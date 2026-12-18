# Modular Code Review & Commit-Signing Workflow (Pilot Plan)

> **Status:** Ready to pilot (`nvim/` cleaned and sanitized).  
> **Core principle:** Agents write code fast; the human superpower is **reading whole modules and verifying invariants** before spending expensive compute (e.g., Slurm GPU runs).

---

## 1. End-to-End Review & Signing Loop

```text
1. Slice work to 1 atomic module / unit (avoid giant multi-module PRs)
        ──▶ Agent implements + writes focused smoke/invariant tests
        ──▶ Unsigned `git commit` (draft / unverified)

2. Open the FULL module in the 3-Pane Neovim Cockpit (inside Herdr)
        ──▶ Left (Toggle): LSP/Treesitter TOC  |  Agent Data-Flow Map (`file:line` jumps)
        ──▶ Center: Full module source (read invariants, definitions, call hierarchy)
        ──▶ Right: Interactive Agent REPL (`agy` / `pi` via `chansend` on visual selection)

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
- **Optional hard enforcement later (Phase 4A):** switch `user.signingkey` to a dedicated passphrase-protected signing key (e.g., `~/.ssh/id_ed25519_signing`, not permanently unlocked in `ssh-agent`) so agents cannot sign silently even if `-S` is passed.

---

## 3. Anti-Lock-In Architecture (3 Swappable Layers)

Avoid nesting one agent harness inside another (e.g., `pi` wrapping `agy`). Keep portability at the **terminal + Markdown** layers instead:

```text
Layer 1: Reading & Review Cockpit (Editor / ADE)
   Herdr (outer session/worktree manager) + Neovim 3-pane cockpit today
   |  Zed or Rex (once Linux client ships)
        │  Native terminal (`chansend`) / LSP
        ▼
Layer 2: Portable Workflow & Knowledge (0% lock-in)
   AGENTS.md, SKILL.md, unit specs, Data-Flow Maps, modular tests, `git commit -S`
        │
        ▼
Layer 3: Swappable Agent Engine (runs in right-pane REPL)
   ├── `agy`              ──▶ Daily driver (Antigravity quota, subagents)
   └── `pi`               ──▶ Open escape hatch (API keys, future homelab local LLMs via vLLM/Ollama)
```

---

## 4. Neovim 3-Pane Modular Review Cockpit

```text
[ Left: Nav (Toggle) ]   ──(Enter / gF)──▶   [ Center: Full Module Code ]   ──(visual + send)──▶   [ Right: Agent REPL ]
 • LSP/TS TOC (100% deterministic)            • Ground-truth source code                             • `agy` or `pi` TUI
 • Data-Flow Map (agent-synthesized)          • Invariants, defs, callers                            • Q&A on exact lines
```

Strict separation of responsibilities:
1. **Hierarchical TOC (Modules ──▶ Files ──▶ Functions/Signatures):** 100% deterministic via **LSP + Treesitter** (zero LLM involvement; cannot hallucinate symbols or line numbers).
2. **Data-Flow Map (`Input ──▶ Transform/State ──▶ Output`):** Agent-synthesized semantic hops anchored to exact `path/to/file:line` references, verified by jumping into real code (`gF`).
3. **Interactive Agent REPL (`iron.nvim`-style):** Native Neovim `:terminal` right split + `vim.fn.chansend` (~40 lines of Lua, zero plugins). Highlight any code block in the Center pane ──▶ send `@relative/path:Lstart-Lend` into the right-pane prompt (without auto-submitting Enter) ──▶ type your review question directly.

---

## 5. Phased Rollout Plan

### Phase 1 — Interactive Agent REPL Bridge (`agent_repl.lua`, zero plugins)
- Add `nvim/lua/config/agent_repl.lua` (~40 lines of native Lua):
  - `<space>ac`: open/toggle `agy` (configurable command, so `pi` works too) in a right vertical `:terminal` split.
  - `<space>as` (visual mode): send `@relative/path:Lstart-Lend` into the REPL input without pressing Enter and focus the pane.
- **Exit criterion:** Empirically verify inside Herdr + Neovim that `agy` TUI receives `chansend` cleanly and feels natural for live Q&A on selected lines.

### Phase 2 — First Real Module Review Pilot (Zero Review Plugins)
- Pick **1 real module** (e.g., a single technique in `kv_bench` or another active repo).
- Review end-to-end using:
  - **Left (deterministic TOC):** existing `:Telescope lsp_document_symbols`, `:Telescope lsp_workspace_symbols`, and `:lua vim.lsp.buf.incoming_calls()` / `outgoing_calls()`.
  - **Left (Data-Flow Map):** agent-generated scratch map (`Input ──▶ Transform/State ──▶ Output` with `file:line` jumps via `gF`).
  - **Center:** full module code.
  - **Right:** `agent_repl.lua` (`<space>ac` / `<space>as`) to interrogate edge cases.
- Complete 1 human sign-off commit (`git commit -S`) using existing SSH signing in `modules/git.nix`.
- **Exit criterion:** Confirms the loop catches invariant bugs faster than diff review and identifies exact Left-pane friction.

### Phase 3 — Left-Pane Polish (Minimal Proven Neovim Plugins)
- Only after Phase 2 validates the loop, add lightweight plugins + keymaps under `nvim/lua/config/plugins/`:
  - Persistent live LSP/Treesitter TOC sidebar (`aerial.nvim`).
  - Branch/commit diff review (`diffview.nvim`).
  - Dedicated keymaps for LSP call hierarchy (`incoming_calls` / `outgoing_calls`) in `nvim/lua/config/plugins/lsp.lua`.
- **Exit criterion:** Seamless keyboard toggle between live TOC, Data-Flow Map, diff view, and full-module reading.

### Phase 4 — Portable Skill & Optional Hardening (Only if Earned)
- **4A — Portable `/review-map` Skill (Layer 2):** Codify the Data-Flow Map prompt/template into a reusable skill once the format stabilizes in Phases 2–3.
- **4B — Dedicated Signing Key:** Switch `user.signingkey` in `modules/git.nix` to a passphrase-protected `~/.ssh/id_ed25519_signing` (not permanently unlocked in `ssh-agent`).
- **4C — Inline `agy acp` (Optional):** Only if the native terminal REPL ever hits a ceiling that requires structured ACP protocol features.
