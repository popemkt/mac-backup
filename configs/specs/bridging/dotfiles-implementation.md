# Dotfiles Implementation Bridge

Maps each functional area to the file, tool, and mechanism that implements it.
Update when responsibility moves, a new layer is added, or a known gap is closed.

Architecture decisions and rationale live in `../dotfiles-system.md`.
Operator procedure lives in `../../README.md`.

---

## Layer Ownership

| Functional area | Tool | Source file(s) |
|---|---|---|
| macOS system settings | nix-darwin | `modules/darwin/system/default.nix` → `system.defaults` |
| Homebrew casks + brews | nix-darwin | `modules/darwin/system/homebrew.nix` → `homebrew` |
| Homebrew taps | nix-darwin | `modules/darwin/system/homebrew.nix` → `homebrew.taps` |
| launchd user agents | nix-darwin | focused modules under `modules/darwin/system/` |
| Global env vars (all apps) | nix-darwin | focused modules under `modules/darwin/system/` |
| CLI tools (nix packages) | home-manager | `modules/common/home-manager/packages.nix` |
| Shell config + aliases | home-manager | `modules/common/home-manager/shell.nix` |
| Git config | home-manager | `modules/common/home-manager/git.nix` |
| Neovim | home-manager | `modules/common/home-manager/neovim.nix` |
| npm global packages | home-manager | `modules/common/home-manager/npm-global.nix` |
| Bun global packages | macOS home-manager | `modules/darwin/home-manager/bun-global.nix` |
| uv tool installs | home-manager activation | owning behavior modules, e.g. `modules/stacks/ai-agents/cognee/server.nix` |
| Direct release packages | nvfetcher + local Nix packages | `nvfetcher.toml`, `_sources/`, `pkgs/` |
| External enrollment + readiness | Nix + Python (`uv2nix`) | `modules/darwin/system/system-setup/default.nix`, `tools/system-setup/` |
| macOS-only shell helpers (`rebuild` is shared, in `modules/common/home-manager/shell.nix`) | home-manager | `modules/darwin/home-manager/default.nix` |
| External workspace + data symlinks | nix-darwin + home-manager | `modules/darwin/system/external-workspace.nix` |
| Private app exposure | Tailscale Services + nix-darwin | `modules/stacks/vpn/services-reconcile.nix` + `hosts/<hostname>/default.nix` |
| Central Cognee server/client split | NixOS systemd + nix-darwin + uv + Tailscale | `modules/stacks/ai-agents/cognee/server.nix`, `cognee/client.nix`, host declarations |
| GUI app configs | Mackup → iCloud | `modules/darwin/home-manager/mackup.nix` → `home.file.".mackup.cfg"` |
| Raw configs (specs, Archon) | git-tracked files | `configs/` |
| Flake inputs + entry point | Nix flake | `flake.nix` |

---

## Bootstrap Flow

| Functional step | Implementation |
|---|---|
| CLT install | `xcode-select --install` (manual, required by Homebrew) |
| Nix install | Determinate installer; `nix.enable = false` in darwin config so nix-darwin doesn't conflict |
| Homebrew install | standard Homebrew curl script |
| First nix-darwin apply | `sudo nix run nix-darwin -- switch --flake ~/.dotfiles#popemkt-personal` (darwin-rebuild not in PATH yet) |
| Subsequent rebuilds | pinned `sudo darwin-rebuild switch`, drift audit, then advisory `system-setup status` via `rebuild` |
| GUI config restore | `mackup restore` after iCloud Mackup folder syncs |

Rationale for `sudo` prefix: nix-darwin activation runs system-level scripts
requiring root since nix-darwin ≥ 2025. See `dotfiles-system.md`.

---

## CLI Tooling

| Functional need | Nix package | File |
|---|---|---|
| Version control | `git` via `programs.git` | `modules/common/home-manager/git.nix` |
| GitHub CLI | `gh` | `modules/common/home-manager/packages.nix` |
| File listing | `eza` | `modules/common/home-manager/packages.nix` |
| File viewing | `bat` | `modules/common/home-manager/packages.nix` |
| Python env manager | `uv` | `modules/common/home-manager/packages.nix` |
| Node runtime | `nodejs` via Nix | `modules/common/home-manager/packages.nix` |
| Bun runtime | `pkgs.bun` via `home.sessionPath` and launchd `PATH` | `modules/darwin/home-manager/default.nix`, `modules/darwin/system/default.nix` |
| Fuzzy finder | `fzf` | `modules/common/home-manager/packages.nix` |
| Git TUI | `lazygit` | `modules/common/home-manager/packages.nix` |
| Config sync | `mackup` | `modules/darwin/home-manager/mackup.nix` |
| Rust toolchain | `rustc`, `cargo` | `modules/common/home-manager/packages.nix` |
| OAuth API proxy | `cli-proxy-api` | `pkgs/cli-proxy-api`, `modules/stacks/ai-agents/cli-proxy-api/` |
| Cursor terminal agent | `cursor-cli` pinned official archive | `pkgs/cursor-cli`, `modules/common/home-manager/packages.nix` |
| Token-optimized shell output | `rtk` via Homebrew + current Claude hook | `modules/stacks/ai-agents/rtk.nix` |
| External setup operator | `system-setup` hermetic Python 3.13 environment | `pkgs/system-setup`, `tools/system-setup/` |

