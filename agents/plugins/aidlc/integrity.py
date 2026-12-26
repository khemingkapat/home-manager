"""Locked test evidence and Git scope for a worktree root."""

import hashlib
import os
import subprocess
from pathlib import Path


def snapshot(root: Path, paths: list[str]) -> dict[str, str]:
    if not isinstance(paths, list) or not paths:
        raise ValueError("expected a nonempty test list")
    root = root.resolve()
    hashes = {}
    for name in paths:
        if (not isinstance(name, str) or not name or name in hashes
                or any(c in name for c in "\r\n\0") or Path(name).is_absolute()
                or str(Path(name)) != name or ".." in Path(name).parts):
            raise ValueError(f"invalid test path: {name!r}")
        path = root / name
        try:
            if path.resolve(strict=True) != path or not path.is_file():
                raise ValueError(f"expected regular test file: {name}")
            hashes[name] = hashlib.sha256(path.read_bytes()).hexdigest()
        except (OSError, RuntimeError) as exc:
            raise ValueError(f"cannot read test: {name}") from exc
    return hashes


def verify(root: Path, manifest: Path, expected: dict[str, str]) -> None:
    if not isinstance(expected, dict) or snapshot(root, list(expected)) != expected:
        raise ValueError("locked tests differ from approval")
    try:
        if manifest.is_symlink() or not manifest.is_file():
            raise ValueError("missing or invalid test manifest")
        data = manifest.read_bytes()
    except OSError as exc:
        raise ValueError("cannot read test manifest") from exc
    approved = "".join(f"{digest}  {name}\n" for name, digest in expected.items())
    if data != approved.encode():
        raise ValueError("test manifest differs from approval")


def changed(root: Path, baseline: str) -> set[str]:
    """Compare adjacent Git states separately so their changes cannot cancel."""
    if not baseline or baseline.startswith("-"):
        raise ValueError("invalid Git baseline")
    paths = set()
    diff = ("diff", "--no-renames", "--name-only", "-z")
    for args in ((*diff, baseline, "HEAD", "--"), (*diff, "--cached", "HEAD", "--"),
                 (*diff, "--"), ("ls-files", "--others", "--exclude-standard", "-z")):
        data = subprocess.check_output(["git", *args], cwd=root)
        paths.update(os.fsdecode(name) for name in data.split(b"\0") if name)
    return paths
