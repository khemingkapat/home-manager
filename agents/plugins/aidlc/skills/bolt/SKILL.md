---
name: bolt
description: Coordinate a full sequential AI-DLC unit with independent audits, locked tests, explicit evidence and supervised closure. Use only for a requested Bolt.
---

# Run one Bolt

The coordinator owns the CLI. Standalone skills never advance it. Start with `aidlc status` in the intended worktree. Read project instructions and any existing project context, unit index, working agreement and decisions. If active, recover the recorded unit, branch, mode, revision, evidence and next step. Stop on conflicts or legacy-only state. Never invent approvals from prior conversation summaries.

For new work resolve the approved branch and scope. Use the managed worktree launcher for isolation. Follow repo branching rules. Run `aidlc start UNIT` (`strict` by default: human approval at A+B, C and D). For delegated work pass `--mode plan-approved` (human approval at A+B and D; agent at C) or `--mode autonomous` (agent at A+B and C; human local code review at D) with `--authorization "approved scope and boundary"`. In `autonomous` mode, resolve design choices using the global Decision Rubric and record the rationale in the spec; pause and escalate only if (1) the goal is missing or contradictory, (2) the change affects state outside the local Git branch, or (3) three attempts fail. Never change mode to bypass a paused gate.

## Context boundaries

Keep planning and coordination together. Execute stages sequentially. Start each independent role with a fresh context and a narrow packet containing worktree, baseline, unit, approved inputs, role, allowed actions and expected receipts. With Codex use a fresh agent without inherited history. With Antigravity delegate to an independent worker with only the packet. If isolation is unavailable, stop. Never self-audit. Send findings back to the author, then repeat independent review. Stop after three unsuccessful attempts or whenever scope or locked tests must change.

## Execution

Run the command matching the current phase only after the work succeeds. Use concise, non-secret evidence with worker identity, command, exit status and observed outcome. Keep durable receipts in the worktree. Do not rely on private UI artifacts. A recorded statement is not proof that a command ran.

1. Use analyze-gap with existing planning context. Record `aidlc gap --evidence "…"`. Use design-spec to write the file named by status. Include happy, negative and integration cases. Run `aidlc spec --allow PATH …` with exact root-relative filenames including tests and intended docs.
2. Send the draft and project constraints to a fresh audit-spec reviewer without planning chat. Resolve findings. Record `aidlc audit-spec --evidence "…"`. Present the revision and scope for A+B.
3. After A+B, give a fresh test engineer the approved requirements, public interfaces and test conventions. Run tests and show expected failure for the intended reason. Record `aidlc tests --test PATH … --evidence "…"`. Have a different reviewer run audit-tests. On acceptance run `aidlc audit-tests --evidence "…"` to lock the exact tested files. Present negative proof and lock list at C.
4. After C, give a fresh implementer the approved specification, interfaces and locked commands. Record implementation with `aidlc implement --evidence "…"`. Rerun the previously failing tests. Record `aidlc green --evidence "…"`. Fix production code only.
5. Run `aidlc check`. A fresh verifier must execute verify and independently inspect all acceptance criteria, changed files, build and test results. Record `aidlc verify --evidence "…"` only for passing results. Present the before/after summary, scope, integrity and empirical receipts at D. On a feature branch with a Git remote, push the branch (`git push -u origin HEAD`) and open a Draft PR (`gh pr create --draft` with the summary and receipts — or `git push` to update an existing Draft PR), then launch `poll-wait --preset gh-pr-merge <PR_NUMBER>` in the background and wait for merge instead of asking for an in-chat Gate D approval card. Keep the in-chat Gate D card only for local-only repos without a remote.
6. When the PR merges (via `poll-wait` wakeup or user signal), record `aidlc d --actor chat --revision TOKEN --evidence "PR #<N> merged"` and `aidlc close --evidence "PR #<N> merged"`, update the project Bolt Log, unit index and decisions where applicable, and run `/post-merge-cleanup`. If the PR is closed without merge, pause and ask the user. Preserve separate unsigned local commits for approved tracked spec, locked tests, implementation and closure. Never merge a PR without explicit human confirmation.

At each gate, consult status and wait for the configured decision channel. If the channel is unavailable, pause. Never edit state, manifests or receipts to simulate a transition.


## Decision cards

Read `aidlc status` immediately before asking. If `decision_by` is `chat`, use the harness's interactive multiple-choice tool (Codex question card or Antigravity ask_question). If unavailable, ask the same short numbered question in chat and wait. Say what passed, any risks and what happens next in plain English. Offer the relevant choices and accept a custom reply.

| Gate | Choices |
| --- | --- |
| A+B | Approve and write tests · Revise the plan · Show the spec · Pause |
| C | Approve and implement · Revise tests · Show the failed test output · Pause |
| D *(local-only repos without a remote)* | Accept and close locally · Request fixes · Show verification evidence · Pause |

Only an explicit approval advances a human gate. Record `aidlc GATE --actor chat --revision TOKEN --evidence "user selection"` using the shown revision and lowercase gate (ab, c, d). This records a reported decision, not independent identity verification. Never treat silence, a question or a request for details as consent. For delegated gates, record the independent review result with `--actor agent`. Never label that a chat decision.

If the user requests changes, record `aidlc reopen --to spec|tests|implement --revision TOKEN --evidence "requested change"` with the applicable earlier stage. Reopening tests releases the lock and requires fresh negative proof and review. Never unlock for a failed implementation. Recheck status after any interruption.
