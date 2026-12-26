#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
printf 'unmanaged instructions\nkeep this file\n' > "$tmp/sentinel"
failed=0

for profile in khemi khemi-wsl; do
    generation=$(nix build --no-link --print-out-paths ".#homeConfigurations.$profile.activationPackage")
    echo "$profile $generation"
    files=$generation/home-files
    home=$tmp/$profile
    # Run only the generated activation preflight. Never source or run activate.
    check=$(awk '/-exec bash .*check-link-targets.sh / {print $3}' "$generation/activate")
    [[ -f "$check" ]] || { echo "Missing collision checker" >&2; exit 1; }
    for path in .gemini/config/AGENTS.md .codex/AGENTS.md; do
        target=$home/$path
        mkdir -p "$(dirname "$target")"
        if [[ ! -L "$files/$path" ]]; then
            echo "$profile missing shared composition at $path" >&2
            failed=1
            continue
        fi
        preflight() {
            env -i HOME="$home" PATH="$PATH" LC_ALL=C bash "$check" "$files" "$files/$path"
        }
        preflight
        cp "$tmp/sentinel" "$target"
        if preflight >"$tmp/log" 2>&1; then
            echo "Expected collision refusal for $target" >&2
            exit 1
        fi
        grep -F "'$target' would be clobbered" "$tmp/log" || { cat "$tmp/log"; exit 1; }
        [[ -f "$target" && ! -L "$target" ]]
        cmp "$tmp/sentinel" "$target"
        if [[ $(realpath -e "$files/$path") != /nix/store/* ]]; then
            echo "$profile missing build-time shared composition at $path" >&2
            failed=1
            continue
        fi
        mkdir -p "$tmp/rendered/$profile/$(dirname "$path")"
        cp "$files/$path" "$tmp/rendered/$profile/$path"
    done
done
(( failed == 0 )) || exit 1
python3 tests/agents/wp01/policy.py "$tmp"
