{ pkgs, isDesktop, ... }:
let
  zdev = pkgs.writeShellScriptBin "zdev" ''
    if [ -f "./dev.kdl" ]; then
      exec zellij --layout ./dev.kdl "$@"
    fi

    dir="$PWD"
    target=""
    while [ "$dir" != "/" ]; do
      dir="$(dirname "$dir")"
      if [ -f "$dir/dev.kdl" ]; then
        target="$dir/dev.kdl"
        break
      fi
    done

    if [ -n "$target" ]; then
      cp "$target" ./dev.kdl
      trap 'rm -f ./dev.kdl' EXIT INT TERM HUP
      zellij --layout ./dev.kdl "$@"
      exit $?
    fi

    echo "Error: dev.kdl not found in current or parent directories." >&2
    exit 1
  '';
in
{
  home.packages = [ zdev ];

  programs.zellij = {
    enable = true;
    settings = {
      default_layout = "compact";
      pane_frames = false;
      show_startup_tips = false;
      copy_command = if isDesktop then "wl-copy" else "xclip -selection clipboard";
    };
  };
}