---

## Shell

| Functional need | Implementation | File |
|---|---|---|
| Default shell | zsh via home-manager | `modules/common/home-manager/shell.nix` |
| Prompt | starship | `modules/common/home-manager/shell.nix` → `programs.starship` |
| Autosuggestions | zsh-autosuggestions | `modules/common/home-manager/shell.nix` |
| Syntax highlighting | zsh-syntax-highlighting | `modules/common/home-manager/shell.nix` |
| Aliases | `shellAliases` block | `modules/common/home-manager/shell.nix` |
| PATH additions | `initContent` | `modules/common/home-manager/shell.nix` |
| SDKROOT (C++ builds) | `xcrun --sdk macosx --show-sdk-path` export | `modules/darwin/home-manager/default.nix` → `initContent` |
| NODE_OPTIONS | `--dns-result-order=ipv4first` | `modules/darwin/home-manager/default.nix` → `initContent` |
| npmg helper | shell function | `modules/common/home-manager/shell.nix` → `initContent` |
| sysaudit alias | calls `scripts/audit-system-discrepancies.sh` | `modules/common/home-manager/shell.nix` |
| dump-login-items alias | calls `scripts/dump-login-items.sh` | `modules/common/home-manager/shell.nix` |
| rebuild helper | `darwin-rebuild switch` (macOS) or `nixos-rebuild switch --sudo` (NixOS); on macOS then read-only checks (drift audit, `system-setup status`); not wired for NixOS yet (a `#gap` node) | `scripts/rebuild`, wrapped in `modules/common/home-manager/shell.nix` |

---

## JavaScript Globals

| Functional need | Package | File |
|---|---|---|
| Declared npm globals | `my.pkgs.npmGlobals` channel plus the executor's base list | `modules/common/home-manager/npm-global.nix` |
| npm install of missing globals | home-manager activation `installNpmGlobals` | `modules/common/home-manager/npm-global.nix` |
| Declared Bun globals | `my.pkgs.bunGlobals` channel | `modules/darwin/home-manager/bun-global.nix` |
| Bun install of missing globals | home-manager activation `installBunGlobals` | `modules/darwin/home-manager/bun-global.nix` |
| Shared libraries for prebuilt binaries (NixOS) | `my.pkgs.nixLdLibraries` channel, handed to `programs.nix-ld.libraries` | `modules/nixos/system/default.nix` |

The tracked packages are whatever stacks contribute to `my.pkgs.npmGlobals`
and `my.pkgs.bunGlobals` (for example `modules/stacks/ai-agents/default.nix`),
plus the npm executor's base list in `modules/common/home-manager/npm-global.nix`.

