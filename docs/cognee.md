# Cognee Service

**Switched off since 2026-12-27: no host enables either role.** Nobody was
using it, while on `shared-server` the API held about 11 GB of memory, its model
calls failed (the proxy did not know `LLM_MODEL`) and the UI restarted on a
failing build. The module, its version pins and this document stay, so the rest
describes Cognee as it runs when enabled. To turn it back on, revert the commit
that switched it off (the host switches, the `svc:cognee` target and its two
policy entries), and fix the model and the UI build.

A rebuild does not remove everything. These stay until removed by hand:

- `shared-server`: databases and credentials under popemkt's
  `~/.local/share/cognee` and `~/.local/state/cognee`, the `cognee` uv tool,
  and the `svc:cognee` definition in the Tailscale admin console.
- Each Mac: the Claude Code and Codex plugins and their marketplace (their
  hooks run in every session until uninstalled), `~/.cognee-plugin`,
  `~/.local/state/cognee` with the client key, the `cognee-mcp` uv tool, and on
  `popemkt-personal` the databases from before the move in
  `~/.local/share/cognee`.

Cognee runs as an authenticated private service on `shared-server`, as
popemkt's account (`my.stacks.ai-agents.cognee.server` in
`hosts/shared-server`). The machine configuration owns the deployed version,
process supervision, loopback routing, local model dependencies, and Tailscale
exposure. Cognee's databases and credentials remain mutable state and must be
backed up separately.

It ran on `popemkt-personal` until December 2026. It moved because its
databases (27 GB and growing) filled that Mac's disk, and because systemd units
on a server need no logged-in desktop session to keep running.

## Endpoints

The external origin is:

```text
https://cognee.<tailnet-id>.ts.net
```

The concrete tailnet domain is declared once as
`my.stacks.vpn.tailnetDomain` in `flake.nix`. Both the service host and remote
clients derive their origin from that typed VPN setting, so moving to another
tailnet remains a one-line change.

One loopback gateway at `127.0.0.1:8088` keeps the browser and API on the same
origin:

| Paths | Local target |
|---|---|
| `/` | production Next.js UI on `127.0.0.1:3000` |
| `/api/v1/*`, `/health*`, `/docs*`, `/openapi.json` | Cognee API on `127.0.0.1:8000` |

Tailscale publishes the gateway as the `svc:cognee` Service identity. The API,
UI, CLIProxyAPI, and Ollama do not bind to the LAN.

## First Start

Apply the machine configuration:

```bash
rebuild
```

The first activation of popemkt's Home Manager installs `cognee[ollama]` and
`cognee-mcp`, at the versions pinned in `_sources/uv-pins.json`, in one uv tool
environment and generates credentials. systemd then:

1. starts Cognee's isolated Ollama instance and pulls `nomic-embed-text:latest`
   if it is missing
2. starts the Cognee API
3. downloads and builds the matching production UI
4. starts the Caddy loopback gateway
5. starts the loopback MCP gateway after its agent API key has been provisioned

The Python install and UI build can take several minutes on the first start.
Check detailed health and show the generated login with:

```bash
cognee-status
cognee-credentials
```

Authenticated UI and API file uploads are enabled. Cognee 1.4 first
materializes every multipart upload as a temporary local file, so the service
must permit its loaders to read local paths. The upload endpoint still accepts
file bodies rather than arbitrary server-side path strings, remains behind
Cognee authentication, and is reachable remotely only through the authorized
Tailscale Service.

Open the external origin and sign in to verify the browser UI. The agents that
use Cognee run on the Macs as clients (below); their `cognee-client-setup` pins the lifecycle plugin configs to the
self-hosted origin, which keeps a GUI agent process with stale environment
variables from falling back to Cognee's separate `localhost:8011` development
server.

## Server And Remote Clients

`shared-server` is the sole Cognee server. It owns the API, UI, databases,
graph processing, embeddings, model calls, and backups. The Macs do not run
another Cognee database or model stack.

