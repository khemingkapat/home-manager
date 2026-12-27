#!/usr/bin/env python3
"""Launch agy or Codex in a managed Git worktree and Rex session."""

from __future__ import annotations

import argparse
import json
import os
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


def harness_file(worktree: Path) -> Path:
    git_dir = subprocess.check_output(
        ["git", "rev-parse", "--absolute-git-dir"], cwd=worktree, text=True
    ).strip()
    return Path(git_dir) / "agent-worktree-harness"


def build_shell_command(harness: str, model: str, mode: str, prompt: str) -> str:
    worker = [harness]
    if mode == "resume":
        worker.extend(["-c"] if harness == "agy" else ["resume", "--last"])
    if model:
        worker.extend(["--model", model])
    if harness == "agy":
        worker.append("--dangerously-skip-permissions")
        if mode in ("bolt", "prompt"):
            worker.extend(["-i", prompt])
    elif mode == "prompt":
        worker.extend(["--", prompt])

    return f"direnv allow . 2>/dev/null || true; exec direnv exec . {shlex.join(worker)}"


# ── Pluggable Multiplexer Backends ───────────────────────────────────────────

def session_file(worktree: Path) -> Path:
    return harness_file(worktree).with_name("agent-worktree-rex-session")


def rex_sessions(cwd: Path) -> list[dict]:
    out = subprocess.check_output(["rex", "ls", "--json"], cwd=cwd, text=True)
    return json.loads(out)["sessions"]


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
    cmd = rex_build_cmd(session_name, window_label, worktree_path, shell_cmd)
    out = subprocess.check_output(cmd, cwd=str(repo_root), text=True)
    res = json.loads(out)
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
        description="Create/reuse a git worktree and launch agy or Codex in a mux session."
    )
    parser.add_argument("--branch", required=True, help="Git branch name (e.g. feat/v2-memory)")
    parser.add_argument("--base", default="", help="Base ref if creating a new branch (default: origin/main or HEAD)")
    parser.add_argument("--unit", default="", help="Override unit name (default: derived from --branch)")
    parser.add_argument("--issue", default="", help="Optional GitHub issue number for worker context")
    parser.add_argument("--issue-title", default="", help="Optional GitHub issue title (auto-fetched via gh if omitted)")
    parser.add_argument("--context", default="", help="Optional free-form goal/context for the worker (no GitHub issue required)")
    parser.add_argument("--name", default="", help="Override session name (default: <repo>-<unit>)")
    parser.add_argument("--window", default="", help="Override initial tab/window label (default: <unit>)")
    parser.add_argument("--path", default="", help="Override worktree directory path (default: ~/.worktrees/<repo>/<unit>)")
    parser.add_argument("--mux", default=DEFAULT_MUX, choices=sorted(MUX_BACKENDS.keys()), help=f"Multiplexer backend (default: {DEFAULT_MUX})")
    parser.add_argument("--harness", choices=("agy", "codex"), help="Override the remembered or configured worker")
    parser.add_argument("--model", help=f"Worker model (agy defaults to {DEFAULT_MODEL}, Codex uses its own default)")
    parser.add_argument("--resume", action="store_true", help="Resume the last conversation in this worktree")
    parser.add_argument("--no-bolt", action="store_true", help="Skip automatic /bolt, retaining supplied context")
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

    remembered = None
    if existing_wt is not None:
        marker = harness_file(existing_wt)
        if marker.exists():
            remembered = marker.read_text().strip()

    harness = args.harness
    if harness is None and args.resume:
        harness = remembered
    use_default = harness is None
    if use_default:
        harness = os.environ.get("AGENT_WORKTREE_HARNESS", "agy")
    if harness not in ("agy", "codex"):
        parser.error(f"invalid harness {harness!r}, expected agy or codex")

    has_context = bool(args.context or args.issue)
    pending = "send_required" if has_context else "none"
    if not args.dry_run:
        if not shutil.which(args.mux):
            parser.error(f"missing executable: {args.mux}")
        sessions = rex_sessions(repo_root)
        if existing_wt is not None:
            saved = session_file(existing_wt)
            session_id = saved.read_text().strip() if saved.exists() else None
            for session in sessions:
                if session_id and session["session_id"] == session_id:
                    if remembered not in ("agy", "codex"):
                        parser.error("cannot verify running worker harness")
                    if args.harness and args.harness != remembered:
                        parser.error(f"running worker uses {remembered}, requested {args.harness}")
                    print(json.dumps({
                        "status": "already_running",
                        "mux": args.mux,
                        "session_id": session_id,
                        "session_name": session["label"],
                        "worktree_path": str(existing_wt),
                        "branch": args.branch,
                        "harness": remembered,
                        "handoff": pending,
                    }, indent=2))
                    return 0
        if any(s["label"] == session_name for s in sessions):
            parser.error(f"Rex session label {session_name!r} is in use by an unverified session. "
                         "Inspect it before choosing another name.")

    if use_default:
        other = "codex" if harness == "agy" else "agy"
        if not shutil.which(harness) and shutil.which(other):
            if args.model:
                parser.error(f"{harness} unavailable, choose --harness explicitly with --model")
            print(f"{harness} unavailable, using {other}", file=sys.stderr)
            harness = other
    if not args.dry_run:
        for executable in (harness, "direnv"):
            if not shutil.which(executable):
                parser.error(f"missing executable: {executable}")

    model = DEFAULT_MODEL if harness == "agy" else ""
    if args.model is not None:
        model = args.model.strip()
    mode = "resume" if args.resume else "plain"
    prompt = ""
    if not args.resume:
        if harness == "agy" and not args.no_bolt:
            mode = "bolt"
            prompt = f"/bolt {unit}"
        elif has_context:
            mode = "prompt"
        if args.issue:
            title = args.issue_title.strip() or fetch_issue_title(args.issue, repo_root)
            issue = f"GitHub Issue #{args.issue}" + (f": {title}" if title else "")
            prompt = f"{prompt} ({issue})" if prompt else issue
        if args.context:
            prompt = f"{prompt} — {args.context}" if prompt else args.context

    shell_cmd = build_shell_command(harness, model, mode, prompt)
    worker = {"harness": harness, "mode": mode, "model": model,
              "handoff": pending if args.resume or not has_context else "startup"}

    build_mux_cmd, launch_mux = MUX_BACKENDS[args.mux]
    mux_cmd = build_mux_cmd(session_name, window_label, worktree_path, shell_cmd)

    if args.dry_run:
        print(json.dumps({
            "mux": args.mux,
            "unit": unit,
            "session_name": session_name,
            "window_label": window_label,
            **worker,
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
        subprocess.check_call(git_wt_cmd, cwd=str(repo_root), stdout=sys.stderr)

    result = launch_mux(session_name, window_label, worktree_path, shell_cmd, repo_root)
    session_file(worktree_path).write_text(result["mux_result"]["session_id"] + "\n")
    harness_file(worktree_path).write_text(harness + "\n")
    result.update({
        "branch": args.branch,
        "unit": unit,
        **worker,
        "worktree_path": str(worktree_path),
    })
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
