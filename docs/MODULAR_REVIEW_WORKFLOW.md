# Modular Code Review & Commit-Signing Workflow (Pilot Plan)

> **Status:** Active pilot (Phase 1 shipped; Phase 2 in progress on `kv_bench/streamingllm`).  
> **Core principle:** Agents write code fast; the human superpower is **reading whole modules and verifying invariants** before spending expensive compute (e.g., Slurm GPU runs).

---

## 1. End-to-End Review & Signing Loop

```text
1. Slice work to 1 atomic module / unit (avoid giant multi-module PRs)
        ──▶ Agent implements + writes focused smoke/invariant tests
        ──▶ Unsigned `git commit` (draft / unverified)

2. Open the FULL module in the 2-Pane Neovim Cockpit (inside Herdr)
        ──▶ Left: Full module source + on-demand TOC overlay (`<space>o`, LSP/Treesitter)
        ──▶ Right: Interactive Agent REPL (`<space>ac` opens `agy` / `pi`; `<space>as` sends `@file#Lstart-Lend`)
        ──▶ Jump back to code in 1 step (`Ctrl+w h`) or enter terminal Normal mode (`<Esc><Esc>`)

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

## 4. Neovim 2-Pane Modular Review Cockpit

*(Pilot finding on 13" laptop: 3 vertical panes crushes code to ~5 columns — 2 panes max + on-demand overlays is the real sweet spot.)*

```text
[ Left: Full Module Code ]   ──(visual + <space>as)──▶   [ Right: Agent REPL (<space>ac) ]
 • `<space>o`  LSP symbol TOC overlay (zero-LLM)          • `agy` (or `pi`) TUI
 • `<space>ci` / `<space>co` LSP call hierarchy           • Plain-English Q&A on exact lines
 • `Ctrl+w h` jumps back here from REPL                   • `<Esc><Esc>` for terminal Normal mode
```

Strict separation of responsibilities:
1. **Hierarchical TOC & Call Graph:** 100% deterministic via **LSP + Treesitter** (zero LLM involvement; opens with `<space>o` inside Neovim).
2. **Data-Flow Explanation (`Input ──▶ Transform/State ──▶ Output`):** Ask `agy` in the right pane directly (or open a scratch Data-Flow Map in the left pane and jump via `gF`).
3. **Interactive Agent REPL (`iron.nvim`-style):** Native Neovim `:terminal` right split + `vim.fn.chansend` (`nvim/lua/config/agent_repl.lua`, zero plugins).

---

## 5. Phased Rollout Plan

### Phase 1 — Interactive Agent REPL Bridge (`agent_repl.lua`, zero plugins) ✅
- Shipped `nvim/lua/config/agent_repl.lua`: `<space>ac` toggles `agy` with injected plain-English review prompt, `<space>as` sends `@file#Lstart-Lend`, `Ctrl+w h` jumps straight back to code, `<Esc><Esc>` enters terminal Normal mode.

### Phase 2 — First Real Module Review Pilot (`kv_bench/streamingllm`, zero new plugins) 🔄
- Pilot the 2-pane loop using only existing plugins:
  - **TOC:** `<space>o` (`Telescope lsp_document_symbols`) + `<space>ci`/`<space>co` (LSP call hierarchy).
  - **REPL:** `<space>ac` / `<space>as` on `src/techniques/streamingllm.py` and `src/techniques/streaming_cache.py`.
  - **Sign-off:** 1 opt-in `git commit -S` using existing SSH signing in `modules/git.nix`.
- **Exit criterion:** Determine whether flat Telescope symbols (`<space>o`) are sufficient or whether an indented tree (`aerial.nvim`) is genuinely needed.

### Phase 3 — Optional Neovim Upgrades (Only if Phase 2 Proves the Need)
- Indented LSP/Treesitter tree overlay (`aerial.nvim` in float mode) — only if Telescope's flat list falls short or Treesitter fallback is needed.
- Branch/commit diff review (`diffview.nvim`).

### Phase 4 — Portable Skill & Optional Hardening (Only if Earned)
- **4A — Portable `/review-map` Skill (Layer 2):** Codify the Data-Flow Map prompt/template into a reusable skill once the format stabilizes in Phases 2–3.
- **4B — Dedicated Signing Key:** Switch `user.signingkey` in `modules/git.nix` to a passphrase-protected `~/.ssh/id_ed25519_signing` (not permanently unlocked in `ssh-agent`).
- **4C — Inline `agy acp` (Optional):** Only if the native terminal REPL ever hits a ceiling that requires structured ACP protocol features.
