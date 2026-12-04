---
name: obsidian-canvas
description: >
  Builds and maintains Obsidian JSON Canvas (.canvas) study maps from Markdown notes.
  Enforces strict single-section ownership, cross-group edge linking, Red/Orange/Green/Default
  importance color coding, non-clipping content-calibrated card dimensions, top-left to bottom-right
  reading flow, and tight rectangular/square packing for high-resolution image exports.
---

# Obsidian Canvas Skill

You are building or extending an **Obsidian Canvas (`.canvas`)** study map that organizes Markdown note sections (`#Heading` subpaths) into structured visual groups.

## 1. Scope & Grouping Modes

1. **Build the Complete Canvas**:
   - Your goal is to construct **all target groups across the entire topic/exam scope**, not merely tweak or re-align existing nodes.
   - **Preserve User-Calibrated Nodes**: Never shrink or compress the `width` or `height` of cards/groups that the user has already manually sized in the canvas.
2. **Two Grouping Modes**:
   - **Default Mode (1 Group = 1 Note File)**: Each `"type": "group"` corresponds to a single Markdown note file (e.g., Group `"Intro to GPU Programming"` holds the sections of `Intro to GPU Programming.md`).
   - **Special Mode (Slide-Mapped / Cross-Note Topic Grouping)**: When mapping notes back to lecture slides or exam modules, each `"type": "group"` corresponds to a lecture slide deck or topic, pulling the matching `#Heading` sections from across multiple notes.

---

## 2. Core Rules

### Rule 1: Single Section Ownership & Cross-Group Edges
- **1 Section = 1 Group Max**: A specific `(file, subpath)` pair (`"file": "Folder/Note.md", "subpath": "#Heading"`) can appear **at most once** across the entire canvas.
- **Never duplicate** a section node into another group.
- **Cross-Group References**: If a concept in Group B depends on or refers to a section already placed in Group A, connect them using an **edge** (`"edges"`) rather than duplicating the card.

### Rule 2: Color Priority Hierarchy
Assign Obsidian Canvas `"color"` codes strictly by conceptual/exam importance:

