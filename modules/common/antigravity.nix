{ config, pkgs, ... }:
let
  hmPath = "${config.home.homeDirectory}/.config/home-manager";

  muxHandoff = pkgs.writeShellScriptBin "mux-handoff" ''
    set -euo pipefail

    JQ="${pkgs.jq}/bin/jq"

    usage() {
      cat <<'EOF'
Usage:
  mux-handoff --list
  mux-handoff [--target <block_id>] [--dry-run] <message...>
  echo "<message>" | mux-handoff [--target <block_id>] [--dry-run] -

Resolves live sibling coding agents in the current multiplexer session
(active backend: Rex via $REX_BLOCK) and sends a handoff message.
Never sends to self or across sessions.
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
          [[ $# -ge 2 ]] || { echo "mux-handoff: --target requires a block id" >&2; exit 2; }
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

    if [[ -z "''${REX_BLOCK:-}" ]]; then
      echo "mux-handoff: REX_BLOCK is not set (not running inside a Rex terminal)" >&2
      exit 1
    fi

    if ! command -v rex >/dev/null 2>&1; then
      echo "mux-handoff: rex binary not found on PATH" >&2
      exit 1
    fi

    self_json="$(rex block inspect "$REX_BLOCK" --json)"
    session_id="$(printf '%s' "$self_json" | "$JQ" -r '.session_id // empty')"
    self_id="$(printf '%s' "$self_json" | "$JQ" -r '.block.block_id // empty')"
    if [[ -z "$session_id" || -z "$self_id" ]]; then
      echo "mux-handoff: could not determine Rex session for block $REX_BLOCK" >&2
      exit 1
    fi

    blocks_json="$(rex block ls -s "$session_id" --json)"

    # Inspect sibling terminal blocks in the same Rex session (exclude self and plain shells/editors).
    candidates_json="[]"
    while IFS=$'\t' read -r bid blabel; do
      [[ -n "$bid" ]] || continue
      [[ "$bid" == "$self_id" ]] && continue

      proc_json="$(rex block call -b "$bid" process 2>/dev/null || echo '{}')"
      status_json="$(rex block call -b "$bid" program_status 2>/dev/null || echo '{}')"

      entry="$(
        "$JQ" -n \
          --arg block_id "$bid" \
          --arg label "$blabel" \
          --argjson proc "$proc_json" \
          --argjson pstatus "$status_json" '
          ($proc.foreground.name // "") as $fg
          | ($proc.foreground.cwd // $proc.child.cwd // "") as $cwd
          | ($pstatus.records[0] // null) as $rec
          | ($rec.effective_app // $rec.app // "") as $app
          | ($rec.state // "unknown") as $state
          | ($rec.title // "") as $title
          | (if $app != "" then $app else $fg end) as $agent
          | select($agent != "")
          | select(
              ($app != "") or
              ((["zsh", "bash", "sh", "fish", "nu", "nvim", "vim", "less", "man", "top", "btop", "htop"] | index($fg)) == null)
            )
          | {block_id: $block_id, label: $label, agent: $agent, status: $state, title: $title, cwd: $cwd}
        '
      )"

      if [[ -n "$entry" ]]; then
        candidates_json="$(printf '%s' "$candidates_json" | "$JQ" --argjson e "$entry" '. + [$e]')"
      fi
    done < <(
      printf '%s' "$blocks_json" | "$JQ" -r '
        (.blocks // [])[]
        | select(.creator_name == "com.superlogical.terminal")
        | [.block_id, (.label // "")] | @tsv
      '
    )

    count="$(printf '%s' "$candidates_json" | "$JQ" 'length')"

    if [[ "$list_only" -eq 1 ]]; then
      printf '%s\n' "$candidates_json" | "$JQ" --arg session "$session_id" --arg self "$self_id" \
        '{backend: "rex", session: $session, self: $self, workers: .}'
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
      echo "mux-handoff: message is empty" >&2
      usage >&2
      exit 2
    fi

    if [[ -n "$target" ]]; then
      if [[ "$target" == "$self_id" ]]; then
        echo "mux-handoff: refusing to send handoff to self ($self_id)" >&2
        exit 2
      fi
      valid_target="$(printf '%s' "$candidates_json" | "$JQ" -r --arg t "$target" '.[] | select(.block_id == $t) | .block_id')"
      if [[ -z "$valid_target" ]]; then
        echo "mux-handoff: target '$target' is not a live sibling coding agent in session '$session_id'" >&2
        printf '%s\n' "$candidates_json" | "$JQ" -r '.[] | "  - \(.block_id) [\(.agent), \(.status)] \(.title) (\(.cwd))"' >&2
        exit 2
      fi
    else
      if [[ "$count" -eq 0 ]]; then
        echo "mux-handoff: no live sibling coding agent found in session '$session_id'" >&2
        exit 1
      elif [[ "$count" -gt 1 ]]; then
        echo "mux-handoff: multiple live coding agents in session '$session_id'; re-run with --target <block_id>:" >&2
        printf '%s\n' "$candidates_json" | "$JQ" -r '.[] | "  - \(.block_id) [\(.agent), \(.status)] \(.title) (\(.cwd))"' >&2
        exit 2
      fi
      target="$(printf '%s' "$candidates_json" | "$JQ" -r '.[0].block_id')"
    fi

    target_agent="$(printf '%s' "$candidates_json" | "$JQ" -r --arg t "$target" '.[] | select(.block_id == $t) | .agent')"

    if [[ "$dry_run" -eq 1 ]]; then
      echo "mux-handoff [dry-run]: would send to $target ($target_agent) in session '$session_id':"
      printf '%s\n' "$message"
      exit 0
    fi

    rex send -b "$target" "$message"
    rex send-key -b "$target" enter
    echo "mux-handoff: sent to $target ($target_agent) in session '$session_id'"
  '';
in
{
  home.packages = [ muxHandoff ];

  # Only link authored, portable Antigravity configs (leave runtime state,
  # marketplace plugins, auth.json, and external hooks untouched).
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
