{
  config,
  lib,
  pkgs,
  ...
}:

# A group kb store: one store several people use together, served by the
# system account `kb`, which owns it and is its only writer (kb DESIGN.md →
# Hosted behind a proxy). Unlike `stores`, which are each one person's and
# run as them, nobody's own processes can open this one's socket: the people
# reach it through its Tailscale Service, and kb learns who each is from the
# Service's Tailscale-User-Login header, refusing a login not in `people`
# (`--identity-config`, kb docs/identity-providers.md). Every write records
# which of them made it.
#
# The Service's requests reach kb through the identity proxy
# (./shared-identity.nix, my.stacks.vpn.identityProxies), which names the
# person from the tailnet's people table (my.stacks.vpn.people), a tagged
# device by the person who owns its tag, and refuses a device it cannot name
# (shared-server's own programs included). Who may reach the Service at all
# is the tailnet's grants (configs/tailscale/policy.hujson).
#
# The store's extensions are declared here too (`marketplaces`,
# `extensions`), as present, not at a version: before every start of
# `kb ui`, `kb-shared-extensions` adds each marketplace the store lacks and
# installs each extension it lacks, as `kb`, into the store's own lock
# (/srv/kb/.kb). What is there it leaves alone, at whatever commit kb has
# it: kb owns versions (`kb ext update`), and the lock is state a redeploy
# does not touch. An unchanged start is offline. kb never trusts what it
# installs: a person trusts each extension's digest, as `kb`, after its
# install and after every update (docs/kb-service.md → Group store); until
# then kb runs the last approved one, or none.
#
# kb's agent (the sidebar, and extensions that ask it, such as Kitty's AI
# entry) runs Claude Code as `kb`, under the Claude login in the unit's
# environment: the optional `agentEnvironmentFile`, the owner's.
let
  inherit (lib) mkOption mkEnableOption types;
  inherit (config.my.stacks) kb vpn;
  cfg = kb.shared;
  user = "kb";
  socketDir = "/run/${user}";
  stateDir = "/var/lib/${user}";
  identityPath = "kb/identity.json";
  # Adds what the store lacks, through kb's own CLI, and nothing else: it
  # never moves a commit, never trusts, never removes what a person added,
  # and never replaces a marketplace of the same name from another
  # repository (no --replace), so a conflict fails instead of overwriting.
  extensionsSync = pkgs.writeShellApplication {
    name = "kb-shared-extensions";
    runtimeInputs = [
      pkgs.kb
      pkgs.jq
      # kb's source transport.
      pkgs.git
    ];
    text = ''
      root=${lib.escapeShellArg cfg.root}
      # One kb call's output, or a failure naming it.
      ok() {
        local out
        out="$(kb --root "$root" --json "$@" </dev/null)" || true
        if [ "$(jq -r '.status // empty' <<<"$out" 2>/dev/null)" != succeeded ]; then
          echo "error: kb $*: $(jq -r '.message // .' <<<"$out" 2>/dev/null || printf '%s' "$out")" >&2
          return 1
        fi
        printf '%s' "$out"
      }
      # Whether the named row is in a listing (stdin).
      has() { [ "$(jq --arg n "$2" "[$1 | select(.name == \$n)] | length")" != 0 ]; }

      marketplaces="$(ok ext marketplace list)"
      ${lib.concatMapStrings (
        { name, value }:
        ''
          if ! has '.output.marketplaces[] | select(.origin == "store")' ${lib.escapeShellArg name} <<<"$marketplaces"; then
            echo "marketplace ${name}: adding ${value}"
            added="$(ok ext marketplace add ${lib.escapeShellArg value} | jq -r '.output.name')"
            if [ "$added" != ${lib.escapeShellArg name} ]; then
              echo "error: ${value} names itself $added, not ${name}" >&2
              exit 1
            fi
          fi
        ''
      ) (lib.attrsToList cfg.marketplaces)}
      # Restore any locked tree missing from kb's cache (offline when none is).
      ok ext install >/dev/null

      extensions="$(ok ext list)"
      ${lib.concatMapStrings (name: ''
        if ! has '.output.extensions[]' ${lib.escapeShellArg name} <<<"$extensions"; then
          echo "extension ${name}: installing"
          ok ext install ${lib.escapeShellArg name} >/dev/null
          extensions="$(ok ext list)"
        fi
        if [ "$(jq -r --arg n ${lib.escapeShellArg name} \
          '.output.extensions[] | select(.name == $n) | .trusted' <<<"$extensions")" != true ]; then
          echo "extension ${name} waits for a person to trust it (until then the last approved one runs after an update, and none after kb moved to another Bun):"
          echo "  sudo -u ${user} env HOME=${stateDir} kb --root $root ext trust ${name}"
        fi
      '') cfg.extensions}
    '';
  };
