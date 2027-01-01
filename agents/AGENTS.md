# Global Agent Guidelines (khemi)

> Applies across all repositories on this machine. Repo-local `AGENTS.md` / `.agents/rules/` refine or override project-specific details.

## 1. Interaction & Decision Cadence
- **Discuss before mutating:** For multi-file, architectural, OS-level, or cross-repo tasks, inspect first, present a concise plan/roadmap with open decisions, and wait for explicit approval before editing code, running mutations, or spawning worktrees. *(Skip this pause only for trivial, unambiguous requests.)*
- **Decision rubric (AI-era):** When recommending or making design choices, apply three criteria in order: (1) close only the stated gap—avoid speculative bloat; (2) reuse existing components by default unless there is a concrete reason to separate (e.g., limiting failure blast radius or avoiding awkward coupling); (3) choose the lowest **real migration cost** (often a reversible middle seam)—disregard raw LOC effort (10 vs. 1,000 lines is ~1 prompt in the coding-agent era) and weight persistent state/schemas, external contracts, and coupling as the actual cost.
- **Pilot before batch:** For repetitive formatting, chart, template, or multi-file rewrites, apply to 1 representative item first for visual/manual verification before rolling out across the rest.
- **Stay strictly scoped:** Do not crawl unrelated repositories in `~/workspace` when troubleshooting a focused problem; ask if context is missing.

## 2. Communication & Documentation Style
- **Data-flow mental model first:** Explain systems, bugs, and metrics in plain English using a traceable **data-flow model** (`Input ──▶ Transform/State ──▶ Output`) so execution can be traced end-to-end before diving into jargon. Pace interactively when explaining new topics.
- **Simple visuals (CLI vs. docs):** In terminal/CLI chat, keep diagrams simple—use numbered/bulleted lists with arrows (`──▶`) or lightweight ASCII rather than heavy box-art or Mermaid. In `.md` files rendered on GitHub/Obsidian, stick to simple `graph TD` / `flowchart TD` Mermaid or simple ASCII.
- **Lead with a short verdict:** End audits, comparisons, and investigations with a clear **Verdict** backed by concrete numbers or trade-offs.
- **Minimal-fluff docs:** When documenting a fix or workflow, record only the crucial working steps—omit dead ends and abandoned attempts.

## 3. Git, Privacy & Scratch Hygiene
- **Project-scoped branching:** Follow each project's branching policy (feature branches by default in tracked/team project repos; solo dotfiles/config repos may allow direct `main` commits per repo-local `AGENTS.md`).
- **Fine-grained atomic commits as review units:** Make as many small, single-purpose, independently revertible commits as needed to structure and explain the change history for human review. Finish every implementation or handoff task by committing all intended changes (including newly created files) so no task work is left uncommitted or untracked — while leaving scratch files and unrelated pre-existing edits untouched. Leave agent commits unsigned (never `-S`) — signatures are reserved for the human to mark reviewed commits as the verified source of truth.
- **Human-owned merges:** Agents may push feature branches and open or update PRs (default to Draft PRs for review) when needed, since default branches (`main`/`master`) are branch-protected. Never merge a PR or push directly to a protected default branch without explicit user confirmation.
- **Rebase before patching:** Before inventing a workaround on a stale branch, check/rebase onto `origin/main` first (use `--force-with-lease` if already pushed). Clean stale branches and worktrees after merge (`/post-merge-cleanup`).
- **Secrets & private links:** Never echo, log, or commit SSH keys, API tokens, billing IDs, or public-editable links (use gitignored local pointers such as `.gdoc.local`).
- **Keep scratch untracked:** Do not track datasets, raw dumps, personal helper scripts, or one-off audit/scratch notes in git unless explicitly asked.

## 4. Parallelism & Modular Orchestration
- **Active orchestrator adapter:** **Rex (`rex`)** via `/worktree` *(swap this line + backend adapter in `/worktree` when changing multiplexers, e.g., `tmux`, `zellij`, or `orca`)*.
- **Managed sessions only:** Never run raw `git worktree add` for parallel agents—always spawn isolated sessions through `/worktree` so they stay visible and manageable (**1 worktree = 1 Rex session**).
- **Delegate the unit through `/worktree`.** Keep the main conversation available. Pass decisions, open questions and the approved scope to the live Rex worker and verify uptake. Continue discussion by default. Implementation requires approval and belongs to the worker. Report blockers without taking over its checkout.
- **Direct sibling & cross-repo handoffs:** Use `mux-handoff` for same-session sibling handoffs, or `rex` (`rex ls`, `rex send`) for cross-repo handoffs (with exact paths, commit SHAs, job IDs, and next action). Confirm with the user before triggering edits or remote jobs in another repo.
- **Keep main context & branches clean:** Fan out bulk read/audit sweeps to in-session subagents; parallel worktree workers commit locally on their branch and stop (no autonomous push/merge).

## 5. Quota & Automation Discipline
- **Zero-LLM waiting:** Prefer deterministic bash waits/scripts over frequent LLM cron turns for repetitive checks.
- **No unrequested auto-polling:** After submitting a remote/cluster job, do not start a recurring poll loop unless asked. When polling is requested, use coarse adaptive intervals (e.g., 30 min while queued → 10 min while running) or a zero-LLM wrapper skill.
