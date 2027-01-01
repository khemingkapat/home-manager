# Specification: issue-4 — Add `repeat` CLI command

**Unit:** `issue-4` (GitHub Issue #4)  
**Branch:** `feat/issue-4`  
**Mode:** `autonomous`

## 1. Decision & Rationale

Following the global Decision Rubric (minimal gap closure, reuse-first, lowest real migration cost):

1. **CLI implementation (`modules/common/repeat.nix`):** Use `pkgs.writeShellScriptBin "repeat"` added to `home.packages`, matching the existing `pkgs.writeShellScriptBin` pattern in `modules/common/rex.nix`. Use `printf '%s\n' "$1"` instead of `echo` so flag-like inputs (`-n`, `-e`) and backslash sequences (`\n`, `\t`) are printed literally.
   - *Migration cost:* Single standalone Nix module auto-imported by `home.nix` (`readModules ./modules/common`). Zero new flake inputs or external runtime dependencies.
2. **Zsh reserved-word unblocking (`modules/common/zsh.nix`):** Add `disable -r repeat` inside `programs.zsh.initContent`.
   - *Rationale:* In zsh, `repeat` is a built-in reserved word (`whence -w repeat` reports `repeat: reserved`), which intercepts `repeat "hello world"` before `PATH` lookup. `disable -r repeat` is zsh's canonical mechanism to disable the reserved word so interactive zsh resolves `repeat` via `PATH` without affecting bash or non-interactive scripts.
3. **Offline test suite (`tests/repeat_test.sh`):** A self-contained bash test script that builds the `repeat` package offline via `nix build --offline` (or evaluates the derivation), tests the built binary directly for happy/negative/edge cases, verifies `zsh` with the generated `.zshrc` / `disable -r repeat` resolves `repeat` via `PATH`, and checks `nix eval --offline` + `nixpkgs-fmt --check`.

## 2. Scope & Exclusions

**In scope:**
- Declarative `repeat` CLI package in `modules/common/repeat.nix`.
- Unblocking `repeat` in interactive zsh via `modules/common/zsh.nix`.
- Offline test script in `tests/repeat_test.sh`.

**Exclusions:**
- No changes to `home.nix` (already auto-imports `modules/common/*.nix`).
- No changes to `flake.nix` or `flake.lock`.
- No changes to `modules/desktop/` or `antigravity/`.
- No `home-manager switch` mutation of the host user environment during tests.

## 3. Data Flow & Public Contract

```
argv ──▶ repeat (bin/repeat) ──▶ $# == 1 ? ──yes──▶ stdout: "<arg>\n" (exit 0)
                                    │
                                    no (0 or >=2 args)
                                    ▼
                           stderr: "Usage: repeat <text>\n" (exit 2)
```

In interactive `zsh`:
```
zsh startup (.zshrc) ──▶ disable -r repeat ──▶ `repeat "hello"` resolves via PATH ──▶ bin/repeat
```

- **Command name:** `repeat` (installed to `$out/bin/repeat` via `home.packages`)
- **Arguments:** Exactly 1 positional argument (`text`).
- **Stdout:** Literal `<text>` followed by a single newline (`\n`). No escape interpretation, no flag parsing.
- **Stderr:** `Usage: repeat <text>` followed by newline when `$# -ne 1`. Empty when `$# -eq 1`.
- **Exit codes:**
  - `0` when `$# -eq 1`
  - `2` when `$# -eq 0` or `$# -ge 2`

## 4. File Boundaries

### Allowed Paths
- `modules/common/repeat.nix` — **create**: Define `repeat` with `pkgs.writeShellScriptBin "repeat"` and add it to `home.packages`.
- `modules/common/zsh.nix` — **modify**: Add `disable -r repeat` inside `programs.zsh.initContent`.
- `tests/repeat_test.sh` — **create**: Offline test suite verifying `repeat` behavior, zsh `PATH` resolution, Nix offline evaluation, and `nixpkgs-fmt --check`.

### Protected Paths
- `home.nix` — Auto-imports `./modules/common/*.nix`; no modification needed.
- `flake.nix`, `flake.lock` — No new inputs or outputs needed.
- `antigravity/` — Protected per `AGENTS.md` (never touch `agy`).
- `modules/desktop/` — Out of scope for a common CLI tool.

## 5. Acceptance Criteria

1. **AC1 (Happy path — standard text):** Given `repeat` is invoked with 1 argument `"hello world"`, When executed, Then stdout is `hello world\n`, stderr is empty, and exit code is `0`.
2. **AC2 (Happy path — literal flags, escapes, empty string):** Given `repeat` is invoked with `"-n"`, `"-e"`, `'a\nb\t'`, or `""`, When executed, Then stdout is the exact literal argument followed by `\n`, stderr is empty, and exit code is `0`.
3. **AC3 (Negative — 0 arguments):** Given `repeat` is invoked with 0 arguments, When executed, Then stdout is empty, stderr contains `Usage: repeat <text>`, and exit code is `2`.
4. **AC4 (Negative — 2 or more arguments):** Given `repeat` is invoked with 2 arguments (`"hello"` `"world"`) or 3 arguments (`a` `b` `c`), When executed, Then stdout is empty, stderr contains `Usage: repeat <text>`, and exit code is `2`.
5. **AC5 (Zsh integration):** Given `modules/common/zsh.nix` configures `disable -r repeat` in `programs.zsh.initContent`, When an interactive-style zsh session sources that `initContent` with `repeat` on `PATH`, Then `whence -w repeat` reports `repeat: command` (not `reserved`) and running `repeat "hello world"` prints `hello world\n` with exit code `0`.
6. **AC6 (Nix evaluation & formatting):** Given the changes in `modules/common/repeat.nix` and `modules/common/zsh.nix`, When running `nix eval --offline .#homeConfigurations.khemi.activationPackage.drvPath`, `nix eval --offline .#homeConfigurations.khemi-wsl.activationPackage.drvPath`, and `nixpkgs-fmt --check modules/common/repeat.nix modules/common/zsh.nix`, Then all commands exit `0`.
7. **AC7 (Scope boundary):** Given `git diff --name-only` against baseline, When inspected, Then only the allowed paths (`modules/common/repeat.nix`, `modules/common/zsh.nix`, `tests/repeat_test.sh`, plus `.aidlc/` state) are created or modified.

## 6. Unresolved Questions & Conflicts

None.
