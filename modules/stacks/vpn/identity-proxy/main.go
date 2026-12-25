// identity-proxy: the front door of an app that trusts a Tailscale login
// header, published as a Tailscale Service (my.stacks.vpn.identityProxies,
// ../nixos.nix). It takes the requests tailscaled sends to its socket
// (systemd's, passed as fd 3), names the person behind each from the
// tailnet's people table (my.stacks.vpn.people, -people), and relays it to
// the app with the identity headers tailscaled itself would set for that
// person. It answers 403 itself to every request it cannot name.
//
// Who is asking: tailscaled's reverse proxy sets X-Forwarded-For to the
// caller's tailnet address, after dropping any X-Forwarded-For the caller
// sent (tailscale ipn/ipnlocal/serve.go, addProxyForwardedHeaders, with
// httputil.ReverseProxy's Rewrite). Only root can open the socket, so that
// address is tailscaled's word. `tailscale whois --json <address>` names
// the device, and the table names the person:
//
//   - untagged: the login it is signed in as (the table's name for it when
//     it is someone's, else the name Tailscale gives);
//   - tagged: the one person whose tags include one of its tags. Tailscale
//     sends no login for a tagged device, so this is what makes a person's
//     tagged machines theirs;
//   - anything else is 403: a tagged device whose tags are nobody's, or
//     more than one person's; an unknown address; a whois that fails or
//     takes longer than -whois-timeout; a Funnel request; anything that is
//     not one address; and, with -allow, a person not in it.
//
// A person is the same from every device: the same login, so the app's id
// for them (kb's tailscale:<login>) is one, and the table's name.
//
// Whatever Tailscale-* headers a request carries are dropped before the
// proxy sets its own. They are set last, after net/http/httputil has
// removed hop-by-hop headers, so a caller's `Connection:` cannot strip
// them. Host, Origin and the rest pass through (kb's request guard reads
// Host and Origin), and so do WebSocket upgrades and streamed responses.
//
// -cache keeps a whois answer per address for that long (0, the default:
// never). A cached answer is what the proxy acts on until it expires, so a
// device that loses a tag, or a person removed from the table's tags, keeps
// that identity for at most that long. Failures are never cached.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"mime"
	"net"
	"net/http"
	"net/http/httputil"
	"net/netip"
	"net/url"
	"os"
	"os/exec"
	"strings"
	"sync"
	"time"
)

const (
	loginHeader = "Tailscale-User-Login"
	nameHeader  = "Tailscale-User-Name"
	picHeader   = "Tailscale-User-Profile-Pic"
)

// The fields of tailscale's apitype.WhoIsResponse the proxy reads.
type whoIs struct {
	Node struct {
		Tags []string
	}
	UserProfile struct {
		LoginName     string
		DisplayName   string
		ProfilePicURL string
	}
}

// whoIsFunc names the device at a tailnet address.
type whoIsFunc func(ctx context.Context, addr netip.Addr) (*whoIs, error)

func tailscaleWhoIs(tailscale string, timeout time.Duration) whoIsFunc {
	return func(ctx context.Context, addr netip.Addr) (*whoIs, error) {
		ctx, cancel := context.WithTimeout(ctx, timeout)
		defer cancel()
		cmd := exec.CommandContext(ctx, tailscale, "whois", "--json", addr.String())
		// Stop waiting on its output too, should a child outlive it.
		cmd.WaitDelay = time.Second
		out, err := cmd.Output()
		if err != nil {
			return nil, err
		}
		var who whoIs
		if err := json.Unmarshal(out, &who); err != nil {
			return nil, err
		}
		return &who, nil
	}
}

