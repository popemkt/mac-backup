{ config, lib, ... }:

# Blender desktop on macOS; the headless MCP server is NixOS-only.
{
  config = lib.mkIf config.my.stacks.blender.enable {
    # 3D modeling for gfx / Three.js Journey; prebuilt Apple Silicon Metal cask.
    my.pkgs.casks = [ "blender" ];
  };
}
