{ pkgs, lib, ... }:
let
  skills = ../../agents/skills;
  skillTool = name: script: pkgs.writeShellScriptBin name ''
    exec ${pkgs.bash}/bin/bash ${skills + "/${name}/scripts"}/${script} "$@"
  '';
in
{
  home.sessionVariables.NVIM_REVIEWER = "agy";
  home.packages = [
    (pkgs.writeShellScriptBin "nvim-reviewer" ''
      set -eu
      harness="''${1-''${NVIM_REVIEWER-agy}}"
      if [[ $# -gt 1 || ( "$harness" != agy && "$harness" != codex ) ]]; then
        echo "Usage: nvim-reviewer [agy|codex]" >&2
        exit 2
      fi
      if ! command -v "$harness" >/dev/null; then
        echo "Reviewer unavailable: $harness" >&2
        exit 127
      fi
      case "$harness" in
        agy)
          exec agy --agent nvim-reviewer --model gemini-4-neon-high \
            --settings ${../../agents/adapters/antigravity/nvim-reviewer-settings.json}
          ;;
        codex)
          exec codex --sandbox read-only --ask-for-approval on-request \
            -c ${lib.escapeShellArg ("developer_instructions=" + builtins.toJSON
              (builtins.readFile ../../agents/roles/nvim-reviewer/ROLE.md))}
          ;;
      esac
    '')
    (pkgs.writeShellScriptBin "mux-handoff" ''
      export PATH="${pkgs.jq}/bin:$PATH"
      exec ${pkgs.bash}/bin/bash ${../../agents/tools/mux-handoff.sh} "$@"
    '')
    (skillTool "obsidian-kb" "kb.sh")
    (skillTool "poll-wait" "poll-wait.sh")
    (pkgs.writeShellScriptBin "post-merge-cleanup" ''
      case "$#" in
        0) ;;
        1)
          case "$1" in
            --force) ;;
            -h|--help) echo 'Usage: post-merge-cleanup [--force]'; exit 0 ;;
            *) echo 'Usage: post-merge-cleanup [--force]' >&2; exit 2 ;;
          esac ;;
        *) echo 'Usage: post-merge-cleanup [--force]' >&2; exit 2 ;;
      esac
      exec ${pkgs.bash}/bin/bash ${skills + "/post-merge-cleanup/scripts"}/post_merge_cleanup.sh "$@"
    '')
  ];
}
