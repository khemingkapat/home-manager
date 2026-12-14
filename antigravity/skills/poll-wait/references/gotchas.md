# Custom `--cmd` Polling Gotchas

Consult this file only when writing a custom `--cmd` (no built-in preset fits). If a gotcha recurs across tasks, promote it into a preset in `../scripts/presets/<name>.sh`.

## GitHub CLI (`gh`)
- **`gh run list --commit <SHA>` silently returns `[]` on short SHAs.** Always resolve with `git rev-parse <ref>` to a 40-char SHA (or use `--preset gh-commit`).
- **`gh pr checks` exit codes:** `0` = all pass, `8` = pending, other non-zero = failed/error. Don't use `--exit-zero` directly with `gh pr checks` or you'll never distinguish pending from failed (use `--preset gh-pr`).
- **Workflow `conclusion` values:** Treat `skipped` and `neutral` as non-failing alongside `success`, otherwise conditional jobs trigger false failures.
- **Don't use `gh run watch` inside `poll-wait.sh`:** `gh run watch` blocks until completion and can drop on transient network blips; polling `gh run view --json` / `gh run list --json` is resilient (use `--preset gh-run` / `--preset gh-commit`).

## Slurm
- **`squeue` drops jobs the moment they finish.** Polling only `squeue` misses `COMPLETED` vs `FAILED`; check `sacct` first and fall back to `squeue` while queued (use `--preset slurm`).

## General Shell / HTTP / Kubernetes
- **Always emit explicit sentinel markers** (e.g., `__PASS__` / `__FAIL__` / `__PENDING__`) when a command's raw output can accidentally contain words like `Error` or `Failed` in job names or commit messages.
- **Avoid `curl` without `-f` (`--fail`)** in `--exit-zero` mode: HTTP 404/500 still exits `0` unless `-f` is passed.
- **Quote single quotes safely** inside `--cmd '...'` or wrap complex multi-line logic in a small script/preset.
