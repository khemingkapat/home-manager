# Unit Specification: `bolt-loop`

## 1. Decision & Rationale (Global Decision Rubric)

- **Goal:** Provide a declarative, zero-prep autonomous issue-loop CLI (`bolt-loop`) and opt-in `systemd.user.timer` Nix module (`agents.boltLoop`) that uses a single swappable **LLM-as-a-Judge** function (default `agy`, swappable to `codex` or any custom CLI command) to select concrete, independent open GitHub issues and launch isolated autonomous Bolts via `agent-worktree`, stopping each unit at Draft PR (Gate D).
- **Rubric Evaluation:**
  1. **Minimal gap closure:** Eliminates manual nightly issue-tagging/dependency-tracking overhead via one read-only LLM judge call, while keeping all execution guardrails (lock, opt-out labels, open-PR exclusion, global issue cap, cutoff clock, per-issue timeout, Draft PR only) deterministic in Python stdlib.
  2. **Reuse-first:** Reuses `gh`, `agent-worktree` (`--branch`, `--issue`, `--context`), `agy -p --json-schema`, `codex exec`, and `home.nix`'s `readModules ./modules/common` auto-import with zero edits to `spawn-worktree.py` or `home.nix`.
  3. **Lowest real migration cost:** Isolates LLM triage behind a single pure function `judge_issues(...) -> dict` with strict JSON schema validation, and defaults `agents.boltLoop.enable = false` so the user can pilot `bolt-loop --dry-run --repo <path>` before enabling the `systemd.user.timer`.
- **Scope:**
  - `agents/tools/bolt_loop.py`: Python 3 stdlib-only CLI & importable module (`judge_issues`, pre-filtering, cutoff/cap/lock guardrails, `agent-worktree` launcher + completion watcher, JSON summary report).
  - `modules/common/bolt-loop.nix`: Home Manager module (`{ config, lib, pkgs, ... }:`) installing `bolt-loop` on `PATH` and providing `agents.boltLoop` options for `systemd.user.services.bolt-loop` and `systemd.user.timers.bolt-loop`.
  - `tests/agents/bolt_loop.py`: Offline Python `unittest` suite covering all acceptance criteria (using fake `gh`/`agent-worktree`/`agy`/`codex`/`cmd` binaries and offline Home Manager `extendModules` eval).
- **Exclusions:**
  - Never auto-merges PRs or runs `poll-wait --preset gh-pr-merge` (autonomous loop units stop at Draft PR).
  - Does not modify `spawn-worktree.py`, `home.nix`, `flake.nix`, `flake.lock`, or `modules/desktop/*`.
  - Does not run `home-manager switch` or enable any live `systemd` timer on the host during Bolt execution.

## 2. Data Flow

```text
systemd.user.timer (01:00, Persistent=false)  OR  manual `bolt-loop [--dry-run] --repo <path>`
  ──▶ 1. Validate & Lock (deterministic, 0 LLM tokens)
         • Validate CLI args, `--cutoff` format, and each `--repo` exists & is a git repo (exit 2 on failure)
         • Non-blocking `fcntl.flock` on `--lock-file` (skipped in `--dry-run`, exit 3 if held; `--dry-run` creates no lock/log dirs)
  ──▶ 2. Per-Repo Fetch & Pre-filter (cwd=repo_path, 0 LLM tokens)
         • `gh issue list --state open --limit 50 --json number,title,body,labels`
         • `gh pr list --state open --limit 50 --json number,title,headRefName,body`
         • `git log -n 10 --oneline` (empty list fallback if repo has no commits)
         • Exclude issues with opt-out/active labels (`no-auto`, `in-progress`, `in-review`, `needs-human`, case-insensitive)
           or already referenced by an open PR (`headRefName == feat/issue-<N>` or digit-boundary `(?<!\d)#<N>(?!\d)` in PR title/body)
         • If 0 candidates or global `remaining == 0` ──▶ skip judge (0 LLM tokens), record empty `selected: []`
  ──▶ 3. Swappable LLM-as-a-Judge: `judge_issues(candidates, open_prs, recent_commits, max_select=remaining, ...)`
         • Writes `JUDGE_SCHEMA` to a temp file (cleaned up via `tempfile`)
         • `agy` (default): `agy -p <prompt> --json-schema <schema_file> --disable-slash-commands --sandbox --print-timeout {timeout_seconds}s [--model M]`
         • `codex`: `codex exec --sandbox read-only --ephemeral --output-schema <schema_file> -o <out_file> [-m M] -` (prompt on stdin, reads JSON from `<out_file>`)
         • `cmd`: `shlex.split(custom_cmd)` (prompt on stdin, reads JSON from stdout)
         • Strictly validates JSON schema, drops unknown issue numbers, deduplicates `selected`, caps at `max_select`
  ──▶ 4. Guarded Execution (skipped in `--dry-run`, sequential 1 issue at a time, cwd=repo_path)
         • Before each selected issue: check global `processed < max_issues` and `now_fn() < cutoff_dt`
         • Best-effort claim: `gh issue edit <N> --add-label in-progress` (and `--remove-label ready` if present; log warning on label failure)
         • Spawn: `agent-worktree --branch feat/issue-<N> --issue <N> --context "<autonomous stop-at-draft-PR prompt>"`
             ├── Non-zero exit or JSON `status == "already_running"` ──▶ do not poll; best-effort swap `in-progress` ──▶ `needs-human`; record `outcome: "spawn_failed"` or `"already_running"`
             └── Launched ──▶ poll `gh pr list --head feat/issue-<N> --state open --json url,isDraft` every `--poll-interval-seconds` up to `--issue-timeout-minutes` (retry transient `gh` errors):
                   ├── Open PR found ──▶ best-effort swap `in-progress` ──▶ `in-review`; record `outcome: "pr_opened"` + `pr_url`
                   └── Timeout reached ──▶ best-effort swap `in-progress` ──▶ `needs-human`; record `outcome: "timeout"`
  ──▶ 5. Output: JSON summary on stdout (+ persisted to `<log-dir>/<timestamp>.json` when not `--dry-run`)
