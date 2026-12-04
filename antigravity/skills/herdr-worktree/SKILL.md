---
name: herdr-worktree
description: >-
  Personal local workflow for provisioning isolated Git worktrees under
  ~/.herdr/worktrees and launching agy (optionally straight into /bolt) in
  Herdr GUI via `hc` with direnv loaded. Completely GitHub-issue-agnostic —
  works with branches from start-issue or ad-hoc tasks.
---

# Personal `hc` (Herdr GUI) Hub-on-`main` Worktree Workflow

Use this skill for provisioning isolated Git worktrees and launching `agy` inside Herdr GUI (`hc` / `herdr-core`) across any repository (`kuda_means`, `kv_bench`, `ai_sandbox`, etc.).

> **Scope & Boundary:**
> - **Active Orchestrator Adapter:** This skill implements the tool-specific `hc` mechanics referenced by `~/.gemini/config/AGENTS.md` Section 4 (if switching to `rex`, `orca`, etc., swap this skill + the 1-line adapter pointer in global `AGENTS.md`).
> - Lives in `~/.gemini/config/skills/` (personal only). Never commit `hc`/Herdr-specific instructions into shared team repositories.
> - **Separation of concerns:** GitHub issue triage, dependency ranking, and `@me` assignment belong to the repo's `start-issue` skill. This skill is **issue-agnostic** — it takes whatever branch(es) or free-form task description you want to work on, creates/reuses the git worktree under `~/.herdr/worktrees/<repo>/<unit>`, loads `direnv`, and launches `agy` in Herdr GUI via `hc`.

## Core Pattern: Primary Checkout Stays on `main`

- Keep the primary repo checkout permanently clean on `main` as the **Coordinator Hub** (triage, PR review, `gpu_lock.sh status`, syncing `main`, and cleanup).
- Every feature, fix, experiment, or ad-hoc task runs in its own isolated git worktree + `hc` terminal.

## 1. Confirm Target(s) & Launch Mode via `ask_question`

Before spawning worktrees:
1. Identify what the user wants to work on:
   - **From `start-issue` / existing branches:** List the claimed/candidate branches (and issue numbers if known) and use **`ask_question` (`is_multi_select: true`)** so the user can pick **one or more** targets to spawn in parallel.
   - **Ad-hoc task (no GitHub issue):** Infer a clean conventional branch name (`feat/<topic>`, `fix/<topic>`, `exp/<topic>`) and concise task `--context` from the user's description.
2. Confirm launch mode via **`ask_question`** (unless the user already specified it):
   - `(Recommended) Start with /bolt <unit>` (`agy --model gemini-4-hydrogen-medium --dangerously-skip-permissions -i "/bolt <unit> ..."`)
   - `Plain agy (no /bolt)` (`--no-bolt`)
   - `Resume existing session` (`--resume`, runs `agy -c --model gemini-4-hydrogen-medium --dangerously-skip-permissions`)

## 2. Spawn Worktree(s) & Launch `agy` in Herdr GUI (`hc`)

Run the personal launcher script for each selected target. It creates/reuses `~/.herdr/worktrees/<repo>/<unit>` (creating the git branch from `origin/main` or `HEAD` if needed), trusts/loads `direnv`, and launches `agy` with `--model gemini-4-hydrogen-medium` (overrideable via `--model <id>`) in a detached, persistent `hc` terminal (`--bg --no-parent --outlive-parent --keep`):

```bash
# Ad-hoc task (no GitHub issue) -> creates branch + worktree + launches /bolt in hc
python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
  --branch <branch-name> --context "<short goal description>"

# Issue-backed branch (e.g., right after `start-issue`) -> fetches title + launches /bolt in hc
python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
  --branch <branch-name> --issue <number>

# Quick ad-hoc worktree without /bolt:
python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
  --branch <branch-name> --no-bolt

# Resume an existing worktree conversation (`agy -c --dangerously-skip-permissions`):
python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
  --branch <branch-name> --resume
```

*(Note: `~/.config/direnv/direnv.toml` whitelists `/home/khemi/.herdr/worktrees`, and the script also runs `direnv allow . && exec direnv exec .` as a safety net.)*

### Mandatory Herdr GUI (`herdr-app`) Visibility Rule
- `herdr-app` only displays terminals in the **Spaces sidebar** when both `herdr.space=<id>` and `herdr.tab=<id>` labels are present.
- `spawn-bolt-worktree.py` sets `--label herdr.space=<hc_name> --label herdr.tab=<hc_name>-1` automatically (and backfills them if reusing an already-live terminal). You can override them with `--space` / `--tab`.
- If you ever launch an agent manually with `hc run`, **always** include `--label herdr.space=<name> --label herdr.tab=<name>-1`. To surface an already-running unlabeled terminal in the GUI:
  ```bash
  ~/.local/bin/hc label <address> herdr.space=<name> herdr.tab=<name>-1
  ```

- Inspect all live terminals/agents across repos anytime:
  ```bash
  ~/.local/bin/hc ls
  ```

## 3. Respect GPU Resource Locks Across Worktrees

When multiple worktrees are active:
- **Slurm (`kuda_means`):** `./.agents/scripts/slurm_ctl.sh` automatically enforces an exclusive `flock` + lease lock (`gpu_lock.sh`). After fetching results for a finished job, release with `./.agents/scripts/slurm_ctl.sh unlock`.
- **Colab:** `scripts/colab/colab_build_and_run.sh` and Nix `colab-start` / `colab-stop` / `colab-submit` automatically use `gpu_lock.sh`. For raw `colab new` / `colab stop`, wrap with `./.agents/scripts/gpu_lock.sh acquire colab` and `release colab`.

## 4. Teardown After PR Merge

1. Stop and remove the finished `hc` terminal (if still open):
   ```bash
   ~/.local/bin/hc ls
   ~/.local/bin/hc kill <name-or-address>
   ~/.local/bin/hc rm <name-or-address>
   ```
2. Clean up the linked git worktree, sync `main`, and delete the merged branch:
   - From inside the worktree or primary checkout, run `post-merge-cleanup` (or `git worktree remove ~/.herdr/worktrees/<repo>/<unit>` + `bash .agents/skills/post-merge-cleanup/scripts/post_merge_cleanup.sh <branch-name>`).

## 5. Cross-Repo Inspection, Broadcasts & Handoffs (`hc`)

When coordinating sibling repo agents (e.g., `kv_bench` ↔ `kv_co-op_hub` ↔ `home-manager`):
1. **Discover live terminals first:**
   ```bash
   ~/.local/bin/hc ls --json
   ~/.local/bin/hc get <t>
   ```
   Check `state`, `status` (`idle` vs `working`), `cwd`, and `where` before sending anything.
2. **Send safely to idle agents only:**
   ```bash
   ~/.local/bin/hc send --if idle <t> "<concise handoff message>"
   ```
   *(Per global `AGENTS.md`: read-only status/handoff pings may be sent directly; confirm with the user before sending instructions that trigger code edits or remote job submissions in another repo.)*
3. **Standard Handoff Payload:** Include these 4 fields so the receiving agent can act without asking the user to copy-paste:
   - **Source:** repo, branch, commit SHA
   - **Artifacts / IDs:** exact absolute paths, PR #, and/or Slurm/CI Job ID
   - **Verification Status:** pass/fail + key metrics
   - **Next Action:** explicit requested task + read-only vs. edit scope
