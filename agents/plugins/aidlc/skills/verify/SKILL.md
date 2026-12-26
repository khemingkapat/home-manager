---
name: verify
description: Verify a PR, branch, commit range or working diff against requirements with empirical checks and independent architecture review.
---

# Verify an implementation

Standalone use is read-only. Leave gate state unchanged, skip workflow tooling and require no Bolt records. Return findings without edits or remote actions.

## Independent review packet

Resolve the Git worktree root. Send a fresh reviewer the root, role, read-only scope, checks below, expected report and target revision or working diff, baseline commit, scope, applicable project rules, criteria or issue and available test receipts. In Bolt include unit, baseline and spec revision. Exclude conversation history and author reasoning outside the supplied documents. If already assigned as the independent reviewer, perform the checks directly. If isolation is unavailable, report the review blocked. Never substitute self-review.

## Gather and review evidence

1. Resolve requirements from the request, linked issue or specification. Confirm the checkout matches the target before attributing results to it. Inspect the full target diff. For local work include committed changes since baseline, staged, unstaged and untracked paths. Count both sides of renames and include deletions. Compare every path with allowed and protected scope. Identify scratch files, debug residue and invariant violations.
2. Discover build, lint and test commands from project instructions, README and configuration. Execute them in the prescribed environment. Map every criterion including negative and boundary cases to command, exit status and observed result. Report missing evidence or unavailable checks explicitly. Reserve PASS for empirically verified requirements and scope.
3. Inspect the implementation and tests for crossed boundaries, broken public contracts, unapproved dependencies, redundant wrappers, runtime workarounds, dead code and architectural drift. Cite paths and impact.
4. Return before and after data flow, file and line counts, a criterion-by-criterion receipt table and separate functional and architecture verdicts. Use PASS or NEEDS REVISION for functionality and scope. Rate architecture CLEAN, WARNING for minor debt or BLOCKING VIOLATION for broken boundaries, contracts or severe bloat. Send required fixes to the implementer for independent re-review. Bolt coordinators separately enforce lock integrity and closure.
