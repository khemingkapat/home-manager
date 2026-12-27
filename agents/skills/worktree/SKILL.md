---
name: worktree
description: >-
  Delegate a unit to a live agy or Codex worker in Rex. Use for /worktree,
  creating or resuming a managed worktree, or moving a discussion or
  approved implementation into a separate session.
---

# Managed worktrees

Stay in the original conversation on the primary checkout. The worker owns the unit. Never implement through its directory or substitute an in-process agent when handoff fails.

## 1. Carry the discussion forward

Use the agreed branch and one Rex session per worktree. Ask only for missing decisions. Review the checkout and direnv configuration before launch. The launcher authorizes the environment and agy bypasses permission prompts.

Write a short, single-line summary in your own words. Include the unit, source branch and SHA, target branch, goal, decisions and reasons, open questions, relevant paths, constraints, verification so far and next action. Omit secrets and private links. Ask the worker to acknowledge the unit and scope in its own words first.

- **Discussion by default.** Ask the worker to continue with the next open question and wait for approval before edits.
- **Approved implementation.** Include the exact approved boundaries, acceptance checks and remaining gates. Ask the worker to implement, test, commit locally and report results. Keep push, PR and deployment outside the handoff unless authorized.
- **Idle by explicit request only.** Use `--no-bolt` without context and report idle.

## 2. Launch and verify uptake

From the project root, preview then launch with the same arguments. Use the agreed base for a new branch. For an existing branch, verify its current HEAD separately because `--base` only applies at creation.

```bash
source_sha=$(git rev-parse HEAD)
summary="Discuss search on feat/search from $(git branch --show-current) at $source_sha. We chose local indexing for offline use. Restate your scope, then ask about refresh timing. No edits."
agent-worktree --branch feat/search --base "$source_sha" --no-bolt --context "$summary" --dry-run
agent-worktree --branch feat/search --base "$source_sha" --no-bolt --context "$summary"
```

Pass explicit choices with `--harness agy` or `--harness codex`. Otherwise use the configured default or the sole available harness. Report any fallback. Use harness-specific models only with an explicit harness. Reserve agy's automatic `/bolt` for a requested Bolt. Add `--resume` to reopen the last conversation with its recorded harness. Switching harnesses requires a fresh conversation with the summary.

1. Read the actual launch result. Match `session_id` (under `mux_result` for a fresh launch) against `rex ls --json`. Check `rex block ls -s "$session_id" --json`, `rex block call -b "$block" process`, `rex block call -b "$block" program_status` and `rex capture -b "$block" --trim`. Use the foreground process as evidence of liveness because status records can be stale. Confirm one live matching harness in the expected worktree and branch. Use explicit IDs throughout. Never switch the coordinator's focus.
2. Follow `handoff`. For `startup`, the initial prompt already contains the summary. For `send_required` on resume or live reuse, verify the worker is idle at its input prompt and the unit hasn't already been submitted. Send once with `printf '%s' "$summary" | rex send -b "$block" && rex send-key -b "$block" enter`. For `none`, report verified idle readiness only if requested and stop. Flag any missing summary.
3. Compare subsequent captures with the initial screen. Allow up to 60 seconds total for readiness and uptake. Require a fresh worker-authored restatement, relevant follow-up question or visible action specific to the unit and authorized scope. Prompt echo, a spinner and a successful send are insufficient. Report the session, block, harness, path, branch and evidence, then return control to the main chat.
4. On ambiguity, mismatch, worker busy on another task, login or trust prompt, failed delivery or timeout, report the blocker and whether delivery was attempted. Leave the session intact. Never blindly resend, replace the worker or take over.

## 3. Respect Shared Resource Locks Across Worktrees

When multiple worktrees are active:
- **Slurm (`kuda_means`):** `./.agents/scripts/slurm_ctl.sh` enforces an exclusive `flock` + lease lock (`gpu_lock.sh`). After fetching results for a finished job, release with `./.agents/scripts/slurm_ctl.sh unlock`.
- **Colab:** `scripts/colab/colab_build_and_run.sh` and Nix `colab-start` / `colab-stop` / `colab-submit` automatically use `gpu_lock.sh`. For raw `colab new` / `colab stop`, wrap with `./.agents/scripts/gpu_lock.sh acquire colab` and `release colab`.

## 4. Teardown After PR Merge

1. Close the finished session (if still open):
   ```bash
   rex ls
   rex kill <session-label-or-id>
   ```
2. Clean up the linked git worktree, sync `main`, and delete the merged branch:
   - Run `/post-merge-cleanup` (or `git worktree remove ~/.worktrees/<repo>/<unit>` + sync `main` + delete merged local branch).

## 5. Sibling & Cross-Repo Handoffs

- **Same-session handoff** (e.g., from `nvim-reviewer` to the sibling coding agent in the same worktree session): use `mux-handoff --list` and `mux-handoff "<message>"`.
- **Cross-repo handoff (Rex backend):**
  1. Discover live sessions and blocks first (`rex ls --json`, `rex block ls -s <session> --json`, `rex block call -b <block_id> program_status`).
  2. Send only to live coding agent blocks (`rex send -b <block_id> "<message>" && rex send-key -b <block_id> enter`).
  3. Confirm with the user before sending instructions that trigger code edits or remote job submissions in another repo.
- **Standard Handoff Payload:** Include these 4 fields so the receiving agent can act without asking the user to copy-paste:
  - **Source:** repo, branch, commit SHA
  - **Artifacts / IDs:** exact absolute paths, PR #, and/or Slurm/CI Job ID
  - **Verification Status:** pass/fail + key metrics
  - **Next Action:** explicit requested task + read-only vs. edit scope
