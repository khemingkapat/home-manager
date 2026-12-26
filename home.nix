{ pkgs
, lib
, nixgl
, isDesktop
, ...
}:
let
  readModules = dir:
    map (name: dir + "/${name}") (
      builtins.attrNames (
        lib.filterAttrs
          (name: type: type == "regular" && lib.hasSuffix ".nix" name)
          (builtins.readDir dir)
      )
    );
in
{
  home.username = "khemi";
  home.homeDirectory = "/home/khemi";
  nixpkgs.config.allowUnfree = true;
  home.stateVersion = "26.05";
  agents.aidlc.enable = true;

  fonts.fontconfig.enable = true;

  home.packages = [
    # ── cli tools (always) ───────────────────────────────────────────
    pkgs.tree
    pkgs.gcc
    pkgs.tmux
    pkgs.bat
    pkgs.ripgrep
    pkgs.btop
    pkgs.gnumake
    pkgs.fastfetch
    pkgs.gh
    pkgs.jless
    pkgs.xclip
    pkgs.uv
    pkgs.codex

    # ── LSPs & formatters (always) ───────────────────────────────────
    pkgs.lua-language-server
    pkgs.nil
    pkgs.nixpkgs-fmt

  ]
  ++ lib.optionals isDesktop [
    # ── desktop only ─────────────────────────────────────────────────
    pkgs.wl-clipboard
    pkgs.gnomeExtensions.tactile
    pkgs.gnomeExtensions.space-bar
    pkgs.gnomeExtensions.switcher
    pkgs.nerd-fonts.jetbrains-mono
    pkgs.noto-fonts
    pkgs.noto-fonts-color-emoji
    pkgs.auto-cpufreq
  ];

  imports = readModules ./modules/common ++ lib.optionals isDesktop (readModules ./modules/desktop);

  targets.genericLinux.nixGL = lib.mkIf isDesktop {
    packages = nixgl.packages;
    defaultWrapper = "mesa";
  };

  programs.home-manager.enable = true;
}
