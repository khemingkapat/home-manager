{ config, pkgs, lib, isDesktop, ... }:
let
  rexPick = pkgs.writeShellScriptBin "rex-pick" ''
    set -euo pipefail

    JQ="${pkgs.jq}/bin/jq"
    FZF="${pkgs.fzf}/bin/fzf"
    REX="${config.programs.rex.package}/bin/rex"

    mode="''${1:-blocks}"
    arg2="''${2:-}"

    case "$mode" in
      blocks)
        sid="$arg2"
        if [[ -z "$sid" && -n "''${REX_BLOCK:-}" ]]; then
          sid="$("$REX" block inspect "$REX_BLOCK" --json | "$JQ" -r '.session_id // empty')"
        fi
        [[ -n "$sid" ]] || exit 0

        self_block="''${REX_BLOCK:-}"
        selection="$(
          "$REX" session inspect "$sid" --json | "$JQ" -r --arg self "$self_block" '
            (.windows // []) | to_entries[] as $we |
            ($we.key + 1) as $widx |
            ($we.value.label // "tab") as $wlabel |
            ($we.value.layers // [])[] as $layer |
            ($layer.blocks // [])[] |
            select(.block_id != $self) |
            (if $layer.kind == "floating" then " [floating]" else "" end) as $tag |
            "\(.block_id)\t\($widx): \($wlabel)\($tag)"
          ' | "$FZF" --height=100% --layout=reverse --border=none --prompt="Blocks > " --delimiter=$'\t' --with-nth=2 || true
        )"
        [[ -n "$selection" ]] || exit 0
        target_block="''${selection%%$'\t'*}"
        "$REX" focus -s "$sid" "$target_block" >/dev/null
        ;;

      sessions)
        cid="$arg2"
        if [[ -z "$cid" ]]; then
          cid="$("$REX" client ls --json | "$JQ" -r '[(.clients // [])[] | select(.info.kind == "app" and .connection_state == "connected")][0].client_id // empty')"
        fi

        selection="$(
          "$REX" ls --json | "$JQ" -r '
            (.sessions // [])[] |
            "\(.session_id)\t\(.label // .session_id)"
          ' | "$FZF" --height=100% --layout=reverse --border=none --prompt="Sessions > " --delimiter=$'\t' --with-nth=2 || true
        )"
        [[ -n "$selection" ]] || exit 0
        target_session="''${selection%%$'\t'*}"
        if [[ -n "$cid" ]]; then
          "$REX" -C "$cid" do session.select "session_id=$target_session" >/dev/null
        fi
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

  # Auto-name Rex tabs after the current folder (and active app) — only when
  # running directly inside a Rex block (never in plain terminals or nvim :term).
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

      _rex_precmd() {
        _rex_set_win_label "$(_rex_dir_label)"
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
