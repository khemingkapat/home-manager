{ config, lib, pkgs, ... }:
let
  cfg = config.agents.boltLoop;

  boltLoopBin = pkgs.writeShellScriptBin "bolt-loop" ''
    exec ${pkgs.python3}/bin/python3 ${../../agents/tools/bolt_loop.py} "$@"
  '';

  serviceArgs =
    lib.concatMap (repo: [ "--repo" repo ]) cfg.repos
    ++ [
      "--judge"
      cfg.judge
      "--max-issues"
      (toString cfg.maxIssues)
      "--issue-timeout-minutes"
      (toString cfg.issueTimeoutMinutes)
    ]
    ++ lib.optionals (cfg.judgeModel != null) [
      "--judge-model"
      cfg.judgeModel
    ]
    ++ lib.optionals (cfg.judgeCmd != null) [
      "--judge-cmd"
      cfg.judgeCmd
    ]
    ++ lib.optionals (cfg.cutoff != null) [
      "--cutoff"
      cfg.cutoff
    ];

  serviceScript = pkgs.writeShellScript "bolt-loop-service" ''
    exec ${boltLoopBin}/bin/bolt-loop ${lib.escapeShellArgs serviceArgs}
  '';
in
{
  options.agents.boltLoop = {
    enable = lib.mkEnableOption "autonomous Bolt issue-loop systemd user timer";

    repos = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "List of git repository paths processed by the bolt-loop service.";
    };

    onCalendar = lib.mkOption {
      type = lib.types.str;
      default = "01:00";
      description = "systemd OnCalendar schedule for the bolt-loop timer.";
    };

    judge = lib.mkOption {
      type = lib.types.enum [ "agy" "codex" "cmd" ];
      default = "agy";
      description = "LLM judge backend used to select issues.";
    };

    judgeModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional model override passed to the judge backend.";
    };

    judgeCmd = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Custom judge command (required when judge is \"cmd\").";
    };

    maxIssues = lib.mkOption {
      type = lib.types.ints.positive;
      default = 3;
      description = "Global maximum number of issues processed per run.";
    };

    cutoff = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "06:00";
      description = "Optional 24-hour HH:MM local cutoff time.";
    };

    issueTimeoutMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 90;
      description = "Maximum minutes to wait for a single issue to open a Draft PR.";
    };
  };

  config = lib.mkMerge [
    {
      home.packages = [ boltLoopBin ];
    }
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = cfg.repos != [ ];
          message = "agents.boltLoop.repos must be non-empty when agents.boltLoop.enable is true.";
        }
        {
          assertion = cfg.judge != "cmd" || cfg.judgeCmd != null;
          message = "agents.boltLoop.judgeCmd must be set when agents.boltLoop.judge is \"cmd\".";
        }
        {
          assertion = cfg.judge == "cmd" || cfg.judgeCmd == null;
          message = "agents.boltLoop.judgeCmd may only be set when agents.boltLoop.judge is \"cmd\".";
        }
      ];

      systemd.user.services.bolt-loop = {
        Unit = {
          Description = "Autonomous Bolt issue loop";
        };
        Service = {
          Type = "oneshot";
          Environment = [
            "PATH=${config.home.homeDirectory}/.local/bin:${config.home.homeDirectory}/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin"
          ];
          ExecStart = "${serviceScript}";
        };
      };

      systemd.user.timers.bolt-loop = {
        Unit = {
          Description = "Timer for Autonomous Bolt issue loop";
        };
        Timer = {
          OnCalendar = cfg.onCalendar;
          Persistent = false;
        };
        Install = {
          WantedBy = [ "timers.target" ];
        };
      };
    })
  ];
}
