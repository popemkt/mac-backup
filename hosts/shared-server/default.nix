{
  config,
  lib,
  pkgs,
  ...
}:

# Shared server: one NixOS host, two people, both administrators. Each runs
# their own T3 Code server, published on the tailnet. Why it has this shape:
# docs/shared-nixos-server-plan.md#decision.
let
  # The `kb ui` arguments that let a person's bb frame their kb page.
  bbFramesKb =
    person:
    let
      bb = config.my.stacks.vpn.services."bb-${person}".publicOrigin;
    in
    [
      # bb frames the page beside a thread (assets/bb-plugins/kb), and the
      # framed page tells bb its tab session (kb DESIGN.md → Surfaces →
      # Embedding the page). No other page may frame it.
      "--embed-origin"
      bb
      # Framed by bb, the page loads bbim's hint bridge from bb itself, so
      # bb's keyboard hints, gi, gs and j/k reach into it and bb's chords
      # typed in it come back (assets/bb-plugins/bbim/core/README.md →
      # Iframes). Needs kb with `--embed-script`.
      "--embed-script"
      "${bb}/api/v1/plugins/bbim/http/bridge.js"
    ];
  # A person's bb server and host daemon as the my.services app `bb`,
  # published as svc:bb-<person>, beside their kb (kbEntry, the my.services
  # entry of their store in my.stacks.kb.stores); why it has this shape is
  # beside the entries below. Each person's pair needs loopback ports of its
  # own. kbStores are the kb plugin's stores beyond the person's own (lines
  # of assets/bb-plugins/kb's KB_CONNECTIONS: `<name> <page URL> [<socket>]`).
  bbHome =
    person:
    {
      serverPort,
      daemonPort,
      kbEntry,
      kbStores ? [ ],
    }:
    let
      origin = config.my.stacks.vpn.services."bb-${person}".publicOrigin;
      serverUrl = "http://127.0.0.1:${toString serverPort}";
    in
    {
      app = "bb";
      owner = person;
      port = serverPort;
      updatedBy.npmGlobal = "bb-app";
      # bb-server has no in-app updates to turn off.
      command = "bb-server --server-port ${toString serverPort}";
      companions.daemon = {
        # bb-host-daemon hands the daemon process what bb-app's launcher did
        # (NODE_ENV, BB_APP_VERSION, BB_CLI_DIR, BB_BRIDGE_DIR, BB_DATA_DIR,
        # BB_HOST_DAEMON_PORT, BB_SERVER_URL: bb-host-daemon.js
        # createDaemonEnv). Without --auto-update it never reinstalls bb over a
        # protocol mismatch; it logs one and keeps retrying.
        command = "bb-host-daemon --server-url ${serverUrl} --host-daemon-port ${toString daemonPort}";
        # The daemon links threads to the app's origin.
        environment.BB_APP_URL = origin;
        # A daemon restart cuts every thread on this machine off ("host daemon
        # disconnected"). Neither a rebuild nor an upgrade restarts it until no
        # thread on this machine, hidden ones included, is running a turn, a
        # background agent, a background command, or a workflow. Threads on
        # other machines (the Macs' own daemons) only see the server blink, so
        # they do not count. If bb or the host id cannot answer, it counts as
        # busy.
        # GAP [[01M5P0D3VP9RXH16D7VJV282BT]]: it asks the server, so a daemon
        # the server cannot see (down) never counts as idle.
        idleCheck = ''
          host=$(cat "$HOME/.bb/host-id") && [ -n "$host" ] || exit 1
          bb thread list --include-hidden --json | jq -e --arg host "$host" '
            type == "array" and all(.[] | select(.environmentHostId == $host);
              .status != "active"
              and ([.activity // {} | (.activeBackgroundAgentCount, .activeBackgroundCommandCount, .activeWorkflowCount) // 0] | add) == 0)
          ' >/dev/null
        '';
      };
      # The server's environment; the daemon inherits none of it.
      environment = {
        BB_APP_URL = origin;
        # The address bb gives the machines it enrolls (Settings → Machines →
        # Server URL overrides it when set): the same Service, since bb itself
        # listens only on loopback.
        BB_EXTERNAL_URL = origin;
        # The kb plugin's stores (assets/bb-plugins/kb, read by its server
        # side), each a name, the kb page its thread panel frames, and where
        # its agent tools call kb. The person's own store comes first and is
        # the default: its owner-only socket, which the tools call as the
        # person, who owns both servers. The person adds more in the
        # plugin's settings.
        KB_CONNECTIONS = lib.concatStringsSep "\n" (
          [
            "kb-${person} ${config.my.stacks.vpn.services."kb-${person}".publicOrigin} ${
              config.my.services.${kbEntry}.socket
            }"
          ]
          ++ kbStores
        );
        KB_DEFAULT = "kb-${person}";
      };
    };
  # bytetum's bb ports (my.services.bb-bytetum below); popemkt's are bb's
  # defaults.
  bytetumBb = {
    serverPort = 38896;
    daemonPort = 38897;
  };
  # axioms' SpacetimeDB state (my.services.axioms below), and the limits on
  # both of its units.
  axiomsState.AXIOMS_STDB_HOME = "${config.users.users.popemkt.home}/.local/share/axioms/spacetime";
  axiomsCaps = {
    MemoryMax = "1G";
    CPUQuota = "200%";
  };
  # The OAuth edge for popemkt's kb MCP (my.stacks.mcp-edge below): the one
  # switch that turns it, its store's kb-remote and its tailnet entry on or
  # off.
  mcpEdge = true;
  # Its own switch for public reach (Funnel, phase 1c): Gemini's and
  # Claude's backends call the edge from their clouds. Needs mcpEdge, and
  # the policy's funnel node attribute for tag:shared-server.
  mcpFunnel = true;
in
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/system
  ];

  # Carried over from the installer configuration.
  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        # A boot-menu entry to test the RAM: a sync flood this often is
        # a failing DIMM or a marginal link until proven otherwise (below).
        memtest86.enable = true;
      };
      efi.canTouchEfiVariables = true;
    };
    kernelPackages = pkgs.linuxPackages_latest;
    # From 2026-10-21 this G14 (GA402RK: a 680M plus an RX 6800S) reset every
    # few minutes, each time an "uncorrected error caused a data fabric sync
    # flood event" (the reset reason the kernel logs at boot). The dGPU's
    # runtime power management is this model's usual trigger, so it stays
    # powered: with it, resets dropped from every few minutes to one in about
    # seven hours. PCIe link power saving (ASPM), the other common AMD
    # trigger, is off too. Neither stopped them: from 2026-10-28 to 10-30 four
    # more resets, each a sync flood, at idle and under load, no panic and no
    # log line before it (a hardware reset leaves nothing for pstore or kdump
    # to save). The two kernel panics efi_pstore did catch (2026-10-16 in
    # tmigr_cpu_deactivate at idle, 2026-10-21 in update_se, both on CPU 6)
    # died in core scheduler/timer code on garbage state, which points at
    # the hardware too: RAM first, then the CPU or its power.
    kernelParams = [
      "amdgpu.runpm=0"
      "pcie_aspm=off"
    ];
  };
  # Records machine checks, PCIe AER and memory errors with timestamps
  # (ras-mc-ctl --errors), so corrected errors before the next flood show up.
  hardware.rasdaemon.enable = true;
  networking.networkmanager.enable = true;
  time.timeZone = "Asia/Ho_Chi_Minh";
  i18n.defaultLocale = "en_US.UTF-8";
  # Set once at install time; it is a compatibility marker, never an upgrade knob.
  system.stateVersion = "26.05";

  # A laptop serving as a server: closing the lid never suspends it, and a
  # short power-key press suspends instead of powering off (a press at
  # 2026-10-24 10:09 shut it down mid-rebuild). Holding the key still forces
  # power-off in firmware.
  services.logind.settings.Login = {
    HandlePowerKey = "suspend";
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  # Keep the installer's desktop (Plasma, sound, printing, Firefox): the screen
  # is the local way in, and a switch never restarts the display manager, so
  # one run from a desktop terminal survives activation.
  services = {
    xserver = {
      enable = true;
      xkb.layout = "us";
    };
    displayManager.sddm.enable = true;
    desktopManager.plasma6.enable = true;
    printing.enable = true;
    pulseaudio.enable = false;
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };
  };
  security.rtkit.enable = true;
  # Agents driven through T3 Code run as their person and cannot answer a
  # password prompt, so sudo needs none here. This makes anything an agent
  # runs able to become root.
  security.sudo.wheelNeedsPassword = false;
  programs.firefox.enable = true;

  # Unfree packages this host runs:
  # - antigravity-cli: Google Antigravity CLI (`agy`) for bb's ACP agent.
  # - claude-code: the Claude Code kb's agent runs for the group store.
  # - spacetimedb: BSL 1.1; axioms needs it.
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "antigravity-cli"
      "claude-code"
      "spacetimedb"
    ];

  # Passwords are machine state (scripts/shared-server-secrets), never declared.
  my.people = [
    "popemkt"
    "bytetum"
  ];
  users.users = lib.genAttrs config.my.people (_: {
    extraGroups = [
      "networkmanager"
      "wheel"
    ];
  });

  my.stacks = {
    ai-agents = {
      enable = true;
      # popemkt's model provider logins, for Cognee's generation.
      cliProxyApi.user = "popemkt";
      # The tailnet's agent memory (svc:cognee), run as popemkt; every Mac is
      # its client. Its databases live in popemkt's home (docs/cognee.md).
      cognee.server = {
        enable = true;
        user = "popemkt";
      };
    };
    bb.enable = true;
    # Blender, and `blender-mcp` for agents: one headless Blender per MCP
    # session (modules/stacks/blender).
    blender.enable = true;
    # Applies the `deploy` branch by itself: each main commit CI passed,
    # without a hand-run rebuild (docs/deploys.md).
    pull-deploy.enable = true;
    # The kb CLI for everyone: agents working in ~/.dotfiles keep its graph.
    kb.enable = true;
    # Sandboxes for agent work, under 8 cores, 12 GiB and 3 at once
    # (the stack's defaults); only popemkt's bb runs them for now
    # (modules/stacks/sandboxes).
    sandboxes = {
      enable = true;
      people = [ "popemkt" ];
    };
    t3-code = {
      enable = true;
      instances = {
        popemkt.port = 3773;
        bytetum.port = 3774;
      };
    };
    vpn = {
      enable = true;
      tags = [ "tag:shared-server" ];
      # Each person logs in as themselves over Tailscale SSH
      # (configs/tailscale/policy.hujson); there is no sshd.
      ssh = true;
      # `adhoc <port>` publishes on this host's own tailnet name; tailscaled
      # lets root and one operator do that, and popemkt is the one who does.
      operator = "popemkt";
      # Each T3 Code server gets its own HTTPS name on the tailnet.
      services =
        lib.mapAttrs' (
          name: instance: lib.nameValuePair "t3-${name}" { target = instance.listenOrigin; }
        ) config.my.stacks.t3-code.instances
        // {
          # popemkt's endpoint for temporary HTTP apps: whatever listens on
          # 127.0.0.1:9001 is reachable at https://adhoc-popemkt.<tailnet>.
          adhoc-popemkt.target = "http://127.0.0.1:9001";
          # Cognee's gateway (modules/stacks/ai-agents/cognee/server.nix),
          # under the tailnet-wide name every client already points at.
          cognee.target = "http://127.0.0.1:${toString config.my.stacks.ai-agents.cognee.gatewayPort}";
        };
    };
  };

  # Vulkan sees only the 680M iGPU (1002:1681), so Chromium's WebGPU and
  # WebGL render there: ANGLE otherwise picks the RX 6800S dGPU, which was
  # implicated in this machine's data fabric sync flood resets. Mesa's
  # device_select layer reads it; `!` hides every other device.
  environment.sessionVariables.MESA_VK_DEVICE_SELECT = "1002:1681!";

  my.stacks.ntfy = {
    enable = true;
    servers.ntfy = {
      owner = "popemkt";
      expose = false; # Hold tailnet exposure until the owner decides on policy.
    };
  };

  # Alerts to popemkt's phone through the ntfy above (topic
  # host-attention): any failed service, and the health checks (disk,
  # memory, units stuck failed, the MCP edge's Funnel drift, Keycloak sign-in
  # errors), each once when it goes wrong and once when it recovers. And
  # Beszel, a read-only dashboard of this machine, as svc:beszel-shared-server
  # for popemkt's own devices: his untagged ones and his Macs
  # (tag:personal-device) (docs/monitoring.md).
  my.stacks.monitoring = {
    enable = true;
    alerts.enable = true;
    dashboard = {
      enable = true;
      login = "hoangng71299@gmail.com";
      ownerTags = [ "tag:personal-device" ];
    };
  };

  # Each person's personal kb in the browser, as svc:kb-<person>
  # (modules/stacks/kb/nixos.nix): their kb home store (kb DESIGN.md →
  # Locations), a root outside any repository that kb ui creates on first
  # start. Not the dotfiles' .kb, which changes only through commits: a live
  # UI there dirtied the checkout with every edit and every kb upgrade's seed
  # nodes, and rebuild refuses a dirty tree. The UI's request guard needs the
  # browser origin, which is that Service's. A request with that Origin acts
  # as the person, so the UI listens on a Unix socket only they and root
  # (tailscaled) can reach, not on a loopback port every account can.
  # popemkt's store also takes captures from their phone (kb's Android app)
  # through a capture-only listener, svc:kb-capture-popemkt, which the
  # tailnet policy grants only to popemkt's own devices; `kb-pair` prints the URL
  # and a pairing code (docs/kb-service.md → Pair a phone). bytetum's is off
  # until they ask for it.
  my.stacks.kb.stores = {
    kb = {
      owner = "popemkt";
      uiArgs = bbFramesKb "popemkt";
      capture.enable = true;
    };
    kb-bytetum = {
      owner = "bytetum";
      uiArgs = bbFramesKb "bytetum";
    };
  };

  # The group kb store popemkt and bytetum use together, as svc:kb-shared
  # (modules/stacks/kb/shared.nix; docs/kb-service.md → Group store): a new
  # store at /srv/kb, owned and served by the system account `kb`, which
  # records each write as the person whose Tailscale login made it. kb
  # refuses any other untagged login; a tagged device (popemkt's Macs)
  # carries none and is served as nobody. The policy's grant for
  # svc:kb-shared names the same two logins.
  #
  # Kitty, kb-extensions' shared-expenses extension, from kb's own
  # marketplace at a commit that lists it (kb's build ships an older index).
  # A new kitty rev is new code, which a person trusts before it runs
  # (docs/kb-service.md → Group store); move it with the marketplace pin. Its AI entry asks kb's agent, which
  # runs under the Claude login in the unit's agent environment file.
  my.stacks.kb.shared = {
    enable = true;
    people = [
      "hoangng71299@gmail.com"
      "bytetum@github"
    ];
    marketplaces.kb = {
      source = "github:popemkt/kb-extensions";
      rev = "137bcaf2017ae67823bca3e244e0cf0bf01440b7";
    };
    extensions.kitty.rev = "e45b9c2184ee0f663735b976c7163268057e8410";
  };

  # popemkt's kb MCP for Gemini and Claude, behind the OAuth edge:
  # https://shared-server.<tailnet>/mcp (docs/mcp-edge.md), on the tailnet,
  # and on the internet through Funnel with `mcpFunnel`. Off until kb's pin
  # ships `kb mcp --listen` and the owner has created the Google client;
  # `mcpEdge` turns off the edge, its store's kb-remote and its tailnet entry.
  my.stacks.mcp-edge = {
    enable = mcpEdge;
    funnel = mcpFunnel;
    clients = {
      # Google publishes Gemini's redirect only as a pattern
      # (https://oauth-redirect.googleusercontent.com/r/*). Until its exact
      # URI is listed here Gemini's sign-in is refused; the first attempt
      # logs it (docs/mcp-edge.md → Gemini's redirect).
      gemini.redirectUris = [
        "https://oauth-redirect.googleusercontent.com/r/user_bound_custom-mcp-7890fb9443a49c511bec57e9"
      ];
      claude.redirectUris = [ "https://claude.ai/api/mcp/auth_callback" ];
    };
  };
  my.stacks.kb.stores.kb.remoteMcp = {
    enable = mcpEdge;
    # The Google accounts whose tokens reach popemkt's store.
    emails = [ "hoangng71299@gmail.com" ];
  };

  # bytetum's Marginalia reading library (github.com/bytetum/marginalia;
  # pkgs/marginalia, pinned by hand), as svc:marginalia-bytetum. It listens on
  # an owner-only socket, so only bytetum and tailscaled reach it, and that is
  # what lets it trust the Service's Tailscale-User-Login header: requests
  # from bytetum's own devices need no token. Everything else (tagged hosts,
  # programs on this one) uses the bearer token from MARGINALIA_TOKEN_FILE,
  # machine state never declared (a person-only file, written once by
  # bytetum; docs/marginalia-service.md → Token).
  my.services.marginalia-bytetum =
    let
      socket = "/run/marginalia-bytetum/marginalia.sock";
    in
    {
      app = "marginalia";
      owner = "bytetum";
      inherit socket;
      package = pkgs.marginalia;
      args = [
        "serve"
        "--socket"
        socket
      ];
      environment = {
        MARGINALIA_DATA = "${config.users.users.bytetum.home}/.local/share/marginalia-nix/data";
        MARGINALIA_TOKEN_FILE = "${config.users.users.bytetum.home}/.config/marginalia/token";
        MARGINALIA_TAILSCALE_LOGINS = "bytetum@github";
      };
    };

  # popemkt's bb server, as svc:bb-popemkt. Its API is unauthenticated and
  # runs commands as popemkt, so the tailnet grant is its access boundary;
  # everyone in my.people here is already root through sudo. BB_APP_URL is
  # the browser origin bb allows and links to.
  #
  # bb runs as two units, so that a server restart never interrupts a
  # thread: app-bb, the server alone, and the companion app-bb-daemon, this
  # machine's host daemon on loopback 38887, which every agent thread here
  # runs under. A thread survives a server restart: the daemon keeps it
  # running, queues its events and reconnects, and the server keeps a thread
  # active across a reconnect from the same daemon process (bb 0.46.1,
  # start-server.js handleHostSessionOpened). So a change to the server's own
  # definition (its command or environment) restarts it within seconds; one
  # to the daemon's waits for idle. The daemon shares the data directory
  # ~/.bb, and with it the machine's identity (host-id and auth.json), so it
  # needs no enrolment. bb-app's launcher used to run both in one process
  # tree; the first switch to this left that running until bb was idle, then
  # started the two units (the companion rule in services.nix).
  #
  # The server accepts only a daemon of its own protocol version, which most
  # bb releases bump. Both units run one pinned copy of bb-app
  # (app-npm-pin), so an npm upgrade, a server crash, or
  # `sudo systemctl restart app-bb` alone keeps the server on the daemon's
  # version. update-npm-globals restarts both together once bb is idle,
  # which moves the copy to the new version. To take an upgrade at once,
  # restart both in one command, which interrupts every thread:
  # `sudo systemctl restart app-bb app-bb-daemon`.
  my.services.bb = bbHome "popemkt" {
    serverPort = 38886;
    daemonPort = 38887;
    kbEntry = "kb";
    # The work Mac's kb (popemkt-work's svc:kb-work), which names this bb's
    # origin in its --embed-origin, so the panel frames it. The tailnet
    # grants tag:shared-server → svc:kb-work, so the agent tools reach it too.
    kbStores = [ "kb-work https://kb-work.${config.my.stacks.vpn.tailnetDomain}" ];
  };

  # bytetum's bb, as svc:bb-bytetum: the same two units (app-bb-bytetum and
  # app-bb-bytetum-daemon), on ports of its own, with its data, and so its
  # machine identity, in bytetum's ~/.bb. Outside a thread the bb CLI asks
  # BB_SERVER_URL, or 127.0.0.1:38886 (popemkt's) when unset: bb's launcher
  # settles that default before it reads the managed env, so a
  # BB_SERVER_PORT there does not move it. bytetum's managed env names their
  # server's URL and daemon port; their idle check and bb-plugins-sync then
  # talk to their own server. bb-server drops BB_SERVER_URL and the daemon
  # takes --server-url, so neither unit reads it.
  # GAP [[01M6E5WQBRKZNQ24GTSBMR2S0Q]]: the daemon was enrolled by hand.
  my.services.bb-bytetum = bbHome "bytetum" (bytetumBb // { kbEntry = "kb-bytetum"; });
  my.stacks.bb.env.bytetum = {
    BB_SERVER_URL = config.my.services.bb-bytetum.listenOrigin;
    BB_HOST_DAEMON_PORT = toString bytetumBb.daemonPort;
  };

  # popemkt's axioms (pkgs/axioms) in live mode, as svc:axioms-popemkt. Two
  # units: app-axioms-db, SpacetimeDB on loopback, never exposed
  # (pkgs/axioms-db); and app-axioms, which publishes its SpacetimeDB module
  # on every start (unchanged, it updates in place; a change that would drop
  # data fails the start instead), serves the UI and API, runs the decompose
  # worker (claude from popemkt's PATH), and relays each browser's
  # SpacetimeDB websocket, so the one Service is all a browser reaches. Its
  # reducers trust any caller: the tailnet grant is its access control.
  # State is AXIOMS_STDB_HOME: docs/backup-strategy.md → axioms.
  my.services.axioms-db = {
    owner = "popemkt";
    port = 4420;
    package = pkgs.axioms-db;
    expose = false;
    environment = axiomsState;
  };
  my.services.axioms = {
    owner = "popemkt";
    port = 4401;
    package = pkgs.axioms;
    environment = axiomsState // {
      AXIOMS_STORE = "spacetime";
      AXIOMS_STDB_URI = config.my.services.axioms-db.listenOrigin;
      # Decomposition steps stream one concept at a time, this far apart.
      AXIOMS_STREAM_MS = "500";
    };
  };

  systemd.services = {
    # axioms' two units, each capped: a gentle load on a host that has had
    # hardware resets (boot.kernelParams above).
    app-axioms-db.serviceConfig = axiomsCaps;
    # Starts once the database has, which it waits for before publishing.
    app-axioms = {
      wants = [ "app-axioms-db.service" ];
      after = [ "app-axioms-db.service" ];
      serviceConfig = axiomsCaps;
    };
    # The work Mac's T3 Code, relayed to loopback so agents here can sign in
    # to its MCP: OAuth refuses plain HTTP off loopback, and T3 names its
    # endpoints after the host it is reached on.
    t3-work-relay = {
      description = "Relay 127.0.0.1:3790 to popemkt-work's T3 Code";
      wantedBy = [ "multi-user.target" ];
      after = [ "tailscaled.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:3790,bind=127.0.0.1,fork,reuseaddr TCP:popemkt-work.taild98079.ts.net:3773";
        DynamicUser = true;
        Restart = "always";
        RestartSec = 5;
      };
    };
  };
}
