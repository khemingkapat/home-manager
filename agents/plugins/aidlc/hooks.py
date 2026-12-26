"""SessionStart and PreToolUse adapters. These are guardrails, not a sandbox."""

import json
from pathlib import Path
import re
import shlex
import subprocess
import sys


def workspace(cwd):
    git = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=cwd,
                         capture_output=True, text=True, timeout=4)
    if git.returncode:
        if any((p / ".aidlc").exists() for p in (cwd, *cwd.parents)):
            raise ValueError("cannot resolve worktree")
        return None
    return Path(git.stdout.rstrip("\n")).resolve()


def locks(root):
    directory = root / ".aidlc"
    state = directory / "state.json"
    protected = set()
    context = []
    expected = None
    if state.is_symlink() or directory.is_symlink():
        raise ValueError("symlinked state")
    if state.exists():
        data = json.loads(state.read_bytes())
        phase, unit, mode = (data[k] for k in ("phase", "unit", "mode"))
        if not all(isinstance(v, str) and re.fullmatch(r"[\w.-]+", v)
                   for v in (phase, unit, mode)):
            raise ValueError("invalid state")
        locked = data["locked"]
        if not isinstance(locked, dict) or (
            phase in {"c", "implement", "green", "verify", "d", "close"} and not locked
        ):
            raise ValueError("invalid lock set")
        for path, digest in locked.items():
            if (not path or Path(path).is_absolute() or ".." in Path(path).parts
                    or not re.fullmatch("[0-9a-f]{64}", digest)):
                raise ValueError("invalid lock")
            protected.add((root / path).resolve())
        if locked:
            expected = directory / f"gate_c_{unit}.manifest"
            if not expected.is_file():
                raise ValueError("missing manifest")
        if phase != "done" or locked:
            protected.add(state.resolve())
            context.append(f"Unit {unit}, phase {phase}, mode {mode}. Check Bolt status before resuming.")
    for manifest in directory.glob("gate_c_*.manifest"):
        lines = manifest.read_text().splitlines()
        if not lines or manifest.is_symlink():
            raise ValueError("invalid manifest")
        entries = {}
        for line in lines:
            digest, path = line.split("  ", 1)
            if path in entries or not path or not re.fullmatch("[0-9a-f]{64}", digest):
                raise ValueError("invalid manifest entry")
            protected.add((root / path).resolve())
            entries[path] = digest
        if manifest == expected and entries != locked:
            raise ValueError("manifest differs from state")
        protected.add(manifest.resolve())
        if not context:
            context.append("Legacy Gate C lock. Stop for explicit import and review.")
    return protected, " ".join(context)


def patch_paths(command):
    paths = re.findall(r"^\*\*\* (?:Add File|Update File|Delete File|Move to): (.+)$",
                       command, re.MULTILINE)
    if not paths:
        raise ValueError("unknown patch format")
    return [p.strip() for p in paths]


def shell_paths(command, cwd):
    # Literal operands only. Expansion, interpreters and indirect writes need Gate D.
    lexer = shlex.shlex(command.replace("\n", ";"), posix=True, punctuation_chars=";&|<>")
    lexer.whitespace_split = True
    words = []
    for token in [*lexer, ";"]:
        if token in {";", "&&", "||", "|", "&"}:
            if words:
                name = Path(words[0]).name
                args = [s for s in words[1:] if not s.startswith("-")]
                if name == "cd" and args:
                    cwd = cwd / args[0]
                elif name in {"mv", "rm", "touch", "tee", "truncate", "unlink"} or (
                    name == "sed" and any(s.startswith("-i") or s.startswith("--in-place")
                                          for s in words)
                ):
                    for arg in args:
                        yield cwd / arg
                elif name in {"cp", "install", "ln"} and args:
                    yield cwd / args[-1]
            words = []
        else:
            if words and ">" in words[-1]:
                yield cwd / token
            words.append(token)


def targets(harness, payload, cwd):
    if harness == "codex":
        name, args = payload["tool_name"], payload["tool_input"]
    else:
        call = payload["toolCall"]
        name, args = call["name"], call["args"]
    if name == "apply_patch":
        return [cwd / p for p in patch_paths(args["command"])]
    if name in {"Bash", "run_command"}:
        command = args.get("command") or args.get("CommandLine") or args["command_line"]
        if not isinstance(command, str) or not command.strip():
            raise ValueError("missing command")
        base = args.get("Cwd") or args.get("cwd") or args.get("workdir") or "."
        return shell_paths(command, cwd / base)
    for key in ("Path", "path", "TargetFile", "file_path", "target_file"):
        if args.get(key):
            return [cwd / args[key]]
    raise ValueError("unknown edit payload")


def main(harness, event):
    try:
        payload = json.load(sys.stdin)
        cwd = Path(payload.get("cwd") or payload["workspacePaths"][0]).resolve()
        root = workspace(cwd)
        if not root:
            return {}
        protected, context = locks(root)
        if not protected:
            return {}
        if event == "guard":
            for target in targets(harness, payload, cwd):
                resolved = target.resolve()
                if any(resolved == p or resolved in p.parents for p in protected):
                    break
            else:
                return {}
            message = "AI-DLC protects this path. Fix production code or request human review."
        else:
            message = f"AI-DLC. {context} Preserve locked tests and gate records."
    except Exception:
        # A traceback or nonzero exit can silently allow the pending edit.
        message = "AI-DLC could not validate the hook input or state. Stop and review."
    if event == "start":
        if harness == "agy":
            return {"injectSteps": [{"systemMessage": {"systemMessage": message}}]}
        return {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": message}}
    if harness == "agy":
        return {"decision": "deny", "reason": message}
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                   "permissionDecision": "deny", "permissionDecisionReason": message}}


if __name__ == "__main__":
    print(json.dumps(main(*sys.argv[1:])))
