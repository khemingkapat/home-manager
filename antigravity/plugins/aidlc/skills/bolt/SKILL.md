---
name: bolt
description: >-
  End-to-end AI-DLC Bolt orchestrator for a unit or work package. Chains
  analyze-gap -> design-spec -> audit-spec -> Gate A+B -> Gate C (test writing
  + audit-tests + SHA-256 test lock in .aidlc/) -> Construction -> Gate D
  (integrity check + verify + unlock) using subagents, Artifacts, and
  ask_question checkpoints. Use ONLY when running a full gated unit lifecycle.
---

# AI-DLC Bolt Orchestrator (Full Gated Lifecycle)

You are the **Bolt Coordinator** running a disciplined, spec-first, test-locked development cycle for a unit (`<unit-name>`).

Stay a **thin, high-signal coordinator** in this main conversation: delegate heavy codebase reading, adversarial auditing, test writing, and implementation to clean-context subagents, and keep the human in control at **Gate A+B**, **Gate C**, and **Gate D** via **Artifacts** + **`ask_question`**.

> **Ownership Boundary:** All Gate checkpoints (`Gate A+B`, `Gate C`, `Gate D`), `.aidlc/gate_c_<unit>.manifest` SHA-256 test locks, `PreToolUse` lock enforcement, and Bolt Log updates belong **exclusively to `/bolt`**—never to the standalone skills when invoked individually.

---

## Core Rules

1. **Repo-Adaptive Context First:**
   - If `docs/aidlc/` already exists in this repo (`PROJECT_CONTEXT.md`, `UNITS.md`, `WORKING_AGREEMENT.md`), read and follow it and store unit specs in `docs/aidlc/units/<unit>.md`.
   - Otherwise, follow the repo's `AGENTS.md` / `README.md` and store the approved spec as an Artifact (do **not** invent a `docs/aidlc/` folder unless requested).
2. **Feature Branch & 4-Step Commit Granularity** (when working in a git repo):
   - Branch: `feat/<unit-name>` (create/switch after strategic decisions are settled).
   - **Commit 1:** Approved unit spec (Gate A+B, if spec is tracked in repo)
   - **Commit 2:** Locked Gate C tests / verification probes
   - **Commit 3:** Production implementation satisfying the locked tests
   - **Commit 4:** Docs / Bolt Log closure (if applicable) and PR creation (Gate D)
3. **3-Strike Anti-Loop Escalation:** If the same failure or approach fails **3 times** without progress—or fixing it requires altering a locked Gate C test—**STOP** and escalate to the user with what you tried, your best hypothesis, and 2–3 options via `ask_question`.
4. **Live Checklist:** Call `update_steps` at the start of the bolt and update it as you cross each phase/gate.

---

## Phase 1: Inception, Spec & Audit (No Production Code Yet)

### 1.1 Empirical Gap Analysis (`analyze-gap`)
1. Following [analyze-gap](../analyze-gap/SKILL.md), run read-only reconnaissance (`research` subagent), present the Plain-English Architectural Briefing + Physical Data Path, and collect the **2–3 Strategic Decisions** via **`ask_question`**.

### 1.2 Draft Unit Spec (`design-spec`)
1. Once decisions are answered, ensure you are on feature branch `feat/<unit-name>` (if in a git repo and not already on a dedicated branch).
2. Following [design-spec](../design-spec/SKILL.md), draft the concrete implementation spec (`Decision`, `Scope`, `Files Allowed to Touch`, `Files NOT to Touch`, objectively testable `Given/When/Then` Acceptance Criteria, `Design Rationale`).
   - Write to `docs/aidlc/units/<unit-name>.md` (`Status: draft`) only if `docs/aidlc/` already exists in the repo; otherwise prepare it as an Artifact.

### 1.3 Adversarial Design Audit (`audit-spec`)
1. Following [audit-spec](../audit-spec/SKILL.md), spawn an independent **`pro` model subagent** (`Principal Platform Architect & Foundation Auditor`)—or 2 parallel `pro` auditors for complex multi-component units—to attack the draft spec for boundary leaks, bloat, stack drift, failure modes, and Gate C falsifiability.
2. Reconcile critiques in 1–2 ping-pong turns and update the spec.

### 1.4 Gate A+B Checkpoint (Spec & Plan Approval)
1. Write a **User-Facing Artifact** (`ArtifactMetadata: { UserFacing: true, RequestFeedback: true }`) containing the reconciled spec + Audit Ping-Pong Diff.
2. Pause with **`ask_question`**:
   - `(Recommended) Approve Gate A+B & proceed to Gate C (write & lock tests)`
   - `Request changes to the spec`
   - `Pause bolt here`
