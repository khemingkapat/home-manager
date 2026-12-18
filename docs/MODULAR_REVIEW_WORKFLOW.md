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
        ──▶ Left: Full module source + `<space>t` (hierarchical tree) / `<space>o`/`<space>O` (fuzzy jump)
        ──▶ Diff (1-pane red/green inline): `<space>dv` (open PR vs `main`, else since last signed commit) or `<space>dV` (`HEAD~1`)
        ──▶ Right: Interactive Agent REPL (`<space>ac` opens `agy` / `pi`; `<space>as` sends `@file#Lstart-Lend`)
        ──▶ Jump back to code in 1 step (`Ctrl+w h`) or enter terminal Normal mode (`<Esc><Esc>`)

3. Human Sign-Off Gate (before pushing / merging on GitHub Web UI)
        ──▶ Sign off on the reviewed agent commit: `git commit --amend -S --no-edit`
            (or stamp a reviewed multi-commit PR: `git commit --allow-empty -S -m "chore: human review sign-off"`)
        ──▶ Signature means: "Human-read, invariant-checked, safe to run/merge"
```

---

## 2. Commit Signing Policy (Opt-In Only)

Current baseline in `modules/git.nix`:
- `gpg.format = "ssh"` and `user.signingkey = "~/.ssh/id_ed25519.pub"` are already configured.
- `commit.gpgsign` is intentionally **not** enabled (defaults to `false`).

Rules for this workflow:
- **Keep `commit.gpgsign = false`** so coding-agent commits remain unsigned drafts by default.
- **Sign only at the human review boundary (before push / GitHub PR merge):** amend the reviewed commit (`git commit --amend -S --no-edit`) or add a signed review stamp (`git commit --allow-empty -S -m "chore: human review sign-off"`). Verify with `git log --show-signature -n 5`.
- **Optional hard enforcement later (Phase 4B):** switch `user.signingkey` to a dedicated passphrase-protected signing key (e.g., `~/.ssh/signing/id_ed25519_signing`, outside top-level `~/.ssh/` so `gcr-ssh-agent` never auto-loads it) so agents cannot sign silently even if `-S` is passed.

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
[ Left: Full Module Code ]   ──(visual + <space>as / <space>am)──▶   [ Right: Agent REPL (<space>ac) ]
 • `<space>t`  Hierarchical tree (`aerial.nvim` float, `<Esc><Esc>` closes)
 • `<space>o` / `<space>O`  Fuzzy file / repo outline (Telescope)
 • `<space>ci` / `<space>co` LSP call hierarchy
 • `<space>dv` / `<space>dV` / `<space>dr` Review checklist (`<Space>` in normal mode to mark `[x]`, `<C-s>` confirm & sign `-S`)
 • `]c` / `[c` / `<space>hp` Jump git hunks & preview old lines inline (no split)
 • `<space>am` / `<space>aS` Queue inline `[review]` comments across files & send numbered batch to `agy`
 • `Ctrl+w h` jumps back here from REPL                   • `<Esc><Esc>` for terminal Normal mode
```

Strict separation of responsibilities:
1. **Hierarchical TOC & Call Graph:** 100% deterministic via **LSP + Treesitter** (`<space>t`, `<space>o`, `<space>O`, `<space>ci`, `<space>co`).
2. **Inline Diff Review (1 pane):** Telescope picks changed files (`<space>dV` / `<space>dv`) and `gitsigns.nvim` highlights hunks inline inside the real code buffer (`]c`, `[c`, `<space>hp`) so `agy` keeps the right half of the screen.
3. **Interactive Agent REPL (`iron.nvim`-style):** Native Neovim `:terminal` right split + `vim.fn.chansend` (`nvim/lua/config/agent_repl.lua`, zero plugins).

---

## 5. Phased Rollout Plan

### Phase 1 — Interactive Agent REPL Bridge (`agent_repl.lua`, zero plugins) ✅
- Shipped `nvim/lua/config/agent_repl.lua`: `<space>ac` toggles `agy` with injected plain-English review prompt, `<space>as` sends `@file#Lstart-Lend`, `Ctrl+w h` jumps straight back to code, `<Esc><Esc>` enters terminal Normal mode.

### Phase 2 — First Real Module Review Pilot (`kv_bench/streamingllm`) ✅
- Validated 2-pane layout on 13" screen, fixed Python/Bash/JSON/TOML/YAML Treesitter parsers + highlight queries, and added filtered Telescope `<space>o`/`<space>O` + LSP call hierarchy `<space>ci`/`<space>co`.

### Phase 3 — Hierarchical Tree & 1-Pane Inline Diff (`aerial.nvim` + `gitsigns.nvim`) ✅
- Added `aerial.nvim` float (`<space>t`, `<Esc><Esc>` close) for indented `Class ──▶ method` structure + Treesitter fallback.
- Added `gitsigns.nvim` + Telescope changed-files picker (`<space>dV`, `<space>dv`, `<space>dr`, `]c`/`[c`, `<space>hp`) for 1-pane inline commit/branch review alongside `agy`.

### Phase 4 — Portable Skill & Optional Hardening (Only if Earned)
- **4A — Portable `/review-map` Skill (Layer 2):** Codify the Data-Flow Map prompt/template into a reusable skill once the format stabilizes in Phases 2–3.
- **4B — Dedicated Signing Key:** Switch `user.signingkey` in `modules/git.nix` to a passphrase-protected `~/.ssh/signing/id_ed25519_signing` (kept in a subdirectory so `gcr-ssh-agent` never auto-loads or caches it).
- **4C — Inline `agy acp` (Optional):** Only if the native terminal REPL ever hits a ceiling that requires structured ACP protocol features.
