{ config, lib, ... }:

# AI coding agent toolchain: agent CLIs, desktop apps, orchestrators, and
# local AI service daemons. This file owns the shared stack gate and the
# components both platforms read (CLIProxyAPI, Cognee); ./darwin.nix and
# ./nixos.nix are the platform sides and declare their own components.
let
  mkStack = import ../mk-stack.nix lib;
  inherit (lib) mkEnableOption mkOption types;
in
{
  options.my.stacks.ai-agents = mkStack {
    description = "AI coding agent toolchain";
    componentOptions = {
      cliProxyApi = {
        port = mkOption {
          type = types.port;
          default = 8317;
          readOnly = true;
          description = "Loopback port CLIProxyAPI listens on; its clients derive their URL from it.";
        };
        user = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = ''
            Account CLIProxyAPI runs as; its provider logins and API keys live in
            that home. A host runs one instance, because the port is fixed. The
            macOS side defaults it to the primary user; a NixOS host runs none
            unless it names someone.
          '';
        };
      };
      cognee = mkOption {
        default = { };
        description = "Cognee server and remote client roles.";
        type = types.submodule {
          options = (import ./cognee/ports.nix lib) // {
            publicUrl = mkOption {
              type = types.str;
              readOnly = true;
              default = "https://cognee.${config.my.stacks.vpn.tailnetDomain}";
              description = "HTTPS origin of the svc:cognee Tailscale Service, the same for the server and every client.";
            };
            server = mkOption {
              default = { };
              description = "Stateful Cognee API, UI, databases, models, and gateway (NixOS).";
              type = types.submodule {
                options = {
                  enable = mkEnableOption "the central Cognee server";
                  user = mkOption {
                    type = types.str;
                    description = "Account the server runs as; its databases and credentials live in that home.";
                  };
                };
              };
            };
            client = mkOption {
              default = { };
              description = "Thin agent client for a Cognee service hosted on another tailnet machine (macOS).";
              type = types.submodule {
                options = {
                  enable = mkEnableOption "the remote Cognee agent client";
                  dataset = mkOption {
                    type = types.str;
                    default = "main_dataset";
                    example = "work";
                    description = "Dataset used by the Codex and Claude Code lifecycle plugins.";
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
