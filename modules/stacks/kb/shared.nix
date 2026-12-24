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
# A tagged device (popemkt's Macs, any program on this host through the
# Service) carries no login, so kb serves it as nobody: its writes are
# admitted and recorded without a person. Who may reach the Service at all
# is the tailnet's grants (configs/tailscale/policy.hujson), not kb.
# GAP [[01M9TSDACB37V2PXH85BJPAMYW]]: tagged devices write as nobody.
#
# The store's extensions are declared here too (`marketplaces`,
# `extensions`): before every start of `kb ui`, `kb-shared-extensions`
# selects each marketplace at its pinned commit and installs each extension
# from them, as `kb`, into the store's own lock (/srv/kb/.kb). It writes only
# when a pin differs from the lock, so an unchanged start is offline. kb
# never trusts what it installs: a person trusts each extension's digest
# once, as `kb`, and again after its pin moves (docs/kb-service.md → Group
# store); until then kb skips it.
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
  commit = types.strMatching "[0-9a-f]{40}";

  # Converges the store's extension selection on the declared pins, through
  # kb's own CLI. Pins only: it never trusts, never removes what a person
  # added, and never replaces a marketplace of the same name from another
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
      kbj() { kb --root "$root" --json "$@" </dev/null; }
      # One kb call's output, or a failure naming it.
      ok() {
        local out
        out="$(kbj "$@")" || true
        if [ "$(jq -r '.status // empty' <<<"$out" 2>/dev/null)" != succeeded ]; then
          echo "error: kb $*: $(jq -r '.message // .' <<<"$out" 2>/dev/null || printf '%s' "$out")" >&2
          return 1
        fi
        printf '%s' "$out"
      }

      ${lib.concatMapStrings (
        { name, value }:
        ''
          rev="$(ok ext marketplace list | jq -r --arg n ${lib.escapeShellArg name} \
            '.output.marketplaces[] | select(.name == $n and .origin == "store") | .selection.locked.rev')"
          if [ "$rev" != ${value.rev} ]; then
            echo "marketplace ${name}: selecting ${value.source}@${value.rev} (was ''${rev:-none})"
            added="$(ok ext marketplace add ${lib.escapeShellArg "${value.source}@${value.rev}"} | jq -r '.output.name')"
            if [ "$added" != ${lib.escapeShellArg name} ]; then
              echo "error: ${value.source} names itself $added, not ${name}" >&2
              exit 1
            fi
          fi
        ''
      ) (lib.attrsToList cfg.marketplaces)}
      # Restore any locked tree missing from kb's cache (offline when none is).
      ok ext install >/dev/null

      ${lib.concatMapStrings (
        { name, value }:
        ''
          installed="$(ok ext list | jq -r --arg n ${lib.escapeShellArg name} \
            '.output.extensions[] | select(.name == $n and .origin.kind == "install") | .origin.selection.locked.rev')"
          if [ "$installed" != ${value.rev} ]; then
            # Checked against the marketplace before anything is written, so a
            # marketplace pin that moved the entry never installs code nobody
            # declared.
            offered="$(ok ext marketplace list | jq -r --arg n ${lib.escapeShellArg name} \
              '[.output.marketplaces[].entries[] | select(.name == $n) | .source.rev] | join(" ")')"
            if [ "$offered" != ${value.rev} ]; then
              echo "error: extension ${name}: declared at ${value.rev}, the marketplaces offer ''${offered:-none}" >&2
              exit 1
            fi
            echo "extension ${name}: installing ${value.rev} (was ''${installed:-none})"
            ok ext install ${lib.escapeShellArg name} >/dev/null
          fi
          if [ "$(ok ext list | jq -r --arg n ${lib.escapeShellArg name} \
            '.output.extensions[] | select(.name == $n) | .trusted')" != true ]; then
            echo "extension ${name} is installed but not trusted, so kb skips it; a person trusts it with:"
            echo "  sudo -u ${user} env HOME=${stateDir} kb --root $root ext trust ${name}"
          fi
        ''
      ) (lib.attrsToList cfg.extensions)}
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
          # Explicit logins only: never "*", which would admit every login
          # the tailnet lets reach the Service.
          type = types.nonEmptyListOf (types.strMatching "[^*@[:space:]]+@[^*@[:space:]]+");
          example = [
            "ana@github"
            "bo@example.com"
          ];
          description = ''
            The Tailscale logins (as the policy spells them) that are people
            here, each as themselves (/etc/kb/identity.json). kb refuses any
            other login; the Service's grant names the same ones.
          '';
        };
        marketplaces = mkOption {
          type = types.attrsOf (
            types.submodule {
              options = {
                source = mkOption {
                  type = types.strMatching "github:[^@[:space:]]+";
                  example = "github:popemkt/kb-extensions";
                  description = "The marketplace's GitHub source, without a ref.";
                };
                rev = mkOption {
                  type = commit;
                  description = "The full commit of the marketplace's index the store selects.";
                };
              };
            }
          );
          default = { };
          description = ''
            Extension marketplaces (kb-marketplace.json indexes) the store
            selects in its own scope, each by the name its index gives
            itself, at a pinned commit. A marketplace named `kb` overrides
            the one kb's build ships for this store.
          '';
        };
        extensions = mkOption {
          type = types.attrsOf (
            types.submodule {
              options.rev = mkOption {
                type = commit;
                description = ''
                  The commit the extension is installed at: the one its
                  marketplace entry, at the marketplace's pin, names. It is
                  checked, never chosen: a marketplace pin that moves the
                  entry fails until this moves with it, so the code people
                  trust is the code declared here.
                '';
              };
            }
          );
          default = { };
          description = ''
            Extensions the store installs by name from `marketplaces`, into
            its own lock. Installing never trusts: each runs once a person
            has trusted its digest as `kb`.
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
          inherit (cfg) people;
        }
      ];
    };

    systemd.services.kb-shared = {
      description = "kb group store ${cfg.root}, as svc:${cfg.serviceName}";
      wantedBy = [ "multi-user.target" ];
      # The network: the extension step fetches from GitHub when a pin moved.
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
        # Before kb ui opens the store, so nothing else writes it meanwhile;
        # a pin change restarts the unit, and so reruns it. Its failure (no
        # network, a pin that does not match) is logged and never keeps the
        # store from starting ("-"); its bound keeps a hung fetch inside the
        # unit's start timeout.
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
        # (tailscaled) can connect: the Service is the one way in, which is
        # what lets kb believe its login header.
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

    # Published on the tailnet only; never Funnel (kb refuses a Funnel
    # request anyway).
    my.stacks.vpn.services.${cfg.serviceName}.target = "unix:${cfg.socket}";
  };
}
