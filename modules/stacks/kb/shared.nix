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
# kb's agent sidebar runs the Claude CLI it finds on PATH, under the unit
# user's own Claude login ($HOME/.claude). `kb` has neither, so the sidebar
# agent does not work on this store; the CLI on the unit's PATH and a
# credential in its state directory would be needed.
let
  inherit (lib) mkOption mkEnableOption types;
  inherit (config.my.stacks) kb vpn;
  cfg = kb.shared;
  user = "kb";
  socketDir = "/run/${user}";
  stateDir = "/var/lib/${user}";
  identityPath = "kb/identity.json";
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
    systemd.tmpfiles.settings."10-kb-shared".${cfg.root}.d = {
      inherit user;
      group = user;
      mode = "0700";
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
      after = [ "systemd-tmpfiles-setup.service" ];
      # A new people list takes effect on restart; an open page keeps the
      # person it opened as until then (kb docs/identity-providers.md).
      restartTriggers = [ config.environment.etc.${identityPath}.source ];
      path = [
        pkgs.bash
        pkgs.coreutils
        pkgs.git
      ];
      # Its own home: kb's per-user data (its home store, trust ledger) lives
      # there, never in a person's.
      environment.HOME = stateDir;
      serviceConfig = {
        User = user;
        Group = user;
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
