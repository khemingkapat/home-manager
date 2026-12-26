"""Publish a validated directory of skill links for both harnesses."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import tempfile

import yaml


def inventory(root, reserved=()):
    links = {}
    names = {name.casefold(): f"plugin skill {name}" for name in reserved}
    for collection in (root / "skills", root / "experimental"):
        if collection.name == "experimental" and not os.path.lexists(collection):
            continue
        for skill in sorted(collection.iterdir()):
            if skill.name.startswith(".") or skill.is_file():
                continue
            source = skill / "SKILL.md"
            lines = source.read_text(encoding="utf-8-sig").splitlines()
            if not lines or lines[0] != "---" or "---" not in lines[1:]:
                raise ValueError(f"missing front matter in {source}")
            metadata = yaml.safe_load("\n".join(lines[1:lines.index("---", 1)]))
            name = metadata.get("name") if isinstance(metadata, dict) else None
            if not isinstance(name, str) or not name.strip():
                raise ValueError(f"invalid name in {source}")
            for key in {skill.name.casefold(), name.strip().casefold()}:
                if key in names:
                    raise ValueError(f"skill collision between {names[key]} and {skill}")
                names[key] = skill
            links[skill.name] = str(skill)
    return links


def read_generation(directory):
    """Only claim generations whose contents still match our manifest."""
    view = directory / "links"
    manifest = directory / "skill-registry-v1.json"
    if (directory.is_symlink() or view.is_symlink() or manifest.is_symlink()
            or set(directory.iterdir()) != {view, manifest}):
        raise ValueError(f"unmanaged generation {directory}")
    links = {p.name: os.readlink(p) for p in view.iterdir()}
    if json.loads(manifest.read_text()) != links:
        raise ValueError(f"modified generation {directory}")
    return links


def publish(output, links, *, check=False):
    prefix = f".{output.name}.generation-"
    old = None
    if os.path.lexists(output):
        target = Path(os.readlink(output))
        if (target.name != "links" or target.parent.parent != Path(".")
                or not target.parent.name.startswith(prefix)):
            raise ValueError(f"unmanaged output {output}")
        old = output.parent / target.parent
        if read_generation(old) == links:
            return

    if check:
        return

    generation = Path(tempfile.mkdtemp(prefix=prefix, dir=output.parent))
    view = generation / "links"
    view.mkdir()
    for name, source in links.items():
        (view / name).symlink_to(source)
    (generation / "skill-registry-v1.json").write_text(json.dumps(links))
    target = view.relative_to(output.parent)
    if old is None:
        output.symlink_to(target)
    else:
        pending = generation / "pending"
        pending.symlink_to(target)
        pending.replace(output)
        for name in read_generation(old):
            (old / "links" / name).unlink()
        (old / "links").rmdir()
        (old / "skill-registry-v1.json").unlink()
        old.rmdir()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check", action="store_true", help="validate without publishing")
    parser.add_argument("--reserve", action="append", default=[])
    args = parser.parse_args()
    output = args.output.absolute()
    if args.check:
        publish(output, inventory(args.root.resolve(), args.reserve), check=True)
        return
    output.parent.mkdir(parents=True, exist_ok=True)
    # Serialize concurrent session starts without creating a persistent lock file.
    lock = os.open(output.parent, os.O_DIRECTORY)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        publish(output, inventory(args.root.resolve(), args.reserve))
    finally:
        os.close(lock)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, yaml.YAMLError) as error:
        raise SystemExit(f"skill-registry: {error}")