| Priority | Obsidian Code | Color | Meaning & Usage |
| :--- | :--- | :--- | :--- |
| **1 (Highest)** | `"color": "1"` | **Red** | **Most Important**: Core formulas, critical algorithms, key hardware/indexing mechanics, must-know exam targets. |
| **2 (High)** | `"color": "2"` | **Orange** | **High Importance**: Major theoretical models, laws (e.g., Amdahl's Law), primary paradigms. |
| **3 (Moderate)** | `"color": "4"` | **Green** | **Important**: Secondary mechanisms, supporting concepts, or foundational overview groups. |
| **4 (Lowest)** | *(omit `"color"`)* | **Default** | **Least Important**: Introductory context (`#Definition`, `#Main Idea`, `#Metaphor`, background setup). |

### Rule 3: Never Cut Off Content (Content-Calibrated Card Sizing)
> **CRITICAL**: When Obsidian exports a canvas to an image, any text, math, code, or image that exceeds a card's `height` is **truncated / cut off** behind a scrollbar. You can never shrink a card's height to force alignment!

Always calculate each new card's `width` and `height` from the actual Markdown content of that `#Heading` section:

1. **Choose Card Width (`width`) Based on Content Type**:
   - Standard prose / short lists (< 400 chars, no wide code/matrix): `width = 400` to `480`
   - Medium prose with image or short code block: `width = 480` to `600`
   - Long section (> 500 chars) or section with wide C++/CUDA code blocks / matrices: `width = 700` to `850` (wider cards prevent excessive vertical height and keep code lines from wrapping).

2. **Calculate Required Card Height (`height`) with Safety Buffer**:
   Calibrated against Obsidian's rendering engine:
   - **Base card padding + `# Heading` title**: `150px`
   - **Wrapped prose lines**: Let `chars_per_line = (width - 60) / 9.5`. For each paragraph/list item, `wrapped_lines = ceil(len(paragraph) / chars_per_line)`. Multiply total wrapped lines by **`32px`**, plus **`24px`** per paragraph/list break.
   - **Blockquotes / Callouts (`> ...`)**: Add **`+60px`** vertical margin per blockquote block on top of its wrapped line height.
   - **Display Math (`$$ ... $$`)**: Add **`+130px`** per single-line formula block, or **`+180px`** for multi-line/matrix blocks (`\begin{bmatrix}`).
   - **Code Blocks (```` ```...``` ````)**: Add **`+70px + (30px * num_code_lines)`**.
   - **Embedded Images (`![[image.png]]`)**: Add **`+300px`** (or inspect the image dimensions and add `(width - 60) * (img_h / img_w) + 40px`).
   - **Safety Margin**: Always add **`+80px`** on top of the sum so the bottom line never touches or clips at the bottom border.

   *Reference Benchmarks from Obsidian*:
   - `~180–280 chars` (1–3 short paragraphs) at `w=400` $\rightarrow$ `h = 320–350`
   - `~300–350 chars` (3–5 paragraphs) at `w=400` $\rightarrow$ `h = 520–600`
   - `~380 chars` (list + blockquote) at `w=400` $\rightarrow$ `h = 690`
   - `~580 chars` (paragraphs + blockquote) at `w=400` $\rightarrow$ `h = 800`
   - `~380 chars + 1 image` at `w=480` $\rightarrow$ `h = 780`
   - `~500 chars + matrix math + code` at `w=830` $\rightarrow$ `h = 610`
   - `~810 chars + list + code` at `w=735` $\rightarrow$ `h = 780`
   - `~620 chars + math + code + callout` at `w=400` $\rightarrow$ `h = 980`

### Rule 4: Breadcrumb Header Clearance & Spacing
- Obsidian renders a `File > Subpath` breadcrumb label (`~35px` tall) **outside and above** the top border (`y`) of every file card.
- **Vertical Gap Between Stacked Cards**: Maintain **at least `55px–70px`** between the bottom of an upper card (`top.y + top.height`) and the `y` coordinate of the card below it so the breadcrumb label never collides with the upper card's border or arrow.
- **Horizontal Gap Between Columns**: Maintain **`35px–50px`** between adjacent cards horizontally.
- **Group Padding**: Leave `20px–30px` from `group.x` / `group.y` on the top/left/right/bottom so the group border cleanly wraps all cards and their top breadcrumb labels.

### Rule 5: Top-Left $\rightarrow$ Bottom-Right Flow & Rectangular Global Packing
- **Inside Each Group**: Arrange cards following the sequential logic of the topic from **top-left** (`#Definition` / `#Main Idea`) to **bottom-right** (applications, formulas, edge cases). Size each group's `width` and `height` around its full-height cards.
- **Global Canvas Grid**: Arrange all groups into a compact multi-row **square or rectangle** across the canvas (`~60px–80px` gap between groups) so that exporting the entire canvas produces the highest resolution at the smallest image file size with minimal empty bounding-box space.

---

## 3. JSON Canvas Schema Reference

```json
{
	"nodes": [
		{
			"id": "16-char-hex-id",
			"x": -1280,
			"y": -1200,
			"width": 1300,
			"height": 1101,
			"color": "4",
			"type": "group",
			"label": "Group Title"
		},
		{
			"id": "16-char-hex-id",
			"x": -1260,
			"y": -1180,
			"width": 407,
			"height": 328,
			"color": "1",
			"type": "file",
			"file": "Folder/Note Name.md",
			"subpath": "#Section Heading"
		}
	],
	"edges": [
		{
			"id": "16-char-hex-id",
			"fromNode": "source-node-id",
			"fromSide": "bottom",
			"toNode": "target-node-id",
			"toSide": "top"
		}
	]
}
```
