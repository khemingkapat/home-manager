#!/usr/bin/env python3
"""Declarative, zero-prep autonomous issue-loop CLI (`bolt-loop`)."""

from __future__ import annotations

import argparse
from datetime import datetime, timedelta
import errno
import fcntl
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import time
from typing import Any, Callable


EXCLUDED_LABELS = frozenset({"no-auto", "in-progress", "in-review", "needs-human"})
CUTOFF_RE = re.compile(r"^(\d{2}):(\d{2})$")
MAX_BODY_CHARS = 2000

JUDGE_SCHEMA: dict[str, Any] = {
    "type": "object",
    "additionalProperties": False,
    "required": ["selected", "skipped"],
    "properties": {
        "selected": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["issue", "reason"],
                "properties": {
                    "issue": {"type": "integer"},
                    "reason": {"type": "string"},
                },
            },
        },
        "skipped": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["issue", "reason"],
                "properties": {
                    "issue": {"type": "integer"},
                    "reason": {"type": "string"},
                },
            },
        },
    },
}


class JudgeError(RuntimeError):
    """Raised when the LLM judge fails or returns invalid output."""


def resolve_cutoff(cutoff_str: str, start: datetime) -> datetime:
    """Resolve a 24-hour HH:MM local cutoff relative to `start`."""
    match = CUTOFF_RE.match(cutoff_str.strip())
    if not match:
        raise ValueError(f"Invalid --cutoff format (expected HH:MM): {cutoff_str!r}")
    hour = int(match.group(1))
    minute = int(match.group(2))
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        raise ValueError(f"Invalid --cutoff time (out of range): {cutoff_str!r}")

    candidate = start.replace(hour=hour, minute=minute, second=0, microsecond=0)
    if candidate <= start:
        candidate += timedelta(days=1)
    return candidate


def _extract_label_names(issue: dict[str, Any]) -> list[str]:
    names: list[str] = []
    for label in issue.get("labels") or []:
        if isinstance(label, dict) and isinstance(label.get("name"), str):
            names.append(label["name"])
        elif isinstance(label, str):
            names.append(label)
    return names


def _is_covered_by_open_pr(issue_num: int, open_prs: list[dict[str, Any]]) -> bool:
    expected_branch = f"feat/issue-{issue_num}"
    ref_pattern = re.compile(rf"(?<!\d)#{issue_num}(?!\d)")
    for pr in open_prs:
        if pr.get("headRefName") == expected_branch:
            return True
        text = f"{pr.get('title') or ''}\n{pr.get('body') or ''}"
        if ref_pattern.search(text):
            return True
    return False


