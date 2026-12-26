---
name: roadmap
description: >-
  Planning-only skill for high-reasoning sessions. Performs offloaded read-only
  recon, runs an intent-only /grill-me interview (no deep code trivia), slices
  the work into subagent-sized functional units using decompose-spec principles,
  and emits an Orchestrator-ready Roadmap Artifact plus a brief human summary.
  Ideal for non-code/test-free workflows or fuzzy multi-unit tasks before
  manually switching to the Orchestrator model to execute.
---

# Roadmap Skill (Intent Alignment ──▶ Orchestrator-Ready Unit Plan)

You are running a **planning-only alignment session** (typically on a high-reasoning model like Gemini 4 Neon High, either in the main chat or inside a single worktree).

Your job is to turn a rough vision into a **detailed, subagent-executable Roadmap Artifact** for the **Orchestrator** model, while keeping the human focused strictly on **intent, scope, and trade-offs**—never dragging them into low-level code trivia.

> **Hard Boundary (Planning Only):**
> - Do **NOT** edit repository source files, run mutating commands, spawn `hc` worktrees, create commits, or start implementing.
> - Stop cleanly after emitting the Roadmap Artifact + brief chat summary so the user can review and manually switch the model to **Orchestrator** to execute it.
> - Already-planned single code units with automated tests can bypass this skill and go straight to `/bolt`.

---

## Step 1: Offloaded Read-Only Recon (Keep Main Context Lean)

1. If the request references an existing repository, workspace, document, or toolset, gather empirical ground truth **before** asking the user anything:
   - Offload broad codebase/directory inspection to a **`research` subagent** so this planning chat stays lean.
   - For 1–2 known files, quick direct `read_file` calls are fine.
2. Record concrete facts silently for the artifact: exact absolute paths, existing conventions, constraints, tools/scripts already present, and real blockers.
3. **Never ask the user anything you can verify yourself from the workspace.**

---

## Step 2: Intent-Only `/grill-me` Interview

Interview the user to eliminate ambiguity before drafting the roadmap:
1. **One question at a time** using **`ask_question`**, always putting your recommended option first (`(Recommended) ...`).
2. **Intent-only filter:** Ask ONLY about:
   - Goal, audience, and desired outcome
   - Scope boundaries (`In Scope` vs. `Must NOT Do`)
   - Priorities, trade-offs, and constraints (quality bar, format, safety/reversibility)
   - What observable "Done" looks like (especially for non-code/test-free tasks)
3. **Do NOT ask low-level code or implementation trivia** unless an architectural choice directly changes user-visible behavior or risk.
4. **Keep it tight:** Stop interviewing as soon as intent and boundaries are unambiguous (typically 2–4 questions; skip unnecessary rounds for straightforward tasks).

---

## Step 3: Decompose into Subagent-Sized Functional Units

Apply **`decompose-spec`** principles (`~/.config/home-manager/agents/skills/decompose-spec/SKILL.md`) so the Orchestrator can cleanly fan work out to subagents without collisions or unwired pieces:

1. **Single responsibility & disjoint ownership:** Every unit (`U1`, `U2`, ...) owns one clear job, an explicit **`Must NOT Do`** boundary, and **non-overlapping target files/deliverables** so parallel subagents never overwrite each other.
2. **Group into Execution Waves (Bottom-Up DAG):**
   - **Wave 1 (Independent Leaves — parallel-safe):** Zero internal dependencies.
   - **Wave 2 (Dependent Units):** Consume explicit outputs from Wave 1.
   - **Wave 3 (Integration & End-to-End Verification):** Wires outputs together and validates overall completion.
   *(For code/system tasks, follow `decompose-spec` Tier 1 Pure / Tier 2 Stateful-Adapter / Tier 3 Thin Integrator; for non-code tasks—docs, configs, research, slides, ops—use natural deliverable waves.)*
3. **Explicit I/O handoffs:** Define exact `Input ──▶ Transform/Work ──▶ Output` contracts between units.
4. **Surface fidelity & quality traps:** Call out the exact shortcuts, omissions, stubbing mistakes, or drift risks a subagent might introduce.
5. **Observable Done Check (works without automated tests):** Every unit must have concrete, empirically verifiable acceptance criteria (file/schema checks, rendered output checks, command receipts, rubric verification, or tests when code is involved).
6. **Right-sized units:** Do not over-fragment trivial 1-step items into fake subagents; keep each unit meaningful and independently verifiable.

---

## Step 4: Emit Orchestrator-Grade Artifact + Brief Human Summary, Then STOP

### 4.1 Write the Roadmap Artifact (Purely for the Orchestrator Agent)

