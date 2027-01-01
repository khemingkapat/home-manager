#!/usr/bin/env bash
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

failures=0

pass() {
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  failures=$((failures + 1))
}

assert_repeat_ok() {
  local label="$1"
  shift
  local expected="$1"
  shift

  local out_file="$TMP_DIR/out"
  local err_file="$TMP_DIR/err"
  local exp_file="$TMP_DIR/exp"

  printf '%s\n' "$expected" > "$exp_file"

  local rc=0
  "$REPEAT_BIN" "$@" >"$out_file" 2>"$err_file" || rc=$?

  if [[ "$rc" -ne 0 ]]; then
    fail "$label (expected exit 0, got $rc; stderr: $(cat "$err_file"))"
    return
  fi
  if [[ -s "$err_file" ]]; then
    fail "$label (expected empty stderr, got: $(cat "$err_file"))"
    return
  fi
  if ! cmp -s "$out_file" "$exp_file"; then
    fail "$label (stdout mismatch; expected $(od -An -tx1 "$exp_file"), got $(od -An -tx1 "$out_file"))"
    return
  fi
  pass "$label"
}

assert_repeat_usage_error() {
  local label="$1"
  shift

  local out_file="$TMP_DIR/out"
  local err_file="$TMP_DIR/err"

  local rc=0
  "$REPEAT_BIN" "$@" >"$out_file" 2>"$err_file" || rc=$?

  if [[ "$rc" -ne 2 ]]; then
    fail "$label (expected exit 2, got $rc)"
    return
  fi
  if [[ -s "$out_file" ]]; then
    fail "$label (expected empty stdout, got: $(cat "$out_file"))"
    return
  fi
  if ! grep -qF "Usage: repeat <text>" "$err_file"; then
    fail "$label (expected stderr to contain 'Usage: repeat <text>', got: $(cat "$err_file"))"
    return
  fi
  pass "$label"
}

# ── Build repeat package offline from flake ──────────────────────────────────
REPEAT_OUT=""
BUILD_ERR="$TMP_DIR/build_err"
if REPEAT_OUT="$(nix build --offline --impure --no-link --print-out-paths --expr '
  let
    flake = builtins.getFlake (toString ./.);
    pkgs = flake.homeConfigurations.khemi.config.home.packages;
    matches = builtins.filter (p: (p.pname or p.name or "") == "repeat") pkgs;
  in
    if matches == [] then
      throw "repeat package not found in home.packages"
    else
      builtins.head matches
' 2>"$BUILD_ERR")"; then
  REPEAT_BIN="$REPEAT_OUT/bin/repeat"
  if [[ -x "$REPEAT_BIN" ]]; then
    pass "build repeat package offline ($REPEAT_BIN)"
  else
    fail "repeat binary not executable at $REPEAT_BIN"
    REPEAT_BIN=""
  fi
else
  fail "build repeat package offline: $(cat "$BUILD_ERR")"
  REPEAT_BIN=""
fi

# ── AC1 & AC2 & AC3 & AC4: Binary behavior ───────────────────────────────────
if [[ -n "$REPEAT_BIN" ]]; then
  # AC1: Happy path — standard text
  assert_repeat_ok "AC1: standard text" "hello world" "hello world"

  # AC2: Happy path — literal flags, escapes, empty string
  assert_repeat_ok "AC2: literal -n" "-n" "-n"
  assert_repeat_ok "AC2: literal -e" "-e" "-e"
  assert_repeat_ok "AC2: literal backslashes" 'a\nb\t' 'a\nb\t'
  assert_repeat_ok "AC2: empty string" "" ""

  # AC3: Negative — 0 arguments
  assert_repeat_usage_error "AC3: 0 arguments"

  # AC4: Negative — 2 or more arguments
  assert_repeat_usage_error "AC4: 2 arguments" "hello" "world"
  assert_repeat_usage_error "AC4: 3 arguments" "a" "b" "c"
else
  fail "AC1-AC4: skipped because repeat binary could not be built"
fi

# ── AC5: Zsh integration ─────────────────────────────────────────────────────
ZSHRC_PATH=""
if ZSHRC_PATH="$(nix build --offline --no-link --print-out-paths '.#homeConfigurations.khemi.config.home.file.".config/zsh/.zshrc".source' 2>"$TMP_DIR/zsh_eval_err")"; then
  if grep -qE '^[[:space:]]*disable[[:space:]]+-r[[:space:]]+repeat([[:space:]]|$)' "$ZSHRC_PATH"; then
    pass "AC5: generated .zshrc contains 'disable -r repeat'"
    if [[ -n "$REPEAT_BIN" ]]; then
      REPEAT_BIN_DIR="$(dirname "$REPEAT_BIN")"
      ZSH_OUT="$TMP_DIR/zsh_out"
      ZSH_ERR="$TMP_DIR/zsh_err"
      ZSH_EXP="$TMP_DIR/zsh_exp"
      printf '%s\n' "repeat: command" "hello world" > "$ZSH_EXP"

      zsh_rc=0
      PATH="$REPEAT_BIN_DIR:$PATH" zsh -fc '
        disable -r repeat
        eval '\''whence -w repeat; repeat "hello world"'\''
      ' >"$ZSH_OUT" 2>"$ZSH_ERR" || zsh_rc=$?

      if [[ "$zsh_rc" -eq 0 ]] && [[ ! -s "$ZSH_ERR" ]] && cmp -s "$ZSH_OUT" "$ZSH_EXP"; then
        pass "AC5: zsh resolves repeat as command and prints hello world"
      else
        fail "AC5: zsh execution failed (rc=$zsh_rc, out=$(cat "$ZSH_OUT"), err=$(cat "$ZSH_ERR"))"
      fi
    else
      fail "AC5: zsh execution skipped because repeat binary could not be built"
    fi
  else
    fail "AC5: generated .zshrc does not contain 'disable -r repeat'"
  fi
else
  fail "AC5: failed to build generated .zshrc: $(cat "$TMP_DIR/zsh_eval_err")"
fi

# ── AC6: Nix evaluation & formatting ─────────────────────────────────────────
if nix eval --offline .#homeConfigurations.khemi.activationPackage.drvPath >/dev/null 2>"$TMP_DIR/eval_khemi_err"; then
  pass "AC6: nix eval --offline .#homeConfigurations.khemi.activationPackage.drvPath"
else
  fail "AC6: nix eval khemi failed: $(cat "$TMP_DIR/eval_khemi_err")"
fi

if nix eval --offline .#homeConfigurations.khemi-wsl.activationPackage.drvPath >/dev/null 2>"$TMP_DIR/eval_wsl_err"; then
  pass "AC6: nix eval --offline .#homeConfigurations.khemi-wsl.activationPackage.drvPath"
else
  fail "AC6: nix eval khemi-wsl failed: $(cat "$TMP_DIR/eval_wsl_err")"
fi

if nixpkgs-fmt --check modules/common/repeat.nix modules/common/zsh.nix >/dev/null 2>"$TMP_DIR/fmt_err"; then
  pass "AC6: nixpkgs-fmt --check modules/common/repeat.nix modules/common/zsh.nix"
else
  fail "AC6: nixpkgs-fmt --check failed: $(cat "$TMP_DIR/fmt_err")"
fi

if [[ "$failures" -gt 0 ]]; then
  printf '\n%d check(s) failed.\n' "$failures" >&2
  exit 1
fi

printf '\nAll checks passed.\n'
exit 0
