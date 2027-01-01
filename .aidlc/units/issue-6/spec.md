# Specification: `issue-6` — Add `backward` CLI command

## 1. Decision & Rationale
- **Goal:** Implement a declarative CLI command `backward` in `modules/common/backward.nix` that takes a single text argument and prints its characters reversed, rejecting 0 or 2+ arguments with a usage message on stderr and exit code 2, with offline tests (GitHub Issue #6).
- **Design Choice:** Define `backward` in `modules/common/backward.nix` using `pkgs.writeShellScriptBin "backward"` delegating to `${pkgs.python3}/bin/python3` (`sys.argv[1][::-1]`), and add it to `home.packages`.
- **Decision Rubric Rationale:**
  1. *Minimal gap closure:* Satisfies exact CLI contract without adding extra flags, stdin modes, or unrelated utilities.
  2. *Reuse-first:* Reuses `home.nix`'s existing `readModules ./modules/common` auto-import, the repo's `pkgs.writeShellScriptBin` pattern (`modules/common/rex.nix`), and `pkgs.python3` (already present in the local Nix store).
  3. *Lowest real migration cost:* Self-contained single-module addition with zero external state, schema, or coupling; avoids locale/flag-parsing/newline quirks of `echo` + `rev`.

## 2. Scope & Exclusions
- **In Scope:**
  - `modules/common/backward.nix` defining `backward` and adding it to `home.packages`.
  - Offline test suite `tests/backward_test.py` verifying CLI behavior and flake integration (`khemi` and `khemi-wsl`).
- **Exclusions:**
  - Reading from `stdin` when 0 arguments are given (explicitly rejected per issue #6).
  - Modifying `home.nix`, `flake.nix`, `modules/desktop/*`, or any existing `modules/common/*` files.
  - Running `home-manager switch` or modifying live user environment state outside the worktree.

## 3. Data Flow & Public Contract
```text
CLI args ("$@") ──▶ backward (writeShellScriptBin + python3) ──▶ len(argv) == 2 ?
   ├── Yes ──▶ stdout: "<reversed text>\n", stderr: "", exit 0
   └── No  ──▶ stdout: "", stderr: "usage: backward <text>\n", exit 2
```

- **Command Name:** `backward` (installed in `home.packages` -> `<profile>/bin/backward`).
- **Arguments:** Exactly 1 positional string argument (`$1`).
  - `0` arguments or `2+` arguments: prints `usage: backward <text>` to `stderr`, nothing to `stdout`, exits with status `2`.
  - `1` argument: prints exact character-reversed string followed by a single `\n` to `stdout`, nothing to `stderr`, exits with status `0`.
  - Handles empty string `""` (outputs `\n`, exit `0`), whitespace (`"hello world"` -> `"dlrow olleh"`), leading dashes (`"-n"`, `"--help"`), newlines inside the argument, and multi-byte UTF-8 characters (e.g. Thai, emoji) without flag interpretation or locale dependency.
- **Integration Points:** Auto-imported by `home.nix` (`imports = readModules ./modules/common ...`) into both `homeConfigurations."khemi"` (`isDesktop = true`) and `homeConfigurations."khemi-wsl"` (`isDesktop = false`).

## 4. File Boundaries
- **Allowed Paths (root-relative):**
  - `modules/common/backward.nix` (create): Home Manager module defining `backward` and adding it to `home.packages`.
  - `tests/backward_test.py` (create): Offline `unittest` suite building `backward` from the local flake (`--offline`) and testing CLI behavior and configuration inclusion.
- **Protected Paths:**
  - `flake.nix`, `flake.lock`, `home.nix`: Unmodified; `home.nix` already auto-imports `modules/common/*.nix`.
  - `modules/common/antigravity.nix`, `modules/common/rex.nix`, and all other existing modules: Unmodified per issue scope and repo rules.

## 5. Acceptance Criteria (Given / When / Then)
1. **Happy path (basic text):** Given `backward` is built, when invoked as `backward "hello world"`, then stdout is `"dlrow olleh\n"`, stderr is empty, and exit code is `0`.
2. **Happy path (empty string):** Given `backward` is built, when invoked as `backward ""`, then stdout is `"\n"`, stderr is empty, and exit code is `0`.
3. **Boundary (leading dashes & special chars):** Given `backward` is built, when invoked as `backward "-n"` or `backward "--help"`, then stdout is `"n-\n"` or `"pleh--\n"` respectively, stderr is empty, and exit code is `0` (not interpreted as flags).
4. **Boundary (UTF-8 / multiline):** Given `backward` is built, when invoked with multi-byte UTF-8 characters (e.g. `"สวัสดี"`) or embedded newlines (`"ab\ncd"`), then stdout reverses all Unicode codepoints in order (`"ีดสัวส\n"`, `"dc\nba\n"`) and exit code is `0`.
5. **Negative (0 arguments):** Given `backward` is built, when invoked with 0 arguments (`backward`), then stdout is empty, stderr contains a non-empty usage message, and exit code is `2`.
6. **Negative (2+ arguments):** Given `backward` is built, when invoked with 2 or more arguments (`backward "a" "b"` or `backward a b c`), then stdout is empty, stderr contains a non-empty usage message, and exit code is `2`.
7. **Integration (both flake configurations & formatting):** Given the local flake, when evaluated offline for both `homeConfigurations.khemi` and `homeConfigurations.khemi-wsl`, then both include `backward` in `config.home.packages`, `nixpkgs-fmt --check modules/common/backward.nix` exits `0`, and `python3 -m unittest tests/backward_test.py` passes offline.
8. **Scope & cleanliness:** Given `git status`, only allowed paths (plus `.aidlc/` state) are added/modified; no out-of-scope files are touched.

## 6. Unresolved Questions & Conflicts
- None.
