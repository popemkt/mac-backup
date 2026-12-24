# Backup Strategy

## Principle

This setup should aim for two complementary outcomes:

1. Rebuild the machine from intentional configuration
2. Restore important state that cannot be derived from configuration

Those are different jobs. Nix and Home Manager handle the first well. Backups handle the second.

## The Core Distinction

Backup and reproducibility are not the same thing.

- A backup preserves what exists right now, including drift, stale settings, and accidental state.
- A declarative system preserves what we intended to exist.

Both matter.

If we only back up blindly:
- we keep everything, but we lose clarity about what the machine is supposed to be
- restores can work, but they become archaeology

If we only declare configuration:
- we get a clean rebuild story
- but we lose runtime state, local databases, and app data that matter in practice

The right model is:
- declare what should exist
- back up what became important through use

## What Nix Does Better

Nix, nix-darwin, and Home Manager are best for:
- installed packages
- shell behavior
- system defaults
- known config files
- app selection
- repeatable service configuration

This is valuable because it captures decisions in an intentional, reviewable form.

Benefits:
- easier machine rebuilds
- less configuration drift
- easier code review
- portability across machines
- fewer hidden dependencies on one specific laptop or desktop

## What Backups Do Better

Backups are best for:
- documents and personal files
- application state
- local databases
- logs worth keeping
- agent memory and runtime history
- exported credentials or local secrets that are not managed elsewhere
- expensive-to-recreate data

Benefits:
- protects against mistakes
- preserves stateful apps
- catches things we forgot to model

## Policy For This Repo

Treat this repo as the source of truth for intentional configuration.

That means:
- if something is a preference, setup choice, package list, service definition, or stable config file, prefer modeling it here
- if something is runtime state, user content, or mutable app data, prefer a backup solution outside this repo

## What Belongs Where

### Put In Nix / Home Manager / Dotfiles

Examples:
- package selections
- shell aliases and environment variables
- editor config
- terminal config
- declarative CLI tool lists
- known app config files under `~/.config`
- stable service definitions

Use this repo when the answer to "should this exist on every rebuild?" is yes.

### Put In Mackup

Use Mackup for GUI app settings that are:
- supported by Mackup
- user preferences rather than large mutable state
- better treated as synchronized config than as Nix-managed files

Examples:
- selected GUI application preferences
- editor/app settings that Mackup already knows how to sync

### Put In Regular Backup

Use Time Machine, cloud backup, or another dedicated backup tool for:
- `~/Documents`
- `~/Desktop`
- `~/Downloads` if needed
- `~/Library/Application Support/...` data
- local databases
- caches only if they are expensive enough to justify preserving
- agent state, working memory, indexes, transcripts, and model artifacts

Use backup when the answer to "is this important state produced by usage?" is yes.

## Managed External Data

For large mutable data that should live on the external `Data` volume but still
appear in its original location, use managed symlinks rather than ad hoc moves.

In this repo, the mirrored target tree lives under:

- `/Volumes/Data/workspace/symlinks/User`

The intention is to preserve the original path shape at a glance. For example:

- `~/.ollama` -> `/Volumes/Data/workspace/symlinks/User/.ollama`
- `~/.local/share/uv` -> `/Volumes/Data/workspace/symlinks/User/.local/share/uv`
- `~/Library/Application Support/Claude/vm_bundles` -> `/Volumes/Data/workspace/symlinks/User/Library/Application Support/Claude/vm_bundles`

This is a pragmatic middle ground:

- apps keep seeing the paths they expect
- the external disk carries the bulky state
- the mapping stays legible and can be rebuilt automatically

Prefer this for large, self-contained directories. Avoid using it as a blanket
strategy for all of `~/Library` or the entire home directory.

## kb Opaque Media (`.kb/assets`)

kb node text can reference media as `![alt](assets/x.png)`; the files live in
`~/.dotfiles/.kb/assets/` (W6a media, uploaded via the `asset.upload` action).
The node text is committed (`.kb/nodes.jsonl`), but the media binaries are not.

Decision: `.kb/assets` is user/application state, not configuration. It is
gitignored and owned by a dedicated Mackup backup decision declared in
`modules/darwin/home-manager/mackup.nix` (the `kb` application). The committed
references stay portable; the media itself is a backup concern.

Mechanism — copy-based Mackup, no symlinks:

