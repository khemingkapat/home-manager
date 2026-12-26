#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
packages=$(nix build --offline --impure --no-link --print-out-paths --expr '
  let pkgs = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux;
  in (import ./modules/common/agent-tools.nix { inherit pkgs; }).home.packages')
for package in $packages; do PATH="$package/bin:$PATH"; done

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
cat > rex <<'REX'
#!/usr/bin/env bash
case "$*" in
  'block inspect parent --json') echo '{"session_id":"test","block":{"block_id":"parent"}}' ;;
  'block ls -s test --json') echo '{"blocks":[{"creator_name":"com.superlogical.terminal","block_id":"worker"}]}' ;;
  'block call -b worker process') echo '{"foreground":{"name":"codex"}}' ;;
  'block call -b worker program_status') echo '{}' ;;
  *) touch unexpected-rex-call; exit 1 ;;
esac
REX
chmod +x rex
export PATH="$fixture:$PATH"
for tool in mux-handoff obsidian-kb poll-wait post-merge-cleanup; do
  type "$tool"
  "$tool" --help | grep 'Usage'
done
poll-wait --list-presets | grep gh-pr
poll-wait --cmd true --exit-zero --timeout 5
if env -u REX_BLOCK mux-handoff --list 2>error; then exit 1; fi
grep 'REX_BLOCK is not set' error
export REX_BLOCK=parent
output=$(printf 'fixture message' | mux-handoff --dry-run --target worker -)
grep -F 'would send to worker (codex)' <<<"$output"
grep -Fx 'fixture message' <<<"$output"
for target in parent outside; do
  if mux-handoff --dry-run --target "$target" test; then exit 1; fi
done
test ! -e unexpected-rex-call
