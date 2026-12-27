# kb service

The `kb` stack owns the packaged CLI and the optional supervised browser UI.
The package (`pkgs/kb`) wraps a release of
[popemkt/kb](https://github.com/popemkt/kb): on the Macs its
platform-independent bundle, on shared-server the archive compiled for Linux,
which runs on the Bun in `pkgs/kb/bun.nix`. Each is pinned like every
[direct release package](github-release-packages.md), and `update-kb.yml` moves
both pins together, hourly. They follow kb's newest release, stable or nightly
(`v<next patch>-nightly.<UTC date>`, published daily when main changed);
`nvfetcher.toml` explains the ordering. kb deletes nightlies after 14 days, so
a nightly pin left that long stops downloading; merge the updater's PR before
then. Links into kb's docs name stable tags only,
since a nightly tag disappears with its release.
Both Macs enable the stack and its supervised browser UI.

## Work instance

`popemkt-work` serves its own home store at
`~/Library/Application Support/kb/home`, separate from the personal and
shared-server graphs. Its launchd agent listens on loopback port 9000;
`vpn.services.kb-work` publishes it as `https://kb-work.taild98079.ts.net`.
The public origin and proxy target derive from the service and kb listener
declarations, and readiness depends on `tailscale-service-kb-work`.
The store is work data: back it up through the work machine's backup policy,
outside personal iCloud/Mackup synchronization.

## What a hosted UI serves

<!-- GAP [[01M56SQJF52DWN2T00D510BRQ3]]: kb links name the pinned release by hand. -->
A hosted UI serves a personal root, never a repository's `.kb`. A committed
store such as this repository's `.kb/nodes.jsonl` belongs to the Git
lifecycle: it changes through deliberate edits committed with the work they
describe. A live UI on it writes every page edit, and every kb upgrade's seed
nodes, into the checkout, and `rebuild` refuses to apply a dirty checkout.

The default root is the person's kb **home store**, kb's own personal root
([kb's DESIGN.md](https://github.com/popemkt/kb/blob/v0.3.0/DESIGN.md) →
Locations): `~/Library/Application Support/kb/home` on macOS and
`~/.local/share/kb/home` on Linux (`$KB_HOME` when set). It already holds the
person's location list, so the hosted page, `kb open` with no argument and
`kb locations` all name the same store. It is state, backed up and never
committed ([backup-strategy.md](backup-strategy.md) → kb Home Store). `kb ui`
creates it on first start and opens an existing one as it is, so nothing
initializes it ahead of time and nothing can clobber it.

Opening another location from the page (the Locations section, ⌘K "Open
location…", `location.open`) starts a separate `kb ui --port 0` on that
root, on a loopback port, and goes to its `http://127.0.0.1:<port>` URL. On a
server reached over the tailnet, that URL is the browser's own loopback, so
the page cannot follow it, and the started server is a plain loopback port
any local account can reach, the exposure the socket deployment below
removes. Opening the dotfiles' location does not itself dirty the checkout,
but every edit made on that page is written into it again. Work on a
repository's `.kb` with the CLI or a local `kb ui` instead, and commit the
result. Stop a server opened this way with `kill` on the pid its
`.kb/ui.json` names.

## shared-server

`hosts/shared-server/default.nix` places each person's home store in
`my.stacks.kb.stores` (`modules/stacks/kb/nixos.nix`), keyed by the
my.services entry each store's UI becomes: popemkt's as the `my.services.kb`
app, published as `svc:kb-popemkt`, and bytetum's as `my.services.kb-bytetum`
(`app = "kb"`), published as `svc:kb-bytetum`. Each listens on the owner-only socket
`/run/kb-<person>/kb.sock` rather than a port, because a request carrying
the UI's Origin acts as that person. The app's `package` is
`pkgs.kb`, run by store path, so a rebuild that moves the kb pin restarts it
(`configs/specs/app-service-contract.md`).

<!-- GAP [[01M7WTAJYW03B2N9ZS36ZJHZ8G]]: kb capture Services ride the tailnet wildcard grant. -->
A store with `capture.enable` also runs a capture-only listener for phones:
`kb ui --capture-only` on the same root, as the owner, as the my.services
entry `<name>-capture` (`app = "kb-capture"`: popemkt's unit is
`app-kb-capture`), on the owner-only socket
`/run/kb-capture-<person>/kb.sock`, published as `svc:kb-capture-<person>`.
It admits only capture version discovery, pairing with a one-use code, and
delivery with the bearer token pairing returns (kb's DESIGN.md → Raw
capture, in the pinned release; no stable tag has it yet); every other
request is refused. The tailnet policy's grant for each listener names only
its owner's own devices (`configs/tailscale/policy.hujson`); until the
tightening pass removes the policy's wildcard grant
([tailscale.md](tailscale.md)), any tailnet member can still connect, and the
pairing code and the device's token are what admit a phone. On
shared-server only popemkt's store has it on; bytetum's stays off until they
ask for it (`capture.enable` on `kb-bytetum`, plus the grant and
auto-approver for `svc:kb-capture-bytetum`).

### Group store

<!-- GAP [[01M9TSC3VDJ269P6JRM862CWCW]]: the group store has no backup. -->
Beside the two personal stores, shared-server serves one store popemkt and
bytetum use together: `my.stacks.kb.shared` in
`hosts/shared-server/default.nix` (`modules/stacks/kb/shared.nix`), the
deployment kb's DESIGN.md describes under Hosted behind a proxy (in the
pinned release; no stable tag has it yet).

- **Who serves it.** The system account `kb` runs `kb ui` on the store at
  `/srv/kb` (`root`), in the unit `kb-shared`. It owns the store, 0700, and
  is its only writer; its own state (kb's per-user data) is `/var/lib/kb`.
  Neither person's account can read the store or open its socket,
  `/run/kb/kb.sock` (a 0700 directory of kb's, the socket 0600).
- **Where.** `svc:kb-shared`, `https://kb-shared.<tailnet>`, the Service
  `serviceName` names; its origin is the UI's `--public-origin`. Never
  Funnel: kb refuses a request Funnel forwards.
- **Who is who.** The Service's requests go through an identity proxy
  first (`modules/stacks/kb/shared-identity.nix`, the vpn stack's
  `identityProxies`): tailscaled → `/run/kb-shared-proxy/kb.sock` (root's
  alone) → the proxy, as `kb` → kb's socket. The proxy asks
  `tailscale whois` who the caller is and names the person from the
  tailnet's people table, `configs/tailscale/people.nix`: an untagged device
  by its login, a tagged one by the person who owns one of its tags
  (popemkt's Macs, `tag:personal-device`, are popemkt). It drops every
  Tailscale-* header the request carries and sets the login, name and
  picture itself, so a person is `tailscale:<login>` from every device. A
  device it cannot name gets 403 from it: a tag nobody owns (shared-server's
  own programs included), tags of two people, an unknown address, a failed
  or slow whois, a Funnel request. kb then decides who is a person here:
  `kb ui --identity-config /etc/kb/identity.json`, generated from `people`
  (`[ "popemkt" "bytetum" ]`, names in the table), lists their logins, and
  kb refuses any other login with 403, page or program; there is never a
  `"*"`. A changed `people` restarts the unit (an open tab keeps the person
  it opened as until then).
- **Adding a person or a tag.** A person: an entry in
  `configs/tailscale/people.nix` (login, tags), their name in `people`, and
  their login and tags in the `svc:kb-shared` grant of
  `configs/tailscale/policy.hujson`. A tag for someone's devices: under
  their entry, on the device in the admin console, and in the grant.
  `scripts/check-tailscale-policy.sh` fails until the grant admits exactly
  the people's logins and tags. The proxy keeps a whois answer for 5 s (each
  `tailscale whois` is a process of about 35 ms, and the page makes many
  requests at once), so a device that loses its tag keeps its person that
  long, and an open tab until its WebSocket closes.
- **Checking the proxy.** `systemctl status kb-shared-proxy.socket
  kb-shared-proxy`; `/run/kb-shared-proxy` and its `kb.sock` are root's
  (0700, 0600). `journalctl -u kb-shared-proxy` says why each request was
  refused (`refused: 100.x.y.z: tags [tag:orca-host] are 0 people's`). As
  root, a request with a device's address (`tailscale status`) shows what
  that device gets: `sudo curl -s -w '%{http_code}\n' --unix-socket
  /run/kb-shared-proxy/kb.sock -H 'Host: kb-shared.<tailnet>' -H
  'X-Forwarded-For: <address>' http://localhost/api/identity` is 200 for a
  person's device and 403 for shared-server's own address.
- **The CLI.** Only `kb` can reach the socket, so a person on the host runs
  the CLI as it: `sudo -u kb env HOME=/var/lib/kb kb --root /srv/kb …`.
  Those writes are a program's, recorded as no person.
- **Extensions: present, not pinned.** `marketplaces` and `extensions` in
  `hosts/shared-server/default.nix` declare what the store has: kb's own
  marketplace, `github:popemkt/kb-extensions` (in the store's scope: the
  index kb's build ships predates Kitty), and Kitty (shared expenses) from
  it. Before every start of `kb ui`, the unit's `kb-shared-extensions` step,
  as `kb`, adds the marketplace if the store lacks it and installs Kitty if
  the store lacks it, into the store's own lock
  (`/srv/kb/.kb/extensions.lock.json`). What the store has it leaves at
  whatever commit kb has it, so dotfiles never move a version back. It also
  restores a locked tree missing from kb's cache. It is offline when nothing
  is missing, never removes or trusts anything, and a failure (GitHub down)
  is logged and leaves the store starting with what it had. kb's cache and
  trust ledger are in `/var/lib/kb/.local/share/kb`.
- **kb owns the version.** The marketplace is added without a ref: kb pins
  the index's commit of the day it adds it, and moves it on an update.
  Update Kitty, index first, as `kb`:

  ```sh
  sudo -u kb env HOME=/var/lib/kb kb --root /srv/kb ext update kitty
  ```

  `kb ext outdated kitty` (same prefix) shows what an update would change,
  without changing anything. The page offers both too, in Settings →
  Extensions, Kitty's menu ("Check for updates", "Update"); that path is
  untested on this store, where every page caller is a person the proxy
  named.
- **A person trusts each new rev.** kb runs no installed code until a person
  approves its digest. After the first deploy, Kitty is installed but
  skipped until someone trusts it as `kb` (below). After an update, the new
  rev waits for the same approval while kb keeps running the last approved
  one. The trust stays across restarts and redeploys.
- **The agent.** kb's agent (the sidebar, and extensions that ask it, such as
  Kitty's AI entry) runs Claude Code, `pkgs.claude-code` on the unit's PATH,
  as `kb`, under the Claude login in `agentEnvironmentFile`,
  `/var/lib/kb-shared-secrets/agent.env`. The unit reads that file if it
  exists and starts without it; the agent then answers "Not logged in".
  The directory is root's (0700), so neither `kb` nor its extensions can
  rewrite it, but the login is in kb's process environment: every trusted
  extension's server code could read it, and every person in `people`
  spends it.
- **Backup.** None yet: `/srv/kb` is state, like the personal stores
  ([backup-strategy.md](backup-strategy.md) → kb group store).

`kb ui` makes an empty store at `/srv/kb` on its first start (tmpfiles
creates the directory, owned by `kb`). To start from an existing store,
copy its `.kb` there, owned by `kb`, before the first start.

Check it on the host after a deploy:

```sh
systemctl status kb-shared
sudo ls -ld /run/kb /run/kb/kb.sock /srv/kb   # drwx------ kb, srw------- kb, drwx------ kb
cat /etc/kb/identity.json
# An unlisted login is refused (403); a listed one is served (200):
sudo curl -s -w '\n%{http_code}\n' --unix-socket /run/kb/kb.sock \
  -H 'Host: kb-shared.taild98079.ts.net' -H 'Origin: https://kb-shared.taild98079.ts.net' \
  -H 'Tailscale-User-Login: stranger@github' http://localhost/api/identity
```

The owner's steps on the host, once (none of them is declared, and an agent
must not do them: the token would enter its transcript):

1. Trust Kitty, after reading the review kb prints (answer `y`):

   ```sh
   sudo -u kb env HOME=/var/lib/kb kb --root /srv/kb ext trust kitty
   ```

   Run it again after every `kb ext update kitty`; the unit's log says when
   one waits: `journalctl -u kb-shared | grep 'waits for a person'`. The
   page's "Review code" in Kitty's menu is the same approval; it is untested
   on this store.

2. Give the agent a Claude login. On any machine where `claude` is signed in
   to the account whose subscription the store should use, run
   `claude setup-token`; it prints a long-lived token. On shared-server:

   ```sh
   sudo install -m 0600 -o root -g root /dev/null /var/lib/kb-shared-secrets/agent.env
   sudo nano /var/lib/kb-shared-secrets/agent.env   # one line: CLAUDE_CODE_OAUTH_TOKEN=<token>
   sudo systemctl restart kb-shared
   ```

   The file is not a restart trigger: restart after every change. Removing
   it and restarting turns the agent off again.

Then check Kitty and the agent:

```sh
journalctl -u kb-shared -b | grep -E 'marketplace|extension'   # the step's log
sudo -u kb env HOME=/var/lib/kb kb --root /srv/kb --json ext list \
  | jq '.output.extensions[] | select(.name == "kitty") | {trusted, enabled, rev: .origin.selection.locked.rev}'
# The agent answers (an error naming the login means step 2 is missing).
# Straight to kb, past the proxy: root can open kb's socket, and the call
# is a program's, as no person.
sudo curl -s --unix-socket /run/kb/kb.sock -H 'Host: kb-shared.taild98079.ts.net' \
  -H 'content-type: application/json' http://localhost/api/action \
  -d '{"id":"ext.agent.complete","input":{"message":"Reply with the word ok."}}'
# The same through the proxy, as the person who owns a device (its address
# from `tailscale status`), the way a page's call arrives:
sudo curl -s --unix-socket /run/kb-shared-proxy/kb.sock -H 'Host: kb-shared.taild98079.ts.net' \
  -H 'X-Forwarded-For: <address>' -H 'content-type: application/json' http://localhost/api/action \
  -d '{"id":"ext.agent.complete","input":{"message":"Reply with the word ok."}}'
```

In the page, Kitty's dock offers the AI entry only while the agent is
available: type an expense in plain words ("I paid 30 for lunch for both of
us") and Kitty drafts it for a person to confirm.

### Pair a phone

kb's Android app (popemkt/kb `apps/android`, README → Pair a store) sends
shares to one of these listeners. On shared-server, signed in as the store's
owner, run:

```sh
kb-pair            # your own store; or name one: kb-pair kb-popemkt
```

It prints the URL and a code, 32 hex characters, valid once for ten
minutes:

```text
Store: kb-popemkt
URL:   https://kb-capture-popemkt.taild98079.ts.net
Code:  097e63ebc5362d9cd4ab74652cc7cb35
Valid once, until 2026-11-20T15:47:47.473Z.
```

In the app, under **Stores**, enter that URL and code and tap **Pair**. The
phone must be on the tailnet as the store's owner. `kb-pair` runs kb's
`capture.pairCode` as you, and refuses a store that is not yours: a code pairs
a device with someone's store, so only its owner issues one.

<!-- GAP [[01M7WTAJDSKJ5H5Q9ES56XG55P]]: shared-server admins can issue kb pairing codes for each other's stores. -->
That refusal is not a boundary between shared-server's administrators. Both
are in `wheel` with passwordless sudo, so either can run `capture.pairCode` as
the other by hand (`sudo -u <owner> kb --root <store> …`) and pair a device
with the other's store; the host's sudo policy is deliberately left as it is.

Revoke a phone on the host with
`kb --root <store> action-invoke '{"id":"capture.revoke","input":{"deviceId":"<id>"}}'`
as the owner.

## Personal instance

<!-- GAP [[01M56SQJF52DWN2T00D510BRQ3]]: kb links name the pinned release by hand. -->
`hosts/popemkt-personal/default.nix` overrides the default root with
`/Volumes/Data/workspace/repos/_brain`, its own graph. The server listens on loopback port 9000. Its
`listenOrigin` supplies the target for `vpn.services.kb`; that service's
computed `publicOrigin` supplies the UI's `--public-origin` argument. The
route, request guard, and health check therefore derive their addresses from
the same declarations. The guard's contract is in
[kb's DESIGN.md](https://github.com/popemkt/kb/blob/v0.3.0/DESIGN.md).

The `org.nixos.kb-ui` user launchd agent executes the Nix-packaged binary with
an explicit `--root`, `--port`, `--no-open`, and, when configured,
`--public-origin`. It starts when the user logs in, restarts if the process
exits, and stops when the user logs out. Its runtime paths are supplied
explicitly; it does not depend on an interactive shell or a source checkout's
`node_modules`. Logs go to `~/Library/Logs/kb-ui.log`.

Apply the declaration with `rtk rebuild`. Stop a manually started kb process
on the same port before applying, so the supervised instance can bind.

## Readiness

`system-setup status` first checks that the declared launchd job is running,
has the evaluated command arguments, and owns the configured listening port.
A manual server cannot satisfy that check. It then checks the declared browser origin's `/api/identity`
with that same `Origin` header, then verifies that the returned `root` is the
configured graph checkout. A process serving only HTML, a request-guard
rejection, or the wrong graph cannot pass. On personal, the check depends on
the existing `tailscale-service-kb` routing and approval check. `rebuild`
already runs this readiness check alongside the system drift audit.

## Other deployments

Use the canonical graph path (resolve symlinks) so it matches kb API identity.

Set `my.stacks.kb.enable` and `server.enable` on the intended host, and
`server.root` only to serve a root other than the home store. Set `server.port` when changing the loopback listener. For a reverse
proxy, set `server.publicOrigin` to the browser origin; for a Tailscale
service, derive it from that service's `publicOrigin` and derive the target
from `server.listenOrigin`, as personal does. Link any routing prerequisite
through the instance's system-setup `dependsOn` declaration.

macOS privacy approvals are external state. A launchd process can be blocked
from reading an external volume even when the same command works in a terminal.
The supervised-listener check exposes this failure and its enrollment action
opens Full Disk Access settings. Authorize the evaluated kb executable there
when required, then restart the job. A new Nix package path may need approval
again. The process uses the user's home as its working directory; the graph
path belongs solely to `--root`.

The served root's `.kb` content remains user data. `kb ui` creates a missing
root as an empty store, so restore a root from backup before starting the
service on a new machine, or it starts empty beside the backup. Backup
ownership follows [backup-strategy.md](backup-strategy.md).
