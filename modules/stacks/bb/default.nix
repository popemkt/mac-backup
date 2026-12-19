{ config, lib, ... }:

# bb (get-bb/bb): an agent IDE whose server drives the provider CLIs already
# signed in on the machine. This file owns the schema every platform shares;
# ./darwin.nix and ./nixos.nix are the platform sides. A server a host runs
# for someone is placement, declared with `my.services` on that host.
let
  mkStack = import ../mk-stack.nix lib;
in
{
  options.my.stacks.bb = mkStack {
    description = "bb agent IDE";
    componentOptions.env = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
      default = { };
      example = {
        bytetum.BB_SERVER_URL = "http://127.0.0.1:38896";
      };
      description = ''
        Variables merged into one person's bb managed env (~/.bb/env.json),
        keyed by person, on top of the stack's own (BB_TELEMETRY). bb's
        launcher, CLI and server read that file over the process environment,
        so this is how a host points a person's `bb` at their own server.
        Merged on every activation: a changed value is rewritten, a dropped
        key stays until `bb-app env unset` removes it.
      '';
    };
  };

  config = lib.mkIf config.my.stacks.bb.enable {
    # What bb hands to every agent it starts (its machine environment, set by
    # modules/common/home-manager/bb-machine-env/). Not the managed env
    # below, which only reaches bb's own server and daemon.
    my.pkgs.bbMachineEnv = {
      # Claude Code's cache lifetime for everything outside the main
      # conversation: subagents, workflows, background and helper requests.
      # bb's account pool sets ENABLE_PROMPT_CACHING_1H=1 on every Claude
      # thread, because behind bb's proxy URL Claude Code would otherwise
      # fall back to a 5-minute cache, and a direct subscription login gets
      # 1 hour. That variable also moves the subagents to 1 hour, which a
      # direct login does not. A 1-hour cache write costs 2x the input price
      # against 1.25x for 5 minutes, and a subagent lives for minutes and
      # never comes back within the hour, so it pays the premium for
      # nothing: about 9% of a bb subagent's cost in the transcripts
      # measured on 2026-12-11. The main conversation keeps its 1 hour. This
      # overrides ENABLE_PROMPT_CACHING_1H for subagents only; checked in a
      # thread, where a subagent's cache writes showed ephemeral_5m and the
      # main conversation's ephemeral_1h.
      CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL = "5m";
    };

    # The repo's own bb plugins, installed from the revision being applied
    # (its Nix store copy) by modules/common/home-manager/bb-plugins/.
    my.pkgs.bbPlugins = [
      # What shapes a thread's agent, and Claude Code's own view of its
      # workspace: the `Agent artifacts` panel tab and `bb artifacts`.
      "assets/bb-plugins/agent-artifacts"
      # Quick, subtle motion for bb on any theme (press, rows rising in,
      # menu springs, send and status pulses), honouring reduced motion,
      # plus the optional Lively palettes.
      "assets/bb-plugins/bb-lively"
      # Vim-style keyboard navigation of bb: link hints (alt+f, f),
      # j/k/gg/G scrolling, gi to the composer.
      "assets/bb-plugins/bbim"
      # The `Canvases` panel tab: tldraw canvases linked to a thread, its
      # project, or everything, read through each machine's `canvas-link`
      # (modules/stacks/ai-agents/canvas-links).
      "assets/bb-plugins/canvas-links"
      # The Chief hierarchy (coordinator, a project chief per project, a
      # task architect per bb Task) as roles in thread metadata on ordinary,
      # visible threads: cm_* agent tools by role, task handoff attached on
      # the board, automatic report-up, the `Chief` page; `bb chief-mode`.
      "assets/bb-plugins/chief-mode"
      # The Context composer page: what feeds a thread's agent, with
      # token weights; keep, drop or add, a trajectory side chat, and
      # spawn with the composition. Reads the inventory through
      # agent-artifacts; `bb composer`.
      "assets/bb-plugins/context-composer"
      # The person's kb beside a thread, and agent tools (kb_call,
      # kb_screen, kb_manifest) that act in that kb tab, each on a named kb
      # store. Its stores come from the bb server's KB_CONNECTIONS and
      # KB_DEFAULT, set where a host places bb (hosts/shared-server,
      # bbHome), plus the plugin's own kb stores setting.
      "assets/bb-plugins/kb"
      # Threads a host daemon restart or lost connection interrupted get a
      # short continuation message, at most 3 in a row per thread.
      "assets/bb-plugins/restart-resume"
      # Continue a Claude Code session that ran outside bb, from any
      # machine bb reaches, as a new thread seeded with its cleaned
      # transcript; the Original session tab; `bb session-import`.
      "assets/bb-plugins/session-import"
      # Talk to bb out loud: a realtime voice concierge (Codex realtime on
      # a ChatGPT login, WebRTC from the bb window) that reads threads with
      # the bb CLI and keeps its conversation out of work threads; the
      # `Voice concierge` page and `bb voice-concierge`.
      "assets/bb-plugins/voice-concierge"
    ];

    # bb's managed env, ~/.bb/env.json (`bb-app env`), which bb reads over
    # the process environment: no anonymous usage telemetry (PostHog) from
    # any bb server or host daemon, the desktop app's and a bb-app's alike,
    # plus the person's own `env` entries. The keys are merged in;
    # `bb-app env set` keeps working for the rest.
    my.everyone =
      hm@{ lib, pkgs, ... }:
      let
        env = {
          BB_TELEMETRY = "false";
        }
        // config.my.stacks.bb.env.${hm.config.home.username} or { };
      in
      {
        home.activation.bbManagedEnv = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          env_file="$HOME/.bb/env.json"
          $DRY_RUN_CMD mkdir -p "$HOME/.bb"
          [ -s "$env_file" ] || $DRY_RUN_CMD sh -c 'umask 077; echo "{}" > "$1"' _ "$env_file"
          if [ -z "''${DRY_RUN_CMD:-}" ]; then
            tmp="$(mktemp)"
            ${lib.getExe pkgs.jq} --argjson add ${lib.escapeShellArg (builtins.toJSON env)} \
              '.env = ((.env // {}) + $add)' "$env_file" > "$tmp"
            command cat "$tmp" > "$env_file"
            rm -f "$tmp"
          fi
        '';
      };
  };
}
