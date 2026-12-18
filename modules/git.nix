{
  programs.git = {
    enable = true;
    ignores = [ "dev.kdl" ".direnv/" ];
    settings = {
      user.name = "khemingkapat";
      user.email = "60930364+khemingkapat@users.noreply.github.com";
      gpg.format = "ssh";
      user.signingkey = "~/.ssh/signing/id_ed25519_signing";
      gpg.ssh.allowedSignersFile = "~/.ssh/allowed_signers";
    };
  };
}