When globals are installed versus upgraded is described in
[`docs/github-release-packages.md` → Rebuild And Update Behavior](../../../docs/github-release-packages.md#rebuild-and-update-behavior).

Known gap: `@tobilu/qmd`, `ccmanager`, `kanban`, `sudocode`, `yarn` installed
but not declared.

---

## uv Tools

| Functional need | Implementation | File |
|---|---|---|
| Tool declaration | `uvTools` list, also contributed to the `my.pkgs.uvTools` channel | `modules/stacks/ai-agents/cognee/{server,client}.nix`, `modules/stacks/ai-agents/semantica.nix` |
| Version pins | generated `_sources/uv-pins.json`, read through `my.uvPins` | `modules/options/uv-pins.nix` |
| Update discovery | `uv-sources update` rewrites `track = "latest"` pins from PyPI; `update-system` calls it | `scripts/uv-sources` |
| Deliberate hold | `track = "manual"` reports newer releases without rewriting the pin | `_sources/uv-pins.json` |
| Install mechanism | `home.activation.installCogneeUvTool` / `installCogneeMcpUvTool` / `installSemanticaUvTool` run on every rebuild | `modules/stacks/ai-agents/cognee/{server,client}.nix`, `modules/stacks/ai-agents/semantica.nix` |
| Idempotency | skips if `uv tool list` already shows the package | same activations |
| C++ build fix | `SDKROOT` set via `xcrun` before install | same activations |
| Drift audit | reads `my.pkgs.uvTools` by evaluation, so it is host-correct | `scripts/audit-system-discrepancies.sh` |

Known gap: editable installs (`browser-harness`) are intentionally excluded —
they live in their own repos and can't be restored from a version string.

---

## Always-On Services

| Functional need | Implementation | File |
|---|---|---|
| CLIProxyAPI daemon | `launchd.user.agents.cli-proxy-api` (macOS), `systemd.services.cli-proxy-api` (NixOS) | `modules/stacks/ai-agents/cli-proxy-api/{darwin,nixos}.nix` |
| CLIProxyAPI endpoint | loopback-only `127.0.0.1:8317`, the read-only `cliProxyApi.port` | `modules/stacks/ai-agents/default.nix` |
| CLIProxyAPI local trust boundary | macOS: no API key, loopback clients trusted; NixOS: a generated client key in `cliProxyApi.clientKeyFile` (0600), sent by Cognee | a Mac is a single-user workstation; other people log in to shared-server |
| CLIProxyAPI auth state | mutable `~/.local/share/cli-proxy-api` | secure backup or provider re-login |
| CLIProxyAPI restart policy | retry unsuccessful exits, throttled to 30 seconds | `KeepAlive.SuccessfulExit = false` |
| CLIProxyAPI logs | `~/Library/Logs/cli-proxy-api.{out,err}.log` (macOS), the journal (NixOS) | `modules/stacks/ai-agents/cli-proxy-api/{darwin,nixos}.nix` |
| `claudex` command | Zsh function with process-scoped Sol and CLIProxyAPI environment | `modules/darwin/home-manager/default.nix` |
| Setup manifest | generated `/etc/system-setup/integrations.json`; Pydantic-validated at runtime | `modules/darwin/system/system-setup/default.nix` |
| Tailscale Service reconciliation | root launchd daemon after Tailscale is online | `modules/stacks/vpn/services-reconcile.nix` |
| Tailscale Service declarations | typed `my.stacks.vpn.services` host inventory | `modules/stacks/vpn/default.nix`, `hosts/<hostname>/default.nix` |
| Native app placement | typed `my.services.<app>` (owner, loopback port or `/run/<dir>` Unix socket, and a Nix `package` run by store path or an `updatedBy` installer that restarts it through `restart-apps-updated-by`); a systemd unit `app-<app>`, plus `app-<app>-<name>` per companion process, run as the owner on NixOS; macOS refuses it by assertion (`#gap`) | `modules/options/services.nix`, `modules/nixos/system/services.nix`, `modules/darwin/system/services.nix` |
| Cognee server | API/UI/databases/models and loopback gateway on `shared-server`, as popemkt | `modules/stacks/ai-agents/cognee/server.nix` |
| Cognee remote client | pinned loopback MCP bridge plus agent enrollment/configuration | `modules/stacks/ai-agents/cognee/client.nix` |
| Tailnet service domain | typed VPN binding consumed by service hosts and clients | `modules/stacks/vpn/default.nix`, `flake.nix` |
| Cognee work isolation | per-machine key, `work` lifecycle dataset, separate user when authorization isolation is required | `hosts/popemkt-work/default.nix`, `docs/cognee.md` |

---

## Private App Exposure

| Functional need | Implementation | File |
|---|---|---|
| Stable service identity | attribute name becomes `svc:<name>` | host `my.stacks.vpn.services` declaration |
| Native app exposure | an exposed `my.services.<app>` becomes `my.stacks.vpn.services."<app>-<owner>"`, targeting its loopback port or `unix:` socket | `modules/nixos/system/services.nix` |
| Loopback port uniqueness | apps may not share a port, nor take a T3 Code instance's or another Service target's | module assertion |
| Policy coverage | every declared Service has a grant and an auto-approver for one of its host's `my.stacks.vpn.tags` | `scripts/check-tailscale-policy.sh` (gate and CI) |
| HTTPS and TailVIP endpoint | generated `tailscale serve --service` invocation | `modules/stacks/vpn/services-reconcile.nix` |
| Local app isolation | target must resolve to `127.0.0.1` or `localhost`, or be a `unix:/abs/path` socket on this host | module assertion |
| Removed-service cleanup | root-owned managed-service inventory under `/var/db` | module launchd implementation |
| Network authorization | Tailscale grant targeting `svc:<name>` | tailnet policy |
| Application authentication | implemented by the app | owning app repository |
| App runtime contract | build, config, state, secret, and deployment ownership rules | `configs/specs/app-service-contract.md` |

---

## GUI App Config Sync (Mackup)

| Functional need | Implementation | File |
|---|---|---|
| Mackup config file | managed by home-manager as `home.file.".mackup.cfg"` | `modules/darwin/home-manager/mackup.nix` |
| Custom Mackup app definitions | managed under `~/.config/mackup/applications/` | `modules/darwin/home-manager/mackup.nix` |
| Storage backend | iCloud (`engine = icloud`) | `modules/darwin/home-manager/mackup.nix` |
| Allowlist | explicit `[applications_to_sync]` block | `modules/darwin/home-manager/mackup.nix` |
| Backup command | `mackup backup --force` | documented in README |
| Restore command | `mackup restore` | documented in README |

Rationale for explicit allowlist: implicit backup synced credential files to
iCloud on first run. See `dotfiles-system.md`.

---

## macOS System Settings

| Functional need | Implementation | File |
|---|---|---|
| Dock autohide | `system.defaults.dock.autohide` | `modules/darwin/system/default.nix` |
| Finder path/status bar | `system.defaults.finder.*` | `modules/darwin/system/default.nix` |
| Tap to click | `system.defaults.trackpad.Clicking` | `modules/darwin/system/default.nix` |
| Key repeat speed | `NSGlobalDomain.KeyRepeat`, `InitialKeyRepeat` | `modules/darwin/system/default.nix` |
| Touch ID sudo | `security.pam.services.sudo_local.touchIdAuth` | `modules/darwin/system/default.nix` |
| /stuff symlink | `system.activationScripts.extraActivation` | `modules/darwin/system/external-workspace.nix` |

---

## Auditing and Drift Detection

| Functional need | Implementation | File |
|---|---|---|
| Homebrew drift | compares declared vs installed casks/brews | `scripts/audit-system-discrepancies.sh` |
| npm global drift | compares `npmGlobalPackages` vs `npm ls -g` | `scripts/audit-system-discrepancies.sh` |
| Bun global drift | compares `bunGlobalPackages` vs Bun's global manifest | `scripts/audit-system-discrepancies.sh` |
| uv tool drift | compares `uvTools` vs `uv tool list` (skips editable) | `scripts/audit-system-discrepancies.sh` |
| Out-of-band freshness | Determinate Nix, macOS softwareupdate, brew outdated, uv/GitHub pin checks (advisory) | `scripts/audit-system-discrepancies.sh` |
| Out-of-band upgrade | Determinate Nix via `determinate-nixd upgrade`; macOS updates listed only | `upgrade-out-of-band` in `modules/darwin/home-manager/default.nix` |
| Login items snapshot | osascript dump to `configs/login-items.txt` | `scripts/dump-login-items.sh` |
| Direct release freshness | nvfetcher resolution compared with the pins; no mutation ([commands](../../../docs/github-release-packages.md#commands)) | `scripts/github-sources check` |
| Direct release update | nvfetcher regenerates pinned versions and hashes | `scripts/github-sources update` |
| External readiness | `system-setup status`, dependency-aware enrollment, and operational checks | `tools/system-setup/` |
| Unpacked browser extensions | Clone under `/stuff/workspace/repos` via `system-setup enroll`; Load unpacked stays manual | `modules/stacks/browsers/` |

---

## Pre-commit Validation

| Check | Tool | Scope |
|---|---|---|
| Format | nixfmt | staged `.nix` files |
| Anti-patterns | statix | whole repo |
| Dead bindings | deadnix | whole repo except generated nvfetcher output |
| Eval-time errors | `nix flake check --no-build` | whole flake |
| Setup application | Ruff, Pyrefly, pytest in the uv2nix dev environment | `checks.<system>.systemSetupCheck` |
| Generated source consistency | `github-sources verify`; what it proves and why freshness gates nothing: [docs/github-release-packages.md](../../../docs/github-release-packages.md#commands) | staged `nvfetcher.toml`, `_sources/`, `pkgs/` changes; authoritative in PR CI |

Hook location: `.githooks/pre-commit`. Activated via `git config core.hooksPath .githooks`.

---

## Known Gaps

| Functional intent | Gap | Gap location |
|---|---|---|
| All npm globals tracked | `@tobilu/qmd`, `ccmanager`, `kanban`, `sudocode`, `yarn` missing | `modules/common/home-manager/npm-global.nix` |
| All repo-owned uv tools tracked | editable tools are excluded by design | owning behavior modules |
| Hermes agent launchd | plist is manual deploy, hardcodes `/Volumes/Data` | `README.md` manual steps |
| `~/.local/bin` scripts | `hermes`, `iii`, `plannotator` depend on `/stuff` workspace | not in repo |
| Full gitconfig | `nbstripout`, `agor safe.directory` not in `git.nix` | `modules/common/home-manager/git.nix` |
| Login item restore | no programmatic API on macOS 13+ | manual |
| Full Xcode | CLT-only; SDKROOT workaround active | `modules/stacks/ai-agents/install-uv-tool.nix`, `modules/darwin/home-manager/default.nix` |
