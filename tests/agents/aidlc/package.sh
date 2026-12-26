#!/usr/bin/env bash
# Smoke-test generated adapters and the packaged executable without activation.
set -euo pipefail
cd "$(dirname "$0")/../../.."
# Disabling the shared implementation must not resurrect a legacy plugin.
disabled=$(nix build --no-link --impure --print-out-paths --expr '
  let f = builtins.getFlake (toString ./.);
      off = profile: (f.homeConfigurations.${profile}.extendModules {
        modules = [({lib,...}: { agents.aidlc.enable = lib.mkForce false; })];
      }).activationPackage;
  in [ (off "khemi") (off "khemi-wsl") ]')
for generation in $disabled; do
    for path in home-files/.gemini/config/plugins/aidlc home-files/.codex/hooks.json \
                home-files/.codex/skills/{analyze-gap,design-spec,audit-spec,audit-tests,bolt,verify} \
                home-path/bin/aidlc; do
        [[ ! -e "$generation/$path" && ! -L "$generation/$path" ]] || {
            echo "Unexpected AI-DLC registration: $generation/$path" >&2
            exit 1
        }
    done
    test -L "$generation/home-files/.gemini/config/agents"
done
gen=$(nix build --no-link --impure --print-out-paths --expr '
  let f = builtins.getFlake (toString ./.);
  in (f.homeConfigurations.khemi.extendModules {
    modules = [{ agents.aidlc.enable = true; }];
  }).activationPackage')
files="$gen/home-files"
plugin="$files/.gemini/config/plugins/aidlc"
for skill in analyze-gap design-spec audit-spec audit-tests bolt verify; do
    cmp "$plugin/skills/$skill/SKILL.md" "$files/.codex/skills/$skill/SKILL.md"
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main
git -c user.name=Test -c user.email=test@example.org commit --no-gpg-sign --allow-empty -qm base
cli="$gen/home-path/bin/aidlc"
"$cli" start pilot | jq -e '.phase=="gap"'
mkdir sub
cd sub
for command in "$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$files/.codex/hooks.json")" \
               "$(jq -r '."aidlc-session-state".SessionStart[0].command' "$plugin/hooks.json")"; do
    jq -n --arg cwd "$PWD" '{cwd:$cwd}' | sh -c "$command" | grep -F 'pilot'
done
"$cli" status | jq -e '.mode=="strict" and .unit=="pilot"'
