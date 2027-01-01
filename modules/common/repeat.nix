{ pkgs, ... }:
{
  home.packages = [
    (pkgs.writeShellScriptBin "repeat" ''
      if [ "$#" -ne 1 ]; then
        printf 'Usage: repeat "<text>"\n' >&2
        exit 2
      fi
      printf '%s\n' "$1"
    '')
  ];
}
