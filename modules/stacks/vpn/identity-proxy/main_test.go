package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"mime"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

var table = []person{
	{Login: "owner@example.com", Name: "Owner Ð", Tags: []string{"tag:personal-device", "tag:owner-phone"}},
	{Login: "friend@github", Name: "friend", Tags: []string{"tag:friend-box"}},
}

// peers is a stand-in for tailscale whois, by address.
type peers map[string]*whoIs

func (p peers) add(addr, login, display string, tags ...string) {
	w := &whoIs{}
	w.Node.Tags = tags
	w.UserProfile.LoginName = login
	w.UserProfile.DisplayName = display
	if len(tags) == 0 {
		w.UserProfile.ProfilePicURL = "https://example.com/" + login + ".png"
	}
	p[addr] = w
}

func (p peers) whoIs(_ context.Context, a netip.Addr) (*whoIs, error) {
	if w, ok := p[a.String()]; ok {
		return w, nil
	}
	return nil, errors.New("no such peer")
}

func testPeers() peers {
	p := peers{}
	p.add("100.64.0.1", "owner@example.com", "Tailscale's name for the owner")
	p.add("100.64.0.2", "tagged-devices", "", "tag:personal-device")
	p.add("100.64.0.3", "tagged-devices", "", "tag:shared-server")
	p.add("100.64.0.4", "stranger@example.com", "Stranger")
	p.add("100.64.0.5", "tagged-devices", "", "tag:shared-server", "tag:personal-device")
	p.add("100.64.0.6", "tagged-devices", "", "tag:personal-device", "tag:friend-box")
	p.add("100.64.0.7", "friend@github", "Friend's Tailscale name")
	p.add("100.64.0.8", "tagged-devices", "", "tag:friend-box")
	p.add("100.64.0.10", "", "")
	return p
}

func newChecker(t *testing.T, allow ...string) *checker {
	t.Helper()
	p, err := newPeople(table)
	if err != nil {
		t.Fatal(err)
	}
	c := &checker{whoIs: testPeers().whoIs, people: p}
	if len(allow) > 0 {
		c.allow = map[string]bool{}
		for _, a := range allow {
			c.allow[a] = true
		}
	}
	return c
}

// app records what the app was sent.
type app struct {
	mu  sync.Mutex
	got *http.Request
}

func (a *app) ServeHTTP(_ http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.got = r.Clone(context.Background())
}

func (a *app) take() *http.Request {
	a.mu.Lock()
	defer a.mu.Unlock()
	got := a.got
	a.got = nil
	return got
}

// unixApp serves h on a Unix socket and returns its path.
func unixApp(t *testing.T, h http.Handler) string {
	t.Helper()
	// Short: a socket path has a ~104-byte limit on macOS.
	dir, err := os.MkdirTemp("", "idp")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.RemoveAll(dir) })
	path := filepath.Join(dir, "app.sock")
	l, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	s := &http.Server{Handler: h}
	go s.Serve(l)
	t.Cleanup(func() { s.Close() })
	return path
}

func proxyTo(t *testing.T, upstream string, c *checker) *httptest.Server {
	t.Helper()
	h, err := newProxy(upstream, c)
	if err != nil {
		t.Fatal(err)
	}
	s := httptest.NewServer(h)
	t.Cleanup(s.Close)
	return s
}

type want struct {
	login, name, picture string
}

