---
name: poll-wait
description: >-
  Generic zero-LLM polling adapter with adaptive intervals, pluggable presets,
  and reactive wakeup. Use whenever waiting on ANY asynchronous task—Slurm jobs,
  GitHub PR/commit/run CI checks, Kubernetes rollouts, HTTP endpoints, log
  markers, or custom shell checks—without burning LLM quota on recurring
  schedule/cron turns.
---

# Zero-LLM Polling Adapter (`poll-wait`)

Use this skill whenever the user asks to watch, poll, wait for, or monitor **any** asynchronous job or condition until completion or failure.

> **Global Policy Reminder:** Never start polling automatically after submitting a job unless the user asks to wait/monitor it.

---

## Step 1: Pick a Preset First (NEVER Hand-Roll `--cmd` for These)

```bash
PW=poll-wait
```

| What You Are Waiting For | Command (Use This Exact Preset) | Why Not Hand-Roll `--cmd` |
| :--- | :--- | :--- |
| **GitHub PR checks** | `"$PW" --preset gh-pr <PR_NUMBER>` | Handles `gh pr checks` exit code `8` (pending) vs `0` (pass) vs fail |
| **GitHub PR merge** | `"$PW" --preset gh-pr-merge <PR_NUMBER>` | Polls `gh pr view` slowly while Draft (180s), faster once Ready (60s), wakes on `MERGED` (`0`) or `CLOSED` (`2`), ignores transient network errors |
| **GitHub CI after a push / commit** | `"$PW" --preset gh-commit HEAD` *(or `<ref\|SHA>`)* | `gh run list --commit` silently returns `[]` on short SHAs; preset resolves full 40-char SHA and watches all workflows |
| **Single GitHub Actions run ID** | `"$PW" --preset gh-run <RUN_ID>` | Handles `skipped`/`neutral` conclusions without false failure |
| **Slurm batch job** | `"$PW" --preset slurm <JOB_ID>` | `squeue` drops finished jobs immediately; preset uses `slurm_ctl.sh` or `sacct`→`squeue` fallback |
| **Anything else** | Generic `--cmd` mode below | Read [references/gotchas.md](./references/gotchas.md) first if writing a tricky CLI check |

*(Run `"$PW" --list-presets` to inspect all presets in `scripts/presets/`. Every preset accepts `--slow-interval`, `--fast-interval`, `--interval`, and `--timeout` overrides.)*

---

## Step 2: Launch Backgrounded & Stop Polling

1. Run `"$PW" ...` via `run_command` with **`WaitMsBeforeAsync: 500`** so it immediately backgrounds as a deterministic bash task.
2. **Stop calling tools** (do **not** create LLM `schedule` crons or manual polling loops).
3. `poll-wait.sh` sleeps adaptively (`--slow-interval` while queued/pending ──▶ `--fast-interval` while running) using **0 LLM tokens**.
4. When the condition matches (`exit 0`), fails (`exit 2`), or times out (`exit 124`), Antigravity automatically wakes you up with the final output.

---

## Generic `--cmd` Mode (Only When No Preset Fits)

```bash
# Regex-based completion + failure + adaptive slow phase
"$PW" \
  --cmd 'kubectl get pod my-app -o jsonpath="{.status.phase}"' \
  --until '^Running$' \
  --fail 'CrashLoopBackOff|Error|Failed' \
  --slow-when 'Pending|ContainerCreating' \
  --slow-interval 60 --fast-interval 15 --timeout 1800

# Exit-code-zero mode (e.g., waiting for HTTP healthcheck or file marker)
"$PW" \
  --cmd 'curl -sf http://localhost:8080/healthz' \
  --exit-zero --interval 10 --timeout 300
```

## Exit Codes
- `0` — Success condition matched (`--until` or `--exit-zero`)
- `2` — Terminal failure matched (`--fail`)
- `124` — Timeout reached (`--timeout`)
- `1` — Invalid CLI usage

## Adding New Presets
When you hit a recurring CLI trap, drop a new `scripts/presets/<name>.sh` (with `# desc:` header) instead of patching `poll-wait.sh`, and add one row to the Decision Table above.
