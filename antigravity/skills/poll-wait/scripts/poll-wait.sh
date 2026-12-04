#!/usr/bin/env bash
set -euo pipefail

# Generic zero-LLM polling adapter with adaptive intervals and built-in presets.
# Exit codes:
#   0   = target condition reached (--until matched or --exit-zero succeeded)
#   2   = terminal failure condition matched (--fail)
#   124 = timeout reached (--timeout)
#   1   = invalid arguments

PRESET=""
PRESET_TARGET=""
CMD=""
UNTIL_REGEX=""
FAIL_REGEX=""
SLOW_REGEX=""
EXIT_ZERO=0
SLOW_INTERVAL=300
FAST_INTERVAL=60
INTERVAL_OVERRIDE=""
TIMEOUT=0
SLURM_CTL=""
MAX_LINES=5

usage() {
  cat <<'EOF'
Usage:
  poll-wait.sh --cmd '<shell-cmd>' (--until '<regex>' | --exit-zero) [options]
  poll-wait.sh --preset <slurm|gh-pr|hc-idle> <target> [options]

Options:
  --cmd <cmd>             Shell command evaluated on each tick
  --until <regex>         Extended regex indicating success (exit 0)
  --exit-zero             Treat command exit code 0 as success (exit 0)
  --fail <regex>          Extended regex indicating terminal failure (exit 2)
  --slow-when <regex>     Extended regex triggering --slow-interval (e.g. PENDING|QUEUED)
  --slow-interval <secs>  Sleep seconds when --slow-when matches (default: 300)
  --fast-interval <secs>  Sleep seconds otherwise (default: 60)
  --interval <secs>       Fixed sleep seconds (sets both slow & fast intervals)
  --timeout <secs>        Max wait seconds before exit 124 (default: 0 = unlimited)
  --slurm-ctl <path>      Explicit path to slurm_ctl.sh (for --preset slurm)
  --max-lines <n>         Max output lines printed per tick (default: 5)
  -h, --help              Show this help
EOF
}

find_slurm_ctl() {
  if [[ -n "$SLURM_CTL" ]]; then
    echo "$SLURM_CTL"
    return
  fi
  if [[ -x "./.agents/scripts/slurm_ctl.sh" ]]; then
    echo "./.agents/scripts/slurm_ctl.sh"
    return
  fi
  local dir="$PWD"
  while [[ "$dir" != "/" ]]; do
    if [[ -x "$dir/.agents/scripts/slurm_ctl.sh" ]]; then
      echo "$dir/.agents/scripts/slurm_ctl.sh"
      return
    fi
    dir="$(dirname "$dir")"
  done
  if command -v slurm_ctl.sh &>/dev/null; then
    echo "slurm_ctl.sh"
  elif command -v squeue &>/dev/null || command -v sacct &>/dev/null; then
    echo "native_slurm"
  else
    echo "./.agents/scripts/slurm_ctl.sh"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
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
      shift 2
      ;;
    --fast-interval)
      FAST_INTERVAL="${2:-60}"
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

# Configure built-in presets
if [[ -n "$PRESET" ]]; then
  if [[ -z "$PRESET_TARGET" ]]; then
    echo "Error: --preset '$PRESET' requires a target argument." >&2
    exit 1
  fi
  case "$PRESET" in
    slurm)
      CTL="$(find_slurm_ctl)"
      if [[ "$CTL" == "native_slurm" ]]; then
        CMD="out=\$(sacct -j '${PRESET_TARGET}' --format=JobID,JobName,State,ExitCode -n -P 2>/dev/null | head -n 1 || true); [[ -n \"\$out\" ]] && echo \"\$out\" || squeue -j '${PRESET_TARGET}' -o '%i|%j|%T|%M' -h 2>/dev/null || true"
      else
        CMD="'${CTL}' status '${PRESET_TARGET}'"
      fi
      UNTIL_REGEX="${UNTIL_REGEX:-${PRESET_TARGET}\\|.*\\|COMPLETED(\\| |\\||\$)}"
      FAIL_REGEX="${FAIL_REGEX:-${PRESET_TARGET}\\|.*\\|(FAILED|TIMEOUT|CANCELLED|OUT_OF_MEMORY|NODE_FAIL|PREEMPTED|BOOT_FAIL|DEADLINE)(\\||\$)}"
      SLOW_REGEX="${SLOW_REGEX:-PENDING|CONFIGURING|RESIZING}"
      ;;
    gh-pr)
      CMD="out=\$(gh pr checks '${PRESET_TARGET}' 2>&1); rc=\$?; echo \"\$out\"; if [[ \$rc -eq 0 ]]; then echo '__GH_PR_PASS__'; elif [[ \$rc -eq 8 ]]; then echo '__GH_PR_PENDING__'; else echo '__GH_PR_FAIL__'; fi"
      UNTIL_REGEX="${UNTIL_REGEX:-__GH_PR_PASS__}"
      FAIL_REGEX="${FAIL_REGEX:-__GH_PR_FAIL__}"
      SLOW_REGEX="${SLOW_REGEX:-__GH_PR_PENDING__}"
      if [[ -z "$INTERVAL_OVERRIDE" ]]; then
        SLOW_INTERVAL=45
        FAST_INTERVAL=30
      fi
      ;;
    hc-idle)
      CMD="hc get '${PRESET_TARGET}'"
      UNTIL_REGEX="${UNTIL_REGEX:-\\b(idle|done|exited)\\b}"
      SLOW_REGEX="${SLOW_REGEX:-\\bworking\\b}"
      if [[ -z "$INTERVAL_OVERRIDE" ]]; then
        SLOW_INTERVAL=30
        FAST_INTERVAL=15
      fi
      ;;
    *)
      echo "Error: unknown preset '$PRESET' (expected: slurm, gh-pr, hc-idle)" >&2
      exit 1
      ;;
  esac
fi

if [[ -n "$INTERVAL_OVERRIDE" ]]; then
  SLOW_INTERVAL="$INTERVAL_OVERRIDE"
  FAST_INTERVAL="$INTERVAL_OVERRIDE"
fi

if [[ -z "$CMD" ]]; then
  echo "Error: provide --cmd or --preset." >&2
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
