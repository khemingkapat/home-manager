#!/usr/bin/env bash
# Read-only helper for querying /home/khemi/workspace/obsidian.
# Uses official `obsidian` CLI when Obsidian desktop is running;
# falls back to `fd` + `rg` when closed (never spawns the GUI).

set -euo pipefail

VAULT="/home/khemi/workspace/obsidian"
VAULT_NAME="obsidian"
INCLUDE_PRIVATE=0

# Parse optional global flag
if [[ "${1:-}" == "--include-private" ]]; then
  INCLUDE_PRIVATE=1
  shift
fi

CMD="${1:-help}"
shift || true

is_obsidian_running() {
  pgrep -x obsidian >/dev/null 2>&1 \
    || pgrep -f -- "share/obsidian/app\.asar|--user-data-dir=.*obsidian" >/dev/null 2>&1
}

has_obsidian_cli() {
  command -v obsidian >/dev/null 2>&1 && is_obsidian_running
}

# Filter out private/internal paths unless --include-private is set
filter_paths() {
  if [[ "$INCLUDE_PRIVATE" -eq 1 ]]; then
    grep -v -E '^((\.obsidian|_attachments)/)' || true
  else
    grep -v -E '^((\.obsidian|_attachments|_Templates|Daily Note|People)/)' || true
  fi
}

# Strip any legacy AppImage startup banners if present
run_cli() {
  obsidian vault="$VAULT_NAME" "$@" 2>/dev/null \
    | grep -v -E '^[0-9]{4}-[0-9]{2}-[0-9]{2} .* Loading updated app package ' \
    | grep -v -E '^Your Obsidian installer is out of date\.' || true
}

is_private_path() {
  local p="$1"
  [[ "$INCLUDE_PRIVATE" -eq 0 ]] && [[ "$p" =~ ^(Daily\ Note|People|_Templates|_attachments|\.obsidian)(/|$) ]]
}

fd_excludes() {
  local args=(--exclude .obsidian --exclude _attachments)
  if [[ "$INCLUDE_PRIVATE" -eq 0 ]]; then
    args+=(--exclude "Daily Note" --exclude People --exclude _Templates)
  fi
  printf '%s\n' "${args[@]}"
}

rg_excludes() {
  local args=(--glob '!.obsidian/**' --glob '!_attachments/**')
  if [[ "$INCLUDE_PRIVATE" -eq 0 ]]; then
    args+=(--glob '!Daily Note/**' --glob '!People/**' --glob '!_Templates/**')
  fi
  printf '%s\n' "${args[@]}"
}

