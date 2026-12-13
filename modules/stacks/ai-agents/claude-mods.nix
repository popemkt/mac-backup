{
  config,
  lib,
  ...
}:

# Claude Code mods: plugins built on function hooks that add panes and status
# lines to the Claude Code UI. Catalogue: karanb192/awesome-claude-code-mods.
# The executor is modules/common/home-manager/agent-plugins/; marketplace
# entries are "name=source".
lib.mkIf config.my.stacks.ai-agents.enable {
  my.pkgs = {
    # The terminal-browser plugin drives this binary (homebrew/cask, upstream
    # zenbu-labs/terminal-browser).
    casks = [ "terminal-browser" ];

    claudeMarketplaces = [
      # Full https URLs: Claude Code clones owner/repo shorthand over ssh.
      "terminal-browser=https://github.com/zenbu-labs/terminal-browser.git"
      "claude-flightdeck=https://github.com/scasella/claude-flightdeck.git"
      # The repo's own plugins (assets/plugins), as the revision applied
      # has them; `agent-plugins-sync --path` tries a checkout's.
      "dotfiles=./assets/plugins"
    ];
    claudePlugins = [
      # A browser pane beside the conversation: /browser.
      "terminal-browser@terminal-browser"
      # A live, read-only dashboard of agents, permissions and cost: /flightdeck.
      "flightdeck@claude-flightdeck"
      # Every skill, agent, hook, MCP server, plugin and setting in force, and
      # per-repo profiles of them: /artifacts, /agent-profile.
      "agent-artifacts@dotfiles"
    ];
  };
}
