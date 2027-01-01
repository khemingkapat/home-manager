# Unit Specification: `repeat-cli`

## 1. Decision & Rationale (Global Decision Rubric)

- **Goal:** Provide a CLI command `repeat` that prints the single text argument passed to it (e.g., `repeat "hello world"` outputs `hello world`), rejecting missing or multiple arguments.
- **Chosen Design:** Add a declarative Home Manager module `modules/common/repeat.nix` exporting `pkgs.writeShellScriptBin "repeat"` (automatically imported by `home.nix`'s `readModules ./modules/common`), and add `disable -r repeat` to `programs.zsh.initContent` in `modules/common/zsh.nix`.
- **Rubric Evaluation:**
  1. **Minimal gap closure:** Closes the exact gap (making `repeat "<text>"` work in bash, zsh, and subshells) without adding flags, options, or speculative features.
  2. **Reuse-first:** Reuses `home.nix`'s existing `readModules ./modules/common` auto-import and `pkgs.writeShellScriptBin` pattern (matching `modules/common/agent-tools.nix`) instead of duplicating shell functions across `.bashrc`, `bash.nix`, and `zsh.nix`.
  3. **Lowest real migration cost:** Zero edits to `home.nix`; single isolated module file `modules/common/repeat.nix` plus one line in `modules/common/zsh.nix` (`disable -r repeat`) to prevent zsh's built-in `repeat` reserved word from shadowing the command on `PATH`.
- **Scope:**
  - `repeat` executable installed via Home Manager `home.packages`.
  - Zsh reserved-word unblock (`disable -r repeat`) in `modules/common/zsh.nix`.
  - Automated Nix + shell integration test script `tests/cli/repeat.sh`.
- **Exclusions:**
  - No `home-manager switch` activation on the host during Bolt execution (verified via offline `nix build` and isolated zsh/bash subshells).
  - No multi-repetition count mode, stdin piping, or flag parsing (all single arguments—including flag-like strings such as `"-n"` or `"--help"`—are printed literally).

## 2. Data Flow

```text
User invokes: repeat "<text>"
  ──▶ Shell strips outer quotes (zsh: reserved word disabled via `disable -r repeat`; bash: PATH lookup)
  ──▶ Executable `repeat` checks `$# -eq 1`
      ├── `$# != 1` ──▶ stderr: `Usage: repeat "<text>"` + exit 2
      └── `$# == 1` ──▶ stdout: `printf '%s\n' "$1"` + exit 0
```

## 3. Public Interface, Errors & Boundaries

- **Command:** `repeat "<text>"`
- **Arguments:** Exactly 1 positional argument (`$# -eq 1`).
  - **Shell-quoting boundary:** At the Unix `execve` boundary, the shell strips quotes before invoking `repeat`, so `repeat "hello world"` arrives as 1 argument (`hello world`), while unquoted `repeat hello world` arrives as 2 arguments and is rejected. A single unquoted word without whitespace (e.g., `repeat hello`) is indistinguishable from `repeat "hello"` after shell tokenization and is accepted as 1 argument.
- **Output (stdout):** Exact literal value of `$1` followed by a single newline (`printf '%s\n' "$1"`). No flag interpretation (`-n`, `-e`, `--help`) and no escape-sequence expansion (`\n`, `\t`).
- **Errors (stderr):** When `$# -ne 1` (0 arguments or 2+ arguments), prints `Usage: repeat "<text>"` to `stderr`, writes nothing to `stdout`, and exits with code `2`.
- **Integration points:**
  - `home.nix` automatically imports `modules/common/repeat.nix` via `readModules ./modules/common`.
  - `modules/common/zsh.nix` runs `disable -r repeat` in `programs.zsh.initContent` so interactive `zsh` resolves `repeat` via `PATH` rather than zsh's built-in `repeat` reserved word.

## 4. File Boundaries

### Allowed Paths (root-relative)

| Path | Action | Precise Change |
| --- | --- | --- |
| `modules/common/repeat.nix` | Create | Home Manager module with signature `{ pkgs, ... }:` adding `pkgs.writeShellScriptBin "repeat"` to `home.packages` implementing the `$# -eq 1` check and `printf '%s\n' "$1"`. |
| `modules/common/zsh.nix` | Edit | Add `disable -r repeat` (with a 1-line comment) inside `programs.zsh.initContent`. |
| `tests/cli/repeat.sh` | Create | Executable bash test suite building `modules/common/repeat.nix` via `nix build --offline --impure` and testing all acceptance criteria in bash and zsh. |
| `.aidlc/units/repeat-cli/spec.md` | Create/Edit | This unit specification. |

### Protected Paths (do not modify)

| Path | Reason |
| --- | --- |
| `home.nix`, `flake.nix`, `flake.lock` | Auto-import already loads `modules/common/*.nix`; flake inputs must not drift. |
| `modules/common/bash.nix`, `.bashrc`, `.profile` | `repeat` is not a bash reserved word; `PATH` binary works without modifying bash init files. |
| `modules/desktop/*` | Desktop/Manoonchai keyboard layout and display config are out of scope and protected. |
| `agents/*`, `modules/common/aidlc.nix`, `modules/common/agent-*.nix` | AI-DLC and agent tooling are out of scope. |

## 5. Acceptance Criteria

1. **AC-1 (Happy path — multi-word text):**
   - **Given** `repeat` is built from `modules/common/repeat.nix` and placed on `PATH`,
   - **When** running `repeat "hello world"`,
   - **Then** stdout is exactly `hello world` (with trailing newline), stderr is empty, and exit status is `0`.
2. **AC-2 (Happy path — literal flags, escapes, and empty string):**
   - **Given** `repeat` is on `PATH`,
   - **When** running `repeat "-n"`, `repeat "--help"`, `repeat 'a\nb'`, and `repeat ""`,
   - **Then** each exits `0` with empty stderr and prints `-n`, `--help`, `a\nb`, and an empty line respectively, without interpreting flags or backslash escapes.
3. **AC-3 (Rejection — zero arguments):**
   - **Given** `repeat` is on `PATH`,
   - **When** running `repeat` with no arguments,
   - **Then** exit status is `2`, stdout is empty, and stderr is `Usage: repeat "<text>"` (with trailing newline).
4. **AC-4 (Rejection — multiple / unquoted multi-word arguments):**
   - **Given** `repeat` is on `PATH`,
   - **When** running `repeat hello world` (2 arguments) or `repeat "a" "b" "c"` (3 arguments),
   - **Then** exit status is `2`, stdout is empty, and stderr is `Usage: repeat "<text>"` (with trailing newline).
5. **AC-5 (Zsh reserved-word integration):**
   - **Given** `modules/common/zsh.nix` adds `disable -r repeat` inside `programs.zsh.initContent`,
   - **When** evaluating `nix eval --offline path:.#homeConfigurations.khemi.config.programs.zsh.initContent --raw` and feeding `disable -r repeat` in a prior parse unit (e.g., via stdin heredoc to `zsh -f`) with `repeat` on `PATH` before running `type repeat` and `repeat "hello world"`,
   - **Then** the evaluated `initContent` contains a line `disable -r repeat`, `type repeat` in the `zsh -f` subshell resolves to the `repeat` executable (not `reserved word`), stdout is `hello world` (with trailing newline), and exit status is `0`.
6. **AC-6 (Nix evaluation & build integration):**
   - **Given** the repository flake at the worktree root,
   - **When** building `modules/common/repeat.nix` with extra Home Manager module args (`{ inherit pkgs; config = {}; lib = pkgs.lib; }`) via `nix build --offline --impure --no-link --print-out-paths`, evaluating `nix eval --offline path:.#homeConfigurations.khemi.activationPackage.drvPath` and `nix eval --offline path:.#homeConfigurations.khemi-wsl.activationPackage.drvPath`, and running `bash tests/cli/repeat.sh`,
   - **Then** all commands exit `0` and all test assertions pass.
7. **AC-7 (Scope integrity):**
   - **Given** the baseline commit `81cef85`,
   - **When** running `git diff --name-only 81cef85..HEAD`, `git status --short`, and `aidlc check`,
   - **Then** only files listed in Section 4 (Allowed Paths) are created or modified in git history, no stray untracked files remain outside Bolt-managed `.aidlc/state.json`, and `aidlc check` exits `0`.

## 6. Unresolved Questions & Conflicts

None.
