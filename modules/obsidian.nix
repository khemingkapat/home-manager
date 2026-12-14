{
  config,
  pkgs,
  ...
}:
{
  programs.obsidian = {
    enable = true;
    cli.enable = true;
    package = config.lib.nixGL.wrap (
      pkgs.obsidian.override {
        commandLineArgs = "--no-sandbox";
      }
    );
  };
}
