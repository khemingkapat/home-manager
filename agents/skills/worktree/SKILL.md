---
name: worktree
description: >-
  Portable local workflow for provisioning isolated Git worktrees under
  ~/.worktrees/<repo>/<unit> and launching agy (optionally straight into /bolt)
  in the active terminal multiplexer (default: Rex) with direnv loaded.
  Completely GitHub-issue-agnostic — works with branches from start-issue or
  ad-hoc tasks.
---

# Portable Worktree Workflow (`/worktree`)

Use this skill to provision isolated Git worktrees and launch `agy` inside a dedicated multiplexer session (currently **Rex**, pluggable via `--mux`) across any repository.

> **Scope & Boundary:**
> - **Portable Orchestrator Skill:** Implements the managed-worktree workflow referenced by `~/.config/home-manager/agents/AGENTS.md` Section 4. Lives in `~/.config/home-manager/agents/skills/` (personal only — never commit personal mux scripts into shared team repositories).
> - **Separation of concerns:** GitHub issue triage, dependency ranking, and `@me` assignment belong to the repo's `start-issue` skill. This skill is **issue-agnostic** — it takes whatever branch(es) or free-form task description you want to work on, creates/reuses `~/.worktrees/<repo>/<unit>`, loads `direnv`, and launches `agy` in its own session.

## Core Pattern: Primary Checkout Stays on `main`

- Keep the primary repo checkout permanently clean on `main` as the **Coordinator Hub** (triage, PR review, resource lock status, syncing `main`, and cleanup).
- Every feature, fix, experiment, or ad-hoc task runs in its own isolated git worktree + multiplexer session (**1 worktree = 1 Rex session**).

## 1. Confirm Target(s) & Launch Mode via `ask_question`

Before spawning worktrees:
1. Identify what the user wants to work on:
   - **From `start-issue` / existing branches:** List the claimed/candidate branches (and issue numbers if known) and use **`ask_question` (`is_multi_select: true`)** so the user can pick **one or more** targets to spawn in parallel.
   - **Ad-hoc task (no GitHub issue):** Infer a clean conventional branch name (`feat/<topic>`, `fix/<topic>`, `exp/<topic>`) and concise task `--context` from the user's description.
2. Confirm launch mode via **`ask_question`** (unless the user already specified it):
   - `(Recommended) Start with /bolt <unit>` (`agy --model gemini-4-hydrogen-medium --dangerously-skip-permissions -i "/bolt <unit> ..."`)
   - `Plain agy (no /bolt)` (`--no-bolt`)
   - `Resume existing session` (`--resume`, runs `agy -c --model gemini-4-hydrogen-medium --dangerously-skip-permissions`)

## 2. Spawn Worktree(s) & Launch `agy`

Run the launcher script for each selected target. It creates/reuses `~/.worktrees/<repo>/<unit>` (creating the git branch from `origin/main` or `HEAD` if needed), trusts/loads `direnv`, and launches `agy` with `--model gemini-4-hydrogen-medium` (overrideable via `--model <id>`) in a dedicated session via the active multiplexer backend (default: `--mux rex`):

```bash
# Ad-hoc task (no GitHub issue) -> creates branch + worktree + launches /bolt
python3 ~/.config/home-manager/agents/skills/worktree/scripts/spawn-worktree.py \
  --branch <branch-name> --context "<short goal description>"

# Issue-backed branch (e.g., right after `start-issue`) -> fetches title + launches /bolt
python3 ~/.config/home-manager/agents/skills/worktree/scripts/spawn-worktree.py \
  --branch <branch-name> --issue <number>

# Quick ad-hoc worktree without /bolt:
python3 ~/.config/home-manager/agents/skills/worktree/scripts/spawn-worktree.py \
  --branch <branch-name> --no-bolt

# Resume an existing worktree conversation (`agy -c --dangerously-skip-permissions`):
python3 ~/.config/home-manager/agents/skills/worktree/scripts/spawn-worktree.py \
  --branch <branch-name> --resume
```

*(Note: `~/.config/direnv/direnv.toml` whitelists `/home/khemi/.worktrees`, and the script also runs `direnv allow . && exec direnv exec .` as a safety net.)*

- Inspect all live sessions across repos anytime (Rex backend):
  ```bash
  rex ls
  ```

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
