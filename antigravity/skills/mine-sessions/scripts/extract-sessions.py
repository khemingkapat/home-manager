#!/usr/bin/env python3
"""Extract explicit user prompts from past Antigravity (and optional Pi) sessions.

Improvements:
  - Excludes subagent transcripts (metadata.rootConversationId != id)
  - Correctly filters by target --cwd even when ANTIGRAVITY_PROJECT_ID=default-cli-project
  - Automatically includes ~/.herdr/worktrees/<repo> sessions (unless --no-worktrees)
  - Avoids cross-repo mention pollution by matching each session's primary workspace
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.request
from collections import Counter
from pathlib import Path

BRAIN_DIR = Path.home() / ".gemini" / "antigravity-cli" / "brain"
PROJECTS_DIR = Path.home() / ".gemini" / "config" / "projects"
WORKTREES_DIR = Path.home() / ".herdr" / "worktrees"
PI_SESSIONS_DIR = Path.home() / ".pi" / "agent" / "sessions"

SECRET_PATTERNS = [
    re.compile(r"AIza[0-9A-Za-z_-]{20,}"),
    re.compile(r"sk-[A-Za-z0-9_-]{16,}"),
    re.compile(r"gh[pousr]_[A-Za-z0-9]{20,}"),
    re.compile(r"(Bearer\s+)[A-Za-z0-9._-]{20,}"),
    re.compile(r"ssh-(?:ed25519|rsa)\s+[A-Za-z0-9+/=]{20,}"),
]

SUBAGENT_PREFIXES = (
    "You are Auditor ",
    "You are a subagent",
    "You are an independent ",
)


def redact(text: str) -> str:
    for pat in SECRET_PATTERNS:
        if pat.groups:
            text = pat.sub(r"\1[REDACTED]", text)
        else:
            text = pat.sub("[REDACTED]", text)
    return text


def clean_user_text(raw: str, max_chars: int) -> str:
    m = re.search(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", raw, re.S)
    txt = m.group(1) if m else raw
    txt = re.sub(r"\s+", " ", txt).strip()
    txt = redact(txt)
    if len(txt) > max_chars:
        txt = txt[:max_chars].rstrip() + "..."
    return txt


def load_project_folder_map() -> dict[str, str]:
    """Map dedicated projectId -> normalized absolute folder path."""
    mapping: dict[str, str] = {}
    if not PROJECTS_DIR.is_dir():
        return mapping
    for fp in PROJECTS_DIR.glob("*.json"):
        try:
            data = json.loads(fp.read_text(encoding="utf-8"))
        except Exception:
            continue
        pid = data.get("id", "")
        if not pid or pid == "default-cli-project":
            continue
        resources = data.get("projectResources", {}).get("resources", [])
        for r in resources:
            uri = (
                r.get("folderUri")
                or r.get("gitFolder", {}).get("folderUri")
                or ""
            )
            if uri.startswith("file://"):
                mapping[pid] = os.path.abspath(uri[len("file://") :])
                break
    return mapping


def canonical_repo_key(path_str: str) -> str:
    """Derive a stable repo/directory identifier for matching main + worktrees."""
    p = Path(os.path.abspath(path_str))
    home = Path.home()
    try:
        rel = p.relative_to(home)
    except ValueError:
        return p.name
    parts = rel.parts
    if len(parts) >= 2 and parts[0] == "workspace":
        return f"workspace/{parts[1]}"
    if len(parts) >= 3 and parts[0] == ".herdr" and parts[1] == "worktrees":
        return f"workspace/{parts[2]}"
    if len(parts) >= 2 and parts[0] == ".config":
        return f".config/{parts[1]}"
    return p.as_posix()


def detect_primary_repo_key(tpath: Path, target_cwd: str) -> str | None:
    """Determine a session's dominant workspace from path references in its transcript."""
    try:
        with tpath.open(encoding="utf-8", errors="ignore") as f:
            chunk = f.read(262144)
    except OSError:
        return None

    home_esc = re.escape(str(Path.home()))
    counts: Counter[str] = Counter()

    for m in re.finditer(rf"{home_esc}/workspace/([A-Za-z0-9_.-]+)", chunk):
        counts[f"workspace/{m.group(1)}"] += 1
    for m in re.finditer(rf"{home_esc}/\.herdr/worktrees/([A-Za-z0-9_.-]+)", chunk):
        counts[f"workspace/{m.group(1)}"] += 1
    for m in re.finditer(rf"{home_esc}/\.config/([A-Za-z0-9_.-]+)", chunk):
        # Ignore generic ~/.config/direnv or ~/.config/herdr-core noise unless targeted
        name = m.group(1)
        if name not in {"direnv", "herdr-core", "nix"}:
            counts[f".config/{name}"] += 1

    # Also support arbitrary non-standard target paths
    if target_cwd and not counts and target_cwd in chunk:
        return canonical_repo_key(target_cwd)

    if not counts:
        return None
    return counts.most_common(1)[0][0]


