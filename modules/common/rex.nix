{ ... }:
{
  programs.rex = {
    enable = true;
    # ~/.ssh/config is managed outside Home Manager; run `rex terminfo setup`
    # once to add the xterm-256color SSH guard without enabling programs.ssh.
    sshGuard = false;
  };

  services.rex.enable = true;
}
