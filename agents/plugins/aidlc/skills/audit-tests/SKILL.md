---
name: audit-tests
description: Check pre-implementation negative proof or an existing suite with empirical runner checks and independent test review.
---

# Audit tests

Standalone use is read-only. Leave gate state unchanged, skip workflow tooling and require no Bolt records. Return findings without edits or remote actions.

## Independent review packet

Resolve the Git worktree root. Send a fresh reviewer the root, role, read-only scope, checks below, expected report and target test paths or diff, pre- or post-implementation mode, public interfaces, available criteria or issue and runner conventions. In Bolt include unit, baseline and spec revision. Exclude conversation history and author reasoning outside the supplied documents. If already assigned as the independent reviewer, perform the checks directly. If isolation is unavailable, report the review blocked. Never substitute self-review.

## Gather and review evidence

1. Infer mode from the request and implementation state. Inspect project instructions, README, runner configuration, fixtures, helpers, isolation rules and target tests. Identify the sanctioned command and environment. Record initial Git status including untracked files.
2. Time two consecutive runs of the target suite. Compare outcomes and status against the initial snapshot for fixture mutations or leftovers. Run at least one test alone and reverse or shuffle order when supported. Report command, exit status, duration and signal for every run. Flag unexplained sleeps, expensive setup, local paths and undeclared dependencies.
3. Before implementation require failure on the intended missing behavior. Capture expected versus observed assertion. Reject syntax, import, setup, fixture and mock errors as negative proof. After implementation require a clean pass.
4. Review receipts and map each requirement to an observable assertion including rejection and boundary cases. Report missing requirements as a coverage limitation. Check F.I.R.S.T. (fast, independent, repeatable, self-validating, timely) and Arrange ──▶ Act ──▶ Assert. Flag swallowed failures, tautological mocks, tests of private internals and uncontrolled network, database or clock dependencies. Prefer unit tests for isolated logic, integration for boundaries and end-to-end tests for critical flows.
5. Report mode, reference, runner pass or needs revision, and quality verdict. Use CLEAN for genuine coverage, WARNING for minor maintenance issues and BLOCKING VIOLATION for false confidence, missing required cases, wrong signal, isolation failures or flakiness. Mark unexecuted checks explicitly. Return file-specific fixes to the test author for independent re-review.
