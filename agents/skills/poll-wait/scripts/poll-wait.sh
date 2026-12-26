#!/usr/bin/env bash
set -euo pipefail

# Generic zero-LLM polling engine with adaptive intervals and pluggable presets.
# Presets live in: <script_dir>/presets/<name>.sh
#
# Exit codes:
#   0   = target condition reached (--until matched or --exit-zero succeeded)
#   2   = terminal failure condition matched (--fail)
#   124 = timeout reached (--timeout)
#   1   = invalid arguments

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRESETS_DIR="${SCRIPT_DIR}/presets"

PRESET=""
PRESET_TARGET=""
CMD=""
UNTIL_REGEX=""
FAIL_REGEX=""
SLOW_REGEX=""
EXIT_ZERO=0
SLOW_INTERVAL=300
FAST_INTERVAL=60
SLOW_INTERVAL_SET=0
FAST_INTERVAL_SET=0
INTERVAL_OVERRIDE=""
TIMEOUT=0
SLURM_CTL=""
MAX_LINES=5

list_presets() {
  if [[ ! -d "$PRESETS_DIR" ]]; then
    echo "(no presets directory found)"
    return
  fi
  local f name desc
  for f in "$PRESETS_DIR"/*.sh; do
    [[ -e "$f" ]] || continue
    name="$(basename "$f" .sh)"
    desc="$(grep -m1 '^# desc:' "$f" | sed 's/^# desc:[[:space:]]*//' || true)"
    printf '  %-14s %s\n' "$name" "$desc"
  done
}