func TestIdentity(t *testing.T) {
	ownerName := encode("Owner Ð")
	owner := &want{"owner@example.com", ownerName, ""}
	ownerUntagged := &want{"owner@example.com", ownerName, "https://example.com/owner@example.com.png"}
	friend := &want{"friend@github", "friend", ""}
	cases := []struct {
		name    string
		headers [][2]string
		want    *want // nil: 403, never relayed
	}{
		{"untagged, in the table: its login, the table's name", [][2]string{{"X-Forwarded-For", "100.64.0.1"}}, ownerUntagged},
		{"tagged with a person's tag: that person", [][2]string{{"X-Forwarded-For", "100.64.0.2"}}, owner},
		{"a person's tag among others nobody owns", [][2]string{{"X-Forwarded-For", "100.64.0.5"}}, owner},
		{"another person's tag", [][2]string{{"X-Forwarded-For", "100.64.0.8"}}, friend},
		{"untagged, not in the table: its own login", [][2]string{{"X-Forwarded-For", "100.64.0.4"}},
			&want{"stranger@example.com", "Stranger", "https://example.com/stranger@example.com.png"}},
		{"tagged, nobody's tags", [][2]string{{"X-Forwarded-For", "100.64.0.3"}}, nil},
		{"tags of two people", [][2]string{{"X-Forwarded-For", "100.64.0.6"}}, nil},
		{"untagged, no login", [][2]string{{"X-Forwarded-For", "100.64.0.10"}}, nil},
		{"unknown address (whois fails)", [][2]string{{"X-Forwarded-For", "100.64.0.9"}}, nil},
		{"no caller", nil, nil},
		{"a list of addresses", [][2]string{{"X-Forwarded-For", "100.64.0.3, 100.64.0.2"}}, nil},
		{"two headers", [][2]string{{"X-Forwarded-For", "100.64.0.3"}, {"X-Forwarded-For", "100.64.0.2"}}, nil},
		{"not an address", [][2]string{{"X-Forwarded-For", "owner"}}, nil},
		{"a Funnel request", [][2]string{{"X-Forwarded-For", "100.64.0.2"}, {"Tailscale-Funnel-Request", "?1"}}, nil},
		{"forged login, no caller", [][2]string{{"Tailscale-User-Login", "owner@example.com"}}, nil},
		{"forged login, nobody's tag", [][2]string{{"X-Forwarded-For", "100.64.0.3"}, {"Tailscale-User-Login", "owner@example.com"}}, nil},
		{"forged headers on a person's device are replaced", [][2]string{
			{"X-Forwarded-For", "100.64.0.8"},
			{"Tailscale-User-Login", "owner@example.com"},
			{"Tailscale-User-Name", "Owner"},
			{"Tailscale-User-Profile-Pic", "https://evil.example/x.png"},
			{"Tailscale-App-Capabilities", `{"x":[{}]}`},
			{"Tailscale-Headers-Info", "forged"},
		}, friend},
		{"a Connection header naming the login cannot strip it", [][2]string{
			{"X-Forwarded-For", "100.64.0.2"},
			{"Connection", "Tailscale-User-Login, Tailscale-User-Name"},
		}, owner},
	}

	a := &app{}
	for _, upstream := range []struct{ kind, addr string }{
		{"tcp", strings.TrimPrefix(httptest.NewServer(a).URL, "http://")},
		{"unix", "unix:" + unixApp(t, a)},
	} {
		proxy := proxyTo(t, upstream.addr, newChecker(t))
		for _, c := range cases {
			req, _ := http.NewRequest("GET", proxy.URL+"/api/identity", nil)
			req.Host = "kb.example.ts.net"
			req.Header.Set("Origin", "https://kb.example.ts.net")
			for _, h := range c.headers {
				req.Header.Add(h[0], h[1])
			}
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				t.Fatalf("%s, %s: %v", upstream.kind, c.name, err)
			}
			resp.Body.Close()
			got := a.take()
			if c.want == nil {
				if resp.StatusCode != http.StatusForbidden || got != nil {
					t.Errorf("%s, %s: status %d, relayed %v; want 403, not relayed", upstream.kind, c.name, resp.StatusCode, got != nil)
				}
				continue
			}
			if resp.StatusCode != http.StatusOK || got == nil {
				t.Errorf("%s, %s: status %d, relayed %v; want it relayed", upstream.kind, c.name, resp.StatusCode, got != nil)
				continue
			}
			for header, value := range map[string]string{loginHeader: c.want.login, nameHeader: c.want.name, picHeader: c.want.picture} {
				values := got.Header.Values(header)
				if value == "" && len(values) != 0 || value != "" && (len(values) != 1 || values[0] != value) {
					t.Errorf("%s, %s: %s = %q, want %q", upstream.kind, c.name, header, values, value)
				}
			}
			for header := range got.Header {
				if strings.HasPrefix(header, "Tailscale-") && header != loginHeader && header != nameHeader && header != picHeader {
					t.Errorf("%s, %s: %s reached the app", upstream.kind, c.name, header)
				}
			}
			if got.Host != "kb.example.ts.net" || got.Header.Get("Origin") != "https://kb.example.ts.net" {
				t.Errorf("%s, %s: Host %q, Origin %q reached the app", upstream.kind, c.name, got.Host, got.Header.Get("Origin"))
			}
		}
	}
}

// One person, one id: their tagged and untagged devices send one login.
func TestSameLoginFromEveryDevice(t *testing.T) {
	c := newChecker(t)
	logins := map[string]bool{}
	for _, addr := range []string{"100.64.0.1", "100.64.0.2", "100.64.0.5"} {
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("X-Forwarded-For", addr)
		id, err := c.identify(r)
		if err != nil {
			t.Fatalf("%s: %v", addr, err)
		}
		logins[id.Login+"|"+id.Name] = true
	}
	if len(logins) != 1 {
		t.Fatalf("one person, several identities: %v", logins)
	}
}