- Source: `~/.dotfiles/.kb/assets` (the live media directory).
- Destination: `~/Library/Mobile Documents/com~apple~CloudDocs/Mackup/.dotfiles/.kb/assets`
  (iCloud Drive, written by `mackup backup`). The HOME-relative path assumes
  the repo lives at `~/.dotfiles`, a repo invariant shared by both hosts.
- Restore: `mackup restore` copies the media back into `~/.dotfiles/.kb/assets`
  as a real directory. No symlink is ever created, so restore cannot form a
  symlink loop; the only prerequisites are iCloud sign-in and a synced Mackup
  folder.
- Refresh: `asset.upload` writes new media locally immediately; it reaches
  iCloud on the next `mackup backup --force`. Nothing re-runs automatically.

Verification and drift:

- `scripts/check-kb-assets-backup.sh check` proves the directory is covered
  (the Mackup declaration, `.gitignore`, and this doc are all in place) and
  that every `assets/…` reference in committed `.kb/nodes.jsonl` resolves
  under `.kb/assets/`. The commit gate (`intent/gate.sh record`) runs it on
  any commit whose staged paths touch its inputs, and CI's `kb-data` job runs
  it on every push.
- `scripts/check-kb-assets-backup.sh status` reports local vs iCloud state; it
  is part of `scripts/audit-system-discrepancies.sh`. It warns when local media
  is missing from storage (run `mackup backup`) or storage is not restored
  locally (run `mackup restore`), when a locally updated file is newer
  than its stored copy, and when the local `.kb/assets` is itself a symlink
  (even one into Mackup storage) — ownership is copy-only, never a link.

Boundary:

- `.kb/nodes.jsonl` and `.kb/queries/` stay committed in this
  repo — they are source of truth, not backup concerns.
- A committed node reference to `assets/…` is only valid if it resolves under
  `.kb/assets/`; anything outside that directory is rejected by the check.
- Before the first `mackup restore` on a fresh machine the media is absent and
  node references render as broken media — by design, the text stays portable.

## kb Code Trust (`.kb/trust.json`)

