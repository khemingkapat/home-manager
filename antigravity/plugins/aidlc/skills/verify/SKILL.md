---
name: verify
description: >-
  Standalone empirical verification and architectural result audit for a PR,
  branch, or git diff. Checks functional build/lint/test receipts, scope
  boundaries, and spawns an independent 'pro' model subagent to audit code
  quality and architectural integrity.
---

# Verify Skill (Standalone PR & Implementation Audit)

You are performing a two-tier empirical review of an implementation:
1. **Functional & Scope QA:** Do the build, lint, tests, acceptance criteria, and scope boundaries pass with real execution receipts?
2. **Architectural Result Audit (`Model: pro`):** Did the implementation introduce silent bloat, boundary leaks, runtime hacks, or technical debt?

## Inputs

Infer from the active branch or user prompt:
- A **PR number**, branch name, commit range, or working-tree diff to verify.
- The **spec**, **GitHub Issue**, or acceptance criteria for the change (if provided or linked).

---

## Step 1: Inspect the Changes & Criteria

1. Gather the target criteria from the user prompt, linked GitHub Issue (`gh pr view <number>`), or spec artifact/file if one exists.
2. Inspect the full diff (`gh pr diff <number>`, `git diff <base>...<head>`, or `git status` + `git diff`) to list all modified/added/deleted files.

---

## Step 2: Functional Verification (Empirical Receipts)

Run the repository's actual build, lint, and test commands (per `AGENTS.md` / `README.md` / project stack):
```bash
# Examples — adapt to repo stack:
# uv run python -m unittest discover tests | pytest | go test -v ./... | ruff check .
```
Confirm every functional acceptance criterion (including negative/boundary cases) passes with real command output—never claim pass without empirical receipts.

---

## Step 3: Scope & Invariant Check

Verify the diff stays clean and within intent:
- Compare changed files against **"Files Allowed to Touch"** / **"Files NOT to Touch"** (if a spec exists) or the stated task scope.
- Check for untracked scratch/data files, debug leftovers, or violations of repo-specific invariants declared in `AGENTS.md`.

---

## Step 4: Architectural Result Audit (`Model: pro`)

Spawn an independent Auditor subagent using `Model: pro` to review the full diff against the repository's architecture and standards:

- **Role:** `Principal Systems Integrator & Result Auditor`
- **Model:** `pro`
- **Audit Focus:**
  1. **Boundary Integrity:** Did the code cross architectural boundaries or leak concerns across layers?
  2. **Hidden Bloat & Runtime Hacks:** Did the changes introduce unapproved dependencies, brittle hacks, dead code, or redundant wrappers?
  3. **Architectural Drift:** Does the implementation contradict established project conventions or create hidden maintenance debt?
- **Important Instruction to Auditor:** Review the implementation strictly on its code, tests, scope, and repo standards. Do **not** flag or warn about missing `.aidlc/` folders, Gate C SHA-256 test manifests, or Bolt Logs—those only apply when explicitly running `/bolt`.

Capture the Auditor's verdict:
- 🟢 **CLEAN:** Adheres strictly to system architecture and boundaries.
- 🟡 **WARNING:** Works functionally, but introduces minor architectural debt worth addressing.
- 🔴 **BLOCKING VIOLATION:** Violates core boundaries (security leak, broken contract, unapproved coupling, or severe bloat).

---

## Output Format

```markdown
## 🔍 Verification & Audit: [PR # / Branch / Change Summary]

**Reference:** [Issue # / Spec / Prompt scope]  
**Functional Verdict:** PASS / NEEDS REVISION  
**Architectural Verdict:** 🟢 CLEAN / 🟡 WARNING / 🔴 BLOCKING VIOLATION

### 1. Before & After Summary
- **Before:** [What the system did or lacked]
- **After:** [What physically happens now]
- **Code Footprint:** [X files changed, +Y / -Z]

### 2. Functional & Scope QA
| Criterion | Status | Notes / Receipt |
| :--- | :---: | :--- |
| Build & lint clean | ✅ / ❌ | |
| Automated tests & edge cases pass | ✅ / ❌ | |
| Scope & repo invariants respected | ✅ / ❌ | [list any out-of-scope edits] |
| [Specific acceptance criteria] | ✅ / ❌ | |

### 3. Architectural Result Audit (`pro` Model Review)
- **Verdict:** [🟢 CLEAN / 🟡 WARNING / 🔴 BLOCKING VIOLATION]
- **Auditor Findings:**
  - **Boundary Checks:** [Summary]
  - **Bloat & Dependencies:** [Summary]
  - **Architectural Debt:** [Specific items or None]

### 4. Verdict & Recommendation
- [Accept / Ready for Push or PR / Required Fixes]
```

## Standalone Boundaries
- **Zero AI-DLC Gate/Bolt coupling:** Do **not** run `check-gate-d.py`, look for `.aidlc/gate_c_*.manifest`, create `.aidlc/`, or warn about missing Gate C hashes or Bolt Logs. Gate C/D lock enforcement belongs strictly to `/bolt`.