func TestEncoding(t *testing.T) {
	if got := encode("bytetum@github"); got != "bytetum@github" {
		t.Errorf("ASCII changed: %q", got)
	}
	got := encode("Hoàng Nguyễn")
	if !strings.HasPrefix(got, "=?utf-8?q?") {
		t.Errorf("not Q-encoded: %q", got)
	}
	if back, err := new(mime.WordDecoder).DecodeHeader(got); err != nil || back != "Hoàng Nguyễn" {
		t.Errorf("does not decode back: %q, %v", back, err)
	}
}

func TestAllow(t *testing.T) {
	c := newChecker(t, "owner@example.com")
	for addr, admit := range map[string]bool{
		"100.64.0.1": true,  // the owner, untagged
		"100.64.0.2": true,  // the owner's tagged Mac
		"100.64.0.7": false, // another person, untagged
		"100.64.0.8": false, // another person's tagged device
		"100.64.0.4": false, // someone not in the table
	} {
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("X-Forwarded-For", addr)
		if _, err := c.identify(r); (err == nil) != admit {
			t.Errorf("%s: admitted %v, want %v (%v)", addr, err == nil, admit, err)
		}
	}
}

func TestTable(t *testing.T) {
	for name, list := range map[string][]person{
		"two people, one login": {{Login: "a@x", Name: "a"}, {Login: "a@x", Name: "b"}},
		"two people, one tag":   {{Login: "a@x", Name: "a", Tags: []string{"tag:t"}}, {Login: "b@x", Name: "b", Tags: []string{"tag:t"}}},
		"not a tag":             {{Login: "a@x", Name: "a", Tags: []string{"personal"}}},
		"no name":               {{Login: "a@x"}},
	} {
		if _, err := newPeople(list); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}

// A WebSocket upgrade (kb's /ws) goes through, over a Unix socket, with the
// identity set, and carries bytes both ways.
func TestWebSocket(t *testing.T) {
	var login atomic.Value
	path := unixApp(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Upgrade") != "websocket" {
			http.Error(w, "not an upgrade", http.StatusBadRequest)
			return
		}
		login.Store(r.Header.Get(loginHeader))
		conn, rw, err := http.NewResponseController(w).Hijack()
		if err != nil {
			return
		}
		defer conn.Close()
		fmt.Fprint(rw, "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n")
		rw.Flush()
		line, _ := rw.ReadString('\n')
		fmt.Fprint(rw, "echo: "+line)
		rw.Flush()
	}))
	proxy := proxyTo(t, "unix:"+path, newChecker(t))

	conn, err := net.Dial("tcp", strings.TrimPrefix(proxy.URL, "http://"))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(5 * time.Second))
	fmt.Fprint(conn, "GET /ws HTTP/1.1\r\nHost: kb.example.ts.net\r\nOrigin: https://kb.example.ts.net\r\n"+
		"Connection: Upgrade\r\nUpgrade: websocket\r\nX-Forwarded-For: 100.64.0.2\r\n"+
		"Tailscale-User-Login: forged@example.com\r\n\r\n")
	r := bufio.NewReader(conn)
	resp, err := http.ReadResponse(r, nil)
	if err != nil {
		t.Fatal(err)
	}
	if resp.StatusCode != http.StatusSwitchingProtocols {
		t.Fatalf("status %d, want 101", resp.StatusCode)
	}
	fmt.Fprint(conn, "hello\n")
	line, err := r.ReadString('\n')
	if err != nil || line != "echo: hello\n" {
		t.Fatalf("got %q, %v", line, err)
	}
	if got := login.Load(); got != "owner@example.com" {
		t.Fatalf("the app saw login %v", got)
	}

	// Refused before any upgrade.
	conn2, err := net.Dial("tcp", strings.TrimPrefix(proxy.URL, "http://"))
	if err != nil {
		t.Fatal(err)
	}
	defer conn2.Close()
	conn2.SetDeadline(time.Now().Add(5 * time.Second))
	fmt.Fprint(conn2, "GET /ws HTTP/1.1\r\nHost: kb.example.ts.net\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nX-Forwarded-For: 100.64.0.3\r\n\r\n")
	resp2, err := http.ReadResponse(bufio.NewReader(conn2), nil)
	if err != nil {
		t.Fatal(err)
	}
	if resp2.StatusCode != http.StatusForbidden {
		t.Fatalf("nobody's tag upgraded: status %d", resp2.StatusCode)
	}
}

// A streamed response (server-sent events) is flushed as it comes.
func TestStreaming(t *testing.T) {
	release := make(chan struct{})
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/event-stream")
		fmt.Fprint(w, "data: one\n\n")
		w.(http.Flusher).Flush()
		<-release
	}))
	defer upstream.Close()
	defer close(release)
	proxy := proxyTo(t, strings.TrimPrefix(upstream.URL, "http://"), newChecker(t))
	req, _ := http.NewRequest("GET", proxy.URL+"/events", nil)
	req.Header.Set("X-Forwarded-For", "100.64.0.1")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	resp, err := http.DefaultClient.Do(req.WithContext(ctx))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	line, err := bufio.NewReader(resp.Body).ReadString('\n')
	if err != nil || line != "data: one\n" {
		t.Fatalf("got %q, %v", line, err)
	}
}

