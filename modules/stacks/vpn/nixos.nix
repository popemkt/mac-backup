{
  config,
  lib,
  pkgs,
  ...
}:

# NixOS side of the vpn stack: tailscaled (with its SSH server when
# `ssh` is set), the `adhoc` command on top of it, and the systemd job that
# reconciles the declared Tailscale Services.
let
  cfg = config.my.stacks.vpn;
  adhoc = import ./adhoc.nix {
    inherit pkgs cfg;
    inherit (config.my) hostname;
    tailscale = "${config.services.tailscale.package}/bin/tailscale";
    ssh = "${pkgs.openssh}/bin/ssh";
  };
  reconcile = import ./services-reconcile.nix {
    inherit lib pkgs cfg;
    tailscale = "${config.services.tailscale.package}/bin/tailscale";
    stateDir = "/var/lib/tailscale-services";
  };

  # The identity proxy (./identity-proxy), and the people table it names
  # people from.
  identityProxy = pkgs.buildGoModule {
    pname = "tailscale-identity-proxy";
    version = "2";
    src = ./identity-proxy;
    vendorHash = null;
    env.CGO_ENABLED = "0";
    meta.mainProgram = "identity-proxy";
  };
  peopleJson = pkgs.writeText "tailscale-people.json" (
    builtins.toJSON (lib.mapAttrsToList (_: person: { inherit (person) login name tags; }) cfg.people)
  );
  loginOf = name: cfg.people.${name}.login;
  unknownPeople = lib.concatLists (
    lib.mapAttrsToList (
      name: proxy:
      map (p: "${name}: ${p}") (lib.filter (p: !(cfg.people ? ${p})) (lib.toList proxy.allow))
    ) (lib.filterAttrs (_: proxy: proxy.allow != null) cfg.identityProxies)
  );
in
{
  # NixOS only: the drift check over the declared node-level entries
  # (./services-reconcile.nix `driftScript`), which the monitoring stack's
  # health check runs.
  options.my.stacks.vpn = lib.mkOption {
    type = lib.types.submodule {
      options.identityProxies = lib.mkOption {
        default = { };
        description = ''
          Identity proxies, each the front door of an app that trusts a
          Tailscale login header, published as the Tailscale Service
          `service`. Each is a socket-activated unit `<name>` (socket and
          service): tailscaled → `socket` (root's alone: 0600 in a 0700
          directory) → ./identity-proxy → `upstream`. The proxy asks
          `tailscale whois` who each caller is, names the person from
          `people` (an untagged device by its login, a tagged one by the
          person who owns one of its tags), drops every Tailscale-* header
          the request carries and sets the login, name and picture headers
          itself; it answers 403 to a device it cannot name. A unit that
          needs more (a network namespace, ordering) adds it to
          systemd.services.<name>.
        '';
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                service = lib.mkOption {
                  type = lib.types.str;
                  description = "The Tailscale Service (my.stacks.vpn.services entry) it is the target of.";
                };
                socket = lib.mkOption {
                  type = lib.types.strMatching "/run/[^/[:space:]]+/[^/[:space:]]+";
                  default = "/run/${name}/proxy.sock";
                  description = "The socket tailscaled sends the Service's requests to; only root can open it.";
                };
                upstream = lib.mkOption {
                  type = lib.types.str;
                  example = "unix:/run/kb/kb.sock";
                  description = "The app: `host:port`, or `unix:/abs/path` for a Unix socket.";
                };
                allow = lib.mkOption {
                  type = lib.types.nullOr (lib.types.nonEmptyListOf lib.types.str);
                  default = null;
                  example = [ "popemkt" ];
                  description = ''
                    The people (names in `people`) let through; the proxy
                    refuses everyone else itself. null lets through everyone
                    it can name, untagged logins outside the table included,
                    for an app that decides who may in on its own.
                  '';
                };
                cacheSeconds = lib.mkOption {
                  type = lib.types.ints.unsigned;
                  default = 0;
                  description = ''
                    How long a whois answer is kept per caller address. Each
                    `tailscale whois` is a process (about 40 ms); kept, a
                    device that loses a tag, or a tag removed from the
                    table's person, keeps that identity this long. 0: never.
                  '';
                };
                user = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = ''
                    The account the proxy runs as, when it must open an
                    owner-only upstream socket; null: a DynamicUser= of its
                    own.
                  '';
                };
              };
            }
          )
        );
      };
      options.serveDriftCheck = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        internal = true;
        description = ''
          Exits 0 when this machine's node-level serve config is exactly
          `nodeServe` (each port's mounts, and Funnel only where declared), 1
          printing each difference, 2 when tailscaled cannot be read. Run as
          root.
        '';
      };
    };
  };

  config = lib.mkMerge [
    {
      my.stacks.vpn.serveDriftCheck = pkgs.writeShellScript "tailscale-serve-drift" reconcile.driftScript;
    }

    (lib.mkIf cfg.enable {
      services.tailscale = {
        enable = true;
        # The UDP port for direct peer connections.
        openFirewall = true;
        # Applied with `tailscale set` once tailscaled is up.
        extraSetFlags =
          lib.optional cfg.ssh "--ssh" ++ lib.optional (cfg.operator != null) "--operator=${cfg.operator}";
      };
      my.everyone.home.packages = [ adhoc ];
    })

    (lib.mkIf (cfg.identityProxies != { }) {
      assertions = [
        {
          assertion = unknownPeople == [ ];
          message = "my.stacks.vpn.identityProxies.*.allow names people not in my.stacks.vpn.people: ${toString unknownPeople}.";
        }
      ];

      systemd.sockets = lib.mapAttrs (name: proxy: {
        description = "${name}'s socket, for tailscaled (svc:${proxy.service})";
        wantedBy = [ "sockets.target" ];
        listenStreams = [ proxy.socket ];
        socketConfig = {
          SocketUser = "root";
          SocketMode = "0600";
          DirectoryMode = "0700";
        };
      }) cfg.identityProxies;

      systemd.services = lib.mapAttrs (_: proxy: {
        description = "Name the person behind each request to svc:${proxy.service}";
        restartTriggers = [ peopleJson ];
        serviceConfig = {
          ExecStart = lib.escapeShellArgs (
            [
              (lib.getExe identityProxy)
              "-upstream=${proxy.upstream}"
              "-tailscale=${config.services.tailscale.package}/bin/tailscale"
              "-people=${peopleJson}"
              "-cache=${toString proxy.cacheSeconds}s"
            ]
            ++ lib.optional (proxy.allow != null) "-allow=${lib.concatMapStringsSep "," loginOf proxy.allow}"
          );
          PrivateTmp = true;
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
        }
        // (if proxy.user == null then { DynamicUser = true; } else { User = proxy.user; });
      }) cfg.identityProxies;
    })

    # Each proxy is its Service's target. Not under the mkIf above: these are
    # definitions of my.stacks.vpn itself, which that condition reads.
    {
      my.stacks.vpn.services = lib.mapAttrs' (
        _: proxy: lib.nameValuePair proxy.service { target = "unix:${proxy.socket}"; }
      ) cfg.identityProxies;
    }

    (lib.mkIf reconcile.enable {
      inherit (reconcile) assertions;

      systemd.services.tailscale-services = {
        description = "Reconcile the declared Tailscale Services";
        wantedBy = [ "multi-user.target" ];
        wants = [ "tailscaled.service" ];
        after = [ "tailscaled.service" ];
        inherit (reconcile) script;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = 30;
        };
      };
    })
  ];
}
