---
name: try-skill
description: >
  Maps the current task to matching local trial skills (from
  ~/.config/home-manager/agents/experimental/). Use when the user invokes
  /try-skill or asks which trial/new skill could help right now.
---

# Try Skill

Your job is to surface which **trial-only skills** fit the user's current task, quickly and with minimal noise.

## Step 1: Load Trial Skill Summaries

Read the local experimental directory and extract the skill summaries:

```bash
python3 - <<'EOF'
import pathlib, re

trials = pathlib.Path.home() / ".config/home-manager/agents/experimental"
for skill_md in sorted(trials.glob("*/SKILL.md")):
    name = skill_md.parent.name
    text = skill_md.read_text()
    fm = re.match(r"^---\n(.*?)\n---", text, re.S)
    desc = ""
    if fm:
        dm = re.search(r"^description:\s*(?:>\s*\n|\|\s*\n)?(.*?)(?=\n[A-Za-z0-9_-]+:|\Z)", fm.group(1), re.M | re.S)
        if dm:
            desc = " ".join(dm.group(1).split())
    print(f"- {name}: {desc}")
EOF
```

## Step 2: Match to the Current Task

Use the user's argument (e.g. `/try-skill <task>`) or the current conversation context to pick the **top 1–3** trial skills that genuinely fit.

Rules:
- Only consider the trial skills returned in Step 1.
- Do **not** compare against or discuss the user's existing tracked skills.
- If no trial skill is a real fit, say so plainly—do not force a weak match.

## Step 3: Present & Wait

Respond concisely in this format:

```markdown
### Trial skills that fit this task
1. **`/skill-name`** — 1-line reason why it helps with this exact task.
2. **`/skill-name`** — 1-line reason why it helps with this exact task.

Pick one to run (or skip).
```

If the user picks one, read `~/.config/home-manager/agents/experimental/<skill-name>/SKILL.md` and execute it.
