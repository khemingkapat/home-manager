---
name: poll-wait
description: >-
  Generic zero-LLM polling adapter with adaptive intervals and reactive wakeup.
  Use whenever waiting on ANY asynchronous task—Slurm jobs, GitHub PR/CI checks,
  Kubernetes rollouts, HTTP endpoints, log markers, or custom shell checks—
  without burning LLM quota on recurring schedule/cron turns.
---

# Zero-LLM Polling Adapter (`poll-wait`)

Use this skill whenever the user asks to watch, poll, wait for, or monitor **any** asynchronous job or condition until completion or failure.

## How It Works (Zero-LLM Reactive Flow)
1. Launch `poll-wait.sh` via `run_command` with **`WaitMsBeforeAsync: 500`** so it immediately backgrounds as a deterministic bash task.
2. **Stop calling tools** (do **not** create LLM `schedule` crons or manual polling loops).
3. `poll-wait.sh` checks on an adaptive schedule (`--slow-interval` while queued/pending ──▶ `--fast-interval` while actively running) using **0 LLM tokens**.
4. When the job succeeds (`exit 0`), fails (`exit 2`), or times out (`exit 124`), Antigravity automatically wakes you up with the final output.

> **Global Policy Reminder:** Never start polling automatically after submitting a job unless the user asks to wait/monitor it.

---

## Quick Usage

### 1. Built-In Presets
```bash
# Slurm batch job (auto-discovers ./.agents/scripts/slurm_ctl.sh or sacct/squeue; 300s PENDING -> 60s RUNNING)
~/.gemini/config/skills/poll-wait/scripts/poll-wait.sh --preset slurm <JOB_ID>

# GitHub PR CI checks (polls gh pr checks until all green or any fail)
~/.gemini/config/skills/poll-wait/scripts/poll-wait.sh --preset gh-pr <PR_NUMBER>

# Herdr (hc) terminal waiting for sibling agent to become idle/done
~/.gemini/config/skills/poll-wait/scripts/poll-wait.sh --preset hc-idle <TERMINAL_ID>
```
*(Any preset accepts `--slow-interval`, `--fast-interval`, `--interval`, and `--timeout` overrides.)*

### 2. Custom On-the-Fly Polling (Any Task)
```bash
# Regex-based completion + failure + adaptive slow phase
~/.gemini/config/skills/poll-wait/scripts/poll-wait.sh \
  --cmd 'kubectl get pod my-app -o jsonpath="{.status.phase}"' \
  --until '^Running$' \
  --fail 'CrashLoopBackOff|Error|Failed' \
  --slow-when 'Pending|ContainerCreating' \
  --slow-interval 60 --fast-interval 15 --timeout 1800

# Exit-code-zero mode (e.g., waiting for HTTP healthcheck or file marker)
~/.gemini/config/skills/poll-wait/scripts/poll-wait.sh \
  --cmd 'curl -sf http://localhost:8080/healthz' \
  --exit-zero --interval 10 --timeout 300
```

## Exit Codes
- `0` — Success condition matched (`--until` or `--exit-zero`)
- `2` — Terminal failure matched (`--fail`)
- `124` — Timeout reached (`--timeout`)
- `1` — Invalid CLI usage