<!-- GAP [[01M56SQJF52DWN2T00D510BRQ3]]: kb links name the pinned release by hand. -->
A kb code view runs model-written code in a sandbox: QuickJS until a person
trusts it, a Worker after ([kb's DESIGN.md](https://github.com/popemkt/kb/blob/v0.3.0/DESIGN.md) → Sandbox → Trust). Trust is
the person's gesture over the digest of exactly what runs, recorded in
`~/.dotfiles/.kb/trust.json`, one record per digest and machine.

Decision: **state, and a backup concern.** Trust is a person's decision made
by using kb, not configuration, and it must never travel with the repo:
committing it would let anyone who can push code also push trust in that
code. So it is gitignored, and the Mackup `kb` application owns it beside
`.kb/assets` (`modules/darwin/home-manager/mackup.nix`), copy-based, so a
restored machine gets its decisions back.

- Each record names the machine (its hostname) it was made on, and kb honours
  only this machine's records: the iCloud copy restores onto the other Mac
  without trusting anything there.
- Losing the file costs nothing but the gestures: every code view runs
  untrusted, in QuickJS, until a person trusts it again.

## kb Transaction Tail (`.kb/tx.jsonl`)

The JSONL store records every committed transaction — what was upserted, what
was deleted, when, and which client asked — in `.kb/tx.jsonl`, appended inside
the same write lock as `nodes.jsonl`. Live clients read it to catch up after a
disconnect instead of refetching the whole graph.

Decision: **state, not intent, and not a backup concern either.** The nodes are
the source of truth and they are committed; the tail only says how they got
there, over a window of the last few thousand transactions. Losing it costs one
full graph refetch per connected client and nothing else, so it is neither
committed nor backed up — it is *derived-shaped*: gitignored the way
`nodes.jsonl.bak` and `kb.sqlite-wal` are, and left to be rebuilt by use.

- Gitignored: `.kb/tx.jsonl` plus its `.bak` and `.tmp` siblings.
- Asserted by the `gitignore-covers-derived` harness check.
- The SQLite store keeps its tail in a `tx` table inside `.kb/kb.sqlite`, which
  *is* committed — the same trade `nodes.jsonl` makes, since one file is the
  whole store and splitting the tail out of it would need a second file the
  backend does not have.
- A tail that is missing, truncated or behind its store is a state the store
  reports (`TxTail.isCurrent`), not a failure: clients take a snapshot.

## kb Home Store

<!-- GAP [[01M56SQJF52DWN2T00D510BRQ3]]: kb links name the pinned release by hand. -->
kb remembers the roots a person has opened, their **locations**, as nodes in
a kb root of its own, the home store ([kb's DESIGN.md](https://github.com/popemkt/kb/blob/v0.3.0/DESIGN.md) → Locations): at
`$KB_HOME` when set, else `~/Library/Application Support/kb/home` on macOS and
`${XDG_DATA_HOME:-~/.local/share}/kb/home` on Linux. `kb ui` and `kb init`
register the root they open there.

<!-- GAP [[01M5QJFWFYAKE90KSRNPN4EX78]]: shared-server's home store has no backup. -->
Decision: **state, and a regular backup concern (Time Machine).** The list is
produced by use, not declared, so Nix never writes it: activation does not
register this repository's stores, which register themselves the first time
they are opened.

- Not committed: it lives outside every repository.
- Not Mackup's: a location is an absolute path on one machine, and Mackup
  syncs between popemkt-work and popemkt-personal, so each Mac would list the
  other's paths as missing.
- Losing it costs the list only. The next `kb ui` over a root registers it
  again; labels and pins set by hand are what is lost.

## kb group store (shared-server)

<!-- GAP [[01M9TSC3VDJ269P6JRM862CWCW]]: the group store has no backup. -->
The kb store popemkt and bytetum share on shared-server
(`my.stacks.kb.shared`, [kb-service.md](kb-service.md#group-store)) is
`/srv/kb/.kb`, owned by the system account `kb`. Decision: **state, backed
up off the machine**, like the personal home stores there; nothing copies it
yet. It is everything both people wrote to it, so losing the disk loses it
all. The store's extension selection is part of it (`.kb/extensions.lock.json`):
which marketplaces and extensions it has, and at which commits. Nix declares
only that they are present, so a lost lock comes back at each one's latest
commit, untrusted. `/var/lib/kb` holds only kb's per-user data for
that account, none of it worth a backup: its own home store, which lists the
one root, rebuilt on the next start; the extension cache, restored from the
store's lock on the next start; the trust ledger, which a person rebuilds by
trusting each extension again; and Claude Code's state. The agent's Claude
login in `/var/lib/kb-shared-secrets/agent.env` is a secret, never backed up:
the owner makes a new one ([kb-service.md](kb-service.md#group-store)).

## axioms (shared-server)

popemkt's axioms runs on shared-server as `my.services.axioms-db` (the
database) and `my.services.axioms` (the server), in
`hosts/shared-server/default.nix`. Its state is one directory,
`AXIOMS_STDB_HOME` = `~popemkt/.local/share/axioms/spacetime`:

- `data/`: the SpacetimeDB database: the shared concept graph, every
  person's marks, and the request log.
- `id_ecdsa`, `id_ecdsa.pub`: the keys that sign SpacetimeDB tokens, made on
  the database's first start. Every browser's identity and the server's are
  tokens these keys signed; new keys orphan them all, though the data stays.
- `cli.toml`: the CLI identity that owns the `axioms` database, as which
  the server's start publishes the module. Losing it means the
  database can no longer be updated in place.

Beside it, `~popemkt/.spacetimedb_client_credentials/axioms-server` is the
server's own client identity (what its decompose worker writes as).

Decision: **state, and a regular backup concern.** The graph and marks are
produced by use and expensive to recreate (each concept is a model call).
Nix declares the units and the package; the module the database runs comes
from the package, so nothing in the directory is configuration. Copy it with
`app-axioms-db` stopped (or from a SpacetimeDB snapshot), never mid-write.
<!-- GAP [[01M692TZSTZ7HPR8V4SS77546Q]]: shared-server's axioms state has no backup. -->

## Monitoring (shared-server)

The Beszel hub ([monitoring.md](monitoring.md)) keeps its metrics history,
its one user and its SSH key in `/var/lib/private/beszel-hub`; the alerts
keep which checks are currently wrong, and when each unit last alerted, in
`/var/lib/monitoring`.

Decision: **disposable state, not backed up.** Nix declares the units, the
viewer and the watched system; a lost directory loses only history and
alert bookkeeping, and the next start recreates the rest.

## Marginalia Library

<!-- GAP [[01M66FVYBMPZV44NS7CTC00ST4]]: marginalia-bytetum's backup is not declared here. -->
Marginalia ([marginalia-service.md](marginalia-service.md)) keeps a person's
saved articles, highlights and syntheses in its data directory
(`~/.local/share/marginalia-nix/data` on shared-server: an embedded SurrealDB
`db/` and a content-addressed `blobs/`).

Decision: **state, and a regular backup concern.** Never committed. Its own
backup is the app's: `GET /export` is the whole library as one JSON snapshot
that does not depend on the database engine, and the blobs are immutable, so
a copy of `blobs/` is complete (the app's README → Backup & restore). Copying
the live `db/` is not a backup, since one process holds it.

## Canvas Links Log

`canvas-link` (`modules/stacks/ai-agents/canvas-links/`) records which tldraw
canvases each agent session touched in
`${XDG_STATE_HOME:-~/.local/state}/canvas-links/links.jsonl`, and pushes the
rows to shared-server (`~/.local/state/canvas-links/hosts/<host>.jsonl`).

Decision: **state, and a regular backup concern.** The rows are produced by
use; shared-server's copy is the union of every Mac's, so a lost Mac log is
recoverable from it, and its own backup is the server's.

## Local Proxy CA

The local proxy (`modules/stacks/local-proxy/`) serves loopback apps at
`https://<site>.localhost` under a root CA the Mac makes for itself, in
`/var/db/local-proxy` (root-owned):

- `ca/private/root.key` (0600, in a 0700 directory): the CA's key.
- `ca/root.crt` (0644): its public certificate, which the person enrolls in
  their trust settings (`system-setup enroll local-proxy-trust`).
- `caddy/`: Caddy's intermediate and per-site certificates, made and
  renewed by Caddy itself under that root
  ([lifetimes](local-proxy.md#certificates)).

Decision: **disposable state, never backed up and never committed.** The
daemon marks the directory excluded from Time Machine (a sticky
`tmutil addexclusion`) on every start, before it makes the CA, and
`system-setup status` checks it (`local-proxy-backup-exclusion`). Any other
backup tool that copies `/var/db` needs the same exclusion. A backup would be
one more copy of a key that can vouch for this Mac's `localhost` names,
while losing it costs one enrollment: the daemon makes a
new CA (and drops Caddy's certificates under the old one) on its next start,
and the readiness check reports the new root as untrusted until it is
enrolled again. The CA's name constraint limits it to DNS names under
`localhost` and excludes every IP address. A root nearing expiry (under a year left of ten) is replaced the
same way.

## App Onboarding Checklist

When adding a new app or agent, classify it using this checklist:

1. What is the install surface?
- package, cask, npm global, service, or manual install

2. Where is the config?
- `~/.config/...`
- dotfile in `~/`
- `~/Library/Preferences/...`
- `~/Library/Application Support/...`

3. Where is the mutable state?
- database
- cache
- logs
- memory store
- downloaded models
- user-created content

4. Is the config stable and intentional?
- if yes, model it declaratively

5. Is the data mutable and valuable?
- if yes, back it up outside the dotfiles repo

## Hermes Example

For an agent like Hermes:
- install method belongs in declarative config if possible
- stable config belongs in the repo if practical
- mutable state belongs in a normal backup system

That means:
- config: likely Nix/Home Manager or an explicitly tracked config file
- runtime memory/state: backup solution, not dotfiles

## Philosophy

The goal is not "copy everything."

The goal is:
- keep the machine understandable
- keep important state recoverable
- minimize drift
- preserve intent

Short version:
- declarative config captures what we want
- backups preserve what we accumulated

Both are necessary for a machine that can be rebuilt cleanly and restored realistically.

## NixOS container state

Back up each container app's `my.services.<entry>.dataDir` (normally
`/srv/<entry>`) with owner and permissions. Stop the app for a filesystem copy
so any database and its journal are consistent. Use encrypted backups for
state that contains credentials or messages. On restore, place the files back
under the declared directory before starting the service. The image and
read-only app configuration come from the pinned repository revision.
See [Container apps](app-containers.md) for moving the deployment.