// cachedWhoIs keeps each successful answer for ttl, and makes concurrent
// lookups of one address share a single whois.
func cachedWhoIs(lookup whoIsFunc, ttl time.Duration, now func() time.Time) whoIsFunc {
	type entry struct {
		who     *whoIs
		err     error
		expires time.Time
		done    chan struct{}
	}
	var mu sync.Mutex
	entries := map[netip.Addr]*entry{}
	return func(ctx context.Context, addr netip.Addr) (*whoIs, error) {
		mu.Lock()
		e, ok := entries[addr]
		if ok {
			select {
			case <-e.done:
				if e.err == nil && now().Before(e.expires) {
					mu.Unlock()
					return e.who, nil
				}
				ok = false
			default:
			}
		}
		if !ok {
			e = &entry{done: make(chan struct{})}
			entries[addr] = e
			mu.Unlock()
			// Not the request's context: a lookup others wait on outlives
			// the request that started it. tailscaleWhoIs bounds it.
			e.who, e.err = lookup(context.Background(), addr)
			e.expires = now().Add(ttl)
			mu.Lock()
			if e.err != nil && entries[addr] == e {
				delete(entries, addr)
			}
			close(e.done)
			mu.Unlock()
			return e.who, e.err
		}
		mu.Unlock()
		select {
		case <-e.done:
			return e.who, e.err
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
}

// A person in the tailnet's people table.
type person struct {
	Login string   `json:"login"`
	Name  string   `json:"name"`
	Tags  []string `json:"tags"`
}

// The identity a request is relayed with.
type identity struct {
	Login, Name, Picture string
}

type people struct {
	byLogin map[string]person
	byTag   map[string]person
}

func newPeople(list []person) (*people, error) {
	p := &people{byLogin: map[string]person{}, byTag: map[string]person{}}
	for _, one := range list {
		if one.Login == "" || one.Name == "" {
			return nil, fmt.Errorf("a person needs a login and a name: %+v", one)
		}
		if _, dup := p.byLogin[one.Login]; dup {
			return nil, fmt.Errorf("two people have the login %s", one.Login)
		}
		p.byLogin[one.Login] = one
		for _, tag := range one.Tags {
			if !strings.HasPrefix(tag, "tag:") {
				return nil, fmt.Errorf("%s: %q is not a tag", one.Login, tag)
			}
			if other, dup := p.byTag[tag]; dup {
				return nil, fmt.Errorf("%s is both %s's and %s's", tag, other.Login, one.Login)
			}
			p.byTag[tag] = one
		}
	}
	return p, nil
}

type checker struct {
	whoIs  whoIsFunc
	people *people
	// Logins let through; nil lets through everyone named.
	allow map[string]bool
}

// callerAddr is the one address tailscaled put in X-Forwarded-For.
func callerAddr(h http.Header) (netip.Addr, error) {
	if h.Get("Tailscale-Funnel-Request") != "" {
		return netip.Addr{}, errors.New("a Funnel request")
	}
	values := h.Values("X-Forwarded-For")
	if len(values) != 1 {
		return netip.Addr{}, errors.New("not exactly one X-Forwarded-For")
	}
	addr, err := netip.ParseAddr(strings.TrimSpace(values[0]))
	if err != nil {
		return netip.Addr{}, errors.New("X-Forwarded-For is not one address")
	}
	return addr, nil
}

// identify names the person behind a request, or says why it cannot.
func (c *checker) identify(r *http.Request) (identity, error) {
	addr, err := callerAddr(r.Header)
	if err != nil {
		return identity{}, err
	}
	who, err := c.whoIs(r.Context(), addr)
	if err != nil {
		return identity{}, fmt.Errorf("%s: whois: %w", addr, err)
	}
	var id identity
	if len(who.Node.Tags) == 0 {
		login := who.UserProfile.LoginName
		if login == "" {
			return identity{}, fmt.Errorf("%s: untagged, with no login", addr)
		}
		id = identity{Login: login, Name: who.UserProfile.DisplayName, Picture: who.UserProfile.ProfilePicURL}
		if p, ok := c.people.byLogin[login]; ok {
			id.Name = p.Name
		}
	} else {
		owners := map[string]person{}
		for _, tag := range who.Node.Tags {
			if p, ok := c.people.byTag[tag]; ok {
				owners[p.Login] = p
			}
		}
		if len(owners) != 1 {
			return identity{}, fmt.Errorf("%s: tags %v are %d people's", addr, who.Node.Tags, len(owners))
		}
		for _, p := range owners {
			id = identity{Login: p.Login, Name: p.Name}
		}
	}
	if c.allow != nil && !c.allow[id.Login] {
		return identity{}, fmt.Errorf("%s: %s is not allowed here", addr, id.Login)
	}
	return id, nil
}

// encode is how tailscaled sends a header value: RFC 2047 Q-encoding when
// it is not plain ASCII (ipn/ipnlocal/serve.go, encTailscaleHeaderValue).
func encode(v string) string {
	return mime.QEncoding.Encode("utf-8", v)
}

type identityKey struct{}

// newProxy relays the requests it can name to upstream and refuses the
// rest. upstream is http://host:port, or unix:/path for a Unix socket.
func newProxy(upstream string, c *checker) (http.Handler, error) {
	target := &url.URL{Scheme: "http"}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	if path, ok := strings.CutPrefix(upstream, "unix:"); ok {
		if !strings.HasPrefix(path, "/") {
			return nil, fmt.Errorf("upstream %s: a Unix socket's path must be absolute", upstream)
		}
		target.Host = "localhost"
		transport.Proxy = nil
		transport.DialContext = func(ctx context.Context, _, _ string) (net.Conn, error) {
			var d net.Dialer
			return d.DialContext(ctx, "unix", path)
		}
	} else {
		if _, _, err := net.SplitHostPort(upstream); err != nil {
			return nil, fmt.Errorf("upstream %s: neither host:port nor unix:/path", upstream)
		}
		target.Host = upstream
	}
	relay := &httputil.ReverseProxy{
		// Rewrite (not Director): the outbound request carries none of the
		// inbound X-Forwarded-* headers, and it runs after hop-by-hop
		// headers are gone, so what it sets reaches the app.
		Rewrite: func(pr *httputil.ProxyRequest) {
			pr.SetURL(target)
			pr.Out.Host = pr.In.Host
			for name := range pr.Out.Header {
				if strings.HasPrefix(name, "Tailscale-") {
					pr.Out.Header.Del(name)
				}
			}
			id := pr.In.Context().Value(identityKey{}).(identity)
			pr.Out.Header.Set(loginHeader, encode(id.Login))
			if id.Name != "" {
				pr.Out.Header.Set(nameHeader, encode(id.Name))
			}
			if id.Picture != "" {
				pr.Out.Header.Set(picHeader, id.Picture)
			}
		},
		Transport: transport,
		// Live updates (server-sent events) go out as they come.
		FlushInterval: -1,
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id, err := c.identify(r)
		if err != nil {
			log.Printf("refused: %v", err)
			http.Error(w, "Not for this device: the tailnet's people table does not name it.", http.StatusForbidden)
			return
		}
		relay.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), identityKey{}, id)))
	}), nil
}