def list_via_api(max_pages: int = 8, page_size: int = 100) -> list[dict] | None:
    """Fetch paginated root conversations from ConversationService."""
    addr = os.environ.get("ANTIGRAVITY_LS_ADDRESS")
    csrf = os.environ.get("ANTIGRAVITY_CSRF_TOKEN")
    if not addr or not csrf:
        return None

    all_convs: list[dict] = []
    page_token = None
    try:
        for _ in range(max_pages):
            payload: dict = {"pageSize": page_size, "includeArchived": True}
            if page_token:
                payload["pageToken"] = page_token
            req = urllib.request.Request(
                f"http://{addr}/product.v1.ConversationService/ListConversations",
                data=json.dumps(payload).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "Connect-Protocol-Version": "1",
                    "x-antigravity-csrf-token": csrf,
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=10) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            all_convs.extend(data.get("conversations", []))
            page_token = data.get("nextPageToken")
            if not page_token:
                break
        return all_convs
    except Exception as exc:
        print(
            f"[warn] ConversationService API failed ({exc}); falling back to filesystem scan.",
            file=sys.stderr,
        )
        return None


def list_via_fs() -> list[dict]:
    transcripts = sorted(
        BRAIN_DIR.glob("*/.system_generated/logs/transcript.jsonl"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    return [
        {
            "id": tpath.parents[2].name,
            "metadata": {},
            "annotations": {},
            "state": {"summary": "", "updateTime": ""},
        }
        for tpath in transcripts
    ]


def session_matches_target(
    conv: dict,
    tpath: Path,
    target_cwd: str,
    target_key: str,
    project_map: dict[str, str],
    include_worktrees: bool,
) -> bool:
    pid = conv.get("metadata", {}).get("projectId", "")
    if pid in project_map:
        proj_path = project_map[pid]
        if proj_path == target_cwd:
            return True
        if include_worktrees and canonical_repo_key(proj_path) == target_key:
            return True
        # Dedicated project belonging to a different repo -> skip immediately
        return False

    # default-cli-project or filesystem fallback: inspect primary workspace in transcript
    if not include_worktrees:
        # Strict CWD match: primary repo must match AND exact target_cwd must appear
        try:
            head = tpath.read_text(encoding="utf-8", errors="ignore")[:262144]
        except OSError:
            return False
        if target_cwd not in head:
            return False

    primary = detect_primary_repo_key(tpath, target_cwd)
    return primary == target_key


def read_agy_user_turns(tpath: Path, max_chars: int, max_turns: int) -> list[str]:
    if not tpath.exists():
        return []
    turns: list[str] = []
    try:
        with tpath.open(encoding="utf-8", errors="ignore") as f:
            for line in f:
                if '"USER_INPUT"' not in line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if obj.get("type") == "USER_INPUT" and obj.get("source") == "USER_EXPLICIT":
                    txt = clean_user_text(obj.get("content", ""), max_chars)
                    if txt:
                        turns.append(txt)
                        if len(turns) >= max_turns:
                            break
    except OSError:
        return []
    return turns


def read_pi_sessions(
    target_cwd: str, limit: int, max_chars: int, max_turns: int
) -> list[tuple[str, list[str]]]:
    encoded = "--" + target_cwd.strip("/").replace("/", "-") + "--"
    pdir = PI_SESSIONS_DIR / encoded
    if not pdir.is_dir():
        return []

    files = sorted(pdir.glob("*.jsonl"), key=lambda p: p.stat().st_mtime, reverse=True)
    out: list[tuple[str, list[str]]] = []
    for fp in files:
        turns: list[str] = []
        try:
            with fp.open(encoding="utf-8", errors="ignore") as f:
                for line in f:
                    try:
                        obj = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if obj.get("type") != "message":
                        continue
                    msg = obj.get("message", {})
                    if msg.get("role") != "user":
                        continue
                    content = msg.get("content", "")
                    if isinstance(content, list):
                        content = " ".join(
                            x.get("text", "") for x in content if isinstance(x, dict)
                        )
                    txt = redact(re.sub(r"\s+", " ", str(content)).strip())
                    if len(txt) > max_chars:
                        txt = txt[:max_chars].rstrip() + "..."
                    if txt:
                        turns.append(txt)
                        if len(turns) >= max_turns:
                            break
        except OSError:
            continue
        if turns:
            out.append((fp.name[:26], turns))
            if len(out) >= limit:
                break
    return out


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Mine past Antigravity & Pi user prompts for AGENTS.md optimization."
    )
    parser.add_argument("--limit", type=int, default=20, help="Max Antigravity root conversations (default: 20)")
    parser.add_argument("--pi-limit", type=int, default=8, help="Max Pi sessions (default: 8)")
    parser.add_argument("--max-turns", type=int, default=15, help="Max user turns per session (default: 15)")
    parser.add_argument("--max-chars", type=int, default=280, help="Max chars per turn (default: 280)")
    parser.add_argument("--all-projects", action="store_true", help="Include root conversations across all projects")
    parser.add_argument("--no-worktrees", action="store_true", help="Do not include ~/.herdr/worktrees/<repo> sessions")
    parser.add_argument("--no-pi", action="store_true", help="Skip scanning ~/.pi/agent/sessions")
    parser.add_argument("--include-current", action="store_true", help="Include the active conversation ID")
    parser.add_argument("--cwd", default=os.getcwd(), help="Target workspace path for filtering")
    args = parser.parse_args()

    target_cwd = os.path.abspath(args.cwd)
    target_key = canonical_repo_key(target_cwd)
    include_worktrees = not args.no_worktrees
    current_cid = os.environ.get("ANTIGRAVITY_CONVERSATION_ID", "")
    project_map = load_project_folder_map()

    convs = list_via_api()
    source_mode = "ConversationService API (root-filtered)"
    if convs is None:
        convs = list_via_fs()
        source_mode = "filesystem scan (root-filtered)"

    scope_label = "ALL PROJECTS" if args.all_projects else f"{target_cwd} (key={target_key}, worktrees={include_worktrees})"
    print(f"# Session Prompt Digest ({scope_label})")
    print(f"# Source: {source_mode}\n")

    shown = 0
    skipped_subagents = 0
    for c in convs:
        cid = c.get("id", "")
        if not cid or (not args.include_current and cid == current_cid):
            continue

        # Exclude subagent conversations when API metadata reports a different rootConversationId
        root_id = c.get("metadata", {}).get("rootConversationId")
        if root_id and root_id != cid:
            skipped_subagents += 1
            continue

        tpath = BRAIN_DIR / cid / ".system_generated" / "logs" / "transcript.jsonl"
        if not tpath.exists():
            continue

        if not args.all_projects and not session_matches_target(
            c, tpath, target_cwd, target_key, project_map, include_worktrees
        ):
            continue

        turns = read_agy_user_turns(tpath, args.max_chars, args.max_turns)
        if not turns:
            continue
        if turns[0].startswith(SUBAGENT_PREFIXES):
            skipped_subagents += 1
            continue

        ann = c.get("annotations", {})
        st = c.get("state", {})
        title = ann.get("title") or st.get("summary") or "(untitled)"
        ut = (st.get("updateTime") or "")[:16]
        print(f"## [AGY] {cid[:8]} | {ut} | {title}")
        for t in turns:
            print(f"- {t}")
        print()
        shown += 1
        if shown >= args.limit:
            break

    print(f"<!-- Extracted {shown} root Antigravity conversations (skipped {skipped_subagents} subagents) -->")

    if not args.no_pi and not args.all_projects:
        pi_sessions = read_pi_sessions(target_cwd, args.pi_limit, args.max_chars, args.max_turns)
        if pi_sessions:
            print(f"\n# Pi Sessions ({target_cwd})\n")
            for name, turns in pi_sessions:
                print(f"## [PI] {name}")
                for t in turns:
                    print(f"- {t}")
                print()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
