{ pkgs, ... }:
let
  backward = pkgs.writeShellScriptBin "backward" ''
    if [ "$#" -ne 1 ]; then
      echo "Usage: backward <text>" >&2
      exit 2
    fi
    exec "${pkgs.python3}/bin/python3" -c 'import sys; print(sys.argv[1][::-1])' "$1"
  '';
in
{
  home.packages = [ backward ];
}
