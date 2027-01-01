{ pkgs, ... }:
let
  backward = pkgs.writeShellScriptBin "backward" ''
    export PYTHONUTF8=1
    exec ${pkgs.python3}/bin/python3 -c '
    import sys

    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")

    if len(sys.argv) != 2:
        sys.stderr.write("usage: backward <text>\n")
        sys.exit(2)

    sys.stdout.write(sys.argv[1][::-1] + "\n")
    ' "$@"
  '';
in
{
  home.packages = [ backward ];
}
