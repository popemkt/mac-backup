{ config, ... }:

# Cognee component of the ai-agents stack, macOS side: the remote client
# role and the agent lifecycle plugins it feeds. The server role runs on
# NixOS (./nixos.nix → ./server.nix); docs/cognee.md says why. The roles are
# mutually exclusive per host, which this component asserts because it owns
# both.
let
  cfg = config.my.stacks.ai-agents.cognee;
in
{
  imports = [
    ./client.nix # thin remote bridge to the Cognee service on shared-server
    ./plugins.nix # Codex/Claude Code lifecycle plugins for the client role
  ];

  assertions = [
    {
      assertion = !cfg.server.enable;
      message = "my.stacks.ai-agents.cognee.server runs on NixOS only; a Mac runs the client role.";
    }
  ];
}
