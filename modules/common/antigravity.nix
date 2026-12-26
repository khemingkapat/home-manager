{ config, lib, agentInstructions, ... }:
let
  hmPath = "${config.home.homeDirectory}/.config/home-manager";
in
{
  # Only link authored, portable Antigravity configs (leave runtime state,
  # marketplace plugins, auth.json, and external hooks untouched).
  home.file = {
    ".gemini/config/AGENTS.md".text = agentInstructions "antigravity";
    ".gemini/config/agents".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/agents";
    ".gemini/config/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.local/state/agent-skills/current";
    ".gemini/config/plugins/aidlc".source = lib.mkDefault
      (config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/plugins/aidlc");
  };
}
