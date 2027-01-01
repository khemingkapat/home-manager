---
name: analyze-gap
description: Analyze the gap between a goal and current behavior before choosing a design. Inspect the project read-only and surface decisions.
---

# Analyze the gap

Keep the coordinator's prior discussion or deliberate planning handoff. Start with the goal, constraints and decisions already made. Work read-only. Standalone use creates no files or directories, changes no gate state and stops after decisions.

1. Resolve the worktree root with `git rev-parse --show-toplevel`. Inspect applicable instructions, README, relevant source, configuration, tests and actual environment. Consult existing project context, unit index, working agreement and decisions under `docs/aidlc/` when present. Cite paths or observations for each current behavior. Label anything unverified.
2. For a broad inspection, delegate a read-only research packet containing the root, goal, bounded paths, questions and expected evidence. Use targeted reads directly for a small scope. Reconcile claims against the live project.
3. Give a four-part briefing in plain English. Explain the underlying mechanism, compare current and target behavior with the practical benefit, trace input ──▶ interface ──▶ state change ──▶ output, then present the strategic trade-offs.
4. Surface unresolved decisions, typically two or three, and score each option against the global Decision Rubric (minimal gap closure, reuse-first unless justified, and lowest real migration cost disregarding raw LOC). Put the recommended option first and explain costs and benefits. Skip trivia and settled choices. Return the evidence, decisions and remaining unknowns to the caller. Leave unresolved choices open until answered (or resolved under autonomous Bolt rules).
