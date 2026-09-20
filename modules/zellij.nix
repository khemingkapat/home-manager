{ pkgs, isDesktop, ... }:
let
  zdev = pkgs.writeShellScriptBin "zdev" ''
    # Derive a stable session name from the full path
    # Strip $HOME prefix then replace / with - for readability
    # e.g. /home/khemi/workspace/my-project → "workspace-my-project"
    session_name=$(echo "$PWD" | sed "s|^$HOME/||; s|^/||; s|/|-|g")

    # Check if an active (non-exited) session with this name already exists
    active=$(zellij list-sessions 2>/dev/null | grep -vE "EXITED" | grep -E "^$session_name( |$)" || true)

    if [ -n "$active" ]; then
      # Session is live — re-attach
      exec zellij attach "$session_name"
    fi

    # No active session — find dev.kdl and start a new one.
    # zellij 0.44+: --session+--layout adds a tab to an EXISTING session,
    # so we use --layout alone (gets a random name), then rename it via
    # a background socket call while zellij runs in the foreground.
    _launch() {
      local layout="$1"
      shift
      # Fire rename in background after zellij has had time to start (no terminal needed)
      ( sleep 1 && zellij action rename-session "$session_name" 2>/dev/null ) &
      # Keep zellij in the foreground — exec replaces this shell process
      exec zellij --layout "$layout" "$@"
    }

    if [ -f "./dev.kdl" ]; then
      _launch ./dev.kdl "$@"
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
      _launch ./dev.kdl "$@"
    fi

    echo "Error: dev.kdl not found in current or parent directories." >&2
    exit 1
  '';
in
{
  home.packages = [ zdev ];

  programs.zellij = {
    enable = true;
    # settings{} serialises to YAML and can't express raw KDL blocks like keybinds,
    # so config.kdl is managed entirely via home.file below instead.
  };

  # Manage config.kdl directly so we can add raw KDL keybind blocks
  home.file.".config/zellij/config.kdl".text = ''
    copy_command "${if isDesktop then "wl-copy" else "xclip -selection clipboard"}"
    default_layout "compact"
    pane_frames false
    show_startup_tips false

    // When zellij quits (Ctrl+Q), kill all child processes instead of detaching
    on_force_close "quit"

    keybinds {
        normal {
            // Ctrl+D → detach (session keeps running in background)
            bind "Ctrl d" { Detach; }
            // Ctrl+Q → quit and terminate ALL child processes (SSH tunnels, servers, etc.)
            bind "Ctrl q" { Quit; }
        }
    }
  '';
}
