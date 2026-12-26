"""One active Bolt per Git worktree. All paths are relative to its root."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

import integrity

STEPS = "gap spec audit-spec ab tests audit-tests c implement green verify d close done".split()
GATES = {"ab", "c", "d"}


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def atomic(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, path)


def valid_path(name):
    p = Path(name)
    require(p.parts and not p.is_absolute() and ".." not in p.parts
            and p.parts[0] not in {".git", ".aidlc"} and str(p) == name
            and not any(c in name for c in "\r\n\0"), f"invalid path {name!r}")
    return name


def start(root, args):
    unit = args.unit
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", unit), "invalid unit")
    require(not list(Path(".aidlc").glob("gate_c_*.manifest")), "legacy or active locks require review")
    spec = (f"docs/aidlc/units/{unit}.md" if Path("docs/aidlc").is_dir()
            else f".aidlc/units/{unit}/spec.md")
    require(not Path(spec).exists(), "existing spec requires explicit review before import")
    require(Path(spec).resolve() == root / spec, "spec path contains symlink")
    require(args.mode == "strict" or args.authorization.strip(), "missing delegation authorization")
    require(not args.intermediate or args.mode == "milestone", "only milestone can be intermediate")
    return dict(unit=unit, phase="gap", mode=args.mode, authorization=args.authorization,
                intermediate=args.intermediate, root=str(root), baseline=git("rev-parse", "HEAD"),
                branch=git("symbolic-ref", "--short", "HEAD"), spec=spec, locked={}, history=[])


def scope(state):
    files = integrity.changed(Path.cwd(), state["baseline"])
    outside = {p for p in files if not p.startswith(".aidlc/")} - set(state["allow"])
    require(not outside, f"outside approved scope: {sorted(outside)}")


def revision(state):
    return hashlib.sha256(json.dumps(state, sort_keys=True).encode()).hexdigest()


def decision(state):
    if state["mode"] == "strict" or (state["phase"] == "d" and not state["intermediate"]):
        return "chat"
    return "agent"


def status(state):
    result = dict(state, revision=revision(state))
    if state["phase"] in GATES:
        result["decision_by"] = decision(state)
    return result


def reviewed_files(state):
    # Include the index independently: staged bytes can differ from the worktree.
    paths = [p for p in state["allow"] if os.path.lexists(p)]
    entries = subprocess.check_output(["git", "ls-files", "--stage", "-z"])
    require(not git("ls-files", "--unmerged"), "unresolved index conflicts")
    return {"index": hashlib.sha256(entries).hexdigest(), "files": integrity.snapshot(Path.cwd(), paths),
            "modes": {p: Path(p).stat().st_mode for p in paths}}


def check_index(approved):
    staged = subprocess.check_output(["git", "diff", "--cached", "--name-only", "--no-renames", "-z"])
    for name in set(map(os.fsdecode, staged.split(b"\0"))) & approved.keys():
        blob = subprocess.check_output(["git", "show", ":" + name])
        require(hashlib.sha256(blob).hexdigest() == approved[name], f"staged bytes differ: {name}")


def check(state, manifest):
    root = Path.cwd()
    if state["phase"] in ("audit-spec", "ab", "audit-tests", "c", "verify", "d", "close"):
        require(git("rev-parse", "HEAD") == state["history"][-1]["head"], "review revision changed")
    if "spec_hash" in state:
        spec = state["spec"]
        require(integrity.snapshot(root, [spec])[spec] == state["spec_hash"], "approved spec changed")
        check_index({spec: state["spec_hash"], **state["locked"]})
    if state["phase"] in ("c", "implement", "green", "verify", "d", "close"):
        integrity.verify(root, manifest, state["locked"])
    if state["phase"] in ("verify", "d", "close"):
        require(reviewed_files(state) == state["reviewed"], "reviewed files changed")
    if state["phase"] in ("green", "verify", "d", "close"):
        scope(state)


def transition(state, args, manifest):
    step = state["phase"]
    require(args.command == step, f"expected {step}, got {args.command}")
    check(state, manifest)
    root = Path.cwd()
    evidence = getattr(args, "evidence", "").strip()
    actor = "worker"
    if step in GATES:
        require(args.revision == revision(state), "stale or missing decision revision")
        require(args.actor in ("chat", "agent") and
                (args.actor == "chat" or decision(state) == "agent"), "expected chat approval")
        require(evidence, "missing decision evidence")
        actor = args.actor
    elif step == "spec":
        allowed = [valid_path(p) for p in args.allow]
        spec = state["spec"]
        require(Path(spec).is_file() and Path(spec).read_text().strip(), "missing or empty spec")
        state["spec_hash"] = integrity.snapshot(root, [spec])[spec]
        state["allow"] = sorted(set(allowed + [spec]))
        evidence = state["spec_hash"]
    else:
        require(evidence, "missing evidence")
    if step == "tests":
        require(set(args.test) <= set(state["allow"]), "test outside approved scope")
        state["candidate"] = integrity.snapshot(root, sorted(args.test))
    if step == "audit-tests":
        hashes = state["candidate"]
        require(integrity.snapshot(root, list(hashes)) == hashes, "tests changed since negative proof")
        if manifest.exists():
            # A crash after writing the manifest can leave this step unrecorded.
            integrity.verify(root, manifest, hashes)
        else:
            atomic(manifest, "".join(f"{digest}  {path}\n" for path, digest in hashes.items()))
        state["locked"] = hashes
    if step == "green":
        state["reviewed"] = reviewed_files(state)
    if step == "close":
        state["locked"] = {}
    state["history"].append(dict(step=step, actor=actor, evidence=evidence, revision=revision(state), head=git("rev-parse", "HEAD")))
    state["phase"] = STEPS[STEPS.index(step) + 1]


def reopen(state, args, manifest):
    require(args.revision == revision(state), "stale or missing decision revision")
    require(args.evidence.strip(), "missing chat approval to reopen")
    require(state["phase"] != "done" and STEPS.index(args.to) <= STEPS.index(state["phase"]),
            "cannot skip ahead or reopen closed unit")
    if args.to == "implement":
        integrity.verify(Path.cwd(), manifest, state["locked"])
    else:
        state["locked"] = {}
        state.pop("candidate", None)
        if args.to == "spec":
            state.pop("spec_hash", None)
            state.pop("allow", None)
    state.pop("reviewed", None)
    state["history"].append(dict(step="reopen", to=args.to, actor="chat", revision=args.revision,
                                 evidence=args.evidence, head=git("rev-parse", "HEAD")))
    state["phase"] = args.to


def run(args):
    root = Path(git("rev-parse", "--show-toplevel")).resolve()
    os.chdir(root)
    path = Path(".aidlc/state.json")
    require(not path.parent.is_symlink() and not path.is_symlink(), "invalid state path")
    # Lock the directory even on first start. Kernel releases it on process exit.
    fd = os.open(root, os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state = json.loads(path.read_text()) if path.exists() else None
        if args.command == "start":
            require(state is None or state["phase"] == "done", "active Bolt exists")
            state = start(root, args)
        else:
            require(state is not None, "no active Bolt")
            require(state["root"] == str(root) and state["branch"] == git("symbolic-ref", "--short", "HEAD"),
                    "wrong worktree or branch")
            require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", state["unit"]), "invalid unit")
            manifest = Path(f".aidlc/gate_c_{state['unit']}.manifest")
            if args.command == "close" and state["phase"] == "done":
                archive = path.parent / (state["unit"] + ".closed.json")
                require(json.loads(archive.read_text()) == state, "closure archive mismatch")
                if manifest.exists():
                    integrity.verify(root, manifest, state["candidate"])
                    manifest.unlink()
                return status(state)
            if args.command == "status":
                return status(state)
            if args.command == "check":
                check(state, manifest)
                return dict(ok=True, phase=state["phase"])
            if args.command == "reopen":
                reopen(state, args, manifest)
            else:
                transition(state, args, manifest)
        text = json.dumps(state, indent=2, sort_keys=True) + "\n"
        if state["phase"] == "done":
            atomic(path.parent / (state["unit"] + ".closed.json"), text)
        atomic(path, text)
        if args.command == "reopen" and not state["locked"]:
            manifest.unlink(missing_ok=True)
        if state["phase"] == "done":
            manifest.unlink()
        return status(state)
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    init = sub.add_parser("start")
    init.add_argument("unit")
    init.add_argument("--mode", choices=["strict", "milestone", "autonomous"], default="strict")
    init.add_argument("--authorization", default="", help="User-approved scope for delegated checks")
    init.add_argument("--intermediate", action="store_true", help="Unit inside a larger approved milestone")
    redo = sub.add_parser("reopen", help="Record a user-requested revision and invalidate later work")
    redo.add_argument("--to", choices=["spec", "tests", "implement"], required=True)
    redo.add_argument("--revision", required=True)
    redo.add_argument("--evidence", required=True)
    for name in ["status", "check", *STEPS[:-1]]:
        command = sub.add_parser(name)
        if name == "spec":
            command.add_argument("--allow", required=True, nargs="+")
        elif name not in ("status", "check"):
            command.add_argument("--evidence", default="")
        if name in GATES:
            command.add_argument("--actor", choices=["chat", "agent"])
            command.add_argument("--revision")
        if name == "tests":
            command.add_argument("--test", required=True, nargs="+")
    try:
        print(json.dumps(run(parser.parse_args()), indent=2))
    except (ValueError, OSError, subprocess.CalledProcessError, KeyError, TypeError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