// A whois that hangs is cut off, child processes and all.
func TestWhoIsTimeout(t *testing.T) {
	script := filepath.Join(t.TempDir(), "tailscale")
	if err := os.WriteFile(script, []byte("#!/bin/sh\nsleep 60\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	_, err := tailscaleWhoIs(script, 200*time.Millisecond)(context.Background(), netip.MustParseAddr("100.64.0.2"))
	if err == nil {
		t.Fatal("a hanging whois gave an answer")
	}
	if elapsed := time.Since(start); elapsed > 5*time.Second {
		t.Fatalf("a hanging whois took %v", elapsed)
	}
}

// A slow whois is a 403, not a hang.
func TestSlowWhoIsRefused(t *testing.T) {
	script := filepath.Join(t.TempDir(), "tailscale")
	if err := os.WriteFile(script, []byte("#!/bin/sh\nsleep 60\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	p, _ := newPeople(table)
	c := &checker{whoIs: tailscaleWhoIs(script, 200*time.Millisecond), people: p}
	a := &app{}
	proxy := proxyTo(t, strings.TrimPrefix(httptest.NewServer(a).URL, "http://"), c)
	req, _ := http.NewRequest("GET", proxy.URL+"/", nil)
	req.Header.Set("X-Forwarded-For", "100.64.0.1")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden || a.take() != nil {
		t.Fatalf("status %d", resp.StatusCode)
	}
}

// A real whois's answer, read from the CLI's JSON.
func TestWhoIsJSON(t *testing.T) {
	script := filepath.Join(t.TempDir(), "tailscale")
	body := `{"Node":{"Name":"mac.example.ts.net.","Tags":["tag:personal-device"]},"UserProfile":{"LoginName":"tagged-devices","DisplayName":"Tagged Devices"}}`
	if err := os.WriteFile(script, []byte("#!/bin/sh\n[ \"$1 $2 $3\" = 'whois --json 100.64.0.2' ] || exit 1\ncat <<'EOF'\n"+body+"\nEOF\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	who, err := tailscaleWhoIs(script, 5*time.Second)(context.Background(), netip.MustParseAddr("100.64.0.2"))
	if err != nil {
		t.Fatal(err)
	}
	if len(who.Node.Tags) != 1 || who.Node.Tags[0] != "tag:personal-device" || who.UserProfile.LoginName != "tagged-devices" {
		t.Fatalf("read %+v", who)
	}
}

func TestCache(t *testing.T) {
	var calls atomic.Int32
	now := time.Unix(0, 0)
	var clock sync.Mutex
	tick := func(d time.Duration) { clock.Lock(); now = now.Add(d); clock.Unlock() }
	gate := make(chan struct{})
	fail := atomic.Bool{}
	lookup := cachedWhoIs(func(_ context.Context, a netip.Addr) (*whoIs, error) {
		calls.Add(1)
		<-gate
		if fail.Load() {
			return nil, errors.New("whois failed")
		}
		return testPeers().whoIs(context.Background(), a)
	}, 5*time.Second, func() time.Time { clock.Lock(); defer clock.Unlock(); return now })
	addr := netip.MustParseAddr("100.64.0.2")

	// Concurrent lookups of one address share one whois.
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := lookup(context.Background(), addr); err != nil {
				t.Error(err)
			}
		}()
	}
	time.Sleep(50 * time.Millisecond)
	close(gate)
	wg.Wait()
	if n := calls.Load(); n != 1 {
		t.Fatalf("20 concurrent lookups ran %d whois", n)
	}
	// Kept for the TTL, then asked again.
	tick(4 * time.Second)
	lookup(context.Background(), addr)
	if n := calls.Load(); n != 1 {
		t.Fatalf("within the TTL: %d whois", n)
	}
	tick(2 * time.Second)
	lookup(context.Background(), addr)
	if n := calls.Load(); n != 2 {
		t.Fatalf("after the TTL: %d whois", n)
	}
	// A failure is never kept.
	tick(10 * time.Second)
	fail.Store(true)
	if _, err := lookup(context.Background(), addr); err == nil {
		t.Fatal("a failed whois answered")
	}
	fail.Store(false)
	if _, err := lookup(context.Background(), addr); err != nil {
		t.Fatalf("a failure was cached: %v", err)
	}
	if n := calls.Load(); n != 4 {
		t.Fatalf("%d whois, want 4", n)
	}
}