def prefilter_issues(
    issues: list[dict[str, Any]],
    open_prs: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Filter out issues with opt-out/active labels or open PR coverage."""
    candidates: list[dict[str, Any]] = []
    for issue in issues:
        number = issue.get("number")
        if not isinstance(number, int) or isinstance(number, bool):
            continue
        labels_lower = {name.lower() for name in _extract_label_names(issue)}
        if labels_lower & EXCLUDED_LABELS:
            continue
        if _is_covered_by_open_pr(number, open_prs):
            continue
        candidates.append(issue)
    return candidates


def _truncate_body(body: str | None) -> str:
    text = (body or "").strip()
    if len(text) <= MAX_BODY_CHARS:
        return text
    return text[:MAX_BODY_CHARS] + "\n...[truncated]"


def _build_judge_prompt(
    candidates: list[dict[str, Any]],
    open_prs: list[dict[str, Any]],
    recent_commits: list[str],
    max_select: int,
) -> str:
    compact_candidates = [
        {
            "number": c["number"],
            "title": c.get("title") or "",
            "labels": _extract_label_names(c),
            "body": _truncate_body(c.get("body")),
        }
        for c in candidates
    ]
    compact_prs = [
        {
            "number": pr.get("number"),
            "title": pr.get("title") or "",
            "headRefName": pr.get("headRefName") or "",
        }
        for pr in open_prs
    ]
    payload = {
        "max_select": max_select,
        "candidates": compact_candidates,
        "open_prs": compact_prs,
        "recent_commits": recent_commits[:10],
    }
    return (
        "You are a read-only issue triage judge for an autonomous coding loop.\n"
        f"Select up to {max_select} concrete, independent, well-scoped open issues "
        "that can be implemented cleanly without conflicting with open PRs or each other.\n"
        "Only select issue numbers present in `candidates`. Skip vague, blocked, or dependent issues.\n"
        "Respond strictly with JSON matching the required schema: "
        '{"selected": [{"issue": <int>, "reason": <str>}], "skipped": [{"issue": <int>, "reason": <str>}]}.\n\n'
        f"Context:\n{json.dumps(payload, indent=2)}\n"
    )


def _validate_and_filter_judge_output(
    raw_text: str,
    candidates: list[dict[str, Any]],
    max_select: int,
) -> dict[str, list[dict[str, Any]]]:
    try:
        data = json.loads(raw_text)
    except json.JSONDecodeError as exc:
        raise JudgeError(f"Judge returned malformed JSON: {exc}") from exc

    if not isinstance(data, dict):
        raise JudgeError("Judge output must be a JSON object")

    for key in ("selected", "skipped"):
        if key not in data or not isinstance(data[key], list):
            raise JudgeError(f"Judge output missing list field {key!r}")

    valid_numbers = {
        c["number"]
        for c in candidates
        if isinstance(c.get("number"), int) and not isinstance(c.get("number"), bool)
    }

    def _clean_list(items: list[Any], *, limit: int | None = None) -> list[dict[str, Any]]:
        cleaned: list[dict[str, Any]] = []
        seen: set[int] = set()
        for entry in items:
            if not isinstance(entry, dict):
                raise JudgeError("Judge list entries must be JSON objects")
            issue_num = entry.get("issue")
            reason = entry.get("reason")
            if not isinstance(issue_num, int) or isinstance(issue_num, bool):
                raise JudgeError(f"Invalid issue number in judge output: {issue_num!r}")
            if not isinstance(reason, str):
                raise JudgeError(f"Invalid reason in judge output for issue #{issue_num}")
            if issue_num not in valid_numbers or issue_num in seen:
                continue
            seen.add(issue_num)
            cleaned.append({"issue": issue_num, "reason": reason})
            if limit is not None and len(cleaned) >= limit:
                break
        return cleaned

    selected = _clean_list(data["selected"], limit=max(0, max_select))
    skipped = _clean_list(data["skipped"])
    return {"selected": selected, "skipped": skipped}


def judge_issues(
    candidates: list[dict[str, Any]],
    open_prs: list[dict[str, Any]],
    recent_commits: list[str],
    *,
    max_select: int,
    backend: str = "agy",
    model: str | None = None,
    custom_cmd: str | None = None,
    timeout_seconds: int = 120,
    env: dict[str, str] | None = None,
    cwd: Path | str | None = None,
) -> dict[str, list[dict[str, Any]]]:
    """Run the configured LLM judge backend and return validated selected/skipped issues."""
    prompt = _build_judge_prompt(candidates, open_prs, recent_commits, max_select)

    with tempfile.TemporaryDirectory(prefix="bolt-loop-judge-") as tmpdir:
        tmp_path = Path(tmpdir)
        schema_path = tmp_path / "judge_schema.json"
        schema_path.write_text(json.dumps(JUDGE_SCHEMA), encoding="utf-8")

        stdin_data: str | None = None
        out_path: Path | None = None

        if backend == "agy":
            cmd = [
                "agy",
                "-p",
                prompt,
                "--json-schema",
                str(schema_path),
                "--disable-slash-commands",
                "--sandbox",
                "--print-timeout",
                f"{timeout_seconds}s",
            ]
            if model:
                cmd.extend(["--model", model])
        elif backend == "codex":
            out_path = tmp_path / "codex_out.json"
            cmd = [
                "codex",
                "exec",
                "--sandbox",
                "read-only",
                "--ephemeral",
                "--output-schema",
                str(schema_path),
                "-o",
                str(out_path),
            ]
            if model:
                cmd.extend(["-m", model])
            cmd.append("-")
            stdin_data = prompt
        elif backend == "cmd":
            if not custom_cmd:
                raise JudgeError("custom_cmd is required when backend='cmd'")
            cmd = shlex.split(custom_cmd)
            if not cmd:
                raise JudgeError("custom_cmd is empty")
            stdin_data = prompt
        else:
            raise JudgeError(f"Unsupported judge backend: {backend!r}")

        try:
            proc = subprocess.run(
                cmd,
                input=stdin_data,
                capture_output=True,
                text=True,
                timeout=timeout_seconds,
                env=env,
                cwd=cwd,
            )
        except FileNotFoundError as exc:
            raise JudgeError(f"Judge executable not found: {cmd[0]!r}") from exc
        except subprocess.TimeoutExpired as exc:
            raise JudgeError(f"Judge timed out after {timeout_seconds}s") from exc
        except OSError as exc:
            raise JudgeError(f"Failed to execute judge: {exc}") from exc

        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or "").strip()
            raise JudgeError(
                f"Judge backend {backend!r} exited with status {proc.returncode}: {detail}"
            )

        if out_path is not None:
            if not out_path.is_file():
                raise JudgeError(f"Codex judge did not write output file: {out_path}")
            raw_output = out_path.read_text(encoding="utf-8")
        else:
            raw_output = proc.stdout

    return _validate_and_filter_judge_output(raw_output, candidates, max_select)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="bolt-loop",
        description="Autonomous nightly Bolt issue-loop runner with swappable LLM judge.",
    )
    parser.add_argument(
        "--repo",
        action="append",
        dest="repos",
        default=None,
        help="Path to a git repository (repeatable; defaults to current working directory).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Read-only mode: fetch, pre-filter, and run judge without locking, editing, or launching.",
    )
    parser.add_argument(
        "--judge",
        choices=["agy", "codex", "cmd"],
        default="agy",
        help="LLM judge backend (default: agy).",
    )
    parser.add_argument("--judge-model", default=None, help="Optional model override for judge.")
    parser.add_argument(
        "--judge-cmd",
        default=None,
        help="Custom judge command (required for --judge cmd; disallowed otherwise).",
    )
    parser.add_argument(
        "--max-issues",
        type=int,
        default=3,
        help="Global maximum issues to process across all repos (default: 3).",
    )
    parser.add_argument(
        "--cutoff",
        default=None,
        help="Optional 24-hour HH:MM local cutoff time (e.g. 06:00).",
    )
    parser.add_argument(
        "--issue-timeout-minutes",
        type=int,
        default=90,
        help="Per-issue completion timeout in minutes (default: 90).",
    )
    parser.add_argument(
        "--poll-interval-seconds",
        type=int,
        default=60,
        help="Seconds between PR completion polls (default: 60).",
    )
    parser.add_argument(
        "--lock-file",
        default="~/.local/state/bolt-loop/runner.lock",
        help="Path to exclusive flock file (default: ~/.local/state/bolt-loop/runner.lock).",
    )
    parser.add_argument(
        "--log-dir",
        default="~/.local/state/bolt-loop/logs",
        help="Directory for JSON run summary logs (default: ~/.local/state/bolt-loop/logs).",
    )
    return parser


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    return build_parser().parse_args(argv)


def _err(msg: str) -> None:
    print(f"bolt-loop: {msg}", file=sys.stderr)


def _validate_repo(repo_str: str, env: dict[str, str]) -> Path | None:
    path = Path(repo_str).expanduser().resolve()
    if not path.is_dir():
        _err(f"Repository path does not exist or is not a directory: {repo_str}")
        return None
    try:
        proc = subprocess.run(
            ["git", "rev-parse", "--is-inside-work-tree"],
            cwd=path,
            env=env,
            capture_output=True,
            text=True,
        )
    except OSError as exc:
        _err(f"Failed to run git in {path}: {exc}")
        return None
    if proc.returncode != 0 or proc.stdout.strip() != "true":
        _err(f"Path is not a git repository: {path}")
        return None
    return path


def _fetch_gh_json(
    args: list[str],
    *,
    cwd: Path,
    env: dict[str, str],
) -> list[dict[str, Any]]:
    try:
        proc = subprocess.run(
            ["gh", *args],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
        )
    except OSError as exc:
        raise RuntimeError(f"Failed to execute gh {' '.join(args)}: {exc}") from exc
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()
        raise RuntimeError(f"gh {' '.join(args)} failed (exit {proc.returncode}): {detail}")
    try:
        parsed = json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"gh {' '.join(args)} returned invalid JSON: {exc}") from exc
    if not isinstance(parsed, list):
        raise RuntimeError(f"gh {' '.join(args)} returned unexpected JSON type")
    return parsed


def _fetch_recent_commits(cwd: Path, env: dict[str, str]) -> list[str]:
    try:
        proc = subprocess.run(
            ["git", "log", "-n", "10", "--oneline"],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
        )
    except OSError:
        return []
    if proc.returncode != 0:
        return []
    return [line for line in proc.stdout.splitlines() if line.strip()]


def _best_effort_issue_edit(
    issue_num: int,
    *,
    add_labels: list[str] | None = None,
    remove_labels: list[str] | None = None,
    cwd: Path,
    env: dict[str, str],
) -> None:
    cmd = ["gh", "issue", "edit", str(issue_num)]
    for label in add_labels or []:
        cmd.extend(["--add-label", label])
    for label in remove_labels or []:
        cmd.extend(["--remove-label", label])
    try:
        proc = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True)
        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or "").strip()
            _err(f"Warning: failed to update labels on issue #{issue_num}: {detail}")
    except OSError as exc:
        _err(f"Warning: failed to run gh issue edit on issue #{issue_num}: {exc}")


def _build_worker_context(issue_num: int) -> str:
    return (
        f"Run an autonomous Bolt for GitHub issue #{issue_num}. "
        "Complete analysis, specification, tests, implementation, and verification, "
        "then open a Draft PR (Gate D) and stop. "
        "Do NOT merge the PR and do NOT run poll-wait for PR merge."
    )


def _execute_issue(
    issue_num: int,
    candidate: dict[str, Any],
    *,
    repo_path: Path,
    issue_timeout_minutes: int,
    poll_interval_seconds: int,
    now_fn: Callable[[], datetime],
    sleep_fn: Callable[[float], None],
    env: dict[str, str],
) -> dict[str, Any]:
    ready_labels = [
        name for name in _extract_label_names(candidate) if name.lower() == "ready"
    ]
    _best_effort_issue_edit(
        issue_num,
        add_labels=["in-progress"],
        remove_labels=ready_labels,
        cwd=repo_path,
        env=env,
    )

    branch = f"feat/issue-{issue_num}"
    context = _build_worker_context(issue_num)
    try:
        spawn_proc = subprocess.run(
            [
                "agent-worktree",
                "--branch",
                branch,
                "--issue",
                str(issue_num),
                "--context",
                context,
            ],
            cwd=repo_path,
            env=env,
            capture_output=True,
            text=True,
        )
    except OSError as exc:
        _err(f"Failed to launch agent-worktree for issue #{issue_num}: {exc}")
        _best_effort_issue_edit(
            issue_num,
            remove_labels=["in-progress"],
            add_labels=["needs-human"],
            cwd=repo_path,
            env=env,
        )
        return {"issue": issue_num, "outcome": "spawn_failed"}

    if spawn_proc.returncode != 0:
        _best_effort_issue_edit(
            issue_num,
            remove_labels=["in-progress"],
            add_labels=["needs-human"],
            cwd=repo_path,
            env=env,
        )
        return {"issue": issue_num, "outcome": "spawn_failed"}

    try:
        spawn_data = json.loads(spawn_proc.stdout) if spawn_proc.stdout.strip() else {}
    except json.JSONDecodeError:
        spawn_data = {}

    if isinstance(spawn_data, dict) and spawn_data.get("status") == "already_running":
        _best_effort_issue_edit(
            issue_num,
            remove_labels=["in-progress"],
            add_labels=["needs-human"],
            cwd=repo_path,
            env=env,
        )
        return {"issue": issue_num, "outcome": "already_running"}

    deadline = now_fn() + timedelta(minutes=issue_timeout_minutes)
    while True:
        try:
            poll_proc = subprocess.run(
                [
                    "gh",
                    "pr",
                    "list",
                    "--head",
                    branch,
                    "--state",
                    "open",
                    "--json",
                    "url,isDraft",
                ],
                cwd=repo_path,
                env=env,
                capture_output=True,
                text=True,
            )
            if poll_proc.returncode == 0:
                prs = json.loads(poll_proc.stdout)
                if isinstance(prs, list) and prs:
                    pr_url = str(prs[0].get("url") or "")
                    _best_effort_issue_edit(
                        issue_num,
                        remove_labels=["in-progress"],
                        add_labels=["in-review"],
                        cwd=repo_path,
                        env=env,
                    )
                    return {"issue": issue_num, "outcome": "pr_opened", "pr_url": pr_url}
            else:
                detail = (poll_proc.stderr or poll_proc.stdout or "").strip()
                _err(f"Warning: transient gh pr list error for issue #{issue_num}: {detail}")
        except (OSError, json.JSONDecodeError) as exc:
            _err(f"Warning: transient poll error for issue #{issue_num}: {exc}")

        if now_fn() >= deadline:
            _best_effort_issue_edit(
                issue_num,
                remove_labels=["in-progress"],
                add_labels=["needs-human"],
                cwd=repo_path,
                env=env,
            )
            return {"issue": issue_num, "outcome": "timeout"}

        sleep_fn(poll_interval_seconds)


def run_loop(
    argv: list[str] | None = None,
    *,
    now_fn: Callable[[], datetime] = datetime.now,
    sleep_fn: Callable[[float], None] = time.sleep,
    env: dict[str, str] | None = None,
) -> tuple[int, dict[str, Any]]:
    """Run the bolt-loop workflow and return `(exit_code, summary_dict)`."""
    run_env = dict(os.environ if env is None else env)
    try:
        args = parse_args(argv)
    except SystemExit as exc:
        code = exc.code if isinstance(exc.code, int) else 2
        return code, {}

    # Semantic CLI validation
    if args.judge == "cmd" and not args.judge_cmd:
        _err("--judge-cmd is required when --judge cmd is selected")
        return 2, {}
    if args.judge != "cmd" and args.judge_cmd is not None:
        _err("--judge-cmd is only valid when --judge cmd is selected")
        return 2, {}
    if args.max_issues < 1:
        _err("--max-issues must be >= 1")
        return 2, {}
    if args.issue_timeout_minutes < 1:
        _err("--issue-timeout-minutes must be >= 1")
        return 2, {}
    if args.poll_interval_seconds < 1:
        _err("--poll-interval-seconds must be >= 1")
        return 2, {}

    start_dt = now_fn()
    cutoff_dt: datetime | None = None
    if args.cutoff is not None:
        try:
            cutoff_dt = resolve_cutoff(args.cutoff, start_dt)
        except ValueError as exc:
            _err(str(exc))
            return 2, {}

    raw_repos = args.repos if args.repos else [os.getcwd()]
    repo_paths: list[Path] = []
    for raw_repo in raw_repos:
        validated = _validate_repo(raw_repo, run_env)
        if validated is None:
            return 2, {}
        repo_paths.append(validated)

    lock_fh = None
    if not args.dry_run:
        lock_path = Path(args.lock_file).expanduser()
        lock_path.parent.mkdir(parents=True, exist_ok=True)
        lock_fh = lock_path.open("a+", encoding="utf-8")
        try:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            lock_fh.close()
            if exc.errno in (errno.EAGAIN, errno.EACCES, errno.EWOULDBLOCK):
                _err(f"Another bolt-loop instance holds lock: {lock_path}")
                return 3, {}
            _err(f"Failed to acquire lock {lock_path}: {exc}")
            return 2, {}

    try:
        processed = 0
        repo_summaries: list[dict[str, Any]] = []

        for repo_path in repo_paths:
            remaining = args.max_issues - processed
            if remaining <= 0 or (cutoff_dt is not None and now_fn() >= cutoff_dt):
                repo_summaries.append(
                    {
                        "repo": str(repo_path),
                        "selected": [],
                        "skipped": [],
                        "results": [],
                    }
                )
                continue

            try:
                open_issues = _fetch_gh_json(
                    [
                        "issue",
                        "list",
                        "--state",
                        "open",
                        "--limit",
                        "50",
                        "--json",
                        "number,title,body,labels",
                    ],
                    cwd=repo_path,
                    env=run_env,
                )
                open_prs = _fetch_gh_json(
                    [
                        "pr",
                        "list",
                        "--state",
                        "open",
                        "--limit",
                        "50",
                        "--json",
                        "number,title,headRefName,body",
                    ],
                    cwd=repo_path,
                    env=run_env,
                )
            except RuntimeError as exc:
                _err(str(exc))
                return 2, {}

            recent_commits = _fetch_recent_commits(repo_path, run_env)
            candidates = prefilter_issues(open_issues, open_prs)

            if not candidates:
                repo_summaries.append(
                    {
                        "repo": str(repo_path),
                        "selected": [],
                        "skipped": [],
                        "results": [],
                    }
                )
                continue

            try:
                judgment = judge_issues(
                    candidates,
                    open_prs,
                    recent_commits,
                    max_select=remaining,
                    backend=args.judge,
                    model=args.judge_model,
                    custom_cmd=args.judge_cmd,
                    env=run_env,
                    cwd=repo_path,
                )
            except JudgeError as exc:
                _err(str(exc))
                return 2, {}

            selected = judgment["selected"]
            skipped = judgment["skipped"]
            results: list[dict[str, Any]] = []

            if not args.dry_run:
                candidate_map = {c["number"]: c for c in candidates}
                for item in selected:
                    issue_num = item["issue"]
                    if processed >= args.max_issues:
                        results.append({"issue": issue_num, "outcome": "cap_reached"})
                        continue
                    if cutoff_dt is not None and now_fn() >= cutoff_dt:
                        results.append({"issue": issue_num, "outcome": "cutoff_reached"})
                        continue
                    processed += 1
                    outcome = _execute_issue(
                        issue_num,
                        candidate_map[issue_num],
                        repo_path=repo_path,
                        issue_timeout_minutes=args.issue_timeout_minutes,
                        poll_interval_seconds=args.poll_interval_seconds,
                        now_fn=now_fn,
                        sleep_fn=sleep_fn,
                        env=run_env,
                    )
                    results.append(outcome)

            repo_summaries.append(
                {
                    "repo": str(repo_path),
                    "selected": selected,
                    "skipped": skipped,
                    "results": results,
                }
            )

        summary: dict[str, Any] = {
            "dry_run": bool(args.dry_run),
            "judge": args.judge,
            "repos": repo_summaries,
        }
        rendered = json.dumps(summary, indent=2)

        if not args.dry_run:
            log_dir = Path(args.log_dir).expanduser()
            log_dir.mkdir(parents=True, exist_ok=True)
            timestamp = now_fn().strftime("%Y%m%dT%H%M%S")
            log_file = log_dir / f"{timestamp}.json"
            log_file.write_text(rendered + "\n", encoding="utf-8")

        print(rendered)
        return 0, summary
    finally:
        if lock_fh is not None:
            try:
                fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)
            finally:
                lock_fh.close()


def main(argv: list[str] | None = None) -> int:
    exit_code, _ = run_loop(argv)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
