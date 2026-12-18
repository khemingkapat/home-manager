# Modular Code Review & Commit-Signing Workflow (Pilot Plan)

> **Status:** Draft / Pre-pilot (revisit after cleaning up `nvim/` config).  
> **Core principle:** Agents write code fast; the human superpower is **reading whole modules and verifying invariants** before spending expensive compute (e.g., Slurm GPU runs).

---

## 1. End-to-End Review & Signing Loop

```text
1. Slice work to 1 atomic module / unit (avoid giant multi-module PRs)
        ──▶ Agent implements + writes focused smoke/invariant tests
        ──▶ Unsigned `git commit` (draft / unverified)

2. Open the FULL module in Neovim (not just a git diff)
        ──▶ Read structure (LSP/Treesitter TOC) + Data-Flow Map (`file:line` jumps)
        ──▶ Challenge edge cases with the agent before running heavy jobs

3. Human Sign-Off Gate
        ──▶ Only when module invariants are verified: `git commit -S` or `git merge --no-ff -S`
        ──▶ Signature means: "Human-read, invariant-checked, safe to run/merge"
```

---

## 2. Commit Signing Policy (Opt-In Only)

Current baseline in `modules/git.nix`:
- `gpg.format = "ssh"` and `user.signingkey = "~/.ssh/id_ed25519.pub"` are already configured.
- `commit.gpgsign` is intentionally **not** enabled (defaults to `false`).

Rules for this workflow:
- **Keep `commit.gpgsign = false`** so coding-agent commits remain unsigned drafts by default.
- **Sign only at the human review boundary:** squash/amend (`git commit -S`) or merge (`git merge --no-ff -S`) after reviewing the module.
- **Optional hard enforcement later:** switch `user.signingkey` to a dedicated passphrase-protected signing key (e.g., `~/.ssh/id_ed25519_signing`, not permanently unlocked in `ssh-agent`) so agents cannot sign silently even if `-S` is passed.

---

## 3. Anti-Lock-In Architecture (3 Swappable Layers)

Avoid nesting one agent harness inside another (e.g., `pi` wrapping `agy`). Keep portability at the **protocol + Markdown** layers instead:

```text
Layer 1: Reading & Review Cockpit (Editor / ADE)
   Neovim + Herdr today  |  Zed or Rex (once Linux client ships)
        │  ACP / LSP / terminal
        ▼
Layer 2: Portable Workflow & Knowledge (0% lock-in)
   AGENTS.md, SKILL.md, unit specs, modular tests, `git commit -S`
        │
        ▼
Layer 3: Swappable Agent Engine
   ├── `agy` / `agy acp`  ──▶ Daily driver (Antigravity quota, subagents, built-in ACP stdio server)
   └── `pi`               ──▶ Open escape hatch (API keys, future homelab local LLMs via vLLM/Ollama)
```

---

## 4. Neovim Modular Review Cockpit (3-Stage Pilot Ladder)

Separate the two views you need during review:
1. **Hierarchical TOC (Modules ──▶ Files ──▶ Functions/Signatures):** 100% deterministic via **LSP + Treesitter** (no custom AST parser needed).
2. **Data-Flow View (`Input ──▶ Transform/State ──▶ Output`):** Hybrid — agent synthesizes semantic data-flow hops anchored to exact `path/to/file:line` references from real code.

Validate one assumption at a time before writing custom plugin code:

### Stage 0 — Zero Plugin Code (Validate Hypothesis)
- Pick **1 real module** (e.g., a single technique in `kv_bench`).
- Have the agent generate a scratch review map with:
  - **Zoomed TOC:** key classes/functions + signatures + `file:line`
  - **Data-Flow Trace:** `Input ──▶ Transform/State ──▶ Output` with `file:line` per hop
- Open the map in a Neovim split; use built-in **`gF`** (jump to `file:line`), LSP `gd`, and `vim.lsp.buf.incoming_calls()` / `outgoing_calls()` to inspect the real code.
- **Success criterion:** Catches real invariant bugs faster than reading diffs.

### Stage 1 — Minimal Existing Neovim Plugins
- Only if Stage 0 works well, add lightweight proven plugins:
  - Live symbol/signature TOC (e.g., `aerial.nvim`)
  - Clean branch diff review (e.g., `diffview.nvim`)
  - Keymaps for built-in LSP call hierarchy (`incoming_calls` / `outgoing_calls`)
- Keep `agy` running alongside Neovim in Herdr.

### Stage 2 — Inline `agy acp` in Neovim (Optional)
- Only if Stages 0–1 prove the layout and prompts, connect Neovim to `agy acp` (via an existing ACP-capable plugin such as `codecompanion.nvim` or a small Lua wrapper) for inline questions on visual selections and one-command Data-Flow Map generation.

---

## 5. Next Steps

1. Audit and clean up the existing `nvim/` configuration.
2. Run a **Stage 0** pilot on one module before adding any new review plugins or changing `modules/git.nix`.
