---
name: paper-review
description: >-
  Produces implementation-grade, Two-Layer reviews of research papers,
  whitepapers, or technical articles from local PDFs or URLs/arXiv. Combines a
  plain-English intuition/data-flow top half with an exact technical/math bottom
  half, verifies human notes against primary ground truth, and fans out batches
  to subagents.
---

# Paper Review Skill (General Two-Layer Method)

Use this skill to review, ingest, summarize, or compare research papers or technical articles in any repository.

> **Global vs. Repo-Local Boundary:** This skill owns the universal Two-Layer review method, PDF ground-truth verification, and subagent fan-out. If the current repository defines a domain rubric (e.g., hardware caps, evaluation axes, or output folders in `AGENTS.md` or a repo-local skill), apply that rubric in **Section 5**.

---

## Step 1: Ground-Truth Source Ingestion

1. **Read Primary Source First:**
   - Check local `papers/` (or the user-specified path) before falling back to arXiv/web.
   - **PDF tool rule:** When calling `read_file` on a `.pdf`, omit `StartLine` and `EndLine` (binary files read in full).
   - Treat the primary paper PDF as **ground truth** for algorithms, equations, diagrams, and empirical numbers.
2. **Verify Human Notes (Never Trust Blindly):**
   - If the repo has rough skimming notes (e.g., `manual_reviews.md` or user bullet notes), cross-check every claim against the PDF. Preserve good brainstorming ideas and gently clarify or correct misunderstandings using ground truth.
3. **Optional Codebase Cross-Check:**
   - If the paper links an official GitHub repo and implementation details are ambiguous, verify against the official code.
4. **Zero-Hallucination Rule:**
   - Never guess or interpolate missing metrics. If the paper omits a metric (e.g., tail latency, memory overhead, ablation), explicitly write `Not reported in paper`.

---

## Step 2: Two-Layer Review Structure

Keep the **Top Half** completely free of raw LaTeX and unexplained jargon; put exact formulas and numbers in the **Bottom Half**. Use simple numbered/bulleted lists with `──▶` arrows for flows.

```markdown
# [Short Name]: [Full Paper Title]

## 0. Plain-English TL;DR (Zero Jargon / Zero Math)
- **The Core Problem:** [2–3 plain sentences explaining what breaks in existing systems.]
- **How It Works (Data Flow in Plain Words):**
  1. `[Input / Setup]` ──▶ [What happens first, translating any fancy paper terms into everyday language]
  2. `[Core Mechanism / Storage]` ──▶ [Where data lives and how it is transformed]
  3. `[Runtime / Output]` ──▶ [How the result is produced at execution time]
- **Bottom-Line Trade-off:**
  - **What You Gain:** [Concrete speedup, memory savings, or accuracy win]
  - **What You Pay:** [Compute overhead, approximation error, extra dependencies, or constraints]

## 1. Key Takeaways & Reusable Ideas
- **Tricks Worth Stealing:** [2–4 concrete ideas/mechanisms reusable in our own designs]
- **Blind Spots & Assumptions:** [Hardware, dataset, or scale assumptions the authors relied on]
- **Verification of Human Notes:** [If notes existed: what matched vs. what the PDF clarified — or "N/A"]

---

## 2. Metadata & Provenance
- **Authors / Venue / Year:** [e.g., NeurIPS 2025 / arXiv:XXXX.XXXXX]
- **Official Codebase:** [URL or "None"]
- **Baseline Stack & Hardware Tested:** [Frameworks, models, GPUs/CPUs used in the paper]

## 3. Under the Hood (Technical & Algorithmic Reference)
- **Data Structures & State:** [Exact buffers, indices, caches, or tables introduced]
- **Algorithm & Equations:**
  - Write key formulas in LaTeX, and **immediately below each formula add a 1–2 line plain-English translation of every symbol and what the formula computes**.
- **Execution Cadence & Complexity:** [Offline vs. per-step/per-batch; time/memory/I/O overheads]

## 4. Real Numbers from the Paper
- **Efficiency / Resource Metrics:** [Exact numbers + model/scale context, or `Not reported in paper`]
- **Speed / Latency Metrics:** [Throughput, mean vs. tail latency, or `Not reported in paper`]
- **Quality / Accuracy Metrics:** [Exact benchmark scores & baselines, or `Not reported in paper`]

## 5. Project-Specific Fit (Optional)
- [Apply any domain rubric from the current repo's `AGENTS.md`, or omit if standalone.]
```

---

## Step 3: Batch Fan-Out & Pipeline Handoff

- **Multiple papers:** When asked to review 2+ papers at once, spawn 1 read-only subagent per paper so the main conversation context stays clean, then present a concise comparison table + Verdict.
- **Next step (Implementation):** Research papers bundle multiple mechanisms together. Before implementing a reviewed paper, pass this review into **`/decompose-spec`** to slice it into single-responsibility functional units, then run **`/audit-spec`** and build/verify one unit at a time.
