---
name: obsidian-kb
description: >-
  Read-only retrieval from the user's personal Obsidian knowledge base
  (/home/khemi/workspace/obsidian). Use this skill when the user asks to check
  their notes, vault, or knowledge base, asks "what did I write about X", wants
  to recall how they learned or set up something, references their university
  notes, or invokes /obsidian-kb.
---

# Obsidian Knowledge Base (`obsidian-kb`)

Retrieve and synthesize information from the user's 4-year personal knowledge
base at `/home/khemi/workspace/obsidian` using a **hybrid backend**:

1. **Primary:** Official `obsidian` CLI (when the Obsidian desktop app is
   running) for graph-aware search, backlinks, outgoing links, outlines, open
   tabs, and `.base` queries.
2. **Fallback:** `fd` + `rg` directly on `/home/khemi/workspace/obsidian` when
   Obsidian is not running (prevents accidentally launching the GUI).

## Hard Rules

- **Strictly read-only:** NEVER create, edit, append, prepend, move, rename, or
  delete any file in `/home/khemi/workspace/obsidian`, and NEVER run mutating
  `obsidian` CLI commands (`create`, `append`, `prepend`, `move`, `rename`,
  `delete`, `property:set`, `property:remove`, `base:create`, `daily:append`,
  `daily:prepend`, `eval`).
- **Privacy exclusions (default):** Exclude `Daily Note/`, `People/`,
  `_Templates/`, `_attachments/`, and `.obsidian/` from all searches and
  listings unless the user **explicitly** asks to read from one of those
  folders.
- **No blind full-vault dumps:** Search first, inspect outlines/snippets, then
  read only the most relevant 1–5 notes (plus 1-hop linked notes if needed).
- **Grounded citations:** Clearly separate what comes from the user's own notes
  vs. general knowledge, and cite every referenced note with a clickable link:
  `[Note Name.md](file:///home/khemi/workspace/obsidian/path/to/Note%20Name.md)`
  (or `file:///home/khemi/workspace/obsidian/path/to/Note Name.md`).

## Retrieval Workflow

Use the helper script [kb.sh](./scripts/kb.sh) (it auto-detects whether
Obsidian is running, strips any CLI banner noise, and enforces default privacy
exclusions):

```bash
KB=~/.gemini/config/skills/obsidian-kb/scripts/kb.sh
```

1. **Locate candidate notes** (combine filename + content search):
   ```bash
   "$KB" find "<topic>"
   "$KB" search "<query>"
   ```
2. **Follow the knowledge graph (1-hop)** on the best match to see outlines,
   outgoing `[[wikilinks]]`, and backlinks:
   ```bash
   "$KB" graph "<Note Name or relative/path.md>"
   ```
3. **Read the relevant note(s)** (prefer `read_file` on
   `/home/khemi/workspace/obsidian/<path>` or `"$KB" read "<path>"`):
   ```bash
   "$KB" read "<relative/path.md>"
   ```
4. **Optional context commands** (when the user references open tabs or bases):
   ```bash
   "$KB" active              # Currently open markdown tabs & recent files
   "$KB" bases               # List .base files
   "$KB" base "<Base Name>"  # Query a .base view (JSON/MD)
   "$KB" tags                # List vault tags
   ```

> Only pass `--include-private` to `kb.sh` if the user explicitly asks about
> `Daily Note/` or `People/`.

## Answering Guidelines

1. **Lead with what the user wrote:** Summarize their own mental model,
   formulas, diagrams, or setup steps from the vault first.
2. **Trace connections:** Mention key linked or backlinked notes discovered via
   `graph` so the user sees how the concept connects across their vault.
3. **Flag gaps honestly:** If the vault has only partial notes (or nothing) on
   the topic, say so plainly before offering supplemental explanation.
