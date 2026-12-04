#!/usr/bin/env python3
"""
Gate D pre-flight checker:
1. Verifies SHA-256 integrity of all files in .aidlc/gate_c_<unit>.manifest.
2. Checks git status / diff against an optional list of allowed files.
Outputs a concise JSON or Markdown report for Gate D verification.

Usage:
  python3 ~/.gemini/config/plugins/aidlc/scripts/check-gate-d.py <unit> [--allowed f1 f2 ...]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path


def sha256_file(path: Path) -> str | None:
    if not path.is_file():
        return None
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def git_changed_files(cwd: Path) -> list[str]:
    files: set[str] = set()
    try:
        out = subprocess.check_output(
            ["git", "status", "--porcelain"],
            cwd=str(cwd),
            stderr=subprocess.DEVNULL,
            text=True,
        )
        for line in out.splitlines():
            if len(line) > 3:
                path = line[3:].strip()
                if " -> " in path:
                    path = path.split(" -> ", 1)[1].strip()
                files.add(path)
    except Exception:
        pass
    return sorted(files)


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify Gate C SHA-256 manifest and git scope for Gate D.")
    parser.add_argument("unit", help="Unit name")
    parser.add_argument("--allowed", nargs="*", default=[], help="Approved relative file paths")
    args = parser.parse_args()

    cwd = Path.cwd().resolve()
    manifest_path = cwd / ".aidlc" / f"gate_c_{args.unit}.manifest"

    tampered: list[str] = []
    verified: list[str] = []

    if manifest_path.exists():
        for line in manifest_path.read_text(encoding="utf-8").splitlines():
            parts = line.strip().split(maxsplit=1)
            if len(parts) != 2:
                continue
            expected_hash, rel = parts[0], parts[1].strip()
            actual_hash = sha256_file((cwd / rel).resolve())
            if actual_hash != expected_hash:
                tampered.append(rel)
            else:
                verified.append(rel)

    changed = git_changed_files(cwd)
    allowed_set = {Path(a).as_posix().lstrip("./") for a in args.allowed}
    out_of_scope: list[str] = []
    if allowed_set:
        for f in changed:
            norm = Path(f).as_posix().lstrip("./")
            if norm.startswith(".aidlc/"):
                continue
            if norm not in allowed_set:
                out_of_scope.append(norm)

    result = {
        "unit": args.unit,
        "manifest_found": manifest_path.exists(),
        "verified_locked_files": verified,
        "tampered_files": tampered,
        "dirty_files": changed,
        "out_of_scope_files": out_of_scope,
        "ok": len(tampered) == 0 and len(out_of_scope) == 0,
    }
    print(json.dumps(result, indent=2))
    return 0 if result["ok"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
