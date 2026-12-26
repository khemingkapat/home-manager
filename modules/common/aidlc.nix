{ config, lib, pkgs, ... }:
let
  src = ../../agents/plugins/aidlc;
  python = "${pkgs.python3}/bin/python3";
  cli = pkgs.writeShellScriptBin "aidlc" ''
    exec ${python} -B ${src}/cli.py "$@"
  '';
  hook = harness: event: {
    type = "command";
    command = "${python} -B ${../../agents/plugins/aidlc/hooks.py} ${harness} ${event}";
    timeout = 10;
  };
  guard = harness: matcher: {
    inherit matcher;
    hooks = [ (hook harness "guard") ];
  };
  agyHooks = pkgs.writeText "aidlc-hooks.json" (builtins.toJSON {
    aidlc-session-state.SessionStart = [ (hook "agy" "start") ];
    aidlc-gate-c-lock.PreToolUse = [
      (guard "agy" "^(write_file|edit_file|run_command|replace_file_content|multi_replace_file_content|write_to_file)$")
    ];
  });
  plugin = pkgs.runCommand "aidlc-plugin" { } ''
    mkdir -p "$out"
    cp ${../../agents/adapters/antigravity/plugin.json} "$out/plugin.json"
    cp ${agyHooks} "$out/hooks.json"
    cp -r ${src}/skills "$out/skills"
  '';
  codexSkills = lib.mapAttrs' (name: _:
    lib.nameValuePair ".codex/skills/${name}" { source = src + "/skills/${name}"; }
  ) (lib.filterAttrs (_: kind: kind == "directory") (builtins.readDir (src + "/skills")));
in
{
  options.agents.aidlc.enable = lib.mkEnableOption "shared AI-DLC CLI and harness adapters";
  config = lib.mkIf config.agents.aidlc.enable {
    home.packages = [ cli ];
    home.file = codexSkills // {
      ".gemini/config/plugins/aidlc".source = plugin;
      ".codex/hooks.json".text = builtins.toJSON {
        hooks = {
          SessionStart = [ { hooks = [ (hook "codex" "start") ]; } ];
          PreToolUse = [ (guard "codex" "^(Bash|apply_patch)$") ];
        };
      };
    };
  };
}
