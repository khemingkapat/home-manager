#!/usr/bin/env python3
"""
PreToolUse hook (write_file|edit_file) for Gate C test lock enforcement.

Reads .aidlc/gate_c_*.manifest in the workspace. If the target file path matches
any locked file in an active manifest, returns {"decision": "deny", ...}.
Otherwise returns {} (no-op, preserving normal permission flow).
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path


def get_git_branch(cwd: Path) -> str:
    try:
        return subprocess.check_output(
            ["git", "rev-parse", "--abbrev-ref", "HEAD"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
    except Exception:
        return ""


def collect_locked_files(cwd: Path) -> dict[Path, str]:
    """Return mapping of resolved Path -> manifest filename for active locked files."""
    aidlc_dir = cwd / ".aidlc"
    if not aidlc_dir.is_dir():
        return {}

    branch = get_git_branch(cwd)
    manifests: list[Path] = []
    if branch.startswith("feat/"):
        unit = branch[len("feat/") :]
        unit_manifest = aidlc_dir / f"gate_c_{unit}.manifest"
        if unit_manifest.exists():
            manifests.append(unit_manifest)

    if not manifests:
        manifests = sorted(aidlc_dir.glob("gate_c_*.manifest"))

    locked: dict[Path, str] = {}
    for mpath in manifests:
        try:
            for line in mpath.read_text(encoding="utf-8").splitlines():
                parts = line.strip().split(maxsplit=1)
                if len(parts) == 2:
                    rel = parts[1].strip().lstrip("@")
                    locked[(cwd / rel).resolve()] = mpath.name
        except Exception:
            continue
    return locked


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"decision": "allow"}))
        return

    cwd_str = payload.get("cwd") or (payload.get("workspacePaths") or [os.getcwd()])[0]
    cwd = Path(cwd_str).resolve()

    locked = collect_locked_files(cwd)
    if not locked:
        print(json.dumps({"decision": "allow"}))
        return

    tool_call = payload.get("toolCall") or {}
    args = tool_call.get("args") or {}
    raw_path = (
        args.get("Path")
        or args.get("path")
        or args.get("TargetFile")
        or args.get("file_path")
        or ""
    )
    if not isinstance(raw_path, str) or not raw_path.strip():
        print(json.dumps({"decision": "allow"}))
        return

    target = Path(raw_path)
    if not target.is_absolute():
        target = cwd / target
    target = target.resolve()

    if target in locked:
        try:
            rel_display = str(target.relative_to(cwd))
        except ValueError:
            rel_display = str(target)
        manifest_name = locked[target]
        print(
            json.dumps(
                {
                    "decision": "deny",
                    "reason": (
                        f'GATE C SECURITY VIOLATION: File "{rel_display}" is LOCKED by '
                        f".aidlc/{manifest_name}. You are strictly forbidden from modifying "
                        "test assertions or verification scripts during construction. "
                        "Fix the production code instead, or escalate to the user if the spec/test is wrong."
                    ),
                }
            )
        )
        return

    print(json.dumps({"decision": "allow"}))


if __name__ == "__main__":
    main()