available_preset_names() {
  local names=() f
  for f in "$PRESETS_DIR"/*.sh; do
    [[ -e "$f" ]] || continue
    names+=("$(basename "$f" .sh)")
  done
  local IFS=", "
  echo "${names[*]}"
}

usage() {
  cat <<EOF
Usage:
  poll-wait.sh --preset <name> <target> [options]
  poll-wait.sh --cmd '<shell-cmd>' (--until '<regex>' | --exit-zero) [options]
  poll-wait.sh --list-presets

Built-in presets (${PRESETS_DIR}):
$(list_presets)

Options:
  --preset <name> <target> Use a built-in preset from presets/<name>.sh
  --list-presets           List available presets and exit
  --cmd <cmd>              Shell command evaluated on each tick
  --until <regex>          Extended regex indicating success (exit 0)
  --exit-zero              Treat command exit code 0 as success (exit 0)
  --fail <regex>           Extended regex indicating terminal failure (exit 2)
  --slow-when <regex>      Extended regex triggering --slow-interval (e.g. PENDING|QUEUED)
  --slow-interval <secs>   Sleep seconds when --slow-when matches (default: 300)
  --fast-interval <secs>   Sleep seconds otherwise (default: 60)
  --interval <secs>        Fixed sleep seconds (sets both slow & fast intervals)
  --timeout <secs>         Max wait seconds before exit 124 (default: 0 = unlimited)
  --slurm-ctl <path>       Explicit path to slurm_ctl.sh (for --preset slurm)
  --max-lines <n>          Max output lines printed per tick (default: 5)
  -h, --help               Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list-presets)
      list_presets
      exit 0
      ;;
    --preset)
      PRESET="${2:-}"
      PRESET_TARGET="${3:-}"
      shift 3
      ;;
    --cmd)
      CMD="${2:-}"
      shift 2
      ;;
    --until)
      UNTIL_REGEX="${2:-}"
      shift 2
      ;;
    --exit-zero)
      EXIT_ZERO=1
      shift
      ;;
    --fail)
      FAIL_REGEX="${2:-}"
      shift 2
      ;;
    --slow-when)
      SLOW_REGEX="${2:-}"
      shift 2
      ;;
    --slow-interval)
      SLOW_INTERVAL="${2:-300}"
      SLOW_INTERVAL_SET=1
      shift 2
      ;;
    --fast-interval)
      FAST_INTERVAL="${2:-60}"
      FAST_INTERVAL_SET=1
      shift 2
      ;;
    --interval)
      INTERVAL_OVERRIDE="${2:-}"
      shift 2
      ;;
    --timeout)
      TIMEOUT="${2:-0}"
      shift 2
      ;;
    --slurm-ctl)
      SLURM_CTL="${2:-}"
      shift 2
      ;;
    --max-lines)
      MAX_LINES="${2:-5}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown argument '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

# Load pluggable preset from scripts/presets/<name>.sh
if [[ -n "$PRESET" ]]; then
  if [[ -z "$PRESET_TARGET" ]]; then
    echo "Error: --preset '$PRESET' requires a target argument." >&2
    exit 1
  fi
  if [[ ! "$PRESET" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Error: invalid preset name '$PRESET'." >&2
    exit 1
  fi
  PRESET_FILE="${PRESETS_DIR}/${PRESET}.sh"
  if [[ ! -f "$PRESET_FILE" ]]; then
    echo "Error: unknown preset '$PRESET' (expected: $(available_preset_names))" >&2
    exit 1
  fi
  # shellcheck source=/dev/null
  source "$PRESET_FILE"
fi

if [[ -n "$INTERVAL_OVERRIDE" ]]; then
  SLOW_INTERVAL="$INTERVAL_OVERRIDE"
  FAST_INTERVAL="$INTERVAL_OVERRIDE"
fi

if [[ -z "$CMD" ]]; then
  echo "Error: provide --preset or --cmd." >&2
  usage >&2
  exit 1
fi

if [[ -z "$UNTIL_REGEX" && "$EXIT_ZERO" -eq 0 ]]; then
  echo "Error: provide --until '<regex>' or --exit-zero." >&2
  usage >&2
  exit 1
fi

echo "==> Zero-LLM Poll Started"
[[ -n "$PRESET" ]] && echo "    Preset        : ${PRESET} (${PRESET_TARGET})"
echo "    Slow interval : ${SLOW_INTERVAL}s${SLOW_REGEX:+ (when matching: $SLOW_REGEX)}"
echo "    Fast interval : ${FAST_INTERVAL}s"
[[ "$TIMEOUT" -gt 0 ]] && echo "    Timeout       : ${TIMEOUT}s"

START_TS="$(date +%s)"

while true; do
  NOW_FMT="$(date '+%Y-%m-%d %H:%M:%S')"
  set +e
  OUT="$(bash -c "$CMD" 2>&1)"
  CMD_RC=$?
  set -e

  SUMMARY="$(printf '%s\n' "$OUT" | head -n "$MAX_LINES" | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g; s/ $//')"
  echo "[${NOW_FMT}] (rc=${CMD_RC}) ${SUMMARY}"

  # 1. Check success condition
  if [[ "$EXIT_ZERO" -eq 1 && "$CMD_RC" -eq 0 ]]; then
    echo "==> Success condition reached (exit code 0)."
    exit 0
  fi
  if [[ -n "$UNTIL_REGEX" ]] && printf '%s\n' "$OUT" | grep -qE "$UNTIL_REGEX"; then
    echo "==> Success condition matched (--until)."
    exit 0
  fi

  # 2. Check terminal failure condition
  if [[ -n "$FAIL_REGEX" ]] && printf '%s\n' "$OUT" | grep -qE "$FAIL_REGEX"; then
    echo "==> Terminal failure matched (--fail)." >&2
    exit 2
  fi

  # 3. Check timeout
  NOW_TS="$(date +%s)"
  ELAPSED=$((NOW_TS - START_TS))
  if [[ "$TIMEOUT" -gt 0 && "$ELAPSED" -ge "$TIMEOUT" ]]; then
    echo "==> Timeout (${TIMEOUT}s) reached." >&2
    exit 124
  fi

  # 4. Adaptive sleep
  SLEEP_SECS="$FAST_INTERVAL"
  if [[ -n "$SLOW_REGEX" ]] && printf '%s\n' "$OUT" | grep -qE "$SLOW_REGEX"; then
    SLEEP_SECS="$SLOW_INTERVAL"
  fi
  sleep "$SLEEP_SECS"
done
