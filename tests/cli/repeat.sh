#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo_root"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_file_eq() {
  local label="$1"
  local expected_file="$2"
  local actual_file="$3"
  if ! cmp -s "$expected_file" "$actual_file"; then
    printf 'FAIL: %s\n' "$label" >&2
    printf '  expected bytes: ' >&2
    od -An -tx1 "$expected_file" >&2
    printf '  actual bytes:   ' >&2
    od -An -tx1 "$actual_file" >&2
    exit 1
  fi
}

assert_cmd() {
  local name="$1"
  local expected_status="$2"
  local expected_stdout="$3"
  local expected_stderr="$4"
  shift 4

  local out_file="$tmp/stdout"
  local err_file="$tmp/stderr"
  local exp_out_file="$tmp/expected_stdout"
  local exp_err_file="$tmp/expected_stderr"

  printf '%s' "$expected_stdout" >"$exp_out_file"
  printf '%s' "$expected_stderr" >"$exp_err_file"

  local status=0
  "$@" >"$out_file" 2>"$err_file" || status=$?

  if [[ "$status" -ne "$expected_status" ]]; then
    fail "$name: expected exit status $expected_status, got $status (stderr: $(cat "$err_file"))"
  fi
  assert_file_eq "$name: stdout mismatch" "$exp_out_file" "$out_file"
  assert_file_eq "$name: stderr mismatch" "$exp_err_file" "$err_file"
}

# ── AC-6 (part 1): Offline Nix build of modules/common/repeat.nix ─────────────
# Pass extra Home Manager module args (config, lib) so a missing `...` fails loudly.
packages="$(nix build --offline --impure --no-link --print-out-paths --expr '
  let pkgs = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux;
  in (import ./modules/common/repeat.nix { inherit pkgs; config = {}; lib = pkgs.lib; }).home.packages')"

[[ -n "$packages" ]] || fail "AC-6: modules/common/repeat.nix produced no home.packages"

repeat_bin=""
for package in $packages; do
  PATH="$package/bin:$PATH"
  if [[ -x "$package/bin/repeat" ]]; then
    repeat_bin="$package/bin/repeat"
  fi
done
export PATH

[[ -n "$repeat_bin" ]] || fail "AC-6: built home.packages does not contain an executable bin/repeat"
resolved_repeat="$(command -v repeat || true)"
[[ "$resolved_repeat" == "$repeat_bin" ]] || fail "AC-6: expected repeat on PATH to resolve to $repeat_bin, got '$resolved_repeat'"

newline=$'\n'
usage_err="Usage: repeat \"<text>\"${newline}"

# ── AC-1: Happy path — multi-word text ────────────────────────────────────────
assert_cmd 'AC-1: repeat "hello world"' \
  0 "hello world${newline}" "" \
  repeat "hello world"

# ── AC-2: Happy path — literal flags, escapes, and empty string ───────────────
assert_cmd 'AC-2: repeat "-n"' \
  0 "-n${newline}" "" \
  repeat "-n"

assert_cmd 'AC-2: repeat "--help"' \
  0 "--help${newline}" "" \
  repeat "--help"

assert_cmd 'AC-2: repeat literal backslash escape' \
  0 'a\nb'"${newline}" "" \
  repeat 'a\nb'

assert_cmd 'AC-2: repeat empty string' \
  0 "${newline}" "" \
  repeat ""

# ── AC-3: Rejection — zero arguments ──────────────────────────────────────────
assert_cmd 'AC-3: repeat with 0 args' \
  2 "" "$usage_err" \
  repeat

# ── AC-4: Rejection — multiple / unquoted multi-word arguments ────────────────
assert_cmd 'AC-4: repeat with 2 args' \
  2 "" "$usage_err" \
  repeat hello world

assert_cmd 'AC-4: repeat with 3 args' \
  2 "" "$usage_err" \
  repeat "a" "b" "c"

# ── AC-5: Zsh reserved-word integration ───────────────────────────────────────
zsh_init="$(nix eval --offline path:.#homeConfigurations.khemi.config.programs.zsh.initContent --raw)"
if ! printf '%s\n' "$zsh_init" | grep -Eq '^[[:space:]]*disable -r repeat([[:space:]]*(#.*)?)?$'; then
  fail "AC-5: programs.zsh.initContent is missing 'disable -r repeat'"
fi

zsh_type_out="$tmp/zsh_type_out"
zsh_type_err="$tmp/zsh_type_err"
zsh_type_status=0
zsh -f <<'ZSH' >"$zsh_type_out" 2>"$zsh_type_err" || zsh_type_status=$?
disable -r repeat
type repeat
ZSH

[[ "$zsh_type_status" -eq 0 ]] || fail "AC-5: zsh type check exited $zsh_type_status (stderr: $(cat "$zsh_type_err"))"
[[ ! -s "$zsh_type_err" ]] || fail "AC-5: zsh type check wrote to stderr: $(cat "$zsh_type_err")"
if grep -q 'reserved word' "$zsh_type_out"; then
  fail "AC-5: zsh still resolves repeat as reserved word: $(cat "$zsh_type_out")"
fi
if ! grep -Fq "$repeat_bin" "$zsh_type_out"; then
  fail "AC-5: zsh type repeat did not resolve to $repeat_bin: $(cat "$zsh_type_out")"
fi

zsh_run_out="$tmp/zsh_run_out"
zsh_run_err="$tmp/zsh_run_err"
zsh_run_exp="$tmp/zsh_run_exp"
printf 'hello world\n' >"$zsh_run_exp"
zsh_run_status=0
zsh -f <<'ZSH' >"$zsh_run_out" 2>"$zsh_run_err" || zsh_run_status=$?
disable -r repeat
repeat "hello world"
ZSH

[[ "$zsh_run_status" -eq 0 ]] || fail "AC-5: zsh repeat execution exited $zsh_run_status (stderr: $(cat "$zsh_run_err"))"
[[ ! -s "$zsh_run_err" ]] || fail "AC-5: zsh repeat execution wrote to stderr: $(cat "$zsh_run_err")"
assert_file_eq 'AC-5: zsh repeat "hello world" stdout mismatch' "$zsh_run_exp" "$zsh_run_out"

# ── AC-6 (part 2): Offline flake evaluation checks ────────────────────────────
nix eval --offline path:.#homeConfigurations.khemi.activationPackage.drvPath >/dev/null \
  || fail "AC-6: failed to evaluate homeConfigurations.khemi.activationPackage.drvPath"

nix eval --offline path:.#homeConfigurations.khemi-wsl.activationPackage.drvPath >/dev/null \
  || fail "AC-6: failed to evaluate homeConfigurations.khemi-wsl.activationPackage.drvPath"

printf 'PASS: repeat-cli tests (AC-1..AC-6)\n'
