#!/usr/bin/env python3
"""
SessionStart hook for the AI-DLC plugin.

Detects active unit, phase, and Gate C locked test files from git branch,
unit spec Status header, and .aidlc/gate_c_<unit>.manifest.
Outputs {} (no-op) on repos/branches without active AI-DLC state.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path


def get_git_branch(cwd: Path) -> str:
    try:
        out = subprocess.check_output(
            ["git", "rev-parse", "--abbrev-ref", "HEAD"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        return out or "unknown"
    except Exception:
        return "unknown"


def read_locked_files(manifest_path: Path) -> list[str]:
    files: list[str] = []
    try:
        for line in manifest_path.read_text(encoding="utf-8").splitlines():
            parts = line.strip().split(maxsplit=1)
            if len(parts) == 2:
                files.append(parts[1].strip())
    except Exception:
        pass
    return files


def detect_phase(spec_path: Path, manifest_path: Path) -> str:
    if spec_path.exists():
        try:
            content = spec_path.read_text(encoding="utf-8")
            m = re.search(r"^Status:\s*([^\n\r]+)", content, flags=re.MULTILINE)
            status = m.group(1).strip().lower() if m else ""
            if "done" in status:
                return "closure"
            if "tests-locked" in status or manifest_path.exists():
                return "construction"
            if "approved" in status:
                return "gate-c"
            return "inception"
        except Exception:
            return "inception"
    if manifest_path.exists():
        return "construction"
    return "inception"


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print("{}")
        return

    cwd_str = payload.get("cwd") or (payload.get("workspacePaths") or [os.getcwd()])[0]
    cwd = Path(cwd_str).resolve()
    branch = get_git_branch(cwd)

    unit = ""
    if branch.startswith("feat/"):
        unit = branch[len("feat/") :]

    aidlc_dir = cwd / ".aidlc"
    manifest_path = aidlc_dir / f"gate_c_{unit}.manifest" if unit else Path()
    spec_path = cwd / "docs" / "aidlc" / "units" / f"{unit}.md" if unit else Path()

    # Fallback: if not on feat/<unit>, check if any active manifest exists in .aidlc/
    if not unit and aidlc_dir.is_dir():
        manifests = sorted(aidlc_dir.glob("gate_c_*.manifest"))
        if len(manifests) == 1:
            manifest_path = manifests[0]
            unit = manifest_path.name[len("gate_c_") : -len(".manifest")]
            spec_path = cwd / "docs" / "aidlc" / "units" / f"{unit}.md"

    has_spec = bool(unit and spec_path.exists())
    has_manifest = bool(unit and manifest_path.exists())

    if not has_spec and not has_manifest:
        print("{}")
        return

    phase = detect_phase(spec_path, manifest_path)
    locked_files = read_locked_files(manifest_path) if has_manifest else []

    lines = [
        f"[AI-DLC Active State] unit={unit} | branch={branch} | phase={phase}",
    ]
    if has_spec:
        lines.append(f"- Spec: {spec_path.relative_to(cwd)}")
    if locked_files:
        lines.append(
            f"- Gate C Lock ACTIVE ({len(locked_files)} file(s) protected by PreToolUse hook): "
            + ", ".join(locked_files)
        )
        lines.append(
            "- Do NOT modify locked test files during construction; fix production code instead."
        )

    out = {
        "injectSteps": [
            {
                "systemMessage": {
                    "systemMessage": "\n".join(lines),
                }
            }
        ]
    }
    print(json.dumps(out))


if __name__ == "__main__":
    main()