func main() {
	upstream := flag.String("upstream", "", "the app: host:port, or unix:/path")
	tailscale := flag.String("tailscale", "tailscale", "the tailscale CLI")
	peopleFile := flag.String("people", "", "the people table, JSON: [{login, name, tags}]")
	allow := flag.String("allow", "", "comma-separated logins let through (empty: everyone named)")
	cache := flag.Duration("cache", 0, "how long a whois answer is kept per address (0: never)")
	timeout := flag.Duration("whois-timeout", 5*time.Second, "how long a whois may take")
	flag.Parse()
	if *upstream == "" || *peopleFile == "" {
		log.Fatal("-upstream and -people are required")
	}
	data, err := os.ReadFile(*peopleFile)
	if err != nil {
		log.Fatal(err)
	}
	var list []person
	if err := json.Unmarshal(data, &list); err != nil {
		log.Fatalf("%s: %v", *peopleFile, err)
	}
	table, err := newPeople(list)
	if err != nil {
		log.Fatalf("%s: %v", *peopleFile, err)
	}
	c := &checker{whoIs: tailscaleWhoIs(*tailscale, *timeout), people: table}
	if *cache > 0 {
		c.whoIs = cachedWhoIs(c.whoIs, *cache, time.Now)
	}
	if *allow != "" {
		c.allow = map[string]bool{}
		for _, login := range strings.Split(*allow, ",") {
			c.allow[login] = true
		}
	}
	handler, err := newProxy(*upstream, c)
	if err != nil {
		log.Fatal(err)
	}
	if os.Getenv("LISTEN_FDS") != "1" {
		log.Fatal("expects one socket from systemd (LISTEN_FDS=1)")
	}
	listener, err := net.FileListener(os.NewFile(3, "socket"))
	if err != nil {
		log.Fatal(err)
	}
	server := &http.Server{Handler: handler, ReadHeaderTimeout: 30 * time.Second}
	log.Fatal(server.Serve(listener))
}
