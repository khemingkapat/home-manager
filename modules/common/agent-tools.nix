{ pkgs, ... }:
let
  skills = ../../agents/skills;
  skillTool = name: script: pkgs.writeShellScriptBin name ''
    exec ${pkgs.bash}/bin/bash ${skills + "/${name}/scripts"}/${script} "$@"
  '';
in
{
  home.packages = [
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
