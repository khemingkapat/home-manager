{ config, ... }:
let
  hmPath = "${config.home.homeDirectory}/.config/home-manager";
in
{
  # Only link authored, portable Antigravity configs (leave runtime state,
  # marketplace plugins, auth.json, and Herdr-managed hooks untouched).
  home.file = {
    ".gemini/config/AGENTS.md".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/AGENTS.md";
    ".gemini/config/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/skills";
    ".gemini/config/plugins/aidlc".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/plugins/aidlc";
  };
}
