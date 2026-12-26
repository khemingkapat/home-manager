#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" REX_BLOCK=self RECEIPT="$tmp/sent"
cat > "$tmp/rex" <<'REX'
#!/usr/bin/env bash
case "$*" in
 'block inspect self --json') echo '{"session_id":"fixture","block":{"block_id":"self"}}' ;;
 'block ls -s fixture --json') jq -n '{blocks: ["self","worker","editor","shell"]|map({block_id:.,label:.,creator_name:"com.superlogical.terminal"})}' ;;
 'block call -b worker process') jq -n --arg worker "${WORKER:-agy}" '{foreground:{name:$worker}}' ;;
 'block call -b worker program_status') echo '{"records":[{"effective_app":"antigravity"}]}' ;;
 'block call -b editor process') echo '{"foreground":{"name":"lazygit"}}' ;;
 'block call -b editor program_status') echo '{"records":[{"app":"lazygit"}]}' ;;
 'block call -b shell process') echo '{"foreground":{"name":"bash"}}' ;;
 'block call -b shell program_status') echo '{"records":[{"app":"codex"}]}' ;;
 'send -b worker') cat > "$RECEIPT.paste" ;;
 send* ) echo "$*" >> "$RECEIPT" ;;
 *) exit 1 ;;
esac
REX
chmod +x "$tmp/rex"
handoff() { bash agents/tools/mux-handoff.sh "$@"; }
handoff --list | jq -e '[.workers[].block_id] == ["worker"]'
for id in self outside editor shell; do
  if handoff -t "$id" test 2>/dev/null; then exit 1; fi
done
test ! -e "$RECEIPT"
handoff 'smoke check'
diff -u <(printf '%s\n' 'send -b worker -- smoke check' 'send-key -b worker enter') "$RECEIPT"
export WORKER=codex
: > "$RECEIPT"
handoff $'first\nsecond'
diff -u <(printf '\033[200~first\nsecond\033[201~') "$RECEIPT.paste"
diff -u <(echo 'send-key -b worker enter') "$RECEIPT"