3. On approval:
   - If using `docs/aidlc/units/<unit-name>.md`, set `Status: approved` and create **Commit 1** (spec).
   - **Do NOT write production code yet.**

---

## Phase 2: Gate C — Black-Box Tests, Test Audit & SHA-256 Lock

1. Spawn a fresh **`Test Engineer` subagent** (`self` type, clean context) given **only** the approved spec and public interfaces. Instruct it to:
   - Write automated unit tests and/or verification probes covering the happy path, negative proof (failure/boundary rejection), and integration contract.
   - Run them and capture **negative proof** (confirming tests fail because the feature is unbuilt, not due to syntax/import bugs).
2. **Adversarial Test Audit (`audit-tests`):** Following [audit-tests](../audit-tests/SKILL.md) in **Pre-Implementation mode**, empirically verify environment compliance & F.I.R.S.T. properties and run the independent `pro` Test Auditor.
   - If the verdict is `🔴 BLOCKING VIOLATION` (or has critical warnings), send the findings back to the `Test Engineer` subagent to fix (1–2 ping-pong turns) and re-verify before locking.
3. Lock the audited test files with the plugin's SHA-256 lock script:
   ```bash
   python3 ~/.gemini/config/plugins/aidlc/scripts/lock-tests.py <unit-name> <test-file-1> [test-file-2 ...]
   ```
   This writes `.aidlc/gate_c_<unit-name>.manifest`, activating the `PreToolUse` hook (`guard-locked.py`) that **hard-blocks** any `write_file`/`edit_file` to those files.
4. Write a concise **Gate C Artifact** (locked test paths, negative proof output, and `audit-tests` verdict) and confirm with **`ask_question`**:
   - `(Recommended) Confirm Gate C lock & start Construction`
   - `Unlock & adjust tests` (if chosen, run `lock-tests.py --unlock <unit-name>` and revise)
   - `Pause bolt here`
5. On confirmation:
   - Update spec `Status: tests-locked` (if `docs/aidlc/units/<unit-name>.md` exists) and create **Commit 2** (locked tests).

---

## Phase 3: Construction (Clean-Context Implementation)

1. Spawn a fresh **`Implementer` subagent** (`self` type) given **only**:
   - The approved spec
   - The list of **Files Allowed to Touch**
   - The locked Gate C test command(s) to satisfy
   - The 3-strike escalation rule
   *(Clean context prevents planning bloat, and the `PreToolUse` hook enforces Gate C test immutability automatically.)*
2. Once all locked tests and build/lint checks pass, review the result and create **Commit 3** (production implementation).

---

## Phase 4: Gate D — Integrity Check, Verification & Closure

1. **Bolt Gate C Integrity & Scope Check** (owned by `/bolt`):
   ```bash
   python3 ~/.gemini/config/plugins/aidlc/scripts/check-gate-d.py <unit-name> --allowed <approved-files...>
   ```
   Confirm zero tampered Gate C test files and zero out-of-scope edits.
2. **Empirical Verification & `pro` Audit:** Run the standalone [verify](../verify/SKILL.md) procedure (build/lint/tests receipts + `pro` Result Auditor verdict).
3. Write a **Gate D Summary Artifact** (`UserFacing: true, RequestFeedback: true`) combining:
   - Before & After plain-English summary + diff footprint
   - Gate C SHA-256 test integrity + scope check receipts (`check-gate-d.py`)
   - Build/lint/test receipts + `pro` Auditor verdict (🟢 CLEAN / 🟡 WARNING / 🔴 BLOCKING)
4. Confirm via **`ask_question`**:
   - `(Recommended) Accept Gate D, unlock manifest, commit closure & open PR`
   - `Accept Gate D, unlock manifest & commit locally (no push/PR yet)`
   - `Request fixes before acceptance`
5. On acceptance:
   - Run `python3 ~/.gemini/config/plugins/aidlc/scripts/lock-tests.py --unlock <unit-name>` (removes the manifest and auto-removes `.aidlc/` if empty).
   - If `docs/aidlc/` exists, update unit spec `Status: done` / Bolt Log / `UNITS.md` and create **Commit 4**.
   - Only if PR was explicitly requested, push `feat/<unit-name>` and run `gh pr create`.
