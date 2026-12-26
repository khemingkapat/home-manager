---
name: audit-spec
description: Independently review a specification or plan before implementation for boundaries, simplicity, failure modes and testability.
---

# Audit a draft

Standalone use is read-only. Leave gate state unchanged, skip workflow tooling and require no Bolt records. Return findings without edits or remote actions.

## Independent review packet

Resolve the Git worktree root. Send a fresh reviewer the root, role, read-only scope, checks below, expected report and the exact draft revision, public contracts, project constraints, applicable decisions and relevant source paths. In Bolt include unit, baseline and spec revision. Exclude conversation history and author reasoning outside the supplied documents. If already assigned as the independent reviewer, perform the checks directly. If isolation is unavailable, report the review blocked. Never substitute self-review.

## Review and reconcile

1. Map components, dependencies and migrations. Trace input ──▶ calls ──▶ state ──▶ output against actual project constraints.
2. Check responsibility and trust boundaries, simpler native alternatives to custom glue, consistency with architecture and resource limits, and failure handling including concurrency. Check that every criterion is objectively testable and contracts are complete. Cite the draft section and project evidence for each finding.
3. Return findings to the original author. In one or two exchanges reconcile each critique with a proposed correction or evidence-backed rebuttal. Review revised drafts independently. Escalate unresolved disagreements.
4. Report the data path, critique and adjustment pairs, and a table of component, layer, responsibility and prohibited behavior. Give a ready or needs-decision verdict for the exact reviewed revision and list remaining choices with trade-offs.
