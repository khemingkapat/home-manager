{ config, lib, pkgs, ... }:
let
  root = "${config.home.homeDirectory}/.config/home-manager/agents";
  output = "${config.home.homeDirectory}/.local/state/agent-skills/current";
  reserved = lib.optionals config.agents.aidlc.enable
    (builtins.attrNames (builtins.readDir ../../agents/plugins/aidlc/skills));
  python = pkgs.python3.withPackages (p: [ p.pyyaml ]);
  refresh = pkgs.writeShellScriptBin "agent-skills-refresh" ''
    set -eu
    exec ${python}/bin/python3 ${../../agents/tools/skill-registry.py} \
      ${lib.escapeShellArg root} ${lib.escapeShellArg output} \
      ${lib.concatMapStringsSep " " (name: "--reserve " + lib.escapeShellArg name) reserved} "$@"
  '';
in
{
  home.packages = [ refresh ];
  home.file.".agents/skills".source = config.lib.file.mkOutOfStoreSymlink output;
  home.activation.validateAgentSkills = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
    ${refresh}/bin/agent-skills-refresh --check
  '';
  home.activation.refreshAgentSkills = lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
    run ${refresh}/bin/agent-skills-refresh
  '';

  # Trials stay outside the flake snapshot. Publish a completed directory by rename.
  systemd.user.paths.agent-skills = {
    Unit.Description = "Watch shared and experimental skill directories";
    Path.PathChanged = [ "${root}/skills" "${root}/experimental" ];
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.agent-skills = {
    Unit.Description = "Refresh the shared agent skill directory";
    Service = {
      Type = "oneshot";
      ExecStart = "${refresh}/bin/agent-skills-refresh";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
