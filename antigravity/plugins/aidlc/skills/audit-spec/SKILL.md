---
name: audit-spec
description: >-
  Standalone pre-implementation architectural audit. Spawns an independent 'pro'
  model Auditor subagent to stress-test a design spec or plan for boundary
  violations, over-engineering, bloat, failure modes, and testability.
---

# Audit Spec Skill (Standalone)

You are conducting a pre-implementation architectural audit. Your goal is to eliminate "Yes-Man" bias by running an adversarial design review with an independent `pro` model subagent before writing code or modifying infrastructure.

## Inputs

- A draft **design spec**, architectural proposal, or work package plan.
- Relevant project references (`AGENTS.md`, architecture docs, configs, or existing ADRs).

---

## Step 1: Prepare the Audit Context

Extract the core architectural assumptions:
1. **Components Involved:** Which services, modules, APIs, or configs are touched?
2. **Data Flow Path:** How do inputs, state, payloads, and calls move end-to-end?
3. **New Dependencies:** Does this introduce third-party libraries, daemons, containers, or schema migrations?
4. **Repo Invariants:** Any hard invariants declared in `AGENTS.md` or project docs (e.g., VRAM/memory limits, isolation, security boundaries).

---

## Step 2: Spawn the Auditor Subagent(s) (`Model: pro`)

Invoke an independent Auditor subagent using `Model: pro`:

- **Role:** `Principal Platform Architect & Foundation Auditor`
- **Model:** `pro`
- **Task Brief:**
  Instruct the auditor to ruthlessly critique the draft design against **4 Foundation Pillars**:
  1. **Boundary Integrity:** Does the design respect separation of concerns and trust boundaries? Are components taking on responsibilities that belong elsewhere?
  2. **Anti-Bloat & Simplicity:** Is this the simplest structural way to solve the problem? Are we adding custom glue, redundant abstractions, or wrappers where native features already suffice?
  3. **Architecture & Stack Consistency:** Does it adhere to existing project conventions, locked-in decisions, and repo invariants?
  4. **Failure Modes & Testability:** Is the data flow unambiguous, are failure/concurrency edge cases handled, and is every acceptance criterion objectively testable (pass/fail)?

*(For complex multi-component designs, you may spawn a second parallel `pro` subagent focused strictly on **Failure Modes, Concurrency & Testability** while the first focuses on **Boundary Integrity & Anti-Bloat**.)*

---

## Step 3: Ping-Pong Reconciliation (1–2 Turns)

1. Receive the Auditor's critique.
2. Address each point:
   - If the Auditor caught a boundary leak, bloat, or missing failure mode: **adopt the simpler/safer fix**.
   - If the Auditor missed a real system constraint: **rebut with concrete evidence**.
3. Synthesize the hardened specification.

---

## Step 4: Output Format

Present the reconciled design cleanly (use simple numbered/arrow lists for data flow, not heavy box-art or Mermaid):

```markdown
## 🏛️ Architectural Audit: [Feature / Plan Name]

### 1. Plain-English Mental Model & Data Path
1. `[Input / Trigger]` ──▶ `[Component A]` ──▶ `[Component B]` ──▶ `[Output / State]`

### 2. What Changed During Audit (Ping-Pong Diff)
- **Critique:** [What the Auditor pushed back on]
- **Adjustment:** [How the design was simplified or hardened]

### 3. Component Responsibility Matrix
| Component | Scope / Layer | Responsibility | What It Must NOT Do |
| :--- | :--- | :--- | :--- |
| [Component A] | [Layer / Module] | [Primary responsibility] | [Explicit non-responsibilities] |

### 4. Verdict & Open Decisions
- **Verdict:** [Ready to proceed / Needs lead decision on X]
- **Decisions for Lead:** [Clear binary choice(s) with trade-offs — or "None."]
```

## Standalone Boundaries
- **High-signal bullets only:** No essay filler.
- **No implementation or AI-DLC scaffolding:** Do not write code, create `.aidlc/` / `docs/aidlc/` directories, or complain about missing Gate/Bolt artifacts.
