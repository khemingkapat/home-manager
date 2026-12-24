#!/usr/bin/env python3
"""
Create (or reuse) a Git worktree under ~/.worktrees/<repo>/<unit>, ensure
direnv is trusted/loaded, and launch `agy --dangerously-skip-permissions` in
a dedicated multiplexer session (default backend: Rex), optionally straight
into `/bolt <unit>`.

Completely GitHub-issue-agnostic: works with a GitHub issue (`--issue`), an
ad-hoc task description (`--context`), or plain `agy` (`--no-bolt` / `--resume`).

Examples:
  # Ad-hoc worktree (no GitHub issue) -> creates branch + worktree + launches /bolt
  python3 ~/.gemini/config/skills/worktree/scripts/spawn-worktree.py \
      --branch feat/warp-shuffle --context "Benchmark warp-shuffle reduction"

  # Issue-backed worktree -> fetches issue title + launches /bolt
  python3 ~/.gemini/config/skills/worktree/scripts/spawn-worktree.py \
      --branch feat/v2-memory --issue 12

  # Plain interactive agy without /bolt
  python3 ~/.gemini/config/skills/worktree/scripts/spawn-worktree.py \
      --branch fix/quick-tweak --no-bolt

  # Resume an existing worktree conversation (`agy -c --dangerously-skip-permissions`)
  python3 ~/.gemini/config/skills/worktree/scripts/spawn-worktree.py \
      --branch feat/v2-memory --resume
"""

from __future__ import annotations

import argparse
import json
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path


BRANCH_PREFIX_RE = re.compile(
    r"^(?:feat|feature|fix|bugfix|hotfix|exp|experiment|docs|chore|refactor|perf|test|ci)/"
)
WORKTREES_ROOT = Path.home() / ".worktrees"
DEFAULT_MODEL = "gemini-4-hydrogen-medium"
DEFAULT_MUX = "rex"


def derive_unit(branch: str) -> str:
    unit = BRANCH_PREFIX_RE.sub("", branch.strip())
    return unit.replace("/", "-")


def sanitize_session_name(raw: str) -> str:
    cleaned = re.sub(r"[^a-z0-9_-]+", "-", raw.lower()).strip("-_")
    return (cleaned or "worktree")[:48]


