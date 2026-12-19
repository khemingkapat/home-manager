{ config, pkgs, ... }:
let
  hmPath = "${config.home.homeDirectory}/.config/home-manager";
in
{
  home.packages = [
    pkgs.neovim
    pkgs.tree-sitter
  ];

  home.file = {
    ".config/nvim" = {
      enable = true;
      source = config.lib.file.mkOutOfStoreSymlink "${hmPath}/nvim";
    };
  };

  home.sessionVariables = {
    EDITOR = "nvim";
  };
}
