{
  config,
  lib,
  pkgs,
  ...
}:

# NixOS side of CLIProxyAPI: one systemd unit, run as the person the host
# names in `my.stacks.ai-agents.cliProxyApi.user` (none when unset), whose
# Home Manager activation renders the config. That person signs in to each
# provider once on this host, for example:
#   cli-proxy-api -config ~/.config/cli-proxy-api/config.yaml -codex-login -no-browser
# Other people log in here, so the gateway requires the client key in
# `clientKeyFile`, which only its owner can read; that person's own clients
# (such as the Cognee server) send it. A NixOS host has no system-setup checks
# yet.
let
  cfg = config.my.stacks.ai-agents;
  inherit (cfg.cliProxyApi) user port clientKeyFile;
  home = config.users.users.${user}.home;
  rendered = import ./render.nix {
    inherit
      pkgs
      lib
      home
      port
      clientKeyFile
      ;
  };
in
{
  # NixOS-only component of the stack's schema, declared with its readers.
  options.my.stacks.ai-agents = lib.mkOption {
    type = lib.types.submodule {
      options.cliProxyApi.clientKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        readOnly = true;
        default = if user == null then null else "${home}/.local/state/cli-proxy-api/client-key";
        description = "File holding the key CLIProxyAPI requires of its clients on this host (mode 0600, owner only).";
      };
    };
  };

  config = lib.mkIf (cfg.enable && user != null) {
    assertions = [
      {
        assertion = builtins.elem user config.my.people;
        message = "my.stacks.ai-agents.cliProxyApi.user is ${user}, who is not one of this host's my.people.";
      }
    ];

    # Named only when someone runs it: an attribute name is read even when the
    # condition above is false.
    home-manager.users = lib.optionalAttrs (user != null) { ${user} = rendered.homeModule; };

    systemd.services.cli-proxy-api = {
      description = "CLIProxyAPI for ${user} on 127.0.0.1:${toString port}";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      # The owner's Home Manager activation renders the config this reads.
      after = [
        "network-online.target"
        "home-manager-${user}.service"
      ];
      environment.HOME = home;
      serviceConfig = {
        User = user;
        WorkingDirectory = home;
        ExecStart = "${pkgs.cli-proxy-api}/bin/cli-proxy-api -config ${rendered.configPath}";
        Restart = "on-failure";
        RestartSec = 30;
      };
    };
  };
}
