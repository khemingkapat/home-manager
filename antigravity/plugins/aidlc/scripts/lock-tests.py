#!/usr/bin/env python3
"""
Gate C helper: computes SHA-256 hashes of test/verification files and writes
.aidlc/gate_c_<unit>.manifest so the PreToolUse hook immediately protects them.

Usage:
  python3 ~/.gemini/config/plugins/aidlc/scripts/lock-tests.py <unit> <file1> [file2 ...]
  python3 ~/.gemini/config/plugins/aidlc/scripts/lock-tests.py --unlock <unit>
"""

from __future__ import annotations

import argparse
import hashlib
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description="Lock or unlock Gate C test files via SHA-256 manifest.")
    parser.add_argument("--unlock", action="store_true", help="Remove the Gate C manifest for <unit> (used at Gate D closure).")
    parser.add_argument("unit", help="Unit name, e.g. wp13-epilog-webhook")
    parser.add_argument("files", nargs="*", help="Test or verification file paths to lock")
    args = parser.parse_args()

    cwd = Path.cwd().resolve()
    aidlc_dir = cwd / ".aidlc"
    manifest_path = aidlc_dir / f"gate_c_{args.unit}.manifest"

    if args.unlock:
        if manifest_path.exists():
            manifest_path.unlink()
            print(f"Unlocked Gate C manifest: {manifest_path.relative_to(cwd)}")
            if aidlc_dir.is_dir() and not any(aidlc_dir.iterdir()):
                aidlc_dir.rmdir()
                print("Removed empty .aidlc/ directory.")
        else:
            print(f"No Gate C manifest found for unit '{args.unit}'.")
        return 0

    if not args.files:
        print("Error: provide at least one test file to lock.", file=sys.stderr)
        return 1

    aidlc_dir.mkdir(parents=True, exist_ok=True)
    lines: list[str] = []
    missing: list[str] = []

    for f in args.files:
        p = Path(f)
        if not p.is_absolute():
            p = cwd / p
        p = p.resolve()
        if not p.is_file():
            missing.append(f)
            continue
        try:
            rel = p.relative_to(cwd).as_posix()
        except ValueError:
            rel = str(p)
        lines.append(f"{sha256_file(p)}  {rel}")

    if missing:
        print(f"Error: file(s) not found: {', '.join(missing)}", file=sys.stderr)
        return 1

    manifest_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Locked {len(lines)} file(s) -> {manifest_path.relative_to(cwd)}")
    for line in lines:
        print(f"  {line}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
