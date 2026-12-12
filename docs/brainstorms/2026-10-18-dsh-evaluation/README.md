# dsh as a replacement for T3 Code and Orca

Evaluation of 2026-10-18, written on `shared-server` for a trial on
`popemkt-work` on 2026-10-19. The owner wants dsh mainly for its
customizability. This file judges it for **production use, not a demo**, in
the owner's priority order:

1. provider connections that break no provider's terms;
2. orchestration (cross-agent delegation, threads, messages between agents);
3. the plugin story, including whether dsh can replace **Orca on the work
   machine**.

Every other T3 feature is secondary and covered briefly. Nothing was
installed, no Nix configuration changed, and no credential was used. The
Nix change in [the plan](#plan-for-popemkt-work-2026-10-19) is a proposal
only. This file is uncommitted, so the owner reviews it first.

**In one paragraph.**
- **Verdict: no-go as a replacement, go for a bounded trial alongside T3 and
  Orca.**
- dsh ([deepseek-ai/deepseek-harness](https://github.com/deepseek-ai/deepseek-harness))
  is a genuinely customizable, MIT-licensed, everything-is-a-plugin harness.
  But it is not production software yet:
  - all 31 releases are prereleases;
  - the README promises breaking changes;
  - issues are disabled and external pull requests are refused;
  - three DeepSeek engineers wrote 55% of the commits.
- It can reach Claude and Codex in a ToS-clean way, through its official
  Claude Agent SDK and `codex app-server` subagent bundles. Each of those is
  **one-shot**, though: no follow-up, steering or streaming. dsh's own main
  loop needs a pay-per-token API key.
- Several *other* routes it ships or that its ecosystem offers are not clean:
  - pi-ai's built-in Claude Pro/Max OAuth;
  - Codex OAuth reuse;
  - Cursor token scraping;
  - `dsh-our-free-model`.
  These must stay off.
- **Orchestration** is native but shallow. Messaging is parent↔child only;
  peer messaging and worktrees are experimental. There is no MCP server
  surface for outside agents.
- **Orca**'s worktree board, many live terminals, Linear/Jira, computer use
  and experimental orchestration have no reputable dsh equivalent.
- **Tomorrow's trial** therefore runs dsh on loopback, pinned to
  0.2.1-rc.2, with DeepSeek uploads off. It tests (a), (b) and (c) end to
  end and leaves T3 and Orca untouched.

## Contents

- [Identities](#identities)
- [Production readiness](#production-readiness)
- [Priority A — provider connections and terms of service](#priority-a--provider-connections-and-terms-of-service)
- [Priority B — orchestration](#priority-b--orchestration)
- [Priority C — plugins, and replacing Orca](#priority-c--plugins-and-replacing-orca)
- [Secondary features](#secondary-features)
- [Gaps and recommendations](#gaps-and-recommendations)
- [Go / no-go](#go--no-go)
- [Plan for popemkt-work, 2026-10-19](#plan-for-popemkt-work-2026-10-19)
- [Sources](#sources)

**How to read the sources.**
- `dsh:<path>` is a file at tag `dsh-v0.2.1-rc.2` of
  `https://github.com/deepseek-ai/deepseek-harness/blob/dsh-v0.2.1-rc.2/<path>`.
- `t3:<region>` is a source region embedded in the installed T3 0.1.0 server
  binary
  (`~/.local/lib/node_modules/t3/node_modules/@t3code/t3-linux-x64/t3`), whose
  upstream is [pingdotgg/t3code](https://github.com/pingdotgg/t3code).
- `orca:<path>` is a file in [stablyai/orca](https://github.com/stablyai/orca),
  under `docs/site/content/docs/` unless the path says otherwise.
- `repo:<path>` is a file in this repository.
- Facts marked *(docs)* come from a project's own documentation and were not
  checked in code. Facts marked *(3P)* come from third parties.

## Identities

| Name the owner used | Settled on | Maintainer | License | Maturity / activity (2026-10-18) | Why this one |
|---|---|---|---|---|---|
| dsh | [deepseek-ai/deepseek-harness](https://github.com/deepseek-ai/deepseek-harness), npm `@deepseek-ai/dsh`, binary `dsh` | DeepSeek (org `deepseek-ai`). npm publishers: `imccyu` and `tianyicui-deepseek` | MIT | Created 2026-08-13, last push 2026-10-17. 31 releases, all prerelease; latest `dsh-v0.2.1-rc.2` (2026-10-17). npm dist-tags: `latest` = 0.2.0-rc.2, `next` = 0.2.1-rc.2. About 253k stars | It is the only project that calls itself "dsh" and is an agent harness. It is also the `@deepseek-ai/dsh` that `repo:modules/stacks/ai-agents/default.nix` already installs on both Macs |
| paseo | [getpaseo/paseo](https://github.com/getpaseo/paseo) (paseo.sh) | Mohamed Boudra (`boudra`, about 4,986 of the commits; the next contributor has 35) | **Apache-2.0.** GitHub shows `NOASSERTION` only because the root `LICENSE` has a custom header. One web summary said AGPL; the LICENSE file says otherwise | Created 2025-10-13. 206 releases; latest v0.12.0-beta.3 (2026-10-18). About 21k stars. One-person project | The only coding-agent orchestrator by that name. Forks such as kapdon/paseo and Aias00/paseo are copies |
| claxedo / claxexo | [kyashrathore/Claxedo](https://github.com/kyashrathore/Claxedo) (claxedo.com), npm `@claxedo/*` | Yash Rathore, sole npm maintainer. Git history is one squashed commit | MIT. The root copyright reads "opencode", because it is a hard fork of OpenCode. Five private packages carry no license field | Created 2026-03-01, about 89 stars, packages at 0.8.0. Early stage | "claxexo" matches nothing on GitHub or npm. "Claxedo" matches exactly one project, which compares itself to T3 Code ([claxedo.com/compare/t3-code](https://claxedo.com/compare/t3-code)) |
| Orca (the tool being replaced on work) | [stablyai/orca](https://github.com/stablyai/orca), cask `stablyai/orca/orca` | Stably, a YC-backed company. Copyright Lovecast Inc. | MIT, mobile relay included (`orca:cloud/README.md`) | v1.4.229 (2026-10-17), shipping about daily. Orchestration and Chat UI are labelled experimental, mobile beta | `repo:modules/stacks/ai-agents/default.nix` installs exactly this tap |

**Ambiguities, for the record:**
- **Popularity numbers are inconsistent.**
  - Press reports dsh star counts from 95k to 672k; the GitHub API says
    252,930.
  - The `dsh-plugin` topic is padded with unrelated popular repositories,
    such as morluto/rea and reactive-resume.
  - `Ebony-Vinyl/dsh-our-free-model` has 24k stars at less than a month
    old.
  - Treat stars as noise.
- **Several "dsh desktop" apps exist.**
  - The official Electron app is in the repository (`dsh:apps/desktop`),
    but releases attach no binaries.
  - `dataelement/dsh-desktop` comes from an established company *(3P)*.
  - `anywhere-labs/dsh-desktop` (org created 2026-05, downloads from
    dshdesktop.cn) and `dsh-tauri` are unofficial.
  - This plan uses only the npm CLI and `dsh web`.

## Production readiness

Each row compares dsh with what the owner runs today.

| Criterion | dsh | T3 Code | Orca |
|---|---|---|---|
| Stability promise | README: "developer preview… THERE WILL BE COMPATIBILITY-BREAKING CHANGES". `SAFETY.md`: "not undergone a security audit" (`dsh:README.md`, `dsh:SAFETY.md`) | 0.1.0, daily use, 3,102 open issues | Experimental flags on orchestration, Chat UI and mobile (`orca:cli/orchestration.mdx`, `orca:mobile.mdx`) |
| Release cadence | 31 tags from 2026-08-17 to 2026-10-17, **none stable** (`/releases/latest` returns 404). On npm, `latest` (0.2.0-rc.2 of 09-29) lags `next` (0.2.1-rc.2) | Continuous | About 230 patch releases in 7 months |
| Bus factor | 44 contributors. tianyicui has 31.6% of commits; the top three (tianyicui, LegGasai, imccyu) have 54.7%. "Cannot accept external pull requests" (`dsh:CONTRIBUTING.md`). Issues disabled; bugs go to Discussions | Company-backed (ping.gg), MIT | Company-backed (Stably) |
| Breaking-change history | No CHANGELOG. Per-version upgrade guides instead; 0.2.1-alpha.1 alone has 23 entries (`dsh:docs/upgrade-guide/`). Session format went v0→v4, with 20 persistence-schema changes since 09-11 (`dsh:docs/persistence-changes/`). A plugin-compatibility field `engines.dsh` arrived only in alpha.3 | — | "CLI and computer-use flags may still shift" (release notes) |
| Secrets | Provider keys in **plaintext YAML** at `$DSH_HOME/.credentials.yaml`. dsh refuses to load it unless the mode is 0600, but any process running as the user can read it. OS keychain is "deferred". Falls back to environment, then project `.env`, then home `.env` (`dsh:packages/credentials/credentials-local/README.md`) | Delegates to each CLI's login. Cursor and Antigravity keys sit in T3's own store (`t3:provider-cursor/src/server/credentialStore.ts`) | Delegates to each CLI's login |
| Default data egress | **Session-log upload to DeepSeek is on by default.** It appends the session log, up to 8 MiB, to every request against the official DeepSeek API, and re-enabling it later uploads events recorded while it was off (`dsh:packages/session/session-log-deepseek/README.md`). OpenTelemetry uploads on feedback; desktop analytics on. Opt out with `DSH_TELEMETRY_DISABLED` (`dsh:packages/bundle/base/cordis.patch.yml`) | — | Anonymous telemetry on; `DO_NOT_TRACK=1` turns it off (`orca:telemetry.mdx`) |
| Web auth / bind | Loopback 127.0.0.1:3080 by default; wildcard addresses rejected. Single owner: a launch token in the printed URL is swapped for a signed cookie, behind a Host allowlist (`dsh:docs/cli-help.md`, `dsh:docs/user/guide/public-deployments.md`) | Pairing tokens with scopes and TTL; DPoP-bound sessions (`t3:src/auth/*`) | One-time pairing code, device token |
| Crash recovery | Append-only JSONL sessions, zstd history. A checkpoint is written before every model request and tool call, failing closed; an interrupted tool call returns "unknown" (`dsh:packages/session/session-persistence-jsonl/README.md`, `session-checkpoint-policy/README.md`) *(docs)* | SQLite (`~/.t3/userdata/statev2.sqlite`), managed by systemd here | Terminal scrollback and session restore across restarts |
| Logs | Console logger with per-logger levels (`dsh:vendor/logger-console/README.md`). Desktop crash reports in `~/Library/Logs/DeepSeek Harness`. No documented structured log file for the CLI | journald here | — |
| Update path | npm, or the desktop app's 10-minute Nightly poll with DeepSeek-enforceable **mandatory update policies** (`dsh:apps/desktop/README.md#updates`). Plugins are pnpm installs into the profile, with no auto-update. Plugins run **in-process with full user privileges** (`dsh:SAFETY.md`) | `update-npm-globals` here, cask on the Mac | Cask |
| Packaging in this repo | Already an npm global in ai-agents on both Macs since 2026-08-15 (`90f1b0231`). nixpkgs has `deepseek-harness` 0.2.1-alpha.3, **Linux only** (`pkgs/by-name/de/deepseek-harness/package.nix`) | `t3-code` stack: cask on darwin, npm plus systemd on NixOS | Cask |

**Readiness verdict.** dsh is not production-ready.
- **Stability:** there is no stable release, the format churns weekly, and
  outside contributors have no route to fix anything.
- **Secrets:** they are stored in plaintext.
- **Data egress:** session-log upload to DeepSeek is on by default.

That last point decides how a *work* machine may use it. The trial must turn
the upload off before the first session, and should not route work code to
DeepSeek's API at all.

## Priority A — provider connections and terms of service

### The bar

These count as acceptable:
- the official CLIs and SDKs: the Claude Code CLI and Claude Agent SDK, the
  Codex CLI and app-server, `cursor-agent`, and the Grok, OpenCode, Pi and
  Muse CLIs;
- official API keys.

These are disqualifying:
- reusing a subscription's OAuth token outside the official client;
- impersonating a client;
- scraped or reverse-engineered consumer endpoints;
- account pools and sharing proxies.

Anthropic's rule, quoted from
[Legal and compliance → Authentication and credential use](https://code.claude.com/docs/en/legal-and-compliance):

> **OAuth authentication** is intended exclusively for purchasers of Claude
> Free, Pro, Max, Team, and Enterprise subscription plans and is designed to
> support ordinary use of Claude Code and other native Anthropic applications.
> … Anthropic does not permit third-party developers to offer Claude.ai login
> into their own applications, or to route requests through Free, Pro, or Max
> plan credentials on behalf of their users. Moreover, developers may not
> collect, store, or intermediate Claude.ai credentials or session tokens —
> sign-in to a Claude account must complete through Anthropic's own flow.
> … Nor does it prevent an end user from signing in to the unmodified Claude
> Code binary with their own Claude subscription …

The last sentence is the carve-out every clean route below relies on: the
user's own login, used by the **unmodified** Claude Code binary. That
includes the binary the Agent SDK bundles.

### Per provider: T3 today versus dsh

| Provider | How T3 drives it (source) | Clean route in dsh | dsh routes to avoid | Verdict for dsh |
|---|---|---|---|---|
| **Claude** | Bundled `@anthropic-ai/claude-agent-sdk` 0.3.276 with `pathToClaudeCodeExecutable` set to the user's `claude`. Login stays with the CLI (`t3:ClaudeDriver.ts`, `ClaudeAdapterV2.ts`) | **(1)** Official bundle `@deepseek-ai/dsh-subagent-claude-code`: pinned Agent SDK 0.3.263, its own bundled Claude Code runtime, "native Claude settings and authentication remain authoritative", credential-shaped variables scrubbed (`dsh:packages/subagent/subagent-claude-code/README.md`). This is the end-user carve-out, the same posture as T3. **(2)** An Anthropic Console API key on the native pi-ai route. This is the cleanest and is metered | pi-ai's built-in **"Claude Pro/Max" OAuth**. It uses Claude Code's client ID, sends `user-agent: claude-cli/2.1.280` and the `claude-code-20250219,oauth-2025-04-20` betas, and fires for any `sk-ant-oat` token, including `ANTHROPIC_OAUTH_TOKEN` (pi-ai 1.1.0 `dist/auth/oauth/anthropic.js`, `dist/api/anthropic-messages.js`). Plugins: TrueNix/dsh-anthropic-oauth (reads `~/.claude/.credentials.json`), antonio-mastropaolo/dsh-anthropic-membership, GooDAnDReaDY/dsh-subscriptions | **Clean via (1) or (2) only.** (1) is one-shot (see [B](#priority-b--orchestration)) |
| **Codex** | `codex app-server` over JSON-RPC, using `CODEX_HOME` (`t3:CodexDriver.ts`, `CodexAdapterV2.ts`) | Official bundle `@deepseek-ai/dsh-subagent-codex`: spawns pinned `@openai/codex` 0.153.4 **`app-server`**, one ephemeral thread per task, native `CODEX_HOME` auth (`dsh:packages/subagent/subagent-codex/src/wire.ts`). That is the official client, so it is clean. An OpenAI API key on pi-ai is also clean; dsh refuses ChatGPT sign-in for `openai` (`dsh:packages/llm/llm-pi-ai/src/login.ts`) | pi-ai's `openai-codex` route: its own PKCE flow with Codex's client ID against `chatgpt.com/backend-api`. Plugins: WSL043/dsh-codex-subscription, franksong2702/dsh-codex-connect, Yan-Zero/dsh-codex, suntianc/dsh-codex-auth (reuses `~/.codex/auth.json`) | **Clean via the app-server bundle or an API key.** The OAuth routes are grey (see [OpenAI](#openai--chatgpt-plans)) |
| **Cursor** | `@cursor/sdk`, signed in or with `CURSOR_API_KEY`, credentials in T3's store (`t3:provider-cursor/src/server/{auth,CursorSdk}.ts`). Disabled on this server | Official `@deepseek-ai/dsh-subagent-acp` with `command: cursor-agent` and ACP arguments. Official CLI, so the mechanism is clean. `cursor-agent` is not installed on either Mac, and its ACP flags must be checked with `cursor-agent --help` | greatyao/dsh-connect-cursor (reads the token from `state.vscdb`, calls private `api2.cursor.sh`), NOirBRight/dsh-llm-cursor, orrinzeng/dsh-cursor-subscription, GooDAnDReaDY/dsh-subscriptions | **Clean in principle, untested.** Not in tomorrow's trial |
| **Grok** | ACP: `grok agent stdio`; `grok login` or `XAI_API_KEY` (`t3:provider-grok/src/server/acpSupport.ts`) | `dsh-subagent-acp` with `command: grok`, `args: [agent, stdio]`, or an xAI API key on pi-ai | NOirBRight/dsh-llm-grok, MaRi23333/dsh-grok-kit (SuperGrok OAuth) | **Clean via the official CLI or an API key.** Grok is not installed on either Mac |
| **OpenCode** | HTTP to a spawned `opencode serve` (`t3:OpenCodeRuntime.ts`) | `dsh-subagent-acp` with `opencode acp` (check the subcommand with `opencode --help`; it is installed via npm `opencode-ai`), or an OpenCode API key on pi-ai | **Ebony-Vinyl/dsh-our-free-model**: calls `opencode.ai/inference` with the shared literal `Bearer public` and forges the OpenCode CLI's user-agent, session-id encoding and tool fingerprints to pass the free-tier gate. It also pools accounts and spoofs devices for other vendors, and runs a relay on 0.0.0.0 (`src/upstream.js`, `vendor/channel-pack/`, `packages/standalone/service.mjs:144`) | **Clean via the CLI or an API key.** `dsh-our-free-model` is disqualifying and a supply-chain risk |
| **Antigravity / Gemini** | T3 downloads Google's own `agy_acp_server` and drives Google's auth methods (`t3:AntigravityDriver.ts`, `antigravityAuthSupport.ts`) | A Gemini API key on pi-ai (`google`, `google-vertex`). In principle, `dsh-subagent-acp` pointed at Google's official ACP server | Any Antigravity or Cloud Code OAuth reuse (the `dsh-our-free-model` channel pack does this through `cloudcode-pa`). [Antigravity terms §6](https://antigravity.google/terms) forbid "Using third party software … to access the Service (e.g. using OpenClaw with Antigravity OAuth)" | **API key only.** Avoid all OAuth reuse |
| **Muse** | `muse serve` over MSP, `muse login` (`t3:provider-muse/src/server/protocol.ts`) | None. Muse speaks no ACP that I could find | — | **Gap** |
| **Pi** | `pi --mode rpc`, Pi's own config (`t3:provider-pi/src/server/rpc.ts`) | None native. dsh *embeds* Pi's `pi-ai` library as its model layer, but that is not the Pi agent | — | **Gap** |
| **DeepSeek** (dsh native) | — | API key or DeepSeek account on `dsh-llm-deepseek` | — | Clean. **Not for work code**, because of the default session-log upload |

The pattern across the table:
- T3 is clean for every provider it ships, because it always drives the
  vendor's own binary, SDK or ACP server.
- dsh is clean only when the owner picks the official subagent bundles or
  API keys, and disables its pi-ai OAuth sign-ins by never using them. The
  sign-ins are registered for every catalog provider except `openai` at
  startup (`dsh:packages/llm/llm-pi-ai/src/login.ts`). I found no
  first-party UI that starts them; third-party plugins do.

### CLIProxyAPI (the `cli-proxy-api` package in this repo)

**Verdict: not ToS-clean for the way this repo uses it.** API-key upstreams
through it are fine. The OAuth logins are not.

**What it does.**
[router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) (MIT)
runs its own OAuth sign-in for each provider using **another vendor's
first-party client ID**. It then calls subscription endpoints while
presenting itself as the official client. Verified at commit `2422c6b`:
- **Claude:**
  - Claude Code's OAuth client ID (`internal/auth/claude/anthropic_auth.go:33`).
  - A spoofed `claude-cli/2.1.280` user-agent (`helps/claude_device_profile.go:23`).
  - Request "cloaking" that injects a Claude Code system prompt and a fake
    user ID (`claude_executor_cloaking.go:307`).
- **Codex:** Codex's client ID with `Originator: codex_cli_rs`.
- **Antigravity:** a Google client ID against `cloudcode-pa.googleapis.com`.
- **xAI:** the Grok CLI's public client ID against `cli-chat-proxy.grok.com`.
- **Kimi:** Kimi Code's client ID.

**Verdict by provider.**

| Upstream | Verdict | Why |
|---|---|---|
| Claude OAuth | **Not ToS-clean** | This is the exact case the Anthropic quote above forbids: a third party collects and stores Claude.ai tokens and routes requests through them, while impersonating Claude Code. **Enforcement history *(3P)*:** Anthropic server-side blocks in January 2026; OpenCode removed Claude OAuth after legal requests in February 2026; subscription limits stopped covering OpenClaw in April 2026 |
| Codex / ChatGPT plan | **Publicly tolerated, not contractual. The proxy's impersonation is grey** | See [the OpenAI section](#openai--chatgpt-plans) |
| Antigravity / Gemini OAuth | **Avoid** | Antigravity terms §6 forbid third-party access with Antigravity OAuth, and name OpenClaw as the example. Users report mass 403 ToS bans on Google accounts ([discuss.ai.google.dev](https://discuss.ai.google.dev/t/urgent-mass-403-tos-bans-on-gemini-api-antigravity-for-open-source-cli-users-paid-tier/124508)) *(3P)* |
| xAI OAuth | **Unsanctioned** | Reuses the Grok CLI client ID behind an allowlist. xAI's terms page could not be fetched (403) |
| Kimi OAuth | Not assessed | — |
| API-key upstreams (DeepSeek, OpenCode Go) | **Clean** | Ordinary keys from `~/.local/state/cli-proxy-api/secrets.env` |

#### What T3 does with CLIProxyAPI

T3 integrates CLIProxyAPI **only as a usage-limit source**.
- The integration is `apps/server/src/usage/cliproxyApi.ts`, added in
  [pingdotgg/t3code#9507](https://github.com/pingdotgg/t3code/pull/9507) by
  juliusmarminge, merged 2026-09-04. It is documented in
  `docs/user/usage.md` → "Connect a CLIProxyAPI hub" as a usage-only
  connection.
- Verified in the installed binary (`t3:src/usage/cliproxyApi.ts`):
  - it calls the hub's `/v0/management/auth-files` and
    `/v0/management/api-call` with `Bearer <managementKey>`;
  - it reads each account's quota and plan;
  - it redeems Codex reset credits at
    `chatgpt.com/backend-api/wham/rate-limit-reset-credits`.
- Model traffic never goes through it. Sessions still run through the
  official CLIs and SDKs.
- Two caveats:
  - The `api-call` path still uses whatever Claude OAuth tokens CLIProxyAPI
    stores, and sends the `oauth-2025-04-20` beta header. Open
    [PR #12069](https://github.com/pingdotgg/t3code/pull/12069) ("restore Claude subscription usage through proxies") would
    add a `claude-code/2.1.273` user-agent to that call. So even the
    quota-only use depends on an intermediated credential store.
  - T3 on this server has no CLIProxyAPI source configured (checked
    `~/.t3/userdata/settings.json` for keys only).

So "Theo uses CLIProxyAPI" is true as a multi-account quota hub. It does not
make CLIProxyAPI's request routing ToS-clean.
- Theo's public setup (search snippets only, because X was unreadable;
  around July 2026) did route Claude Code through CLIProxyAPI "with Claude
  and Codex auth" behind a "claudex" alias, and an OpenAI executive
  endorsed it.
- This repo's `claudex` follows that recipe. The endorsement covers the
  OpenAI side only; it says nothing about Anthropic's terms.

#### OpenAI / ChatGPT plans

**Rating: publicly tolerated, non-contractual.**

The evidence:
- OpenAI runs a sanctioned path, **Sign in with ChatGPT**
  ([developers.openai.com/siwc/quickstart](https://developers.openai.com/siwc/quickstart)).
  It is a separate, user-granted plan-usage scope for "approved" clients:
  "all open-source partners and selected private clients". It was expanded
  at DevDay on 2026-09-29, and coverage lists T3, OpenCode and Pi among the
  open-source partners
  ([The New Stack](https://thenewstack.io/sign-in-with-chatgpt/),
  [manifest.build](https://manifest.build/blog/chatgpt-plus-tokens-third-party-harnesses)
  *(3P)*).
- An OpenAI executive (Tibo Sottiaux) publicly said ChatGPT accounts may be
  used in third-party harnesses *(3P; I could not read the primary post)*.
- That is a public statement, not a term of service.
- Reusing the **Codex CLI client ID** with a forged `codex_cli_rs` or
  `codex-tui` identity, as CLIProxyAPI and pi-ai's `openai-codex` route do,
  is **not** Sign in with ChatGPT.

What would change the rating:
- OpenAI updates its terms, or enforces against client-ID reuse;
- Sign in with ChatGPT becomes the only accepted path;
- the executive's statement is withdrawn.

Any of these would make the impersonating routes non-compliant overnight.
dsh's `dsh-subagent-codex` is unaffected, because it runs the official
`codex` binary.

#### What in this repo depends on CLIProxyAPI's OAuth routes

The owner should decide what to do with each of these. **The trial plan
depends on none of them.**

| Dependent | Where | OAuth route it uses |
|---|---|---|
| `claudex` zsh function | `repo:modules/darwin/home-manager/default.nix` (≈ lines 75–90) | Runs the real `claude` against `ANTHROPIC_BASE_URL=http://127.0.0.1:8317` with model `gpt-5.6-sol`, so its main traffic is the **Codex OAuth** route. If a `-claude-login` exists, Claude Code's background calls that use claude-* model names (such as the small/fast model) would likely go through the **Claude OAuth** route. Check which `auth-dir` files exist on the Mac |
| CLIProxyAPI launchd agent and config | `repo:modules/stacks/ai-agents/cli-proxy-api.nix` | Hosts the OAuth state in `~/.local/share/cli-proxy-api`, loopback with **no API key** (`api-keys = [ ]`), so any local process can spend the stored subscription tokens. Its Antigravity model alias (`gemini-3.8-flash-*`) is the Antigravity OAuth route |
| Login instructions | `repo:README.md` → "CLIProxyAPI provider login" (`-codex-login`, `-claude-login`, `-antigravity-login`, `-kimi-login`, `-xai-login`) | All the OAuth routes |
| Cognee server generation | `repo:modules/stacks/ai-agents/cognee/server.nix` (`LLM_ENDPOINT=http://127.0.0.1:8317/v1`), `repo:docs/cognee.md` → Models | Codex OAuth (`gpt-5.6-luna`). It earlier used Antigravity OAuth, which `repo:docs/system-setup.md` still shows |
| system-setup integration checks | `repo:modules/stacks/ai-agents/system-setup.nix` (four probes of `:8317/v1/models`) | They assert the OAuth-backed models are exposed |

## Priority B — orchestration

| Capability | T3 today (source) | dsh native (source) | dsh plugin | Assessment |
|---|---|---|---|---|
| Threads with their own workspace | Thread plus worktree under `~/.t3/worktrees`; `t3_worktree_*` and `t3_thread_launch` with `workspaceStrategy` (`t3:src/mcp/WorktreeMcpService.ts`) | Sessions. Worktrees are **experimental**: `@deepseek-ai/dsh-experimental-tool-worktree` adds `create_worktree`, which moves the *same* session to a new branch and checkout. Ships off, and **exists only in 0.2.1-rc.2**, not npm `latest` 0.2.0-rc.2 (`dsh:packages/experimental/worktree/README.md`; npm registry) | — | Partial: no automatic worktree per session |
| Delegated subagent, same harness, any model | `delegate_task` across providers and models; `task_status` and `task_cancel` (`t3:src/mcp/toolkits/orchestrator/tools.ts`) | `subagent` tool with `provider` and `model` parameters plus `list_subagent_models`. The child runs dsh's own loop on any configured route (`dsh:packages/subagent/tool-subagent/README.md`, `dsh:docs/tool-catalog.md`) | — | Covered, but every route needs an API key |
| Delegated subagent on **Claude Code / Codex** | A full multi-turn child thread on the Agent SDK or app-server | `subagent_claude_code` and the Codex bundle: **one-shot**. One text task in, the final answer out. "Accepts no follow-up input or resume", no transcript streamed to the parent, unattended permissions (`dontAsk` by default) (`dsh:packages/subagent/subagent-claude-code/README.md`, `subagent-codex/README.md`) | lcestou/dsh-oh-my-claude (13★) and GeekRicardo/claude-in-dsh (3★) spawn the real `claude -p --input-format stream-json`. The mechanism is clean, but neither is reputable | **Gap for production:** no steering, approval relay or follow-up |
| Parent ↔ child messaging | Results delivered to the parent automatically; `t3_thread_send`, `t3_thread_wait`, `t3_thread_interrupt` | `send_message`, `interrupt_agent`, `wait_agent`, `list_agents`, **between a direct parent and child only** (`dsh:packages/subagent/tool-subagent-control/README.md`) | — | Covered for in-process children only |
| Messaging between peer threads | `t3_thread_send` to any thread, permission-checked (`t3:mcp/threadAccess.ts`) | **Experimental** agent team: `spawn_teammate`, direct messages, a shared task board (`dsh:packages/experimental/agent-team/README.md`; `@deepseek-ai/dsh-experimental-agent-team-profile`) | — | Experimental |
| Queue and steering | Queue with edit, reorder, cancel and promote-to-steer (`t3:queued-message.promote-to-steer`) | Inbox queue; steering through the `agent/pre-step` waterfall (`dsh:docs/agent-lifecycle.md`) *(docs)* | — | Covered, but not for one-shot external children |
| Agent-launched top-level threads | `create_threads`, `t3_thread_launch` | **None** for the model. Webhooks can create root sessions (`dsh:packages/experimental/webhook/README.md`) | — | **Gap** |
| MCP surface for outside agents | HTTP `/mcp` with per-thread bearer tokens and MCP OAuth (scopes `orchestration:read` and `orchestration:operate`) (`t3:McpHttpServer.ts`, `auth/McpOAuth.ts`) | **No MCP server.** Outside agents use ACP (`dsh --profile acp`) or the JSON-RPC SDK (`dsh --profile sdk`) (`dsh:docs/cli-help.md`). dsh *consumes* MCP via `dsh-mcp-client` | — | **Gap**, though ACP and the SDK are a reasonable substitute |

**Orchestration verdict.** dsh's model is good inside one dsh process: typed
subagents, parent/child control and a lifecycle with steering hooks. It is
weak exactly where the owner's T3 habit lives:
- long-running, steerable Claude Code and Codex sessions;
- messages between top-level threads;
- an MCP surface other agents can drive.

## Priority C — plugins, and replacing Orca

### The plugin model

- Everything is a [Cordis](https://github.com/deepseek-ai/deepseek-harness/tree/dsh-v0.2.1-rc.2/vendor/cordis)
  plugin; DeepSeek vendors its own fork.
- **Profiles:** a profile (`$DSH_HOME/profiles/<name>/`) stacks bundle
  layers. On top of those come the profile's `cordis.patch.yml`, then the
  **home patch** `$DSH_HOME/cordis.patch.yml`, then `--patch` overlays
  (`dsh:docs/architecture.md`).
- **Patches:** a patch row `- id: <row>` with `config:` replaces that row's
  config; `insert:` adds rows. `dsh --profile web --dump-config` prints the
  composed tree.
- **Installing:** `dsh plugin --profile <p> add <pkg>` runs pnpm in the
  profile.
- **Market:** the plugin market is experimental, off, and ships no trusted
  index (`dsh:docs/user/guide/plugin-market.md`).
- **Execution:** plugins run **in-process with full user privileges**.

This genuinely is the customizability the owner wants. Every row can be
patched, and a bundle is just a package. It is also why plugin hygiene
matters: there is no sandbox between a plugin and the user's keys.

**Reputable plugins: only DeepSeek's own.**
- The official `@deepseek-ai/dsh-*` bundles, experimental ones included,
  live in the main repository, are versioned in lockstep and published by
  the maintainers.
- No third-party plugin I examined met the bar "maintained, used, readable,
  not a one-off". Most are single-author, 0–30 stars and 1–2 months old.
- The two heavily starred third-party ones, `dsh-our-free-model` and
  `iJetLi/dsh-providers-hub`, are account pools or free-model proxies.

### Orca capability map

These are the Orca capabilities the owner demonstrably relies on, from this
repo:
- `repo:docs/orca-worktree-inventory.md`: `orca worktree list/ps/rm`, 28
  live terminals on one worktree, cards with `in-progress` and unread state;
- `repo:docs/orca-mobile-*.md` and `repo:docs/tailscale.md`: Orca Mobile;
- `repo:assets/plugins/desktop-computer-use/`: `orca computer`;
- `repo:modules/darwin/home-manager/default.nix`: `~/.orca/keybindings.json`.

Rows below are ranked by that evidence, then by Orca's documented features.

| Orca capability (source) | dsh equivalent | Plugin | Recommendation |
|---|---|---|---|
| Worktree per task: create, pin, nest, archive, clean up; `orca worktree` CLI used by agents (`orca:model/worktrees.mdx`) | Experimental `create_worktree` tool, one session moving to a new branch | — | **Build (M):** a worktree-per-session bundle with list/remove tools. Port ideas from paseo's worktree service (Apache-2.0) |
| Worktree board: status dots, unread, Agents feed, notifications, Dock badge (`orca:notifications.mdx`, `orca:activity.mdx`) | Session list in the web UI | — | **Keep Orca.** A board is **L** to build |
| Many live terminals per worktree, scrollback that survives restarts (`orca:terminal.mdx`) | A native user terminal in the sidebar; agent terminal tools in `dsh-experimental-terminal-bundle` (0.2.1-rc.2 only) | — | Partial. Keep Orca for heavy terminal work |
| Runs any agent CLI in a PTY: Claude Code, Codex and others, with each CLI's own login (`orca:agents/claude-code.mdx`) | Claude Code and Codex only as one-shot subagents | dsh-oh-my-claude (not reputable) | **Port (L):** a session-host plugin. See [gaps](#gaps-and-recommendations) |
| Cross-agent orchestration: `orca orchestration worker-start --agent claude\|codex`, Runs, Tasks DAG, messages, gates. Experimental (`orca:cli/orchestration.mdx`) | Subagent tool, plus the experimental agent team | — | Partial. dsh is stronger in-process and weaker across CLIs |
| Computer use: `orca computer` and `orca skills get computer-use` (`orca:cli/computer-use.mdx`; `repo:assets/plugins/desktop-computer-use/SKILL.md`) | Experimental `@deepseek-ai/dsh-experimental-cua-macos`, `dsh-experimental-computer-use-cua-driver-mcp` and `-native` | — | **Existing (experimental):** the CuaDriver bridge matches the owner's *background* computer-use route. Trial later: it needs macOS Accessibility and Screen Recording grants on an ESET-managed Mac |
| Built-in browser and Design Mode (`orca:browser/overview.mdx`) | A native sidebar browser (iframe or `<webview>`); optional Stagehand, Playwright MCP and Chrome DevTools MCP bundles | official experimental | Covered for preview. No Design Mode |
| Diff viewer, annotate the diff back to the agent, commit and push (`orca:review/*.mdx`) | — | `dsh-experimental-auto-review` bundle (official) | **Build (M)** or keep Orca |
| GitHub, Linear and Jira integration, worktree from issue (`orca:review/{github,linear,jira}.mdx`) | Webhook `dsh-webhook-github` (experimental, PR-ready → review session) | `dsh-mcp-client` plus the vendors' official MCP servers | **Existing (S):** Linear and Atlassian MCP through `dsh-mcp-client`. "Worktree from issue" is a build |
| Orca Mobile: status, scrollback, reply, push. Beta; **never worked natively on popemkt-work**, where Orca binds loopback only behind ESET (`repo:docs/orca-mobile-pairing-report.md`) | `dsh web` reachable over Tailscale with `--host <tailnet IP>` or a Tailscale Service, single-owner token, no push | dsh-tauri QR pairing *(3P, unofficial)* | **Build (S)** for browser access over Tailscale. **Port (L)** for real pairing and push (paseo's relay, Apache-2.0). Not a regression on work, since it never worked there |
| Skills for agents (`orca skills get …`) | dsh skills bundles (`dsh-experimental-badge-skill-bundle` and others) | — | Covered (format differs) |
| Usage and rate-limit tracking, account hot-swap (`orca:agents/usage-tracking.mdx`) | — | — | **Build (S–M)** for usage. **Skip** hot-swap until its ToS posture is checked |
| Scheduled automations (`orca:cli/automations.mdx`) | Native schedules (`dsh:packages/schedule/schedule/README.md`) | — | Covered |
| Keybindings file | dsh UI settings | — | n/a |

**Verdict for Orca on work: dsh cannot replace Orca tomorrow, or in this
release line.**
- **Partial:** worktrees and terminals.
- **Missing:** the board and feeds, multi-CLI PTY hosting, diff review, and
  issue-to-worktree.
- **Experimental only:** computer use.

A realistic target is "dsh replaces Orca's *orchestration* use", after the
session-host plugin in [gaps](#gaps-and-recommendations) exists. Orca stays
for terminals, worktree triage and computer use.

## Secondary features

| Feature | T3 (source) | dsh (source) | Notes |
|---|---|---|---|
| Remote: headless server paired to a client | `t3 serve` plus `t3 pair` (scoped one-time token), Tailscale Serve, T3 Connect relay (`t3:src/auth/*`, `packages/tailscale`) | `dsh web` headless, single owner with a launch-token cookie; `--public-url` and `--trusted-host` for proxies; `/connect?token=` for non-browser clients | No pairing, scopes or multi-device. **Could run on shared-server** (see [plan step 9](#9-later-not-tomorrow-dsh-on-shared-server)) |
| Scheduled tasks | Interval and fixed-time schedules (`t3:src/scheduledTasks/*`) | Native: one-shot, fixed-rate, daily or weekly, cron | Covered |
| Webhook tasks | `/api/hooks/:hookId/:token`, HMAC (`t3:webhookRoute.ts`) | `dsh-webhook` plus `dsh-webhook-github` (experimental, 127.0.0.1:3081, HMAC) | Covered (experimental) |
| Approvals and runtime modes | `approval-required` / `auto-accept-edits` / `auto` / `full-access`, plus plan mode | `user-approval` (`ask`/`never`, fails closed), `permission-presets`, `sandbox-local` that fails with `SANDBOX_UNAVAILABLE` rather than running unconfined | Covered, and the sandbox is stronger. External subagents run unattended |
| Terminals | node-pty, scoped (`t3:src/terminal`) | Native sidebar terminal; agent terminal bundle experimental | Partial |
| Preview browser | Server-side headless Chrome, `preview_*` tools, recording (`t3:src/preview/*`) | Sidebar browser; browser-use bundles | Covered for viewing |
| PR linking and watching | `link_pull_request`, `watch_pull_request`, six forges (`t3:src/pullRequest/*`) | None | **Gap** |
| Other T3-only features | Forks and merge-back, `request_secret`, `html_render`, device control | Session search and inspector bundles | — |

## Gaps and recommendations

Sizes: **S** is up to 2 days, **M** is 1–2 weeks, **L** is 3+ weeks for one
person.

**Port licenses, checked:**
- T3 Code is MIT.
- paseo is **Apache-2.0**. Porting is fine with the LICENSE and NOTICE
  kept, and changes marked.
- Claxedo is MIT, inherited from OpenCode. Single maintainer, so port ideas
  rather than code.
- Orca is MIT.

None of the candidate sources is closed. The exceptions are hosted services
(Orca's relay and push, paseo's relay.paseo.sh), which can't be ported as
services.

| # | Gap | Priority | Recommendation | Size | What it takes |
|---|---|---|---|---|---|
| 1 | Claude Code and Codex as **long-running, steerable sessions**, not one-shot | A/B | **Port** paseo's adapters: `providers/claude/agent.ts` (Agent SDK with `pathToClaudeCodeExecutable`), `codex-app-server-agent.ts`, `jsonl-rpc-process.ts` (Apache-2.0). T3's `ClaudeAdapterV2.ts` and `CodexAdapterV2.ts` are the MIT alternative but are only available as compiled bundles here, so read them from upstream source. Wrap them as a dsh session-host bundle | **L** | A dsh plugin that owns a session's turn loop, maps events to `SessionEvent`, and relays approvals to `user-approval`. dsh refuses external pull requests, so the plugin must be maintained out of tree and re-checked against each release's `engines.dsh` |
| 2 | Multi-turn external subagents (follow-up, streaming, approval relay) | B | **Build** on top of #1 by exposing it through `dsh-tool-subagent` | M (after #1) | Reuses #1 |
| 3 | MCP server for outside agents, and agent-launched top-level sessions | B | **Port** paseo's `agent/mcp-server.ts` (Apache-2.0) as a dsh plugin over the SDK surface | M | Tools: list, launch, send, wait, interrupt; bearer auth on loopback |
| 4 | Peer messaging between top-level sessions | B | **Existing (experimental):** agent-team profile. Reassess once it leaves experimental | — | Trial it tomorrow (stretch goal) |
| 5 | Automatic worktree per session, plus list and clean-up | B/C | **Build** on `dsh-experimental-tool-worktree` | S–M | A session-start hook and two tools |
| 6 | Muse and Pi providers | A | **Port** T3's Pi RPC and Muse MSP drivers, or wait. Low priority: neither is installed on work | M each | — |
| 7 | Keychain-backed secrets | Prod | **Build (S):** launch dsh with keys read from macOS Keychain into the environment. Never use `.credentials.yaml` | S | The wrapper in the plan does this |
| 8 | PR linking and watching | Secondary | **Build** with `gh` plus `dsh-webhook-github` | M | — |
| 9 | Remote access from phone or tablet | C | **Build (S):** a Tailscale Service in front of `dsh web`. **Port (L)** for pairing and push (paseo relay) | S / L | — |
| 10 | Orca board, diff annotation, issue-to-worktree | C | **Keep Orca.** Rebuilding them is L, for no customizability gain over Orca's MIT source | L | — |
| 11 | Usage and limit tracking | Secondary | **Build** from each CLI's own status output. Not through CLIProxyAPI | S–M | — |

## Go / no-go

**No-go as a replacement for T3 or Orca. Go for a one-week trial alongside
both**, judged on the three priorities:

- **(a) Providers: conditional pass.**
  - Clean routes exist for Claude (Agent SDK bundle with the owner's own
    login, or an API key), Codex (app-server bundle) and API-key providers.
  - dsh's *main* loop has no subscription route that is clean. It needs a
    metered API key, which is a cost and policy question on a work machine.
  - The OAuth sign-ins dsh registers must never be used.
- **(b) Orchestration: fail for now.** There are no steerable Claude or
  Codex sessions, no MCP surface and no agent-launched threads. Peer
  messaging is experimental. Gaps 1–3 are about 6–8 weeks of out-of-tree
  work against a format that breaks weekly.
- **(c) Plugins: pass on design, fail on ecosystem.**
  - The Cordis patch model is the most customizable of the three harnesses.
  - The only reputable plugins are DeepSeek's own, and the most popular
    third-party ones are disqualifying.
  - Orca's worktree board, terminals and computer use stay.

**Re-evaluate when** any of these happens:
- dsh ships a stable release;
- the official Claude or Codex bundles gain continuation;
- gap #1 has been built and survived two dsh releases.

## Plan for popemkt-work, 2026-10-19

### What is true on popemkt-work today (from this repo)

- **dsh is declared.** `@deepseek-ai/dsh` is in ai-agents
  `my.pkgs.npmGlobals` (`repo:modules/stacks/ai-agents/default.nix`; added in
  `90f1b0231` on 2026-08-15). ai-agents is enabled on popemkt-work
  (`repo:hosts/popemkt-work/default.nix`).
- **But which version is installed is unknown.** The npm executor installs
  `@latest` once, when the package is missing. It does not upgrade until
  `update-npm-globals` runs
  (`repo:modules/common/home-manager/npm-global.nix`). Today `latest` is
  0.2.0-rc.2, which lacks the worktree and terminal bundles.
- **Nothing dsh-specific is configured:**
  - no `DSH_TELEMETRY_DISABLED`;
  - no home patch;
  - no launchd job;
  - session-log upload is at its default (**on**) if dsh was ever run with
    a DeepSeek route.
- **Logins already exist for the clean routes.** `claude` (cask
  `claude-code@latest`) and `codex` (npm `@openai/codex`) are installed and
  carry the owner's own logins. Those logins are what the official subagent
  bundles use. Node is 24.20.0 from the pinned nixpkgs, which satisfies
  dsh's `^22.19.0 || >=24.0.0`.
- **T3 and Orca are running.** T3 is the desktop cask, whose local server
  listens on `:3773`; shared-server relays it as `t3-work-relay` on
  127.0.0.1:3790. Orca is the cask, on `:6768`. CLIProxyAPI is on
  `127.0.0.1:8317`.
- **I did not probe the Mac.** Step 0 establishes the real state.

### Smallest useful trial, and what slips

**In scope tomorrow (about 3–4 hours):**
1. dsh 0.2.1-rc.2 on loopback, with DeepSeek uploads and telemetry off.
2. One metered API-key route for dsh's own loop.
3. The official Claude Code and Codex subagent bundles.
4. The experimental worktree and agent-team bundles.
5. One real task, done in dsh and in T3 side by side.

**Slips past tomorrow, explicitly:**
- steerable Claude and Codex sessions (gap 1);
- an MCP surface (gap 3);
- computer use (needs TCC grants on the ESET-managed Mac);
- Cursor, Grok and OpenCode through ACP (CLIs not installed or not
  verified);
- mobile access;
- dsh on shared-server;
- any decision about `claudex` and CLIProxyAPI.

### 1. Nix change (proposed, not applied)

The change gives dsh its own ai-agents component, following the
`hermes.nix` pattern. The component then owns its membership and its
environment (AGENTS.md → Module Boundaries). Files:

- **New `modules/stacks/ai-agents/dsh.nix`**, imported from
  `modules/stacks/ai-agents/default.nix`.
- **`modules/stacks/ai-agents/default.nix`:** remove `"@deepseek-ai/dsh"`
  from the `npmGlobals` list (it moves into the component), and add one
  import line, `./dsh.nix`.

```nix
{ config, lib, pkgs, ... }:

# dsh (DeepSeek Harness): trial alongside T3 Code and Orca.
# Why and how: docs/brainstorms/2026-10-18-dsh-evaluation/README.md.
let
  inherit (config.my) username;
  cfg = config.my.stacks.ai-agents;
  # The worktree and terminal bundles exist only from 0.2.1-rc.2; npm
  # `latest` (what the npm executor installs) is older, so the trial runs a
  # pinned version through npx instead of moving the declared global.
  trialVersion = "0.2.1-rc.2";
  dshTrial = pkgs.writeShellScriptBin "dsh-trial" ''
    set -euo pipefail
    export DSH_TELEMETRY_DISABLED=1
    # Never let pi-ai's Claude Pro/Max OAuth path see a subscription token.
    unset ANTHROPIC_OAUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN
    # Metered keys come from the login Keychain, never ~/.dsh/.credentials.yaml.
    if key="$(/usr/bin/security find-generic-password -s dsh-anthropic -w 2>/dev/null)"; then
      export ANTHROPIC_API_KEY="$key"
    fi
    exec ${pkgs.nodejs}/bin/npx --yes "@deepseek-ai/dsh@${trialVersion}" "$@"
  '';
in
lib.mkIf cfg.enable {
  my.pkgs.npmGlobals = [ "@deepseek-ai/dsh" ];

  # Apps launched from Dock/Spotlight inherit these too (hermes.nix pattern).
  launchd.user.envVariables.DSH_TELEMETRY_DISABLED = "1";

  home-manager.users.${username} = {
    home.packages = [ dshTrial ];
    home.sessionVariables.DSH_TELEMETRY_DISABLED = "1";

    # Home patch: outranks every profile patch and the Web settings form, so
    # session logs never go to DeepSeek from any profile on this machine.
    home.file.".dsh/cordis.patch.yml".text = ''
      - id: session-log-deepseek
        config:
          enabled: false
    '';
  };
}
```

Notes:
- **No new option.** `my.stacks.ai-agents.enable` already gates it. Add a
  `componentOptions.dsh` toggle only if the trial is kept, following
  [Rule 1](https://github.com/popemkt/kb/blob/v0.2.2/AGENTS.md#rule-1--abstraction-before-addition).
- **Home Manager owns the home patch file.** It is a read-only symlink, and
  dsh never writes home patches ("Home patches … are not write targets",
  `dsh:packages/boot/config-editor/README.md`).
- **The pinned npx run caches outside the npm prefix.** It leaves the
  declared global untouched.

**Verify:**
- `rtk nix flake check`
- `rtk rebuild`
- `command -v dsh-trial`
- `launchctl getenv DSH_TELEMETRY_DISABLED`, which should print `1`
- `cat ~/.dsh/cordis.patch.yml`

### 2. Preflight: find the real state, no changes

```bash
npm ls -g --depth=0 @deepseek-ai/dsh          # declared global: which version?
ls -la ~/.dsh 2>/dev/null && ls ~/.dsh/profiles  # was dsh ever run? which profiles?
test -f ~/.dsh/.credentials.yaml && echo "PLAINTEXT CREDENTIALS PRESENT — review"
lsof -nP -iTCP -sTCP:LISTEN | grep -E ':(3080|3081|3773|6768|8317)\b'   # ports in use
claude --version && codex --version           # the official CLIs the bundles drive
env | grep -E '^(ANTHROPIC_OAUTH_TOKEN|CLAUDE_CODE_OAUTH_TOKEN)=' | cut -d= -f1  # must print nothing
```

**Verify:** port 3080 is free. No OAuth-token variable is exported. If
`~/.dsh` exists with a DeepSeek route, set session-log off before step 3
(the home patch from step 1 does this).

### 3. (a) Providers: one metered route plus the two official bundles

1. **Decide the API key.** This is a work machine, so confirm the employer
   allows sending work code to Anthropic's or OpenAI's API on a personal
   key. If not, run the trial on a personal or open-source repository.
   **Do not use the DeepSeek route for work code.**
2. **Store the key in the Keychain, not in dsh.** The owner types it at the
   prompt:
   ```bash
   security add-generic-password -s dsh-anthropic -a "$USER" -w   # prompts; nothing in shell history
   ```
   Then set a spend cap on the key in the Anthropic Console.
3. **Start dsh on loopback:**
   ```bash
   dsh-trial web --no-open --host 127.0.0.1 --port 3080
   ```
   Open the printed URL, which contains the launch token, in a browser
   **on the Mac**. Don't paste it anywhere.
4. **Configure the main loop.** In Settings → Models, add `anthropic` and
   leave the key blank, so it uses `ANTHROPIC_API_KEY` from the environment.
   Pick a model.
5. **Enable the official bundles.** On the Plugins page, turn on **Claude
   Code subagent** and **Codex subagent**. Equivalently:
   ```bash
   dsh-trial plugin --profile web add @deepseek-ai/dsh-subagent-claude-code@0.2.1-rc.2 @deepseek-ai/dsh-subagent-codex@0.2.1-rc.2
   ```
   Restart dsh if the installer asks.
6. **Confirm what must stay off.** Install **no** third-party provider
   plugin. Never use a "Sign in" button on Anthropic, `openai-codex`, xAI or
   Copilot in dsh's Models page. Those are the impersonating pi-ai OAuth
   routes.

**Verify (a):**
```bash
dsh-trial --profile web --dump-config | grep -A3 'session-log-deepseek'   # enabled: false
dsh-trial --profile web --dump-config | grep -E 'subagent-(claude-code|codex)'  # both mounted
test ! -e ~/.dsh/.credentials.yaml && echo "no plaintext key file"        # key stayed in Keychain
```
Then:
- In a dsh session, ask for a trivial answer from the main loop. Expect one
  request in the Anthropic Console usage view.
- Ask the agent to "use subagent_claude_code to print the repo's git
  branch". The answer arrives as a completion notice.
- Ask the same of the Codex subagent.
- With `lsof -nP -p <dsh pid> -iTCP`, check that dsh holds no connections
  to `api.deepseek.com`, `deepseeksvc.com` or `127.0.0.1:8317`.

### 4. (b) Orchestration: worktree, subagents, messaging

```bash
dsh-trial plugin --profile web add \
  @deepseek-ai/dsh-experimental-tool-worktree@0.2.1-rc.2 \
  @deepseek-ai/dsh-experimental-agent-team-profile@0.2.1-rc.2
```

Pick one real, small task in a scratch clone of a repository, **not** a
checkout T3 or Orca is using. Run it twice:
- **in dsh:** the main loop plans, `create_worktree` moves the session onto
  a new branch, Codex implements through `dsh-subagent-codex`, and Claude
  reviews through `subagent_claude_code`;
- **in T3:** the same task, with `delegate_task` to Codex and Claude.

**Verify (b):**
- `git worktree list` shows the dsh branch. Subagents report back without
  manual relay.
- `send_message` and `wait_agent` to an in-process child work.
- Stretch: two agent-team teammates exchange a direct message and share the
  task board.
- Record each result as pass or fail:
  - follow-up to a Claude or Codex subagent (expected: **impossible**,
    because the bundles are one-shot);
  - steering mid-turn;
  - wall-clock time and cost against T3.

### 5. (c) Plugins: the Orca mapping, hands-on

1. **Terminals:**
   `dsh-trial plugin --profile web add @deepseek-ai/dsh-experimental-terminal-bundle@0.2.1-rc.2`.
   Run the task's test command from the sidebar terminal and from the agent.
2. **MCP:** enable `dsh-mcp-client` and attach **one** MCP server the owner
   already uses with Claude Code (for example kb's: `kb mcp`). Check that
   the agent can call it.
3. **Customizability:** write one home-patch override, for example the
   default permission preset or the subagent's `permissionMode: plan`. Then
   confirm it in `--dump-config` and in behavior.
4. **Orca stays open throughout.** For each row of the
   [Orca capability map](#orca-capability-map) touched during the day, note
   "dsh did it", "needed Orca", or "missing".

**Verify (c):**
- the terminal bundle loads;
- an MCP tool call succeeds;
- the patch override shows up in `--dump-config`;
- a filled-in Orca map, with one line per row.

### 6. Living alongside T3 and Orca during the trial

- **Ports:** dsh 3080 and the optional webhook on 3081. T3 3773, Orca 6768
  and CLIProxyAPI 8317 are untouched. dsh rejects wildcard binds, so it
  stays on loopback.
- **Logins:** all three harnesses read the same `~/.claude` and
  `CODEX_HOME`. dsh never writes login state. T3 and Orca keep working
  unchanged.
- **Workspaces:** dsh works only in its own clones or worktrees, never a
  checkout a T3 thread or Orca worktree is using.
- **One dsh version:** use only `dsh-trial` during the trial. The declared
  global `dsh` (npm `latest`, older) shares `~/.dsh`, and its profiles would
  then hold plugins built for 0.2.1-rc.2.
- **Daily driver:** T3 stays the default. Use dsh for a fixed share of
  tasks, for example the first two each morning, and log the comparison in
  this folder.

### 7. Rollback to Orca and T3 (any time, about 10 minutes)

T3 and Orca are never modified, so rollback only removes dsh:

```bash
# stop the trial (Ctrl-C the dsh-trial web process), then keep its state for the record
mv ~/.dsh ~/.dsh.trial-2026-10-19
security delete-generic-password -s dsh-anthropic   # and revoke the key in the Anthropic Console
git -C ~/.dotfiles restore modules/stacks/ai-agents/default.nix   # if step 1 was applied but not committed
rm -f ~/.dotfiles/modules/stacks/ai-agents/dsh.nix                 # the new, untracked component
rtk rebuild
```

If dsh is dropped for good, also run `npm rm -g @deepseek-ai/dsh` and record
it as an `#archived` kb node, because removing the declaration does not
uninstall it (AGENTS.md → kb rules):
`kb add "dsh" --tag archived --prop purpose=… --prop reason=… --prop droppedOn=… --prop lastDeclared=… --prop cleanup=…`.

**Verify rollback:**
- `command -v dsh-trial` finds nothing;
- `launchctl getenv DSH_TELEMETRY_DISABLED` is empty;
- T3 still lists its threads, and Orca's `orca worktree ps --json` still
  works;
- `lsof` shows nothing on 3080.

### 8. Decision checkpoint (end of the trial week)

**Keep going** only if all of these hold:
- (a) no unclean route was ever needed;
- (b) the missing continuation and steering are acceptable, or gap 1 is
  funded;
- (c) the patch model delivered at least one customization T3 and Orca
  can't.

Otherwise roll back, and record the gaps as kb `#gap` nodes for a
re-evaluation when dsh ships a stable release.

### 9. Later, not tomorrow: dsh on shared-server

Yes, dsh can run here the way T3 does, with these caveats:

- **Packaging.** Either nixpkgs `deepseek-harness` (Linux only,
  `mainProgram = "dsh"`, but 0.2.1-alpha.3, which lags), or the npm package
  through nix-ld, as T3 does.
  - ai-agents is imported only on darwin (`repo:modules/stacks/darwin.nix`),
    so the dsh component would first need a platform-neutral home.
  - That is a stack-schema move per AGENTS.md → Where To Edit.
- **Placement.** `my.services.dsh = { owner = "popemkt"; port = 3080;
  command = ''dsh web --no-open --host "$HOST" --port "$PORT"''; }`
  (`repo:modules/options/services.nix`). It is published as
  `svc:dsh-popemkt`, which needs a grant and auto-approver in
  `configs/tailscale/policy.hujson`.
  - dsh also needs `--public-url https://dsh-popemkt.<tailnet>/` and
    `--trusted-host` for the Service name.
  - The launch-token URL has to be read from the journal.
- **Limits.** It is a single owner per instance, with no pairing or scopes
  like `t3 pair`. The machine-wide data egress setup from step 1 applies
  there too.
- **Size:** M.

## Sources

**Research files.** Research clones are in `/tmp/dsh-research`,
`/tmp/harness-research` and `/tmp/orca-research`. They were read only and
never executed.

**Primary sources:**
- **dsh:** [repo](https://github.com/deepseek-ai/deepseek-harness) at tag
  `dsh-v0.2.1-rc.2`, plus the GitHub API (`repos/deepseek-ai/deepseek-harness`,
  `/releases`, `/contributors`).
- **npm:** [`@deepseek-ai/dsh`](https://registry.npmjs.org/@deepseek-ai/dsh)
  and the `@deepseek-ai/dsh-*` bundle documents.
- **nixpkgs:** `pkgs/by-name/de/deepseek-harness/package.nix` (PR #571214).
- **pi-ai:** the 1.1.0 tarball, with `dist/auth/oauth/anthropic.js` and
  `dist/api/anthropic-messages.js`.
- **dsh plugins:** TrueNix/dsh-anthropic-oauth (`lib/index.js`),
  GooDAnDReaDY/dsh-subscriptions (`lib/vendors/*`),
  WSL043/dsh-codex-subscription (`src/connectors.js`), Yan-Zero/dsh-codex
  (`src/oauth-browser.ts`), suntianc/dsh-codex-auth (`src/codex-auth.ts`),
  greatyao/dsh-connect-cursor (`lib/auth.js`), loeanxi/dsh-cursor-acp,
  lcestou/dsh-oh-my-claude (`src/process.ts`), GeekRicardo/claude-in-dsh,
  Ebony-Vinyl/dsh-our-free-model (`src/upstream.js`, `src/kilo.js`,
  `vendor/channel-pack/`), iJetLi/dsh-providers-hub.
- **T3 Code:** the installed 0.1.0 binary (source regions cited inline),
  `t3 --help`, `/etc/systemd/system/t3-code-popemkt.service`, the T3 MCP
  tools `orchestrator_capabilities` and `t3_environment_read`,
  [pingdotgg/t3code#9507](https://github.com/pingdotgg/t3code/pull/9507),
  and PR #12069 (open).
- **CLIProxyAPI:** [router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)
  at `2422c6b`: `internal/auth/claude/anthropic_auth.go:33`,
  `helps/claude_device_profile.go:23`, `claude_executor_cloaking.go:307`,
  `internal/auth/{codex,antigravity,xai,kimi}/*`.
- **paseo:** [getpaseo/paseo](https://github.com/getpaseo/paseo): `LICENSE`,
  `docs/providers.md`, `packages/server/src/server/agent/providers/`,
  `packages/relay`, `CHANGELOG.md`.
- **Claxedo:** [kyashrathore/Claxedo](https://github.com/kyashrathore/Claxedo):
  `LICENSE`, `packages/agent-runtime-contract/src/harnesses.ts`.
- **Orca:** [stablyai/orca](https://github.com/stablyai/orca): `LICENSE`,
  `docs/site/content/docs/*`, releases.
- **Provider terms and docs:**
  - [Claude Code legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)
  - [Anthropic consumer terms](https://www.anthropic.com/legal/consumer-terms)
  - [Antigravity terms](https://antigravity.google/terms)
  - [OpenAI Sign in with ChatGPT](https://developers.openai.com/siwc/quickstart)
  - [OpenAI Codex auth](https://learn.chatgpt.com/docs/auth)
  - [OpenCode terms](https://opencode.ai/legal/terms-of-service)
- **This repo:**
  - `modules/stacks/ai-agents/{default,cli-proxy-api,hermes,system-setup}.nix`
  - `modules/stacks/t3-code/*`
  - `modules/common/home-manager/npm-global.nix`
  - `modules/darwin/home-manager/default.nix`
  - `modules/options/services.nix`
  - `hosts/{popemkt-work,shared-server}/default.nix`
  - `docs/orca-*.md`, `docs/tailscale.md`, `docs/cognee.md`, `README.md`

**Secondary sources *(3P)*:**
- [The New Stack on Sign in with ChatGPT](https://thenewstack.io/sign-in-with-chatgpt/)
- [manifest.build on ChatGPT tokens in third-party harnesses](https://manifest.build/blog/chatgpt-plus-tokens-third-party-harnesses)
- [zylos.ai on subscription auth boundaries](https://zylos.ai/research/2026-07-13-subscription-auth-boundaries-official-cli-agent-automation)
- [Google AI forum ban reports](https://discuss.ai.google.dev/t/urgent-mass-403-tos-bans-on-gemini-api-antigravity-for-open-source-cli-users-paid-tier/124508)
- [Kanaries](https://docs.kanaries.net/topics/AICoding/deepseek-harness-how-to-use),
  [kocpc](https://en.kocpc.com.tw/?p=24435) and
  [orcarouter](https://www.orcarouter.ai/blog/deepseek-harness-plugins), for
  the conflicting star counts
- Theo's CLIProxyAPI and claudex posts (search snippets only, because X was
  unreadable)
- The enforcement history for January, February and April 2026, as relayed
  from the coordinator thread's research