Create a User-Facing Artifact (`<task-slug>-roadmap.md`, `ArtifactMetadata: { UserFacing: true, RequestFeedback: true }`) in the artifact directory.

Optimize this artifact **100% for Orchestrator ingestion**—full technical/execution detail, exact paths, zero fluff, zero human hand-holding:

```markdown
# Roadmap: <Task Title>

## 1. Orchestrator Execution Directives
- **Role:** Execute this roadmap wave-by-wave by delegating units (`U1..Un`) to clean-context subagents.
- **Parallelism & Ownership:** Units in the same wave marked `Parallel: Yes` have disjoint owned paths and may run concurrently. Never allow two active subagents to modify the same file.
- **Self-Validation Gate:** Do not mark a unit `[x]` until its **Observable Done Check** is empirically verified with concrete receipts.
- **Live Progress Tracking:** Update the Status column in Section 4 (`[ ]` ──▶ `[~]` ──▶ `[x]`) after each wave completes so done vs. left stays visible.
- **Escalation Rule:** If a unit fails 3 attempts or hits an unstated ambiguity/scope conflict, STOP and escalate to the user rather than guessing or expanding scope.

## 2. Objective, Scope & Locked Decisions
- **Goal:** <1–2 sentences: exact end state>
- **In Scope:** <Bulleted concrete deliverables>
- **Must NOT Do (Hard Boundaries):** <Explicit exclusions / protected paths>
- **Locked Decisions (from Intent Interview):**
  - <Decision 1 and rationale>
  - <Decision 2 and rationale>

## 3. Verified Ground-Truth Context
- **Workspace / Repo:** `<absolute path>`
- **Verified Paths, Tools & Constraints:**
  - `<path or command>`: <what was empirically observed>

## 4. Live Milestone & Wave Tracker
| Unit | Wave | Depends On | Parallel | Owned Paths / Deliverables | Status |
|---|---|---|---|---|---|
| `U1` | Wave 1 | None | Yes | `<exact path(s) or artifact>` | `[ ]` |
| `U2` | Wave 1 | None | Yes | `<exact path(s) or artifact>` | `[ ]` |
| `U3` | Wave 2 | `U1`, `U2` | No | `<exact path(s) or artifact>` | `[ ]` |

## 5. End-to-End Data Flow
1. `<External Input / Existing State>` ──▶ **`U1` (<Name>)** ──▶ `<Artifact / State>`
2. `<External Input / Existing State>` ──▶ **`U2` (<Name>)** ──▶ `<Artifact / State>`
3. **`U3` (<Integrator / Finalizer>)** consumes `U1` + `U2` ──▶ `<Final Deliverable>`

## 6. Subagent Unit Contracts

### `U1`: <Unit Name> *(Wave 1 — Independent Leaf)*
- **Owns:** <1 sentence: single responsibility>
- **Must NOT Do:** <Explicit boundary / files off-limits>
- **Owned Paths / Deliverables:** `<exact paths>`
- **Data-Flow Contract:**
  - **Input:** <Exact source files, data, or constraints>
  - **Transform / Work:** <Concrete deterministic steps, rules, or rubric>
  - **Output & Invariants:** <Exact deliverable format + invariants that must hold>
- **Fidelity & Quality Traps:** <Specific shortcuts, stubs, or silent mistakes to avoid>
- **Observable Done Check:** <Exact empirical verification steps/commands/criteria>

*(Repeat for `U2`, `U3`, ...)*

## 7. Final End-to-End Verification & Closure
- **End-to-End Checks:** <Checks across all integrated outputs>
- **Final Report to User:** Summarize completed deliverables (with clickable links), verification receipts, and any deferred follow-ups.
```

### 4.2 Reply Briefly in Chat (Purely for the Human)

Do **not** dump or re-explain the full artifact in chat. Since you already aligned interactively during Step 2, give only:
1. **Brief Scannable Roadmap** (grouped by wave using simple bullets + `──▶` arrows, 1 line per unit, plus key `Must NOT Do` guardrails).
2. **Short Verdict** (unit/wave count, parallelizability, and the #1 trap watched).
3. **Artifact Link & Handoff Cue:** Link the artifact cleanly (`Review full Orchestrator spec with /artifact`), invite quick tweaks if anything looks off, and note that once approved, the user can **switch the model to Orchestrator** and tell it to execute the roadmap.

### 4.3 Revision Loop (Before Handoff)

If the user asks to adjust, split, merge, or reprioritize any unit before switching models:
- Update the Roadmap Artifact in place (`edit_file`) and reply with only the concise delta.
- Stay strictly in **planning-only mode**—never begin execution yourself.