The server contributes no MCP server or agent plugin to the host's channels:
those reach every person's agents on shared-server, and both would act with
popemkt's key. For the same reason the server runs no MCP bridge: one would
listen on loopback with popemkt's key, open to every account on the host.
Ollama's port (`127.0.0.1:11435`) is open to them too, but it only computes
embeddings and holds no memory. Agents use Cognee from the Macs. They run only
`cognee-mcp` as a
loopback protocol bridge and point their lifecycle plugins at the central HTTPS
origin.

```text
Mac agent   -> 127.0.0.1:8001/mcp -> Tailscale HTTPS -> shared-server Cognee
Mac browser ---------------------> Tailscale HTTPS -> shared-server Cognee UI
```

The local bridge keeps API keys out of Cursor, OMP, and Hermes configuration
files. It stores one per-machine key at:

```text
~/.local/state/cognee/agent-api-key
```

`popemkt-personal` declares the client role with the shared `main_dataset`. The
key it held as the server (`agent-integrations`) is still valid against the
migrated database, so it needs no enrollment; `cognee-client-setup` points its
plugins at the service. `popemkt-work` declares the client role with lifecycle
dataset `work`. After
applying that host's configuration, enroll and verify it from a terminal on the
work Mac:

```bash
rebuild
cognee-client-enroll
cognee-client-status
```

Enrollment registers or signs into a Cognee account, creates an API key named
`agent-popemkt-work`, stores only that key, and configures the lifecycle
plugins. Home Manager registers the loopback endpoint with supported
harnesses. Restart active agent sessions after enrollment.

Use a distinct Cognee account for the work Mac if work knowledge must be
authorization-isolated from personal agents. A distinct dataset name alone
controls normal plugin recall but is not a security boundary for API keys owned
by the same Cognee user. Confirm company policy before sending employer data to
a personally administered machine, even though transport remains inside the
tailnet.

To add another machine, enable `my.stacks.ai-agents.cognee.client`, choose its
dataset, rebuild it, and enroll it. Use one API key per machine so a lost device
can be revoked independently. `cognee-client-enroll --replace` rotates the
local key; revoke the superseded key from Cognee afterward.

Only Cognee knowledge processing is centralized. The coding agents themselves
and any provider-backed inference they invoke continue to run according to
their own configuration.

## Agent Integrations

Cognee uses two integration styles:

| Agents | Integration | Automatic session trace | Shared graph memory |
|---|---|---:|---:|
| Codex, Claude Code | Cognee lifecycle plugin | Yes | Yes |
| Cursor CLI, Oh My Pi, Hermes | Streamable HTTP MCP | No | Yes |

The lifecycle plugins capture prompts, tool traces, and assistant output. They
recall relevant context when a prompt is submitted and sync the session into
graph memory at session end, so these conversations appear in the Cognee
Sessions UI.

MCP clients expose explicit Cognee memory tools. They can search and update the
same graph, but Cognee does not currently ship lifecycle hooks that upload the
complete Cursor, OMP, or Hermes conversation timeline.

### Future: lifecycle tracing for MCP-only agents

TODO: add thin, local lifecycle adapters for Cursor CLI, Oh My Pi, and Hermes
that mirror the behavior of Cognee's Codex and Claude Code plugins. All three
clients expose the events needed to do this without relying on the model to
remember to call an MCP tool.

The per-agent event mapping, shared protocol, repository layout, delivery
phases, and upstream sources are recorded in
[cognee-agent-hooks.md](./cognee-agent-hooks.md).

The adapters should assign one stable, agent-prefixed Cognee session ID per
native conversation; recall context before each prompt; submit paired Q&A and
structured tool traces to `/api/v1/remember/entry`; call `improve` when the
session ends; and preserve native resume semantics. They must be asynchronous
or tightly time-bounded, fail open when Cognee is unavailable, redact likely
credentials, and apply the same field-size caps as the upstream plugins before
persisting tool inputs or outputs. Subagents, retries, compaction, duplicate
events, and abrupt process termination need explicit test coverage. Cursor is
the exception for per-turn recall: its current `beforeSubmitPrompt` hook cannot
inject context, so it can record the full lifecycle but can only add recalled
context at `sessionStart` until Cursor exposes a richer hook.

