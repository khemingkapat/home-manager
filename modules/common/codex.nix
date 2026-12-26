{ agentInstructions, ... }:
{
  home.file.".codex/AGENTS.md".text = agentInstructions "codex";
}
