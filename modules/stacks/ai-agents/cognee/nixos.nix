{ config, ... }:

# Cognee component of the ai-agents stack, NixOS side: the central server
# (./server.nix). The remote client role is macOS-only (./default.nix).
let
  cfg = config.my.stacks.ai-agents.cognee;
in
{
  imports = [ ./server.nix ];

  assertions = [
    {
      assertion = !cfg.client.enable;
      message = "my.stacks.ai-agents.cognee.client runs on macOS only; a NixOS host runs the server role.";
    }
  ];
}