Until that work lands, the Sessions UI is a complete automatic trace only for
Codex and Claude Code. Cursor, OMP, and Hermes may create partial sessions when
they explicitly use Cognee tools with a stable `session_id`, but the MCP
connection alone is not a lifecycle recorder.

The personal client's agents use `main_dataset`; the work client uses
`work` for its Codex and Claude lifecycle plugins. A dataset is the durable
searchable graph; a session is the traceable prompt/tool/answer timeline that
the lifecycle plugins capture. Choosing a dataset does not disable Sessions.

MCP tools accept their dataset on each call (`dataset_name` for writes and
`datasets` for recall/search); the MCP protocol has no client-wide dataset
setting (observed in cognee-mcp 0.5.4). On the work machine, MCP-only agents
should pass `work`. A separate work user remains the reliable authorization boundary if an
agent supplies another dataset name.

On each Mac (a single-user workstation), one unauthenticated but loopback-only
MCP process listens at:

```text
http://127.0.0.1:8001/mcp
```

It holds the Cognee API key server-side and connects to the authenticated
external Cognee origin. The shared MCP executor gives each harness the
loopback URL. Run `mcp-servers-sync --check` to inspect registration and
`mcp-servers-sync` to register with a harness installed since the last rebuild.

The live Integrations page currently emits `COGNEE_BASE_URL` in MCP snippets,
but `cognee-mcp` reads `COGNEE_SERVICE_URL` (observed in 0.5.4). It also
cannot recover a self-hosted API key because the frontend key helper returns an
empty value (observed in Cognee 1.4.0). The client's MCP launcher sets
`COGNEE_SERVICE_URL`, and `cognee-client-enroll` mints the key through the
authenticated API.

Known upstream limitation, observed in cognee-mcp 0.5.4: in serve mode,
administrative tools such as `list_data` and dataset deletion still take a local-database code
path. Use the Cognee UI or authenticated API for dataset administration. The
remote `remember`, `recall`, `search`, and session-memory routes use the shared
self-hosted service.

## Tailscale Setup

The host declaration configures the local `tailscale serve` endpoint, but the
tailnet must also authorize the Service:

1. create the `svc:cognee` Service in the Tailscale admin console
2. `shared-server` carries the repo-owned `tag:shared-server`; Tailscale
   Service hosts must be tagged nodes
3. enroll the Tailscale GitOps workflow described in
   [tailscale.md](./tailscale.md); the tracked policy owns the Service grant and
   configures `tag:shared-server` as the auto-approver for `svc:cognee`. The
   Service keeps its tailnet-wide name rather than the host's per-person
   `<app>-<owner>` convention, so every client's saved origin survived the move
Application login remains required even for clients allowed by Tailscale.
Grant the work device or user access to `svc:cognee`; it does not host or
advertise a Tailscale Service itself.

## Models

Cognee sends generation requests to popemkt's CLIProxyAPI on shared-server
(`my.stacks.ai-agents.cliProxyApi.user`, a systemd unit run as the same
account). Because other people log in there, that gateway requires a client
key, generated on first activation into `cliProxyApi.clientKeyFile` (mode 0600)
and sent by Cognee; the Macs' gateways need none. It holds its own OAuth logins, separate from the Macs' gateways: two
instances sharing one refresh token would rotate it out from under each other.
Sign it in once, as popemkt on shared-server:

```bash
cli-proxy-api -config ~/.config/cli-proxy-api/config.yaml -codex-login -no-browser
```

The model and endpoint:

```text
model:    openai/gpt-5.6-luna
endpoint: http://127.0.0.1:8317/v1
mode:     Instructor json_mode
```

The generation model is the Codex/OAuth-backed `gpt-5.6-luna`. It replaced
`openai/gemini-3.5-flash-low` (Antigravity) after that provider entered a
multi-day quota/cooldown: every completion retried into `model_cooldown`, the
`/health/detailed` LLM probe timed out after 30s, and the system-setup
"Cognee backend and generation path" check flagged it. CLIProxyAPI must
therefore retain its Codex OAuth state; the `cli-proxy-codex` integration check
validates the model is exposed.

Embeddings are generated locally by a Cognee-only Ollama process on
`127.0.0.1:11435` using `nomic-embed-text:latest` with 768 dimensions.

