---
name: decompose-spec
description: >-
  Distills a complex, monolithic source (a paper review, research paper, RFC,
  proposal, or multi-component feature) into atomic, single-responsibility
  functional units with strict Input -> Transform -> Output contracts, a
  bottom-up dependency DAG, fidelity traps, and isolated test strategies before
  writing per-unit specs or code.
---

# Decompose Spec Skill (Component Distillation)

Research papers, RFCs, and large feature proposals describe many intertwined mechanisms at once. Implementing them as a single monolith causes unwired buffers, stubbed counters, and subtle fidelity drift.

Use this skill to **slice any complex system into atomic, single-responsibility functional units** so each unit can be audited (`/audit-spec`), specified (`/design-spec`), built (or `/bolt`-locked), and verified (`/verify`) independently before wiring everything together.

---

## Inputs

- Any multi-component source: a `/paper-review` output, raw paper/doc, architectural RFC, thesis proposal, or complex feature description.
- Optionally: existing repository interfaces/constraints (`AGENTS.md`, harness base classes, runtime boundaries).

---

## Step 1: Extract Tangled Mechanisms (Read-Only)

1. Read the source material (and any target repo interfaces if integrating into an existing codebase).
2. List every distinct concern bundled in the source (for example: parsing/chunking, scoring/policy, compression/encoding, memory/state store, I/O transport, orchestration/wiring, telemetry).
3. Flag any ambiguities or unstated assumptions in the source rather than silently inventing behavior.

---

## Step 2: Apply the Single-Responsibility Split Rules

Slice the mechanisms into functional units (`U1`, `U2`, ...) following 4 strict rules:
1. **One functional job per unit:** Each unit should have a single reason to change and an explicit **"Must NOT Do"** boundary.
2. **Isolatable & testable alone:** Every unit must be verifiable with synthetic inputs/mocks without booting the whole system.
3. **Separate pure logic from stateful/runtime wiring:**
   - **Tier 1 (Pure Leaves):** Stateless math, scoring, encoding/decoding, validators, data structures (zero external I/O).
   - **Tier 2 (Stateful / Adapters):** Buffers, caches, storage/network adapters, framework hooks depending on Tier 1.
   - **Tier 3 (Thin Integrator):** Wires Tier 1 + Tier 2 together end-to-end (contains minimal logic of its own).
4. **Surface fidelity traps early:** For each unit, call out the exact shortcut or stubbing mistake an implementer might make (e.g., hardcoded `0` metrics, unwired buffers, silent fallback to identity/no-op, mismatched tensor/data shapes).

---

## Step 3: Output the Component Decomposition Blueprint

Present the blueprint cleanly in chat (or as a User-Facing Artifact for large 5+ unit systems). Use simple numbered/bulleted lists with `──▶` arrows for data flow (no heavy box-art or CLI Mermaid).

```markdown
## 🧩 Component Decomposition: [System / Paper / Feature Name]

**Source:** [Paper review path / RFC / Prompt]<br>
**Total Units:** [N] ([X] pure leaves, [Y] stateful/adapters, [Z] integrator)

### 1. End-to-End Data Flow
1. `[External Input]` ──▶ **`U1` ([Name])** ──▶ `[Intermediate Artifact / State]`
2. `[Intermediate Artifact]` ──▶ **`U2` ([Name])** ──▶ `[Transformed State]`
3. **`U3` ([Integrator])** wires `U1` + `U2` ──▶ `[Final Output / Telemetry]`

### 2. Dependency DAG & Bottom-Up Build Order
- **Tier 1 (Build & verify first — no internal deps):** `U1`, `U2`
- **Tier 2 (Depends on Tier 1):** `U3` (depends on `U1`, `U2`)
- **Tier 3 (End-to-end wiring):** `U4` (depends on `U3`)

### 3. Functional Unit Contracts

#### `U1`: [Unit Name] *(Tier 1 — Pure)*
- **Owns:** [1 sentence: exact single responsibility]
- **Must NOT Do:** [Explicit non-responsibilities]
- **Data-Flow Contract:**
  - `Input:` [Exact types, shapes, or schemas]
  - `Transform / State:` [Exact deterministic rule or state transition]
  - `Output & Invariants:` [Exact return contract + invariants that must always hold]
- **Fidelity / Stubbing Traps:** [What naive implementations tend to fake, skip, or silently break]
- **Isolated Verification:** [1 happy-path test + 1 negative/boundary rejection test runnable in isolation]

*(Repeat for `U2`, `U3`, ...)*

### 4. Ambiguities, Cross-Cutting & Deferred Scope
- **Source Gaps / Questions for Lead:** [Any underspecified details from the paper/RFC — or "None."]
- **Explicitly Deferred (Not in v1):** [Out-of-scope features]

### 5. Recommended Next Step
1. Optionally run **`/audit-spec`** on this decomposition to stress-test unit boundaries before building.
2. Build bottom-up one unit at a time: **`/design-spec`** (`U1`) ──▶ **`/audit-spec`** ──▶ Implement (or **`/bolt`**) ──▶ **`/verify`**.
```

---

## Boundaries

- **No production code and no repo scaffolding:** Do **not** edit source code, create `.aidlc/` directories, or jump straight into implementation.
- **Keep units right-sized:** Do not over-fragment trivial 10-line helpers into separate units; each unit should represent a meaningful, independently verifiable functional boundary.
