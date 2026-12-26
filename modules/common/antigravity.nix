{ config, pkgs, agentInstructions, ... }:
let
  reviewer = pkgs.writeTextDir "nvim-reviewer/agent.md" (
    builtins.readFile ../../agents/adapters/antigravity/reviewer-frontmatter.md + "\n"
    + builtins.readFile ../../agents/roles/nvim-reviewer/ROLE.md
  );
in
{
  # Only link authored, portable Antigravity configs (leave runtime state,
  # marketplace plugins, auth.json, and external hooks untouched).
  home.file = {
    ".gemini/config/AGENTS.md".text = agentInstructions "antigravity";
    ".gemini/config/agents".source = reviewer;
    ".gemini/config/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.local/state/agent-skills/current";
  };
}