Cognee deliberately runs its own isolated Ollama instead of reusing the
workstation-wide `~/.ollama`:

- **registry isolation**: a second Ollama sharing `~/.ollama` would corrupt the
  signing key and model registry that the interactive instance also owns
- **model guarantee**: the `cognee-embedding-model` agent keeps
  `nomic-embed-text` present, so embeddings cannot silently break when the
  shared registry is pruned or replaced by interactive use
- **deterministic runtime**: the private daemon pins its own KV-cache and
  flash-attention settings without affecting interactive model loads

The private instance keeps its signing key and configuration in durable state
and its model blobs in durable service data, so routine cache cleanup cannot
make embeddings unavailable:

```text
key/config: ~/.local/state/cognee/ollama-home/.ollama
models:     ~/.local/share/cognee/models
```

Ollama only generates `id_ed25519` at server startup. The key lives in state,
while model blobs live outside the cache cleanup boundary. Both are recoverable:
losing the key regenerates it on restart, and losing the model causes a
re-download.

## State And Backup

Back up these paths together while Cognee is stopped:

```text
~/.local/share/cognee/data
~/.local/share/cognee/system
~/.local/state/cognee/secrets.env
~/.local/state/cognee/agent-api-key
~/.local/state/cognee/ollama-home
```

The two share directories contain uploaded content and databases. The secret
file contains the JWT signing material and initial login password. Losing it
invalidates sessions and can make the generated default credentials
unrecoverable. The agent API key is the recoverable source for the derived
`~/.cognee-plugin/api_key.json` used by the Codex and Claude plugins; both files
must remain mode `0600`. `ollama-home` holds the Cognee Ollama identity key;
it regenerates on restart if lost.

These paths are rebuildable; backing them up is optional:

```text
~/.cache/cognee
~/.cognee/ui-cache
~/.local/state/cognee/logs
~/.local/share/cognee/models
```

`~/.cache/cognee` holds the Caddy/npm build caches. The model directory holds
re-downloadable Ollama blobs, but is deliberately separate from that generic
cache so cache cleanup cannot interrupt embeddings. It may be excluded from
backups if storage matters more than avoiding a re-download. CLIProxyAPI OAuth
state follows its own backup policy.

## Operations

The systemd units are `cognee-api`, `cognee-ui`, `cognee-gateway`,
`cognee-mcp`, `cognee-ollama`, and `cognee-embedding-model`, all run as
popemkt and started at boot without a login session:

```bash
systemctl status 'cognee-*'
journalctl -u cognee-api -f
```

Cognee's own log files live in `~/.local/state/cognee/logs`. Clients fail
closed when the server is offline and recover without re-enrollment when it
returns.

A live copy of SQLite, Ladybug, and LanceDB files is not guaranteed to be
point-in-time consistent. Keep the documented stopped-service backup as the
disaster-recovery copy; client machines intentionally hold no second copy of
the knowledge base.

### Moving the server

Ladybug (the graph store) loads its `json` extension from
`~/.lbdb/extension/<version>/<platform>/`, downloading it on first use. The
pinned Ladybug 0.18.2 asks for extension version 0.18.1, which upstream no
longer serves, so a new host needs it built from LadybugDB's v0.18.2 source
(`cmake -DBUILD_EXTENSIONS=json`, with the `extension` submodule) and copied
there; without it the graph store reports unhealthy. This is gap
`01M9Q82TVYBQPQ50H1VEF8GZR6`.

The relational database stores absolute file paths (`data.raw_data_location`,
`data.original_data_location`, `pipeline_runs.run_info`,
`dataset_database.vector_database_url`). A move to a host with a different home
directory rewrites that prefix in `cognee_db` after copying, while Cognee is
stopped on both hosts. The move from `popemkt-personal` rewrote
`/Users/popemkt/` to `/home/popemkt/`; a copy of the Mac's state as it was is
kept in `~/backups/popemkt-personal` on shared-server.

After changing Cognee's version, model, public URL, or service configuration,
run `rebuild`. The UI build marker includes both the Cognee version and public
URL, so relevant changes trigger a clean dependency install and production
build automatically.
