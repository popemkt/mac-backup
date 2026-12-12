{ lib, ... }:

# Blender's shared stack schema; ./nixos.nix owns the NixOS implementation.
let
  mkStack = import ../mk-stack.nix lib;
in
{
  options.my.stacks.blender = mkStack {
    description = "Blender, with a headless MCP server for agents";
  };
}
