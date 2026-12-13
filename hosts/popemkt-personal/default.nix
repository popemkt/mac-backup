{ config, ... }:

# Personal machine.
# Only diffs from the shared Darwin system module go here.
{
  imports = [ ../../modules/darwin/system ];

  my.role = "personal";

  # Functional stacks (modules/stacks/*) enabled on this machine.
  my.stacks = {
    ai-agents = {
      enable = true;
      # Cognee runs on shared-server; this Mac's agents keep the shared dataset.
      cognee.client.enable = true;
    };
    bb.enable = true;
    browsers.enable = true;
    kb = {
      enable = true;
      server = {
        enable = true;
        root = "/Volumes/Data/workspace/repos/_brain";
        publicOrigin = config.my.stacks.vpn.services.kb.publicOrigin;
      };
    };
    office-docs.enable = true;
    t3-code.enable = true;
    vpn = {
      enable = true;
      tags = [
        "tag:home-server"
        "tag:personal-device"
      ];
      # The home kb UI listens on loopback; Tailscale provides its HTTPS name.
      services.kb.target = config.my.stacks.kb.server.listenOrigin;
      # Keep a separate endpoint available for temporary HTTP apps.
      services.adhoc.target = "http://127.0.0.1:9001";
    };
  };

  my.systemSetup.integrations.kb-ui.dependsOn = [ "tailscale-service-kb" ];

  # This machine is the tailnet's stateful service host. Let displays and
  # disks idle normally, but keep the computer reachable and reboot after an
  # outage.
  power = {
    restartAfterPowerFailure = true;
    sleep.computer = "never";
  };
}