def get_repo_root(cwd: Path) -> Path:
    try:
        top = subprocess.check_output(
            ["git", "rev-parse", "--show-toplevel"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        if top:
            return Path(top).resolve()
    except Exception:
        pass
    return cwd.resolve()


def git_ref_exists(ref: str, cwd: Path) -> bool:
    p = subprocess.run(
        ["git", "show-ref", "--verify", "--quiet", ref],
        cwd=str(cwd),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return p.returncode == 0


def resolve_default_base(cwd: Path) -> str:
    for candidate in ("refs/remotes/origin/main", "refs/remotes/origin/master"):
        if git_ref_exists(candidate, cwd):
            return candidate.replace("refs/remotes/", "")
    return "HEAD"


def find_existing_worktree_for_branch(branch: str, cwd: Path) -> Path | None:
    try:
        out = subprocess.check_output(
            ["git", "worktree", "list", "--porcelain"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        )
    except Exception:
        return None

    current_path: Path | None = None
    target_ref = f"refs/heads/{branch}"
    for line in out.splitlines():
        if line.startswith("worktree "):
            current_path = Path(line[len("worktree ") :].strip()).resolve()
        elif line.startswith("branch ") and current_path is not None:
            if line[len("branch ") :].strip() == target_ref:
                return current_path
        elif not line.strip():
            current_path = None
    return None


def fetch_issue_title(issue_num: str, cwd: Path) -> str:
    try:
        out = subprocess.check_output(
            ["gh", "issue", "view", str(issue_num), "--json", "title"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        )
        data = json.loads(out)
        return (data.get("title") or "").strip()
    except Exception:
        return ""


def build_shell_command(
    unit: str,
    issue: str | None,
    issue_title: str,
    context: str,
    resume: bool,
    no_bolt: bool,
    model: str = DEFAULT_MODEL,
) -> str:
    agy_parts = ["agy"]
    if resume:
        agy_parts.append("-c")
    if model:
        agy_parts.extend(["--model", model])
    agy_parts.append("--dangerously-skip-permissions")

    if not resume and not no_bolt:
        prompt = f"/bolt {unit}"
        if issue:
            if issue_title:
                prompt += f" (GitHub Issue #{issue}: {issue_title})"
            else:
                prompt += f" (GitHub Issue #{issue})"
        if context:
            prompt += f" — {context}"
        agy_parts.extend(["-i", prompt])

    agy_cmd = " ".join(shlex.quote(p) for p in agy_parts)
    return f"direnv allow . 2>/dev/null || true; exec direnv exec . {agy_cmd}"


# ── Pluggable Multiplexer Backends ───────────────────────────────────────────

def rex_find_session(rex_bin: str, label: str, cwd: Path) -> dict | None:
    try:
        out = subprocess.check_output(
            [rex_bin, "ls", "--json"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        )
        data = json.loads(out)
        for sess in data.get("sessions", []):
            if sess.get("label") == label:
                return sess
    except Exception:
        pass
    return None


def rex_build_cmd(
    session_name: str,
    window_label: str,
    worktree_path: Path,
    shell_cmd: str,
) -> list[str]:
    rex_bin = shutil.which("rex") or "rex"
    return [
        rex_bin,
        "new",
        session_name,
        "--cwd",
        str(worktree_path),
        "--keep-open",
        "--window",
        window_label,
        "--env",
        "REX_SESSION_LOCKED=1",
        "--json",
        "--",
        "bash",
        "-lc",
        shell_cmd,
    ]


def rex_launch(
    session_name: str,
    window_label: str,
    worktree_path: Path,
    shell_cmd: str,
    repo_root: Path,
) -> dict:
    rex_bin = shutil.which("rex") or "rex"
    existing = rex_find_session(rex_bin, session_name, repo_root)
    if existing is not None:
        return {
            "status": "already_running",
            "mux": "rex",
            "session_id": existing.get("session_id"),
            "session_name": session_name,
        }

    cmd = rex_build_cmd(session_name, window_label, worktree_path, shell_cmd)
    out = subprocess.check_output(cmd, cwd=str(repo_root), text=True)
    try:
        res = json.loads(out)
    except json.JSONDecodeError:
        res = {"raw": out.strip()}
    return {
        "status": "launched",
        "mux": "rex",
        "session_name": session_name,
        "mux_result": res,
    }


MUX_BACKENDS = {
    "rex": (rex_build_cmd, rex_launch),
}


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Create/reuse a git worktree and launch agy (optionally into /bolt) in a mux session."
    )
    parser.add_argument("--branch", required=True, help="Git branch name (e.g. feat/v2-memory)")
    parser.add_argument("--base", default="", help="Base ref if creating a new branch (default: origin/main or HEAD)")
    parser.add_argument("--unit", default="", help="Override unit name (default: derived from --branch)")
    parser.add_argument("--issue", default="", help="Optional GitHub issue number for /bolt context")
    parser.add_argument("--issue-title", default="", help="Optional GitHub issue title (auto-fetched via gh if omitted)")
    parser.add_argument("--context", default="", help="Optional free-form goal/context for /bolt (no GitHub issue required)")
    parser.add_argument("--name", default="", help="Override session name (default: <repo>-<unit>)")
    parser.add_argument("--window", default="", help="Override initial tab/window label (default: <unit>)")
    parser.add_argument("--path", default="", help="Override worktree directory path (default: ~/.worktrees/<repo>/<unit>)")
    parser.add_argument("--mux", default=DEFAULT_MUX, choices=sorted(MUX_BACKENDS.keys()), help=f"Multiplexer backend (default: {DEFAULT_MUX})")
    parser.add_argument(
        "--model",
        default=DEFAULT_MODEL,
        help=f"Model for the agy CLI session (default: {DEFAULT_MODEL}; pass empty string to use agy default)",
    )
    parser.add_argument("--resume", action="store_true", help="Launch with `agy -c` instead of starting `/bolt`")
    parser.add_argument("--no-bolt", action="store_true", help="Launch plain `agy --dangerously-skip-permissions` without `/bolt`")
    parser.add_argument("--dry-run", action="store_true", help="Print planned commands without executing")
    args = parser.parse_args()

    cwd = Path.cwd().resolve()
    repo_root = get_repo_root(cwd)
    repo = repo_root.name
    unit = args.unit.strip() or derive_unit(args.branch)
    session_name = sanitize_session_name(args.name.strip() or f"{repo}-{unit}")
    window_label = args.window.strip() or unit
    base = args.base.strip() or resolve_default_base(repo_root)
    branch_exists = git_ref_exists(f"refs/heads/{args.branch}", repo_root)

    existing_wt = find_existing_worktree_for_branch(args.branch, repo_root)
    worktree_path = (
        existing_wt
        if existing_wt is not None
        else (Path(args.path).expanduser().resolve() if args.path.strip() else (WORKTREES_ROOT / repo / unit))
    )

    if existing_wt is not None:
        git_wt_cmd = None
    elif branch_exists:
        git_wt_cmd = ["git", "worktree", "add", str(worktree_path), args.branch]
    else:
        git_wt_cmd = ["git", "worktree", "add", "-b", args.branch, str(worktree_path), base]

    issue_title = args.issue_title.strip()
    if args.issue and not issue_title and not args.resume and not args.no_bolt:
        issue_title = fetch_issue_title(args.issue, repo_root)

    model = args.model.strip()
    shell_cmd = build_shell_command(
        unit=unit,
        issue=args.issue or None,
        issue_title=issue_title,
        context=args.context.strip(),
        resume=args.resume,
        no_bolt=args.no_bolt,
        model=model,
    )

    build_mux_cmd, launch_mux = MUX_BACKENDS[args.mux]
    mux_cmd = build_mux_cmd(session_name, window_label, worktree_path, shell_cmd)

    if args.dry_run:
        print(json.dumps({
            "mux": args.mux,
            "unit": unit,
            "session_name": session_name,
            "window_label": window_label,
            "model": model,
            "branch": args.branch,
            "branch_exists": branch_exists,
            "worktree_path": str(worktree_path),
            "worktree_reused": existing_wt is not None,
            "git_worktree_cmd": git_wt_cmd,
            "mux_cmd": mux_cmd,
        }, indent=2))
        return 0

    if git_wt_cmd is not None:
        worktree_path.parent.mkdir(parents=True, exist_ok=True)
        subprocess.check_call(git_wt_cmd, cwd=str(repo_root))

    result = launch_mux(session_name, window_label, worktree_path, shell_cmd, repo_root)
    result.update({
        "branch": args.branch,
        "unit": unit,
        "model": model,
        "worktree_path": str(worktree_path),
    })
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
