{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) username;
  inherit (lib) mkIf mkMerge;
  home = config.users.users.${username}.home;
  aiCfg = config.my.stacks.ai-agents;
  cogneeClient = aiCfg.enable && aiCfg.cognee.client.enable;
in

{
  config = mkMerge [
    (mkIf aiCfg.enable {
      my.systemSetup = {
        components = {
          "cli-proxy-api" = {
            name = "CLIProxyAPI";
            description = "Local OpenAI-compatible gateway to authenticated model providers.";
            managedBy = "hybrid";
          };

          codex = {
            name = "Codex";
            description = "Externally authenticated OpenAI model provider.";
            managedBy = "external";
          };

          deepseek = {
            name = "DeepSeek";
            description = "OpenAI-compatible DeepSeek API provider (API key).";
            managedBy = "external";
          };

          opencode-go = {
            name = "OpenCode Go";
            description = "OpenAI-compatible OpenCode Go model provider (API key).";
            managedBy = "external";
          };
        };

        integrations."cli-proxy-deepseek" = {
          name = "CLIProxyAPI DeepSeek";
          description = "Prove CLIProxyAPI can expose DeepSeek V4 models via openai-compatibility.";
          required = false;
          requiredBy = [ "Kun / OpenAI-compatible clients (optional)" ];
          connections = [
            {
              source = "cli-proxy-api";
              target = "deepseek";
            }
          ];
          check = {
            kind = "openai_models";
            url = "http://127.0.0.1:${toString aiCfg.cliProxyApi.port}/v1/models";
            expected_models = [
              "deepseek-v4-flash"
              "deepseek-v4-pro"
            ];
          };
          enrollment = {
            kind = "manual";
            url = "https://platform.deepseek.com/api_keys";
            instructions = ''
              Create a DeepSeek API key, put DEEPSEEK_API_KEY=... in
              ~/.local/state/cli-proxy-api/secrets.env (mode 0600), then rebuild
              so Home Manager merges it into ~/.config/cli-proxy-api/config.yaml.
              Do not commit the key.
            '';
          };
          statePaths = [
            "${home}/.local/state/cli-proxy-api/secrets.env"
            "${home}/.config/cli-proxy-api/config.yaml"
          ];
          secretPolicy = "DEEPSEEK_API_KEY stays in secrets.env (mode 0600) and must not enter Git or the Nix store.";
          recovery = "Restore secrets.env from an encrypted backup, or paste a new DeepSeek key and rebuild.";
        };

        integrations."cli-proxy-opencode-go" = {
          name = "CLIProxyAPI OpenCode Go";
          description = "Prove CLIProxyAPI can expose the OpenCode Go model catalog.";
          required = false;
          requiredBy = [ "OpenCode and OpenAI-compatible clients (optional)" ];
          connections = [
            {
              source = "cli-proxy-api";
              target = "opencode-go";
            }
          ];
          check = {
            kind = "openai_models";
            url = "http://127.0.0.1:${toString aiCfg.cliProxyApi.port}/v1/models";
            expected_models = [
              "opencodego/qwen3.8-max"
              "qwen3.8-max"
            ];
          };
          enrollment = {
            kind = "manual";
            url = "https://opencode.ai/zen/go/v1";
            instructions = ''
              Put the OpenCode Go key in ~/.dotfiles/.env as KEY=..., then rebuild.
              Home Manager migrates it into ~/.local/state/cli-proxy-api/secrets.env
              (mode 0600) and merges it into ~/.config/cli-proxy-api/config.yaml.
              Do not commit the key.
            '';
          };
          statePaths = [
            "${home}/.local/state/cli-proxy-api/secrets.env"
            "${home}/.config/cli-proxy-api/config.yaml"
          ];
          secretPolicy = "OPENCODE_GO_API_KEY stays in secrets.env (mode 0600) and must not enter Git or the Nix store.";
          recovery = "Restore secrets.env from an encrypted backup, or paste a new OpenCode Go key and rebuild.";
        };

        integrations."cli-proxy-codex" = {
          name = "CLIProxyAPI Codex OAuth";
          description = "Prove CLIProxyAPI can expose the GPT model Claudex runs against.";
          required = false;
          requiredBy = [ "Claudex (optional)" ];
          connections = [
            {
              source = "cli-proxy-api";
              target = "codex";
            }
          ];
          check = {
            kind = "openai_models";
            url = "http://127.0.0.1:${toString aiCfg.cliProxyApi.port}/v1/models";
            expected_models = [ "gpt-5.6-sol" ];
          };
          enrollment = {
            kind = "command";
            instructions = ''
              Authenticate Codex inside CLIProxyAPI. This is separate from the codex CLI login.
            '';
            argv = [
              "${pkgs.cli-proxy-api}/bin/cli-proxy-api"
              "-config"
              "${home}/.config/cli-proxy-api/config.yaml"
              "-codex-login"
            ];
          };
          statePaths = [ "${home}/.local/share/cli-proxy-api" ];
          secretPolicy = "OAuth refresh state is mutable secret material and must not enter Git.";
          recovery = "Run this enrollment again or restore the auth directory from an encrypted backup.";
        };
      };
    })

    (mkIf cogneeClient {
      my.systemSetup = {
        components = {
          cognee = {
            name = "Central Cognee service";
            description = "Knowledge service hosted by another tailnet machine.";
            managedBy = "external";
          };

          "agent-clients" = {
            name = "Local agent clients";
            description = "Local agents and their supervised remote Cognee MCP bridge.";
            managedBy = "hybrid";
          };
        };

        integrations."cognee-client" = {
          name = "Cognee remote client";
          description = "Prove the central service, per-machine key, and local MCP bridge work together.";
          requiredBy = [ "Remote agent memory" ];
          dependsOn = [ "tailscale-device" ];
          connections = [
            {
              source = "agent-clients";
              target = "cognee";
            }
          ];
          check = {
            kind = "command";
            argv = [ "cognee-client-status" ];
            success_detail = "Cognee client is enrolled and its MCP bridge is running";
          };
          enrollment = {
            kind = "command";
            instructions = "Create a distinct per-machine Cognee API key and configure local agents.";
            argv = [ "cognee-client-enroll" ];
          };
          statePaths = [ "${home}/.local/state/cognee/agent-api-key" ];
          secretPolicy = "The per-machine key stays mode 0600 and must not enter Git or agent config.";
          recovery = "Re-enroll with --replace and revoke the superseded key in Cognee.";
        };
      };
    })
  ];
}
