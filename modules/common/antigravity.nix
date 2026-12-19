{ config, pkgs, ... }:
let
  hmPath = "${config.home.homeDirectory}/.config/home-manager";

  hcHandoff = pkgs.writeShellScriptBin "hc-handoff" ''
    set -euo pipefail

    JQ="${pkgs.jq}/bin/jq"

    usage() {
      cat <<'EOF'
Usage:
  hc-handoff --list
  hc-handoff [--target <id>] [--dry-run] <message...>
  echo "<message>" | hc-handoff [--target <id>] [--dry-run] -

Resolves live sibling coding agents in the current Herdr space ($HC_TERMINAL_ID)
and sends a handoff message via `hc send`. Never sends to self or across spaces.
EOF
    }

    list_only=0
    dry_run=0
    target=""

    while [[ $# -gt 0 ]]; do
      case "$1" in
        -l|--list)
          list_only=1
          shift
          ;;
        -t|--target)
          [[ $# -ge 2 ]] || { echo "hc-handoff: --target requires a terminal id" >&2; exit 2; }
          target="$2"
          shift 2
          ;;
        --dry-run)
          dry_run=1
          shift
          ;;
        -h|--help)
          usage
          exit 0
          ;;
        --)
          shift
          break
          ;;
        *)
          break
          ;;
      esac
    done

    if [[ -z "''${HC_TERMINAL_ID:-}" ]]; then
      echo "hc-handoff: HC_TERMINAL_ID is not set (not running inside a Herdr terminal)" >&2
      exit 1
    fi

    if ! command -v hc >/dev/null 2>&1; then
      echo "hc-handoff: hc binary not found on PATH" >&2
      exit 1
    fi

    space="$(hc get "$HC_TERMINAL_ID" --json | "$JQ" -r '.labels["herdr.space"] // empty')"
    if [[ -z "$space" ]]; then
      echo "hc-handoff: could not determine herdr.space for terminal $HC_TERMINAL_ID" >&2
      exit 1
    fi

    # Live sibling terminals in the same Herdr space running a coding agent (exclude self and plain shells).
    candidates_json="$(
      hc ls --label "herdr.space=$space" --json | "$JQ" --arg self "$HC_TERMINAL_ID" '
        [
          (.terminals // [])[]
          | select(.state == "live")
          | select(.address != $self)
          | select((.agent // "") != "")
          | select((.agent // "") as $a | (["zsh", "bash", "sh", "fish", "nu", "nvim", "vim"] | index($a)) == null)
          | {address, agent, status: (.status // "unknown"), where: (.where // ""), cwd: (.cwd // "")}
        ]
      '
    )"

    count="$(printf '%s' "$candidates_json" | "$JQ" 'length')"

    if [[ "$list_only" -eq 1 ]]; then
      printf '%s\n' "$candidates_json" | "$JQ" --arg space "$space" --arg self "$HC_TERMINAL_ID" \
        '{space: $space, self: $self, workers: .}'
      exit 0
    fi

    message=""
    if [[ $# -eq 1 && "$1" == "-" ]]; then
      message="$(cat)"
    elif [[ $# -gt 0 ]]; then
      message="$*"
    elif [[ ! -t 0 ]]; then
      message="$(cat)"
    fi

    if [[ -z "$message" ]]; then
      echo "hc-handoff: message is empty" >&2
      usage >&2
      exit 2
    fi

    if [[ -n "$target" ]]; then
      if [[ "$target" == "$HC_TERMINAL_ID" ]]; then
        echo "hc-handoff: refusing to send handoff to self ($HC_TERMINAL_ID)" >&2
        exit 2
      fi
      valid_target="$(printf '%s' "$candidates_json" | "$JQ" -r --arg t "$target" '.[] | select(.address == $t) | .address')"
      if [[ -z "$valid_target" ]]; then
        echo "hc-handoff: target '$target' is not a live sibling coding agent in space '$space'" >&2
        printf '%s\n' "$candidates_json" | "$JQ" -r '.[] | "  - \(.address) [\(.agent), \(.status)] \(.where) (\(.cwd))"' >&2
        exit 2
      fi
    else
      if [[ "$count" -eq 0 ]]; then
        echo "hc-handoff: no live sibling coding agent found in Herdr space '$space'" >&2
        exit 1
      elif [[ "$count" -gt 1 ]]; then
        echo "hc-handoff: multiple live coding agents in space '$space'; re-run with --target <id>:" >&2
        printf '%s\n' "$candidates_json" | "$JQ" -r '.[] | "  - \(.address) [\(.agent), \(.status)] \(.where) (\(.cwd))"' >&2
        exit 2
      fi
      target="$(printf '%s' "$candidates_json" | "$JQ" -r '.[0].address')"
    fi

    target_where="$(printf '%s' "$candidates_json" | "$JQ" -r --arg t "$target" '.[] | select(.address == $t) | .where')"

    if [[ "$dry_run" -eq 1 ]]; then
      echo "hc-handoff [dry-run]: would send to $target ($target_where) in space '$space':"
      printf '%s\n' "$message"
      exit 0
    fi

    hc send "$target" "$message"
    echo "hc-handoff: sent to $target ($target_where) in space '$space'"
  '';
in
{
  home.packages = [ hcHandoff ];

  # Only link authored, portable Antigravity configs (leave runtime state,
  # marketplace plugins, auth.json, and Herdr-managed hooks untouched).
  home.file = {
    ".gemini/config/AGENTS.md".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/AGENTS.md";
    ".gemini/config/agents".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/agents";
    ".gemini/config/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/skills";
    ".gemini/config/plugins/aidlc".source =
      config.lib.file.mkOutOfStoreSymlink "${hmPath}/antigravity/plugins/aidlc";
  };
}