```

## 3. Public Interface, Errors & Boundaries

### CLI Signature (`bolt-loop`)
- `--repo PATH` (repeatable; defaults to current working directory; each path must exist and pass `git rev-parse --is-inside-work-tree`, else exit `2`)
- `--dry-run` (read-only: skips lockfile creation/acquisition, GitHub label edits, `agent-worktree` launch, and log dir/file creation; runs fetch, pre-filter, and judge; prints JSON summary)
- `--judge {agy,codex,cmd}` (default: `agy`)
- `--judge-model MODEL` (optional)
- `--judge-cmd CMD` (required when `--judge cmd`; rejected with exit `2` if supplied with `agy`/`codex` or omitted with `cmd`)
- `--max-issues N` (default: `3`, integer `>= 1`; global cap across all `--repo` entries in a run)
- `--cutoff HH:MM` (optional 24-hour local cutoff, e.g. `06:00`; if `HH:MM` is at or before run-start time, cutoff resolves to tomorrow at `HH:MM`; invalid format exits `2`)
- `--issue-timeout-minutes N` (default: `90`, integer `>= 1`)
- `--poll-interval-seconds N` (default: `60`, integer `>= 1`)
- `--lock-file PATH` (default: `~/.local/state/bolt-loop/runner.lock`)
- `--log-dir PATH` (default: `~/.local/state/bolt-loop/logs`)
- **Exit codes:** `0` = completed normally (including empty queue, cutoff reached, or `--dry-run`); `2` = invalid CLI arguments, invalid `--repo`, invalid `--cutoff`, missing judge executable, or invalid/non-JSON judge output; `3` = lock already held by another live `bolt-loop` process.

### JSON Summary Output Schema (stdout & log file)
```json
{
  "dry_run": true,
  "judge": "agy",
  "repos": [
    {
      "repo": "/abs/path/to/repo",
      "selected": [{"issue": 10, "reason": "..."}],
      "skipped": [{"issue": 11, "reason": "..."}],
      "results": [{"issue": 10, "outcome": "pr_opened", "pr_url": "https://..."}]
    }
  ]
}
```
*(In `--dry-run`, `results` is `[]`. Possible non-dry-run `outcome` values: `"pr_opened"`, `"timeout"`, `"spawn_failed"`, `"already_running"`, `"cutoff_reached"`, `"cap_reached"`.)*

### Python Module Contract (`agents/tools/bolt_loop.py`)
- `judge_issues(candidates, open_prs, recent_commits, *, max_select, backend="agy", model=None, custom_cmd=None, timeout_seconds=120, env=None, cwd=None) -> dict`
  - Returns `{"selected": [{"issue": int, "reason": str}, ...], "skipped": [{"issue": int, "reason": str}, ...]}`.
  - Unknown issue numbers (not in `candidates`) are discarded; duplicate `selected` entries are deduplicated preserving order; `selected` is capped at `max_select`.
  - Non-zero judge exit, timeout (`subprocess.TimeoutExpired`), missing executable, or malformed/non-object JSON raises `JudgeError` (CLI exits `2` with diagnostic on stderr).
- `resolve_cutoff(cutoff_str: str, start: datetime) -> datetime` and injectable `now_fn` / `sleep_fn` parameters on `run_loop(...)` so tests can verify midnight wraparound and mid-run cutoff expiration deterministically without sleeping.

### Nix Module Contract (`modules/common/bolt-loop.nix`)
- Signature: `{ config, lib, pkgs, ... }:`
- Always adds `pkgs.writeShellScriptBin "bolt-loop"` (invoking `${pkgs.python3}/bin/python3 ${../../agents/tools/bolt_loop.py} "$@"`) to `home.packages`.
- Options under `agents.boltLoop`:
  - `enable` (`lib.types.bool`, default `false`)
  - `repos` (`lib.types.listOf lib.types.str`, default `[]`)
  - `onCalendar` (`lib.types.str`, default `"01:00"`)
  - `judge` (`lib.types.enum [ "agy" "codex" "cmd" ]`, default `"agy"`)
  - `judgeModel` (`lib.types.nullOr lib.types.str`, default `null`)
  - `judgeCmd` (`lib.types.nullOr lib.types.str`, default `null`)
  - `maxIssues` (`lib.types.ints.positive`, default `3`)
  - `cutoff` (`lib.types.nullOr lib.types.str`, default `"06:00"`)
  - `issueTimeoutMinutes` (`lib.types.ints.positive`, default `90`)
- When `enable = true`:
  - Asserts `cfg.judge != "cmd" || cfg.judgeCmd != null` and `cfg.repos != []`.
  - Configures `systemd.user.services.bolt-loop`:
    - `Service.Type = "oneshot"`
    - `Service.Environment = [ "PATH=${config.home.homeDirectory}/.local/bin:${config.home.homeDirectory}/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin" ]`
    - `Service.ExecStart` points to a `pkgs.writeShellScript "bolt-loop-service"` wrapper using `lib.escapeShellArgs` so `--judge-cmd` and `--repo` paths with spaces/quotes are safely preserved.
  - Configures `systemd.user.timers.bolt-loop` (`OnCalendar = cfg.onCalendar`, `Persistent = false`, `WantedBy = [ "timers.target" ]`).

## 4. File Boundaries

### Allowed Paths (root-relative)

| Path | Action | Precise Change |
| --- | --- | --- |
| `agents/tools/bolt_loop.py` | Create | Python 3 stdlib-only CLI & swappable `judge_issues` + `run_loop` implementation. |
| `modules/common/bolt-loop.nix` | Create | Home Manager module installing `bolt-loop` and defining `agents.boltLoop` + `systemd.user.{services,timers}.bolt-loop`. |
| `tests/agents/bolt_loop.py` | Create | Offline Python `unittest` suite testing AC-1 through AC-6. |
| `.aidlc/units/bolt-loop/spec.md` | Create/Edit | This unit specification. |

### Protected Paths (do not modify)

| Path | Reason |
| --- | --- |
| `home.nix`, `flake.nix`, `flake.lock` | `modules/common/*.nix` is auto-imported; flake pins must not drift. |
| `agents/skills/worktree/scripts/spawn-worktree.py`, `modules/common/agent-worktree.nix` | Reused as-is; must not regress existing worktree launcher. |
| `modules/desktop/*`, `modules/common/antigravity.nix` | Desktop/Manoonchai layout and `agy` setup are protected. |

## 5. Acceptance Criteria

1. **AC-1 (Pre-filter, digit-boundary PR matching & zero-token empty queue):**
   - **Given** a fake `gh` returning open issues with `no-auto`, `in-progress`, `in-review`, `needs-human`, an issue `#2` with open PR `feat/issue-2`, an issue `#3` referenced as `#3` in an open PR body (while issue `#1` is NOT falsely excluded by a PR mentioning `#10`), and a case where zero candidates remain,
   - **When** running `bolt-loop --dry-run --repo <dir> --judge cmd --judge-cmd <sentinel>` on the empty-candidate repo,
   - **Then** exit status is `0`, the judge sentinel is NOT invoked, stdout JSON has `dry_run: true` and `repos[0].selected == []`, no `gh issue edit` or `agent-worktree` calls occur, and `--lock-file` / `--log-dir` are not created.
   - **And** on the repo containing `#1` alongside an open PR mentioning `#10`, `#1` remains eligible.
2. **AC-2 (Swappable LLM-as-a-Judge backends — `agy`, `codex`, `cmd`):**
   - **Given** fake `agy`, `codex`, and custom script executables on `PATH`,
   - **When** invoking `judge_issues` / `bolt-loop --dry-run` with `--judge agy` (default), `--judge codex`, and `--judge cmd --judge-cmd ...` (with and without `--judge-model`),
   - **Then** `agy` receives `-p`, `--json-schema <temp_file>`, `--disable-slash-commands`, `--sandbox`, `--print-timeout 120s` (plus `--model` when set); `codex` receives `exec --sandbox read-only --ephemeral --output-schema <temp_file> -o <out_file>` (plus `-m` when set) with prompt on stdin; `cmd` receives prompt on stdin; unknown/duplicate issue numbers are dropped and `selected` is capped at `--max-issues`.
3. **AC-3 (Judge & CLI error handling):**
   - **Given** invalid CLI args (`--judge cmd` without `--judge-cmd`, `--judge agy --judge-cmd foo`, `--max-issues 0`, `--cutoff 25:99`, non-existent `--repo`), or a judge returning malformed JSON or non-zero exit,
   - **When** running `bolt-loop`,
   - **Then** exit status is `2` with a clear diagnostic on stderr and no `agent-worktree` calls occur.
4. **AC-4 (End-to-end execution, claim, spawn, Draft PR completion, transient poll retry, timeout & spawn failure):**
   - **Given** fake `gh` and fake `agent-worktree` on `PATH` and a judge selecting 3 issues:
     - issue `#10`: `gh pr list` fails transiently on poll 1, then returns a Draft PR on poll 2,
     - issue `#11`: `agent-worktree` returns `{"status": "already_running"}`,
     - issue `#12`: never opens a PR before timeout,
   - **When** running `run_loop` / `bolt-loop --repo <dir> --judge cmd --judge-cmd <stub>`,
   - **Then** all `gh` / `git` / `agent-worktree` subprocesses run with `cwd=repo_path`; `#10` is claimed (`in-progress`), spawned via `agent-worktree --branch feat/issue-10 --issue 10 --context ...` (instructing autonomous Bolt stopping at Draft PR without `poll-wait`), retried past the transient poll error, transitioned to `in-review`, and recorded as `pr_opened`; `#11` is not polled, transitions to `needs-human`, and is recorded as `already_running`; `#12` transitions to `needs-human` and is recorded as `timeout`; a JSON summary is printed to stdout and written to `--log-dir`.
5. **AC-5 (Concurrency lock, midnight wraparound & mid-run cutoff clock):**
   - **Given** an active `flock` lock held on `--lock-file`,
   - **When** running a second non-dry-run `bolt-loop --lock-file <same>`,
   - **Then** the second instance exits `3` immediately without invoking `gh` or the judge.
   - **Given** `resolve_cutoff("06:00", datetime(2027, 1, 1, 23, 30))` and `run_loop` with an injectable `now_fn` that crosses `cutoff_dt` before the second selected issue starts,
   - **Then** `resolve_cutoff` returns `datetime(2027, 1, 2, 6, 0)` (next day), and `run_loop` stops starting further issues (`outcome: "cutoff_reached"`) and exits `0`.
6. **AC-6 (Declarative Nix module & offline Home Manager evaluation):**
   - **Given** `modules/common/bolt-loop.nix`,
   - **When** evaluating offline via `nix eval --offline path:.#homeConfigurations.khemi.activationPackage.drvPath`, `nix eval --offline path:.#homeConfigurations.khemi-wsl.activationPackage.drvPath`, and `nix eval --offline --impure --json` using `homeConfigurations.khemi.extendModules` (both default `enable = false` and overridden `agents.boltLoop = { enable = true; repos = [ "/tmp/repo with space" ]; }`), plus assertion failure checks for `enable = true` with `repos = []` and `judge = "cmd"` with `judgeCmd = null`,
   - **Then** both `khemi` and `khemi-wsl` evaluate with exit `0`, default `agents.boltLoop.enable` is `false` (no `bolt-loop` timer enabled by default), `bolt-loop` is present in `home.packages`, enabled mode sets `systemd.user.timers.bolt-loop.Timer.Persistent == false`, `OnCalendar == "01:00"`, `Service.Environment` includes `.local/bin` and `.nix-profile/bin`, `Service.ExecStart` uses a wrapped script, and invalid assertion configs fail evaluation.
7. **AC-7 (Test suite & scope integrity):**
   - **Given** the baseline commit `81cef85`,
   - **When** running `python3 -m unittest tests/agents/bolt_loop.py`, `git diff --name-only 81cef85..HEAD`, `git status --short`, and `aidlc check`,
   - **Then** all tests pass (`exit 0`), only Section 4 Allowed Paths appear in git history, no stray untracked files exist outside Bolt-managed `.aidlc/state.json`, and `aidlc check` exits `0`.

## 6. Unresolved Questions & Conflicts

None.
