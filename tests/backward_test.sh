#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

failures=0

pass() {
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  failures=$((failures + 1))
}

assert_cli_success() {
  local name="$1"
  local expected_stdout="$2"
  shift 2

  local stdout_file="$tmp_dir/stdout"
  local stderr_file="$tmp_dir/stderr"
  local expected_file="$tmp_dir/expected"
  local rc=0

  printf '%s' "$expected_stdout" > "$expected_file"
  "$bin" "$@" > "$stdout_file" 2> "$stderr_file" || rc=$?

  if [[ "$rc" -ne 0 ]]; then
    fail "$name (expected exit 0, got $rc)"
    return
  fi

  if [[ -s "$stderr_file" ]]; then
    fail "$name (expected empty stderr, got: $(cat "$stderr_file"))"
    return
  fi

  if ! cmp -s "$expected_file" "$stdout_file"; then
    fail "$name (stdout mismatch: expected $(od -An -tx1 "$expected_file"), got $(od -An -tx1 "$stdout_file"))"
    return
  fi

  pass "$name"
}

assert_cli_usage_error() {
  local name="$1"
  shift

  local stdout_file="$tmp_dir/stdout"
  local stderr_file="$tmp_dir/stderr"
  local rc=0

  "$bin" "$@" > "$stdout_file" 2> "$stderr_file" || rc=$?

  if [[ "$rc" -ne 2 ]]; then
    fail "$name (expected exit 2, got $rc)"
    return
  fi

  if [[ -s "$stdout_file" ]]; then
    fail "$name (expected empty stdout, got: $(cat "$stdout_file"))"
    return
  fi

  if ! grep -q "Usage: backward" "$stderr_file"; then
    fail "$name (expected stderr to contain 'Usage: backward', got: $(cat "$stderr_file"))"
    return
  fi

  pass "$name"
}

# AC7: Formatting check
if nixpkgs-fmt --check modules/common/backward.nix; then
  pass "AC7: nixpkgs-fmt --check modules/common/backward.nix"
else
  fail "AC7: nixpkgs-fmt --check modules/common/backward.nix"
fi

# AC7: Home Manager evaluation checks (offline)
for cfg in khemi khemi-wsl; do
  eval_out="$(
    nix eval --offline --no-write-lock-file \
      ".#homeConfigurations.${cfg}.config.home.packages" \
      --apply 'pkgs: builtins.any (p: (p.pname or p.name) == "backward") pkgs'
  )" || {
    fail "AC7: nix eval for homeConfigurations.${cfg} failed"
    continue
  }

  if [[ "$eval_out" == "true" ]]; then
    pass "AC7: homeConfigurations.${cfg} includes backward"
  else
    fail "AC7: homeConfigurations.${cfg} expected 'true', got '$eval_out'"
  fi
done

# Build backward package offline
pkg_out="$(
  nix build --offline --no-link --print-out-paths --impure \
    --expr 'let f = builtins.getFlake (toString ./.); pkgs = f.homeConfigurations.khemi.config.home.packages; in builtins.head (builtins.filter (p: (p.pname or p.name) == "backward") pkgs)'
)"
bin="$pkg_out/bin/backward"

if [[ ! -x "$bin" ]]; then
  fail "backward binary not found or not executable at $bin"
  exit 1
fi
pass "Built backward binary at $bin"

# AC1: ASCII with spaces
assert_cli_success "AC1: ASCII with spaces" $'dlrow olleh\n' "hello world"

# AC2: Empty string
assert_cli_success "AC2: empty string" $'\n' ""

# AC3: Leading dashes and special characters
assert_cli_success "AC3: leading dashes and special chars" $'#@! e- n-\n' "-n -e !@#"

# AC4: Multi-byte UTF-8 (Thai) and embedded newline
assert_cli_success "AC4a: multi-byte UTF-8 (Thai)" $'ีดสัวส\n' "สวัสดี"
assert_cli_success "AC4b: embedded newline" $'dc\nba\n' $'ab\ncd'

# AC5: 0 arguments
assert_cli_usage_error "AC5: 0 arguments"

# AC6: 2 or more arguments
assert_cli_usage_error "AC6a: 2 arguments" "hello" "world"
assert_cli_usage_error "AC6b: 3 arguments" "a" "b" "c"

if [[ "$failures" -ne 0 ]]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi

printf 'All tests passed!\n'