in
{
  options.my.stacks.kb = mkOption {
    type = types.submodule {
      options.shared = {
        enable = mkEnableOption ''
          the group kb store: `kb ui` on `root` as the system account `kb`,
          on the socket `/run/kb/kb.sock`, published as svc:<serviceName> for
          the logins in `people`. The Service still needs its grant and
          auto-approver in configs/tailscale/policy.hujson
        '';
        serviceName = mkOption {
          type = types.strMatching "[a-z0-9][a-z0-9-]*";
          default = "kb-shared";
          description = ''
            The Tailscale Service the store is published as (svc:<name>), and
            so its page, https://<name>.<tailnet>. Renaming it moves the page:
            the policy's grant and auto-approver follow it.
          '';
        };
        root = mkOption {
          type = types.strMatching "/[^[:space:]]+";
          default = "/srv/kb";
          description = ''
            Absolute path of the store's root (the directory holding .kb/),
            created owned by `kb`, 0700. `kb ui` makes an empty store there
            on its first start.
          '';
        };
        people = mkOption {
          # People by name, so their logins are listed once (never "*",
          # which would admit every login the tailnet lets reach the Service).
          type = types.nonEmptyListOf types.str;
          example = [
            "ana"
            "bo"
          ];
          description = ''
            The people (names in my.stacks.vpn.people) the store is for,
            whose logins kb takes as people here (/etc/kb/identity.json),
            from their untagged and tagged devices alike. kb refuses any
            other login; the Service's grant names the same ones.
          '';
        };
        marketplaces = mkOption {
          type = types.attrsOf (types.strMatching "github:[^@[:space:]]+");
          default = { };
          example = {
            kb = "github:popemkt/kb-extensions";
          };
          description = ''
            Extension marketplaces (kb-marketplace.json indexes) the store
            has in its own scope, each by the name its index gives itself,
            from its GitHub source without a ref: kb pins the index's commit
            when it adds it, and `kb ext update` moves it. One the store
            lacks is added before the next start; one it has is left as it
            is. A marketplace named `kb` overrides the one kb's build ships
            for this store.
          '';
        };
        extensions = mkOption {
          type = types.listOf (types.strMatching "[a-z0-9][a-z0-9.-]*");
          default = [ ];
          example = [ "kitty" ];
          description = ''
            Extensions the store has, installed by name from its
            marketplaces into its own lock when it lacks them, and otherwise
            left at whatever commit kb has them (`kb ext update` moves it).
            Installing never trusts: each runs once a person has trusted its
            digest as `kb`.
          '';
        };
        agentEnvironmentFile = mkOption {
          type = types.strMatching "/[^[:space:]]+";
          default = "/var/lib/kb-shared-secrets/agent.env";
          description = ''
            An environment file the unit reads if it exists, owned by root
            and outside the Nix store, for the Claude login kb's agent runs
            Claude Code under (CLAUDE_CODE_OAUTH_TOKEN from
            `claude setup-token`). Without it the store runs, and only the
            agent fails, as not logged in. Its directory is created 0700
            root; the file is the owner's to write.
          '';
        };
        socket = mkOption {
          type = types.str;
          readOnly = true;
          internal = true;
          default = "${socketDir}/kb.sock";
          description = "The socket `kb ui` listens on; only `kb` and root can reach it.";
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = kb.enable;
        message = "my.stacks.kb.shared needs my.stacks.kb.enable.";
      }
      {
        assertion = vpn.enable;
        message = "my.stacks.kb.shared is published as a Tailscale Service: it needs my.stacks.vpn.enable.";
      }
      {
        assertion = lib.all (p: vpn.people ? ${p}) cfg.people;
        message = "my.stacks.kb.shared.people names people not in my.stacks.vpn.people: ${
          toString (lib.filter (p: !(vpn.people ? ${p})) cfg.people)
        }.";
      }
    ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      home = stateDir;
      description = "kb's group store (${cfg.root})";
    };
    users.groups.${user} = { };

    # The store's root: only kb (and root) may enter it. kb ui fills it.
    # GAP [[01M9TSC3VDJ269P6JRM862CWCW]]: the group store has no backup.
    systemd.tmpfiles.settings."10-kb-shared" = {
      ${cfg.root}.d = {
        inherit user;
        group = user;
        mode = "0700";
      };
      # The agent's login: root's, so `kb` (and the extensions it runs)
      # cannot rewrite it; systemd reads it before dropping to `kb`.
      ${dirOf cfg.agentEnvironmentFile}.d = {
        user = "root";
        group = "root";
        mode = "0700";
      };
    };

    environment.etc.${identityPath}.text = builtins.toJSON {
      providers = [
        {
          kind = "tailscale";
          people = map (p: vpn.people.${p}.login or p) cfg.people;
        }
      ];
    };

    systemd.services.kb-shared = {
      description = "kb group store ${cfg.root}, as svc:${cfg.serviceName}";
      wantedBy = [ "multi-user.target" ];
      # The network: the extension step fetches from GitHub when the store
      # lacks a declared marketplace or extension, or a tree in kb's cache.
      wants = [ "network-online.target" ];
      after = [
        "systemd-tmpfiles-setup.service"
        "network-online.target"
      ];
      # A new people list takes effect on restart; an open page keeps the
      # person it opened as until then (kb docs/identity-providers.md).
      restartTriggers = [ config.environment.etc.${identityPath}.source ];
      path = [
        pkgs.bash
        pkgs.coreutils
        pkgs.git
        # The Claude Code kb's agent runs, pinned with the system. Without one
        # on PATH, kb's Claude SDK fetches its own native build from npm at
        # run time, unpinned, into $HOME/.bun.
        pkgs.claude-code
      ];
      # Its own home: kb's per-user data (its home store, trust ledger,
      # extension cache) and Claude Code's state live there, never in a
      # person's.
      environment.HOME = stateDir;
      serviceConfig = {
        User = user;
        Group = user;
        EnvironmentFile = "-${cfg.agentEnvironmentFile}";
        # Before kb ui opens the store, so nothing else writes it meanwhile.
        # Its failure (no network, a marketplace name taken by another
        # repository) is logged and never keeps the store from starting
        # ("-"); its bound keeps a hung fetch inside the unit's start
        # timeout.
        ExecStartPre = "-${pkgs.coreutils}/bin/timeout 120 ${lib.getExe extensionsSync}";
        TimeoutStartSec = 180;
        ExecStart = lib.escapeShellArgs [
          (lib.getExe pkgs.kb)
          "--root"
          cfg.root
          "ui"
          "--no-open"
          "--socket"
          cfg.socket
          "--public-origin"
          vpn.services.${cfg.serviceName}.publicOrigin
          "--identity-config"
          "/etc/${identityPath}"
        ];
        # The socket's directory is kb's alone, 0700, and the socket 0600
        # (kb refuses a directory others can write), so only kb and root
        # can connect: the identity proxy, as kb, is the one way in, which
        # is what lets kb believe its login header.
        RuntimeDirectory = baseNameOf socketDir;
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        StateDirectory = baseNameOf stateDir;
        StateDirectoryMode = "0700";
        WorkingDirectory = stateDir;
        # Nothing of the people's: it never needs their homes.
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        Restart = "on-failure";
        RestartSec = 10;
      };
    };

    # Published on the tailnet only, through the identity proxy
    # (./shared-identity.nix); never Funnel (both refuse a Funnel request).
  };
}
