---
name: design-spec
description: >-
  Standalone specification writer after a design decision is made. Produces a
  concrete 1-page blueprint defining scope, files to touch/protect, objectively
  testable Given/When/Then acceptance criteria, and design rationale.
---

# Design Spec Skill (Standalone)

You are writing a concrete **implementation specification**. The design decision has already been made by the user. Translate that decision into an unambiguous blueprint an implementer can follow without guessing.

## Inputs

- The **feature or task** to specify
- The **design decision** already made (approach, technology, pattern)
- Optionally: context from a prior `analyze-gap` or `research` output

## Step 1: Consistency Check (Do This First)

Before writing the spec, verify against the existing codebase and project docs:
- Does this conflict with existing configs, `AGENTS.md`, architecture docs, or existing ADRs (including `docs/aidlc/decisions/` if that directory already exists)?
- Does this depend on unfinished prerequisites (e.g., `WORK_PACKAGES.md` or `UNITS.md` if present)?
- Will this work across all target environments for this repo (e.g., local dev + production/cluster)?
- Does this introduce new dependencies that affect other modules or work packages?

Flag any conflicts clearly in the spec. Do not silently skip them.

## Step 2: Spec Output Format

Present the spec as a clean Markdown document (or User-Facing Artifact when appropriate).
- **Storage rule:** Only write to `docs/aidlc/units/<unit>.md` if `docs/aidlc/` **already exists** in the repo. Otherwise, keep the spec in chat or an Artifact (or a path explicitly requested by the user)—**never** create `.aidlc/` or `docs/aidlc/` on your own.

```markdown
## Spec: [Feature / Task Name]

Status: draft

### Decision
[One sentence: what was decided and why.]

### Scope
[One paragraph: what this spec covers and explicitly what it does NOT cover.]

### Files Allowed to Touch (Create / Modify)
| File | Action | Purpose / Specific Changes |
|---|---|---|
| `path/to/new/file` | Create | [What it does, key contents] |
| `path/to/existing/file` | Modify | [Specific changes — not vague like "update this"] |

### Files NOT to Touch
| File | Reason |
|---|---|
| `path/to/protected/file` | [Reason] |

### Acceptance Criteria (Given / When / Then)
Every criterion must be **objectively testable** (pass/fail) and cover: (a) happy path, (b) at least one negative/failure rejection case, and (c) integration/build contract.

- [ ] **Happy Path:** Given ..., when ..., then ...
- [ ] **Failure / Boundary Rejection:** Given ..., when ..., then ...
- [ ] **Integration / Build Check:** [Specific build/lint/test command exits 0]
- [ ] No changes to files outside "Files Allowed to Touch"

### Design Rationale
[2–4 sentences: why this approach over alternatives.]

### Open Questions
[Anything still unresolved for the implementer — or "None."]
```

## Quality Bar

Before presenting the spec, check:
- [ ] Every acceptance criterion is objectively pass/fail
- [ ] Every file path is relative to repo root (not just a bare filename)
- [ ] Out-of-scope boundaries are explicit
- [ ] No implementation details are left ambiguous

## Standalone Boundaries

- Do **not** re-open the decided approach unless you discovered a hard technical conflict in Step 1.
- Do **not** write implementation code, lock tests, or create `.aidlc/` / `docs/aidlc/` directories.
- Do **not** create GitHub Issues (use `edit-issue` / `populate-project` for that).
