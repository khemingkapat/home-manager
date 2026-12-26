"""Compare both generated profiles against the pre-migration rule inventory."""

from pathlib import Path
import re
import subprocess
import sys

BASE = "040db7bf3c97ecf8ea60cfff69132ce118703601"


def baseline(path):
    return subprocess.check_output(["git", "show", f"{BASE}:{path}"])


def require(condition, message):
    if not condition:
        raise SystemExit(message)


legacy = "antigravity/AGENTS.md"
original = baseline(legacy)
require(Path(legacy).read_bytes() == original, "Antigravity compatibility file changed")
local = Path("AGENTS.md").read_bytes()
before = baseline("AGENTS.md")
reference = b"~/.gemini/config/AGENTS.md"
prefix, suffix = before.split(reference)
require(local.startswith(prefix) and local.endswith(suffix), "Repo overrides changed")

replacement = local[len(prefix):-len(suffix)]
require(re.fullmatch(rb"(?:\./|~/\.config/home-manager/|/home/khemi/\.config/home-manager/)?agents/AGENTS\.md", replacement),
        "Expected a single shared inheritance path")
if sys.argv[1:] == ["--source-only"]:
    sys.exit(0)

# The frozen original is the inventory. Preserve entire rules, including their
# qualifications, and check labels separately to catch rewritten duplicates.
rules = [line for line in original.decode().splitlines() if line.startswith(("## ", "- "))]
workflow = next(line for line in rules if line.startswith("- **AI-DLC"))
rules.remove(workflow)
common = Path("agents/AGENTS.md").read_text().strip()
require("Repo-local `AGENTS.md`" in common and "refine or override" in common,
        "Missing repository override policy")
for line in rules:
    require(common.splitlines().count(line) == 1, f"Missing or changed shared rule {line}")

root = Path(sys.argv[1]) / "rendered"
for harness, destination, foreign in [
    ("antigravity", ".gemini/config/AGENTS.md", r"\bcodex\b"),
    ("codex", ".codex/AGENTS.md", r"\b(antigravity|gemini|agy)\b|/(analyze-gap|design-spec|audit-spec|audit-tests|verify|bolt)\b"),
]:
    adapter = Path(f"agents/adapters/{harness}/AGENTS.md").read_text().strip()
    require(adapter and harness in adapter.lower(), f"Missing {harness} adapter identity")
    output = (root / "khemi" / destination).read_bytes()
    require(output == (root / "khemi-wsl" / destination).read_bytes(), f"Profile drift for {harness}")
    text = output.decode()
    require(text.startswith(common) and text[len(common):].strip() == adapter,
            f"Expected shared rules and only the {harness} adapter")
    require(not re.search(foreign, text, re.I), f"Foreign harness reference in {harness}")
    for line in rules:
        label = line.split(":", 1)[0]
        require(text.count(label) == 1, f"{harness} duplicate or absent rule {label}")
    if harness == "antigravity":
        require(text.count(workflow) == 1, "Antigravity AI-DLC workflow changed")
    else:
        require("AI-DLC" in adapter, "Missing Codex AI-DLC workflow")
        for skill in ("analyze-gap", "design-spec", "audit-spec", "audit-tests", "verify", "bolt"):
            require(re.search(rf"(?<![\w-]){skill}(?![\w-])", adapter),
                    f"Missing Codex AI-DLC skill {skill}")
    print(f"{harness} policy verified in both profiles")
