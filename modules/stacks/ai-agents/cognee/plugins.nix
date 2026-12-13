{ config, lib, ... }:

# Cognee's agent-side lifecycle plugins, for the client role: the agents on a
# Mac that use the central service. They come from one upstream repository.
#
# The executor is modules/common/home-manager/agent-plugins/. Marketplace
# entries are "name=source" because both CLIs list marketplaces by resolved
# name, not by source. Codex pins its ref with the "@main" suffix its CLI
# accepts; Claude Code exposes no ref surface.
let
  cfg = config.my.stacks.ai-agents;
  # Only clients: on the NixOS server these channels reach every person's
  # agents, and the plugins would act with the server owner's key.
  cogneeEnabled = cfg.enable && cfg.cognee.client.enable;
in
{
  config = lib.mkIf cogneeEnabled {
    my.pkgs = {
      claudeMarketplaces = [
        "cognee=topoteretes/cognee-integrations"
      ];
      claudePlugins = [
        "cognee-memory@cognee"
      ];
      codexMarketplaces = [
        "cognee=topoteretes/cognee-integrations@main"
      ];
      codexPlugins = [
        "cognee@cognee"
      ];
    };
  };
}
