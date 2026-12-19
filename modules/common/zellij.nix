{ pkgs, isDesktop, ... }:
let
  zdev = pkgs.writeShellScriptBin "zdev" ''
    # Derive a stable session name from the full path
    # Strip $HOME prefix then replace / with - for readability
    # e.g. /home/khemi/workspace/my-project → "workspace-my-project"
    session_name=$(echo "$PWD" | sed "s|^$HOME/||; s|^/||; s|/|-|g")

    # Check if an active (non-exited) session with this name already exists
    # -n disables ANSI escape codes so grep regex matching succeeds
    active=$(zellij list-sessions -n 2>/dev/null | grep -vE "EXITED" | grep -E "^$session_name( |$)" || true)

    if [ -n "$active" ]; then
      # Session is live — re-attach
      exec zellij attach "$session_name"
    fi

    # Clean up any dead (EXITED) session with the same name before recreating
    if zellij list-sessions -n 2>/dev/null | grep -E "^$session_name( |$)" >/dev/null; then
      zellij delete-session "$session_name" >/dev/null 2>&1 || true
    fi

    # No active session — find dev.kdl and start a new one directly with $session_name.
    # zellij 0.44+: --session <name> --new-session-with-layout <file> reliably creates
    # the named session synchronously without background rename hacks.
    _launch() {
      local layout="$1"
      shift
      exec zellij --session "$session_name" --new-session-with-layout "$layout" "$@"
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
      _launch "$target" "$@"
    fi

    echo "Error: dev.kdl not found in current or parent directories." >&2
    exit 1
  '';

  denv = pkgs.writeShellScriptBin "denv" ''
    if direnv exec . true >/dev/null 2>&1; then
      exec direnv exec . "$@"
    fi
    exec "$@"
  '';
in
{
  home.packages = [ zdev denv ];

  programs.zellij = {
    enable = true;
    # settings{} serialises to YAML and can't express raw KDL blocks like keybinds,
    # so config.kdl is managed entirely via home.file below instead.
  };

  # Manage config.kdl directly so we can add raw KDL keybind blocks
  home.file.".config/zellij/config.kdl".text = ''
    default_shell "${pkgs.zsh}/bin/zsh"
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
