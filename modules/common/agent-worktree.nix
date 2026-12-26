{ config, lib, pkgs, ... }:
let
  harness = config.agents.defaultHarness;
in
{
  options.agents.defaultHarness = lib.mkOption {
    type = lib.types.enum [ "agy" "codex" ];
    default = "agy";
    description = "Default worker for new managed worktrees.";
  };

  config = {
    home.sessionVariables.AGENT_WORKTREE_HARNESS = harness;
    home.packages = [
      (pkgs.writeShellScriptBin "agent-worktree" ''
        export AGENT_WORKTREE_HARNESS="''${AGENT_WORKTREE_HARNESS-${harness}}"
        exec ${pkgs.python3}/bin/python3 ${../../agents/skills/worktree/scripts/spawn-worktree.py} "$@"
      '')
    ];
  };
}
