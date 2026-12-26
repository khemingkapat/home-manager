# desc: Slurm batch job (auto-discovers slurm_ctl.sh or falls back to sacct/squeue; 300s PENDING -> 60s RUNNING)
# target: <JOB_ID>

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

CTL="$(find_slurm_ctl)"
if [[ "$CTL" == "native_slurm" ]]; then
  # Gotcha: squeue drops jobs immediately upon completion; prefer sacct, fall back to squeue while queued.
  CMD="out=\$(sacct -j '${PRESET_TARGET}' --format=JobID,JobName,State,ExitCode -n -P 2>/dev/null | head -n 1 || true); [[ -n \"\$out\" ]] && echo \"\$out\" || squeue -j '${PRESET_TARGET}' -o '%i|%j|%T|%M' -h 2>/dev/null || true"
else
  CMD="'${CTL}' status '${PRESET_TARGET}'"
fi
UNTIL_REGEX="${UNTIL_REGEX:-${PRESET_TARGET}\\|.*\\|COMPLETED(\\| |\\||\$)}"
FAIL_REGEX="${FAIL_REGEX:-${PRESET_TARGET}\\|.*\\|(FAILED|TIMEOUT|CANCELLED|OUT_OF_MEMORY|NODE_FAIL|PREEMPTED|BOOT_FAIL|DEADLINE)(\\||\$)}"
SLOW_REGEX="${SLOW_REGEX:-PENDING|CONFIGURING|RESIZING}"