case "$CMD" in
  status)
    if has_obsidian_cli; then
      echo "backend=obsidian-cli (running)"
      run_cli version
    else
      echo "backend=fd+rg (Obsidian desktop not running)"
    fi
    ;;

  find)
    QUERY="${1:-}"
    if [[ -z "$QUERY" ]]; then
      echo "Usage: kb.sh [--include-private] find <pattern>" >&2
      exit 1
    fi
    mapfile -t EX < <(fd_excludes)
    fd -i -e md "${EX[@]}" "$QUERY" "$VAULT" | sed "s|^$VAULT/||" | sort | head -n 40
    ;;

  search)
    QUERY="${1:-}"
    LIMIT="${2:-25}"
    if [[ -z "$QUERY" ]]; then
      echo "Usage: kb.sh [--include-private] search <query> [limit]" >&2
      exit 1
    fi
    if has_obsidian_cli; then
      echo "=== Files (obsidian CLI) ==="
      run_cli search query="$QUERY" | filter_paths | head -n "$LIMIT"
      echo ""
      echo "=== Matching Context ==="
      run_cli search:context query="$QUERY" limit="$LIMIT" | filter_paths | head -n 60
    else
      echo "=== Files & Context (rg fallback) ==="
      mapfile -t EX < <(rg_excludes)
      rg -i -n --max-count 3 --glob '*.md' "${EX[@]}" -- "$QUERY" "$VAULT" \
        | sed "s|^$VAULT/||" | head -n 60 || true
    fi
    ;;

  graph)
    TARGET="${1:-}"
    if [[ -z "$TARGET" ]]; then
      echo "Usage: kb.sh [--include-private] graph <note-name-or-relative-path>" >&2
      exit 1
    fi
    if is_private_path "$TARGET"; then
      echo "Refused: '$TARGET' is in an excluded folder. Re-run with --include-private only if explicitly requested." >&2
      exit 2
    fi
    if has_obsidian_cli; then
      if [[ "$TARGET" == */* || "$TARGET" == *.md ]]; then
        ARG="path=$TARGET"
      else
        ARG="file=$TARGET"
      fi
      echo "=== Outline ==="
      run_cli outline "$ARG"
      echo ""
      echo "=== Outgoing Links ==="
      run_cli links "$ARG" | filter_paths
      echo ""
      echo "=== Backlinks ==="
      run_cli backlinks "$ARG" | filter_paths
    else
      # Fallback: resolve file path and extract headings + [[wikilinks]]
      local_path="$VAULT/$TARGET"
      if [[ ! -f "$local_path" && -f "$VAULT/$TARGET.md" ]]; then
        local_path="$VAULT/$TARGET.md"
      fi
      if [[ ! -f "$local_path" ]]; then
        echo "Note not found at '$TARGET' (Obsidian CLI offline; pass exact relative path)." >&2
        exit 1
      fi
      echo "=== Headings (fallback) ==="
      grep -E '^#{1,6} ' "$local_path" || true
      echo ""
      echo "=== Outgoing [[wikilinks]] (fallback) ==="
      grep -oE '\[\[[^]]+\]\]' "$local_path" | sort -u || true
      echo ""
      echo "=== Backlinks (rg fallback) ==="
      base="$(basename "$local_path" .md)"
      mapfile -t EX < <(rg_excludes)
      rg -l --glob '*.md' "${EX[@]}" -- "\[\[$base([|#]|\]\])" "$VAULT" \
        | sed "s|^$VAULT/||" | sort || true
    fi
    ;;

  read)
    TARGET="${1:-}"
    if [[ -z "$TARGET" ]]; then
      echo "Usage: kb.sh [--include-private] read <relative-path-or-name>" >&2
      exit 1
    fi
    if is_private_path "$TARGET"; then
      echo "Refused: '$TARGET' is in an excluded folder. Re-run with --include-private only if explicitly requested." >&2
      exit 2
    fi
    if [[ -f "$VAULT/$TARGET" ]]; then
      cat "$VAULT/$TARGET"
    elif [[ -f "$VAULT/$TARGET.md" ]]; then
      cat "$VAULT/$TARGET.md"
    elif has_obsidian_cli; then
      run_cli read file="$TARGET"
    else
      echo "Note not found: '$TARGET'" >&2
      exit 1
    fi
    ;;

  active)
    if has_obsidian_cli; then
      echo "=== Open Tabs ==="
      run_cli tabs
      echo ""
      echo "=== Recent Files ==="
      run_cli recents | filter_paths | head -n 15
    else
      echo "Obsidian desktop is not running; open tabs unavailable."
    fi
    ;;

  bases)
    if has_obsidian_cli; then
      run_cli bases | filter_paths
    else
      fd -e base --exclude .obsidian "$VAULT" | sed "s|^$VAULT/||" | sort
    fi
    ;;

  base)
    TARGET="${1:-}"
    FORMAT="${2:-md}"
    if [[ -z "$TARGET" ]]; then
      echo "Usage: kb.sh base <base-name> [md|json|csv|tsv|paths]" >&2
      exit 1
    fi
    if has_obsidian_cli; then
      run_cli base:query file="$TARGET" format="$FORMAT"
    else
      echo "Obsidian desktop is not running; cannot evaluate .base query." >&2
      exit 1
    fi
    ;;

  tags)
    if has_obsidian_cli; then
      run_cli tags
    else
      mapfile -t EX < <(rg_excludes)
      rg -o --no-filename --glob '*.md' "${EX[@]}" '(^|[[:space:]])#[A-Za-z][A-Za-z0-9_/-]*' "$VAULT" \
        | tr -d '[:space:]' | sort | uniq -c | sort -nr | head -n 50 || true
    fi
    ;;

  *)
    cat <<'EOF'
Usage: kb.sh [--include-private] <command> [args...]

Read-only commands:
  status                    Show active backend (obsidian-cli vs fd+rg fallback)
  find <pattern>            Search note filenames (case-insensitive)
  search <query> [limit]    Search vault content & matching lines
  graph <note>              Show outline, outgoing links, and backlinks
  read <path-or-name>       Print note contents
  active                    List open Obsidian tabs & recent files
  bases                     List .base files in vault
  base <name> [format]      Query a .base file (default format: md)
  tags                      List tags in vault
EOF
    ;;
esac
