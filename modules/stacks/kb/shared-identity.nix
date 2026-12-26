{ config, lib, ... }:

# The group store's front door: tailscaled (svc:<serviceName>) →
# /run/kb-shared-proxy/kb.sock (root's alone) → the identity proxy
# (my.stacks.vpn.identityProxies), as `kb`, the one account besides root
# that can open kb's 0600 socket → kb ui. The proxy names the person behind
# each request from the tailnet's people table, a tagged device by the
# person who owns one of its tags, and refuses with 403 a device it cannot
# name. It lets through every person it names, untagged logins outside the
# table included: kb decides who is a person here (`people`,
# /etc/kb/identity.json) and refuses the rest itself.
#
# It keeps a whois answer per address for 5 s: kb's page makes many requests
# at once, and each `tailscale whois` is a process of about 40 ms. A device
# that loses its tag keeps its person that long, and an open page longer:
# kb keeps a WebSocket's person until it closes (kb
# docs/identity-providers.md → Not covered yet).
let
  cfg = config.my.stacks.kb.shared;
  name = "kb-shared-proxy";
in
{
  config = lib.mkIf cfg.enable {
    my.stacks.vpn.identityProxies.${name} = {
      service = cfg.serviceName;
      socket = "/run/${name}/kb.sock";
      upstream = "unix:${cfg.socket}";
      user = config.systemd.services.kb-shared.serviceConfig.User;
      cacheSeconds = 5;
    };
    systemd.services.${name} = {
      wants = [ "kb-shared.service" ];
      after = [ "kb-shared.service" ];
    };
    # Its grant names exactly these people's logins and tags.
    my.stacks.vpn.services.${cfg.serviceName}.audience = cfg.people;
  };
}
