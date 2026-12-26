---
name: design-spec
description: Turn an agreed design into a one-page implementation spec with public contracts, file boundaries and testable acceptance criteria.
---

# Draft the specification

Use the coordinator's planning discussion or an explicit handoff containing the goal, chosen approach, constraints and any gap analysis. Ask for missing decisions. Reopen an agreed approach only for a demonstrated technical conflict.

1. Resolve the Git worktree root. Check applicable instructions, architecture decisions, configuration, existing interfaces, work packages and prerequisites. Check compatibility across target environments and dependency effects on other units. Identify conflicts with evidence.
2. Write a Markdown draft with a unit identifier, decision and rationale, scope and exclusions. Trace input ──▶ state ──▶ output. Specify public signatures, formats, errors and integration points. List allowed root-relative paths with actions and precise changes, then protected paths with reasons.
3. Number objective Given / When / Then acceptance criteria for happy paths, rejection and boundaries, integration and build commands with expected results, and no out-of-scope changes. Check each requirement has a pass/fail observation. List unresolved questions and conflicts explicitly, or state none. Return the exact draft for review.
4. Standalone use defaults to chat. Use an explicitly requested path or the project's existing unit convention such as `docs/aidlc/units/<unit>.md` when that documentation tree exists and writing is authorized. Never initialize workflow directories, advance gate state, lock tests, open issues or implement the draft. In Bolt the coordinator persists the revision and handles transitions.
