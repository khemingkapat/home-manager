{ config, pkgs, lib, isDesktop, ... }:
let
  rexPick = pkgs.writeShellScriptBin "rex-pick" ''
    set -euo pipefail

    JQ="${pkgs.jq}/bin/jq"
    FZF="${pkgs.fzf}/bin/fzf"
    REX="${config.programs.rex.package}/bin/rex"
    TR="${pkgs.coreutils}/bin/tr"
    TAIL="${pkgs.coreutils}/bin/tail"
    REX_RUNE="$HOME/.local/bin/rex-rune"
    WS_JSON="$HOME/.config/rex-rune/workspace.json"
    SELF="$0"

    mode="''${1:-blocks}"
    arg2="''${2:-}"
    arg3="''${3:-}"

    FZF_TELESCOPE_OPTS=(
      --height=100%
      --layout=default
      --style=full
      --border=none
      --list-border=rounded
      --list-label=' Results '
      --input-border=rounded
      --preview-border=rounded
      --preview-window='right:58%:nowrap'
      --prompt='> '
      --pointer='>'
      --info=inline-right
      --no-scrollbar
      --color='bg:#222436,fg:#c8d3f5,hl:#82aaff,bg+:#2d3f76,fg+:#c8d3f5,hl+:#ff966c,info:#828bb8,prompt:#82aaff,pointer:#82aaff,marker:#c3e88d,spinner:#c099ff,header:#828bb8,border:#589ed7,label:#589ed7,list-border:#589ed7,list-label:#589ed7,preview-border:#589ed7,preview-label:#589ed7,input-border:#ff966c,input-label:#ff966c'
    )

    resolve_host_uri() {
      if [[ -f "$WS_JSON" ]]; then
        "$JQ" -r '(.last_host // .hosts[0].endpoint // empty) | @uri' "$WS_JSON" 2>/dev/null || true
      fi
    }

    resolve_client() {
      local want="$1"
      "$REX" client ls --json | "$JQ" -r --arg want "$want" '
        [(.clients // [])[] | select(.info.kind == "app" and .connection_state == "connected")] as $apps
        | (($apps[] | select(.client_id == $want) | .client_id) // $apps[0].client_id // empty)
      '
    }

    load_display_env() {
      if [[ -z "''${WAYLAND_DISPLAY:-}" || -z "''${DISPLAY:-}" || -z "''${XDG_SESSION_TYPE:-}" ]] && command -v systemctl >/dev/null 2>&1; then
        local line
        while IFS= read -r line; do
          case "$line" in
            WAYLAND_DISPLAY=*|DISPLAY=*|XDG_SESSION_TYPE=*|XAUTHORITY=*)
              export "$line"
              ;;
          esac
        done < <(systemctl --user show-environment 2>/dev/null || true)
      fi
    }

    select_target() {
      local target_sid="$1"
      local target_wid="$2"
      local cid="$3"
      local host_uri
      host_uri="$(resolve_host_uri)"

      if [[ -x "$REX_RUNE" && -n "$host_uri" ]]; then
        load_display_env
        local url="rex://session?host=''${host_uri}&session=''${target_sid}"
        [[ -n "$target_wid" ]] && url="''${url}&tab=''${target_wid}"
        "$REX_RUNE" "$url" >/dev/null 2>&1 && return 0
      fi

      cid="$(resolve_client "$cid")"
      if [[ -n "$cid" ]]; then
        if [[ -n "$target_wid" ]]; then
          "$REX" -C "$cid" do session.select "session_id=$target_sid" "window_id=$target_wid" >/dev/null 2>&1 || true
        else
          "$REX" -C "$cid" do session.select "session_id=$target_sid" >/dev/null 2>&1 || true
        fi
      fi
    }

    case "$mode" in
      preview-block)
        bid="$arg2"
        lines="''${FZF_PREVIEW_LINES:-40}"
        "$REX" capture -b "$bid" --format=vt --trim 2>/dev/null \
          | "$TR" -d '\r' \
          | "$TAIL" -n "$lines" || true
        ;;

      preview-session)
        sid="$arg2"
        lines="''${FZF_PREVIEW_LINES:-40}"
        view_json="$("$REX" session inspect "$sid" --json 2>/dev/null || echo '{}')"
        printf '\033[1;38;2;130;170;255mTabs:\033[0m\n'
        printf '%s' "$view_json" | "$JQ" -r '
          .active_window_id as $act
          | (.windows // []) | to_entries[]
          | (if .value.window_id == $act then "▸" else " " end) as $mark
          | "  \($mark) \(.key + 1): \(.value.label // "tab")"
        '
        printf '\033[38;2;68;74;115m────────────────────────────────────────\033[0m\n'
        active_blk="$(printf '%s' "$view_json" | "$JQ" -r '
          .active_window_id as $act
          | ((.windows // [])[] | select(.window_id == $act) | .focused_block_id)
          // (.windows[0].focused_block_id // empty)
        ')"
        if [[ -n "$active_blk" ]]; then
          tab_count="$(printf '%s' "$view_json" | "$JQ" -r '(.windows // []) | length')"
          rem=$(( lines - tab_count - 3 ))
          (( rem < 8 )) && rem=8
          "$REX" capture -b "$active_blk" --format=vt --trim 2>/dev/null \
            | "$TR" -d '\r' \
            | "$TAIL" -n "$rem" || true
        fi
        ;;

      blocks)
        sid="$arg2"
        cid="$arg3"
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
            (if ($wlabel | startswith("nvim:")) then " "
             elif ($wlabel | startswith("agy:")) then "󰚩 "
             elif ($wlabel | startswith("ssh:")) then "󰣀 "
             elif ($wlabel | startswith("lazygit:")) then "󰊢 "
             else " " end) as $icon |
            ($we.value.layers // [])[] as $layer |
            ($layer.blocks // [])[] |
            select(.block_id != $self) |
            (if $layer.kind == "floating" then " [float]" else "" end) as $tag |
            "\($wid)\t\(.block_id)\t\($icon)\($widx): \($wlabel)\($tag)"
          ' | "$FZF" \
            "''${FZF_TELESCOPE_OPTS[@]}" \
            --input-label=' Find Blocks ' \
            --preview-label=' Live Preview ' \
            --preview="$SELF preview-block {2}" \
            --delimiter=$'\t' \
            --with-nth=3 || true
        )"
        [[ -n "$selection" ]] || exit 0
        IFS=$'\t' read -r target_window target_block _ <<< "$selection"
        "$REX" focus -s "$sid" "$target_block" >/dev/null 2>&1 || true
        select_target "$sid" "$target_window" "$cid"
        ;;

      sessions)
        cid="$arg2"
        selection="$(
          "$REX" ls --json | "$JQ" -r '
            (.sessions // [])[] |
            "\(.session_id)\t󰖯 \(.label // .session_id)"
          ' | "$FZF" \
            "''${FZF_TELESCOPE_OPTS[@]}" \
            --input-label=' Find Sessions ' \
            --preview-label=' Session Preview ' \
            --preview="$SELF preview-session {1}" \
            --delimiter=$'\t' \
            --with-nth=2 || true
        )"
        [[ -n "$selection" ]] || exit 0
        target_session="''${selection%%$'\t'*}"
        select_target "$target_session" "" "$cid"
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
