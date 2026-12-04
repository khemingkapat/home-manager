---
name: mine-sessions
description: >-
  Mines past Antigravity (and optional Pi) session transcripts for the current
  project or across all projects to uncover recurring user corrections,
  preferences, and repo gotchas, then proposes clean Global (~/.gemini/config/AGENTS.md)
  vs. Repo-Local (./AGENTS.md) rule optimizations. Use when optimizing AGENTS.md,
  rules, or subagents across active projects.
---

# Mine Sessions Skill

Extract recurring user corrections, style preferences, and project-specific gotchas from past Antigravity sessions so you can optimize `~/.gemini/config/AGENTS.md` (global) and `./AGENTS.md` (repo-local) based on real history instead of guesswork.

## Step 1: Extract Past User Prompts

Run the bundled extractor script. It filters out subagent transcripts (`rootConversationId != id`), matches each session's primary workspace (including linked `~/.herdr/worktrees/<repo>` worktrees by default, even under `default-cli-project`), and redacts common secret patterns.

- **Current project only (default — best for optimizing `./AGENTS.md`):**
  ```bash
  python3 ~/.gemini/config/skills/mine-sessions/scripts/extract-sessions.py --limit 20 --include-current
  ```
- **Specific repo path (from any session or standalone shell):**
  ```bash
  python3 ~/.gemini/config/skills/mine-sessions/scripts/extract-sessions.py --cwd /path/to/repo --limit 20
  ```
- **Across all projects (best for optimizing global `~/.gemini/config/AGENTS.md`):**
  ```bash
  python3 ~/.gemini/config/skills/mine-sessions/scripts/extract-sessions.py --all-projects --limit 30 --no-pi
  ```

*(Tune `--limit`, `--max-turns`, `--max-chars`, or `--no-worktrees` if needed.)*

## Step 2: Classify Recurring Signals (Do NOT Edit Files Yet)

Analyze the extracted user messages for patterns that appeared **more than once** or caused clear friction:

1. **Global Candidates (`~/.gemini/config/AGENTS.md`)** — behaviors that apply to every repo:
   - Communication / explanation format preferences (e.g., plain-English data flow first, no broken CLI visuals, conciseness).
   - Git / PR / branching habits.
   - Decision-making style (discuss before coding, push back on anti-patterns, step-by-step pacing).
   - Safety / privacy boundaries (e.g., never echo secrets).
2. **Repo-Local Candidates (`./AGENTS.md`)** — facts & guardrails unique to the current repo:
   - Architecture/hardware context that should be `@[label](path)`-inlined (respecting Antigravity's **24,000-byte per-file cap** after include expansion).
   - Access / environment prerequisites (VPN, SSH tunnels, Nix/direnv, local DBs).
   - Required local lint/test commands before PRs.
   - Hard domain/security boundaries agents repeatedly forgot.
3. **Skip / Keep On-Demand** — one-off tasks, historical logs, or bulky workflows that belong in skills or `.agents/rules/*.md` (`model_decision` / `glob`), not always-on `AGENTS.md`.

## Step 3: Present a Short Decision Table & Discuss First

Present two concise Markdown tables (**Global Candidates** vs **Repo-Local Candidates**), citing the short session IDs where each pattern appeared. Let the user pick which numbered items to keep, cut, or tweak before editing any `AGENTS.md` file.
