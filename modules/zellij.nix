{ isDesktop, ... }:
{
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
