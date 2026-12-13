{
  config,
  lib,
  pkgs,
  ...
}:

# macOS side of CLIProxyAPI: the primary user's launchd agent.
let
  cfg = config.my.stacks.ai-agents;
  inherit (cfg.cliProxyApi) user port;
  inherit (config.users.users.${user}) home;
  rendered = import ./render.nix {
    inherit
      pkgs
      lib
      home
      port
      ;
  };
in
lib.mkIf cfg.enable {
  home-manager.users.${user} = rendered.homeModule;

  # CLIProxyAPI exposes OAuth-backed and OpenAI-compatible providers through a
  # local API that clients opt in to one by one.
  launchd.user.agents.cli-proxy-api = {
    command = lib.escapeShellArgs [
      "${pkgs.cli-proxy-api}/bin/cli-proxy-api"
      "-config"
      rendered.configPath
    ];
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
      ThrottleInterval = 30;
      WorkingDirectory = home;
      StandardOutPath = "${home}/Library/Logs/cli-proxy-api.out.log";
      StandardErrorPath = "${home}/Library/Logs/cli-proxy-api.err.log";
      EnvironmentVariables.HOME = home;
    };
  };
}
