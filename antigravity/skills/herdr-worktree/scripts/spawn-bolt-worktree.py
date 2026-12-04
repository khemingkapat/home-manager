#!/usr/bin/env python3
"""
Create (or reuse) a Git worktree under ~/.herdr/worktrees/<repo>/<unit>, ensure
direnv is trusted/loaded, and launch `agy --dangerously-skip-permissions` in
Herdr GUI (`hc` / herdr-core), optionally straight into `/bolt <unit>`.

Completely GitHub-issue-agnostic: works with a GitHub issue (`--issue`), an
ad-hoc task description (`--context`), or plain `agy` (`--no-bolt` / `--resume`).

Examples:
  # Ad-hoc worktree (no GitHub issue) -> creates branch + worktree + launches /bolt in hc
  python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
      --branch feat/warp-shuffle --context "Benchmark warp-shuffle reduction"

  # Issue-backed worktree -> fetches issue title + launches /bolt in hc
  python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
      --branch feat/v2-memory --issue 12

  # Plain interactive agy without /bolt
  python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
      --branch fix/quick-tweak --no-bolt

  # Resume an existing worktree conversation (`agy -c --dangerously-skip-permissions`)
  python3 ~/.gemini/config/skills/herdr-worktree/scripts/spawn-bolt-worktree.py \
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
WORKTREES_ROOT = Path.home() / ".herdr" / "worktrees"
DEFAULT_MODEL = "gemini-4-hydrogen-medium"


def resolve_hc_bin() -> str:
    found = shutil.which("hc")
    if found:
        return found
    fallback = Path.home() / ".local" / "bin" / "hc"
    if fallback.is_file():
        return str(fallback)
    return "hc"


def derive_unit(branch: str) -> str:
    unit = BRANCH_PREFIX_RE.sub("", branch.strip())
    return unit.replace("/", "-")


def sanitize_hc_name(raw: str) -> str:
    """hc --name requires 1-32 chars of [a-z0-9-_]."""
    cleaned = re.sub(r"[^a-z0-9_-]+", "-", raw.lower()).strip("-_")
    return (cleaned or "bolt")[:32]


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


def find_live_hc_terminal(hc_bin: str, name: str, cwd: Path) -> dict | None:
    try:
        out = subprocess.check_output(
            [hc_bin, "ls", "--json"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        )
        data = json.loads(out)
        for term in data.get("terminals", []):
            if term.get("name") == name and term.get("state") == "live":
                return term
    except Exception:
        pass
    return None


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


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Create/reuse a git worktree and launch agy (optionally into /bolt) via hc."
    )
    parser.add_argument("--branch", required=True, help="Git branch name (e.g. feat/v2-memory)")
    parser.add_argument("--base", default="", help="Base ref if creating a new branch (default: origin/main or HEAD)")
    parser.add_argument("--unit", default="", help="Override unit name (default: derived from --branch)")
    parser.add_argument("--issue", default="", help="Optional GitHub issue number for /bolt context")
    parser.add_argument("--issue-title", default="", help="Optional GitHub issue title (auto-fetched via gh if omitted)")
    parser.add_argument("--context", default="", help="Optional free-form goal/context for /bolt (no GitHub issue required)")
    parser.add_argument("--name", default="", help="Override hc terminal name (default: <repo>-<unit>, max 32 chars)")
    parser.add_argument("--space", default="", help="Override Herdr GUI space id (default: same as hc terminal name)")
    parser.add_argument("--tab", default="", help="Override Herdr GUI tab id (default: <hc-name>-1)")
    parser.add_argument("--path", default="", help="Override worktree directory path (default: ~/.herdr/worktrees/<repo>/<unit>)")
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
    hc_bin = resolve_hc_bin()
    hc_name = sanitize_hc_name(args.name.strip() or f"{repo}-{unit}")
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

    space_id = args.space.strip() or hc_name
    tab_id = args.tab.strip() or f"{hc_name}-1"

    hc_cmd = [
        hc_bin,
        "run",
        "--json",
        "--bg",
        "--no-parent",
        "--outlive-parent",
        "--keep",
        "--cwd",
        str(worktree_path),
        "--name",
        hc_name,
        "--label",
        f"herdr.space={space_id}",
        "--label",
        f"herdr.tab={tab_id}",
        "--label",
        f"repo={repo}",
        "--label",
        f"unit={unit}",
        "--label",
        f"branch={args.branch}",
        "--",
        "bash",
        "-lc",
        shell_cmd,
    ]

    if args.dry_run:
        print(json.dumps({
            "unit": unit,
            "hc_name": hc_name,
            "model": model,
            "branch": args.branch,
            "branch_exists": branch_exists,
            "worktree_path": str(worktree_path),
            "worktree_reused": existing_wt is not None,
            "git_worktree_cmd": git_wt_cmd,
            "hc_cmd": hc_cmd,
        }, indent=2))
        return 0

    # 1. Create git worktree if it does not already exist
    if git_wt_cmd is not None:
        worktree_path.parent.mkdir(parents=True, exist_ok=True)
        subprocess.check_call(git_wt_cmd, cwd=str(repo_root))

    # 2. Avoid duplicating an already-live hc terminal with the same name
    live = find_live_hc_terminal(hc_bin, hc_name, repo_root)
    if live is not None:
        addr = live.get("address") or hc_name
        # Ensure herdr-app Spaces sidebar visibility even if the live terminal lacked labels
        subprocess.run(
            [hc_bin, "label", str(addr), f"herdr.space={space_id}", f"herdr.tab={tab_id}"],
            cwd=str(repo_root),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        print(json.dumps({
            "status": "already_running",
            "address": addr,
            "name": hc_name,
            "herdr_space": space_id,
            "herdr_tab": tab_id,
            "worktree_path": str(worktree_path),
            "branch": args.branch,
            "unit": unit,
        }, indent=2))
        return 0

    # 3. Launch in Herdr GUI via hc
    out = subprocess.check_output(hc_cmd, cwd=str(repo_root), text=True)
    try:
        hc_res = json.loads(out)
    except json.JSONDecodeError:
        hc_res = {"raw": out.strip()}

    print(json.dumps({
        "status": "launched",
        "branch": args.branch,
        "unit": unit,
        "hc_name": hc_name,
        "model": model,
        "worktree_path": str(worktree_path),
        "hc_result": hc_res,
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
