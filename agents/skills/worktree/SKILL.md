---
name: worktree
description: >-
  Create or resume isolated Git worktrees in Rex with direnv. Use when
  launching parallel workers, choosing agy or Codex for a branch, or
  reopening a managed session. GitHub issues are optional.
---

# Managed worktrees

Keep the coordinator on the primary checkout. Use one worktree and one Rex session per branch. Leave issue selection and assignment to the project's triage workflow.

## 1. Resolve the worker

Use the approved branch, goal and launch mode. Ask only for missing decisions. An explicit `--harness` wins. New workers default to the Home Manager setting `agents.defaultHarness` (agy), independently of the coordinator. Resume uses the previous worker when recorded.

- **agy** retains the existing Gemini default, permission bypass and automatic `/bolt` prompt. Use only for trusted projects. Use `--no-bolt` for an empty interactive session.
- **Codex** uses its own model and permission settings. It starts plain unless given task context. Full Bolt support awaits the Codex adapter. Never treat a plain launch as a gated run.
- Use `--model` only for a model supported by the selected harness. Review the target checkout and its direnv configuration before launch. The launcher authorizes its environment.

## 2. Launch from the project root

```bash
agent-worktree --branch feat/search --context "Implement search" --dry-run
agent-worktree --branch feat/search --context "Implement search"
agent-worktree --branch fix/header --harness codex
agent-worktree --branch feat/login --issue 42
agent-worktree --branch fix/header --resume
```

Inspect the returned path and Rex session. Check `rex ls --json` and the terminal before reporting readiness. If the session is already running, use the existing worker. Never close it to change harness without approval. Resume reopens the latest conversation for the selected harness and directory. Pass planning decisions explicitly when changing harnesses.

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
