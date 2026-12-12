{ lib, ... }:

# Blender's shared schema: the desktop cask on macOS (./darwin.nix);
# Blender plus a headless MCP server for agents on NixOS (./nixos.nix).
let
  mkStack = import ../mk-stack.nix lib;
in
{
  options.my.stacks.blender = mkStack {
    description = "Blender desktop on macOS; Blender with a headless MCP server for agents on NixOS";
  };
}
