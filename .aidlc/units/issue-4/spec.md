# Unit Specification: issue-4 — Add `repeat` CLI command

## 1. Decision & Rationale
- **Goal (GitHub Issue #4):** Add a declarative CLI command `repeat` in `modules/common/repeat.nix` that takes a single text argument and prints it literally to stdout, rejects 0 or 2+ arguments with a usage message on stderr and exit code 2, unblocks zsh's built-in `repeat` reserved word in `modules/common/zsh.nix`, and includes offline tests.
- **Design Choices (per Global Decision Rubric):**
  1. *Minimal gap closure:* Create `modules/common/repeat.nix` using `pkgs.writeShellScriptBin "repeat"` (matching existing CLI helpers `zdev`, `denv`, `mux-handoff`, `rex-pick` in `modules/common/`), and add `disable -r repeat` in `modules/common/zsh.nix`.
  2. *Reuse-first:* `home.nix` already auto-imports every `*.nix` file in `modules/common/` via `readModules ./modules/common`, so no changes to `home.nix` or `flake.nix` are needed. Both `khemi` and `khemi-wsl` configurations inherit `modules/common/`.
  3. *Lowest real migration cost:* Using `printf '%s\n' "$1"` instead of `echo` avoids flag/escape interpretation (`-n`, `-e`, `\n`) and requires zero external runtime dependencies beyond `bash` (`writeShellScriptBin`).

## 2. Scope & Exclusions
- **In scope:**
  - `modules/common/repeat.nix`: declarative Home Manager module adding `repeat` to `home.packages`.
  - `modules/common/zsh.nix`: disable zsh's `repeat` reserved word in `programs.zsh.initContent`.
  - `tests/test-repeat.sh`: offline test suite verifying Nix evaluation, `repeat` CLI behavior, and interactive zsh resolution.
- **Out of scope:**
  - Modifying `home.nix`, `flake.nix`, `modules/desktop/*`, or any unrelated shell modules.
  - Running `home-manager switch` or modifying live user state outside the Git branch.

## 3. Data Flow
`Input (argv) ──▶ Argument count check ($# == 1) ──▶ Output`
- `$# -eq 1`: `printf '%s\n' "$1"` to `stdout`, exit `0`.
- `$# -ne 1` (0 or 2+ args): `printf 'Usage: repeat <text>\n' >&2` to `stderr`, nothing to `stdout`, exit `2`.
- Interactive zsh: `initContent` executes `disable -r repeat` ──▶ zsh treats `repeat` as a command name resolved via `PATH` rather than a reserved keyword.

## 4. Public Contracts & File Boundaries
- **Allowed paths:**
  - `modules/common/repeat.nix` (create): Home Manager module `{ pkgs, ... }: { home.packages = [ (pkgs.writeShellScriptBin "repeat" ...) ]; }`
  - `modules/common/zsh.nix` (edit): Add `disable -r repeat` in `programs.zsh.initContent`.
  - `tests/test-repeat.sh` (create): Executable (`chmod +x`) offline test script.
- **Protected paths:**
  - `home.nix`, `flake.nix`, `flake.lock` (no changes needed; `readModules ./modules/common` already imports `modules/common/repeat.nix`).
  - `antigravity/*`, `AGENTS.md` (untouched).

## 5. Acceptance Criteria (Given / When / Then)
1. **Happy path (single argument):**
   - Given `repeat` is built from `modules/common/repeat.nix`,
   - When invoked as `repeat "hello world"`,
   - Then stdout is `hello world\n`, stderr is empty, and exit code is `0`.
2. **Literal output (flags, escapes, empty string):**
   - Given `repeat` is built,
   - When invoked with `"-n"`, `"-e"`, `"a\\nb"`, or `""`,
   - Then stdout is the exact literal argument followed by a single newline, stderr is empty, and exit code is `0`.
3. **Rejection (0 arguments):**
   - Given `repeat` is built,
   - When invoked with 0 arguments (`repeat`),
   - Then stdout is empty, stderr contains a usage message (`Usage: repeat <text>`), and exit code is `2`.
4. **Rejection (2+ arguments):**
   - Given `repeat` is built,
   - When invoked as `repeat "one" "two"`,
   - Then stdout is empty, stderr contains a usage message (`Usage: repeat <text>`), and exit code is `2`.
5. **Zsh reserved-word unblocking & PATH resolution:**
   - Given `programs.zsh.initContent` from `homeConfigurations.khemi` includes `disable -r repeat`,
   - When an interactive zsh session (with isolated `ZDOTDIR` sourcing the evaluated `disable -r repeat` and `PATH` containing the built `repeat` bin dir) runs `repeat "hello zsh"`,
   - Then zsh resolves `repeat` via `PATH` (not the `repeat` reserved word), prints `hello zsh\n` to stdout, and exits `0`.
6. **Nix evaluation & offline test suite:**
   - Given both `khemi` and `khemi-wsl` home configurations,
   - When `nix eval --offline` inspects `home.packages` and `programs.zsh.initContent`, and `./tests/test-repeat.sh` runs offline,
   - Then all assertions pass with exit code `0` and no out-of-scope files are modified.

## 6. Unresolved Questions / Conflicts
- None.
