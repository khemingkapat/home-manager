---
name: audit-tests
description: >-
  Standalone test quality & environment compliance auditor. Empirically runs
  target tests against the repo's test environment and spawns an independent
  'pro' model Auditor to verify F.I.R.S.T. principles, AAA structure, spec
  traceability, anti-over-testing, and anti-false-confidence (both
  pre-implementation TDD/Gate C and post-implementation PRs).
---

# Audit Tests Skill (Standalone)

You are performing a two-tier, **read-only** audit of a test suite or test diff:
1. **Empirical Environment & F.I.R.S.T. Runner Checks:** Do the tests actually run in the repository's sanctioned test environment cleanly, fast, independently, and repeatably?
2. **Adversarial Test Quality Audit (`Model: pro`):** Do the tests genuinely prove the specification without false confidence, tautological mocks, brittle internal coupling, or over-testing?

## Inputs

Infer from the active branch, diff, or user prompt:
- Target **test file(s)**, test directory, PR, or commit diff to audit.
- The **spec**, **acceptance criteria**, or **GitHub Issue** the tests are meant to verify (if provided or linked).
- **Mode (auto-inferred):**
  - **Pre-Implementation (TDD / Gate C):** Feature is unbuilt; tests are expected to **fail for the right reason** (missing behavior / contract assertion mismatch — not syntax, import, fixture, or mock-setup crashes).
  - **Post-Implementation (PR / Existing Suite):** Feature is implemented; tests are expected to **pass cleanly**.

---

## Step 1: Project Test Environment Discovery

Before running or judging any test, inspect the repository's test baseline:
- Read `AGENTS.md`, `README.md`, and relevant test configs (`pyproject.toml`, `pytest.ini`, `flake.nix`, `go.mod`, `package.json`, `Makefile`, etc.).
- Identify the sanctioned test runner command, fixture/helper patterns, test directory layout, and isolation rules (e.g., `uv run pytest`, `go test`, `nix develop`, temp dirs, mock boundaries).
- Read the target test file(s) and, if available, the spec/acceptance criteria and public interfaces under test.

---

## Step 2: Empirical Runner Verification

Execute the target tests using the repository's actual runner command to collect empirical receipts:
1. **Environment Compliance:** Runs cleanly via the repo's standard command/toolchain without manual workarounds, hardcoded local paths, or unapproved dependencies.
2. **Fast:** Measure wall-clock duration; flag unexplained sleeps, real network calls, or heavy setup inside unit tests.
3. **Independent:** Run at least one test in isolation (and in reversed/randomized order if the runner supports it, e.g., `--randomly`, `-shuffle=on`) to verify no hidden ordering or shared-state dependency.
4. **Repeatable:** Run the target test command **twice back-to-back** and confirm identical outcomes and a clean working tree (`git status` shows no untracked test leftovers or mutated fixtures).
5. **Failure Signal (Pre-Implementation mode only):** Verify the negative proof fails on a real contract/behavior assertion, not an import error, broken fixture, or misconfigured mock.

---

## Step 3: Adversarial Test Quality Audit (`Model: pro`)

Spawn an independent Auditor subagent using `Model: pro` to ruthlessly review the test file(s), empirical runner receipts, and spec/criteria (if available):

- **Role:** `Principal Test & Verification Auditor`
- **Model:** `pro`
- **Audit Focus (4 Pillars):**
  1. **F.I.R.S.T. & AAA Structure:**
     - **Fast, Independent, Repeatable, Self-Validating** (explicit assertions; no swallowed exceptions, empty assertions, or manual log reading), **Timely**.
     - Clear **Arrange ──▶ Act ──▶ Assert** separation.
  2. **Environment & Isolation Compliance:**
     - Adheres to the repo's test runner, fixtures, and conventions.
     - Uses clean Dependency Injection / boundary mocks rather than hitting real external networks, production databases, wall-clock `now()`, or host-specific paths.
  3. **Anti-False-Confidence & Spec Traceability:**
     - Covers happy path AND negative/failure/boundary cases from the spec/criteria.
     - Tests **observable contracts/outputs**, not private implementation details ("small change breaks big test").
     - Flags **tautological mocks** (mocking the unit under test or asserting only that a mock returned its own stubbed value).
  4. **Right Test Level (Anti-Over-Testing):**
     - Matches the right layer (Unit for pure/isolated logic, Integration for component boundaries, E2E only for critical user flows).
     - Flags slow, brittle, or hard-to-debug tests that inflate maintenance cost without adding real confidence.
- **Important Instruction to Auditor:** Review strictly on test quality, F.I.R.S.T. principles, spec coverage, and repo test conventions. Do **not** flag or warn about missing `.aidlc/` folders, Gate C SHA-256 test manifests, or Bolt Logs—those only apply when explicitly running `/bolt`.

Capture the Auditor's verdict:
- 🟢 **CLEAN:** Tests are F.I.R.S.T.-compliant, env-aligned, and provide genuine verification signal.
- 🟡 **WARNING:** Tests work, but have minor maintainability, clarity, or F.I.R.S.T. smells worth tightening.
- 🔴 **BLOCKING VIOLATION:** False confidence (tautological mocks / missing negative cases), broken negative proof, environment/isolation violation, or flaky/non-independent tests.

---

## Output Format

```markdown
## 🧪 Test Audit: [Target Test File(s) / PR / Unit]

**Mode:** Pre-Implementation (TDD) / Post-Implementation  
**Reference:** [Spec / Issue # / Target files]  
**Empirical Runner Check:** PASS / NEEDS REVISION  
**Test Quality Verdict:** 🟢 CLEAN / 🟡 WARNING / 🔴 BLOCKING VIOLATION

### 1. Empirical Environment & Runner Receipts
| Check | Status | Notes / Receipt |
| :--- | :---: | :--- |
| Repo test environment & runner compliance | ✅ / ❌ | [Command used] |
| Fast (runtime) | ✅ / ❌ | [Measured duration] |
| Independent (isolated / order check) | ✅ / ❌ | |
| Repeatable (2x consecutive + clean tree) | ✅ / ❌ | |
| Signal check (negative proof / clean pass) | ✅ / ❌ | |

### 2. F.I.R.S.T. & Quality Audit (`pro` Model Review)
- **F.I.R.S.T. & AAA Structure:** [Summary]
- **Environment & Isolation:** [Summary]
- **Anti-False-Confidence & Spec Traceability:** [Summary]
- **Test Level & Anti-Over-Testing:** [Summary]

### 3. Findings & Required Fixes
- [Concrete, actionable test improvements — or "None."]

### 4. Verdict & Recommendation
- [Ready to lock / Ready to merge / Required Fixes before locking or merging]
```

## Standalone Boundaries
- **Strictly read-only:** Do **not** edit test files, production code, or repo configs. Report findings and let the user (or `/bolt` Coordinator) decide what to fix.
- **Zero AI-DLC Gate/Bolt coupling:** Do **not** run `lock-tests.py` or `check-gate-d.py`, look for `.aidlc/gate_c_*.manifest`, create `.aidlc/`, or warn about missing Gate C hashes or Bolt Logs.
