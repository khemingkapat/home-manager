#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

pass() {
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

# ── 1. Offline Nix evaluation ────────────────────────────────────────────────
for host in khemi khemi-wsl; do
  has_repeat="$(
    nix eval --offline "path:$REPO_ROOT#homeConfigurations.$host.config.home.packages" \
      --apply 'pkgs: builtins.any (p: (p.pname or p.name or "") == "repeat") pkgs'
  )"
  if [[ "$has_repeat" != "true" ]]; then
    fail "homeConfigurations.$host.config.home.packages does not include 'repeat' (got: $has_repeat)"
  fi
  pass "homeConfigurations.$host.config.home.packages includes 'repeat'"
done

init_content="$(
  nix eval --offline --extra-experimental-features dynamic-derivations \
    --raw "path:$REPO_ROOT#homeConfigurations.khemi.config.programs.zsh.initContent"
)"
disable_line="$(printf '%s\n' "$init_content" | grep -E '^[[:space:]]*disable -r repeat([[:space:]]|$)' | head -n 1 || true)"
if [[ -z "$disable_line" ]]; then
  fail "homeConfigurations.khemi.config.programs.zsh.initContent does not contain 'disable -r repeat'"
fi
pass "homeConfigurations.khemi.config.programs.zsh.initContent contains 'disable -r repeat'"

# ── 2. Build repeat derivation offline ───────────────────────────────────────
repeat_out="$(
  nix build --offline --no-link --print-out-paths --impure --expr "
    let
      f = builtins.getFlake \"path:$REPO_ROOT\";
      matches = builtins.filter (p: (p.pname or p.name or \"\") == \"repeat\") f.homeConfigurations.khemi.config.home.packages;
    in
      if matches == [] then throw \"repeat package not found in homeConfigurations.khemi.config.home.packages\"
      else builtins.head matches
  "
)"
repeat_bin="$repeat_out/bin/repeat"
if [[ ! -x "$repeat_bin" ]]; then
  fail "Built repeat binary is not executable at $repeat_bin"
fi
pass "Built repeat binary offline at $repeat_bin"

# ── 3. CLI behavior tests ────────────────────────────────────────────────────
assert_success() {
  local label="$1"
  local expected="$2"
  shift 2

  local stdout_file="$TMP_DIR/stdout"
  local stderr_file="$TMP_DIR/stderr"
  local expected_file="$TMP_DIR/expected"
  local rc=0

  "$repeat_bin" "$@" >"$stdout_file" 2>"$stderr_file" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    fail "$label: expected exit 0, got $rc (stderr: $(cat "$stderr_file"))"
  fi
  if [[ -s "$stderr_file" ]]; then
    fail "$label: expected empty stderr, got: $(cat "$stderr_file")"
  fi

  printf '%s\n' "$expected" >"$expected_file"
  if ! cmp -s "$stdout_file" "$expected_file"; then
    fail "$label: stdout mismatch (expected $(wc -c <"$expected_file") bytes, got $(wc -c <"$stdout_file") bytes)"
  fi
  pass "$label"
}

assert_usage_error() {
  local label="$1"
  shift

  local stdout_file="$TMP_DIR/stdout"
  local stderr_file="$TMP_DIR/stderr"
  local rc=0

  "$repeat_bin" "$@" >"$stdout_file" 2>"$stderr_file" || rc=$?
  if [[ "$rc" -ne 2 ]]; then
    fail "$label: expected exit 2, got $rc"
  fi
  if [[ -s "$stdout_file" ]]; then
    fail "$label: expected empty stdout, got: $(cat "$stdout_file")"
  fi
  if ! grep -qF 'Usage: repeat <text>' "$stderr_file"; then
    fail "$label: expected stderr to contain 'Usage: repeat <text>', got: $(cat "$stderr_file")"
  fi
  pass "$label"
}

assert_success 'single argument ("hello world")' 'hello world' 'hello world'
assert_success 'literal flag (-n)' '-n' '-n'
assert_success 'literal flag (-e)' '-e' '-e'
assert_success 'literal escape (a\nb)' 'a\nb' 'a\nb'
assert_success 'empty string ("")' '' ''

assert_usage_error '0 arguments rejected'
assert_usage_error '2+ arguments rejected' 'one' 'two'

# ── 4. Interactive zsh test (isolated ZDOTDIR) ───────────────────────────────
zdotdir="$TMP_DIR/zdotdir"
mkdir -p "$zdotdir"
printf '%s\n' "$disable_line" >"$zdotdir/.zshrc"

zsh_stdout="$TMP_DIR/zsh_stdout"
zsh_stderr="$TMP_DIR/zsh_stderr"
zsh_expected="$TMP_DIR/zsh_expected"
zsh_rc=0

ZDOTDIR="$zdotdir" PATH="$repeat_out/bin:$PATH" zsh -i -c 'repeat "hello zsh"' </dev/null >"$zsh_stdout" 2>"$zsh_stderr" || zsh_rc=$?
if [[ "$zsh_rc" -ne 0 ]]; then
  fail "interactive zsh repeat: expected exit 0, got $zsh_rc (stderr: $(cat "$zsh_stderr"))"
fi
printf '%s\n' 'hello zsh' >"$zsh_expected"
if ! cmp -s "$zsh_stdout" "$zsh_expected"; then
  fail "interactive zsh repeat: stdout mismatch (got: $(cat "$zsh_stdout"))"
fi
pass "interactive zsh resolves repeat via PATH and prints 'hello zsh'"

printf 'All tests passed!\n'
