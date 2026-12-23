{ lib, isDesktop, ... }:
{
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
