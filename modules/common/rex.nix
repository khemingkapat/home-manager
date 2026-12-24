{ config, pkgs, lib, isDesktop, ... }:
let
  rexPick = pkgs.writeShellScriptBin "rex-pick" ''
    set -euo pipefail

    JQ="${pkgs.jq}/bin/jq"
    FZF="${pkgs.fzf}/bin/fzf"
    REX="${config.programs.rex.package}/bin/rex"

    mode="''${1:-blocks}"
    out_file="''${2:-}"
    sid="''${3:-}"

    [[ -n "$out_file" ]] || exit 0

    case "$mode" in
      blocks)
        if [[ -z "$sid" && -n "''${REX_BLOCK:-}" ]]; then
          sid="$("$REX" block inspect "$REX_BLOCK" --json | "$JQ" -r '.session_id // empty')"
        fi
        [[ -n "$sid" ]] || exit 0

        self_block="''${REX_BLOCK:-}"
        selection="$(
          "$REX" session inspect "$sid" --json | "$JQ" -r --arg self "$self_block" '
            (.windows // []) | to_entries[] as $we |
            ($we.key + 1) as $widx |
            ($we.value.window_id) as $wid |
            ($we.value.label // "tab") as $wlabel |
            ($we.value.layers // [])[] as $layer |
            ($layer.blocks // [])[] |
            select(.block_id != $self) |
            (if $layer.kind == "floating" then " [floating]" else "" end) as $tag |
            "\($wid)\t\(.block_id)\t\($widx): \($wlabel)\($tag)"
          ' | "$FZF" --height=100% --layout=reverse --border=none --prompt="Blocks > " --delimiter=$'\t' --with-nth=3 || true
        )"
        [[ -n "$selection" ]] || exit 0
        IFS=$'\t' read -r target_window target_block _ <<< "$selection"
        printf '%s\t%s\n' "$target_window" "$target_block" > "$out_file"
        ;;

      sessions)
        selection="$(
          "$REX" ls --json | "$JQ" -r '
            (.sessions // [])[] |
            "\(.session_id)\t\(.label // .session_id)"
          ' | "$FZF" --height=100% --layout=reverse --border=none --prompt="Sessions > " --delimiter=$'\t' --with-nth=2 || true
        )"
        [[ -n "$selection" ]] || exit 0
        target_session="''${selection%%$'\t'*}"
        printf '%s\n' "$target_session" > "$out_file"
        ;;
    esac
  '';
in
{
  home.packages = [ rexPick ];

  programs.rex = {
    enable = true;
    config = ./rex/init.lua;
    # ~/.ssh/config is managed outside Home Manager; `rex terminfo setup`
    # installs the xterm-256color SSH guard without enabling programs.ssh.
    sshGuard = false;
  };

  services.rex = {
    enable = true;
    # Embedded Tailscale node on desktop so iOS Rex can connect without
    # conflicting with a future WSL node name.
    tailscale = {
      enable = isDesktop;
      hostname = "rex-khemlaptop";
    };
  };

  # Auto-name Rex tabs (and single-tab ad-hoc sessions) after the current folder
  # — only when running directly inside a Rex block (never outside Rex or in nvim :term).
  programs.zsh.initContent = lib.mkAfter ''
    if [[ -n "''${REX_BLOCK:-}" && -z "''${NVIM:-}" ]] && command -v rex >/dev/null 2>&1; then
      _rex_dir_label() {
        if [[ "$PWD" == "$HOME" ]]; then
          printf '~'
        elif [[ "$PWD" == "/" ]]; then
          printf '/'
        else
          printf '%s' "''${PWD##*/}"
        fi
      }

      _rex_set_win_label() {
        local label="$1"
        [[ "$label" == "''${_REX_LAST_WIN_LABEL:-}" ]] && return
        _REX_LAST_WIN_LABEL="$label"
        rex window rename "$label" >/dev/null 2>&1 &!
      }

      _rex_maybe_rename_session() {
        [[ -n "''${REX_SESSION_LOCKED:-}" ]] && return
        local dir="$1"
        [[ "$dir" == "~" || "$dir" == "/" ]] && return
        [[ "$dir" == "''${_REX_LAST_SESS_LABEL:-}" ]] && return
        _REX_LAST_SESS_LABEL="$dir"
        (
          local win_count
          win_count="$(rex session inspect "$REX_BLOCK" --json 2>/dev/null | ${pkgs.jq}/bin/jq -r '(.windows // []) | length' 2>/dev/null || echo 0)"
          if [[ "$win_count" == "1" ]]; then
            rex session rename "$dir" >/dev/null 2>&1
          fi
        ) &!
      }

      _rex_precmd() {
        local dir="$(_rex_dir_label)"
        _rex_set_win_label "$dir"
        _rex_maybe_rename_session "$dir"
      }

      _rex_preexec() {
        local cmd="''${1%% *}"
        cmd="''${cmd##*/}"
        case "$cmd" in
          ""|cd|ls|ll|la|tree|clear|pwd|echo|cat|rg|fd|git|which|type|export|source)
            return
            ;;
        esac
        _rex_set_win_label "''${cmd}:$(_rex_dir_label)"
      }

      autoload -Uz add-zsh-hook
      add-zsh-hook precmd _rex_precmd
      add-zsh-hook preexec _rex_preexec
    fi
  '';
}
