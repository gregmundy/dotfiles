#!/usr/bin/env bash
# Unit tests for lib/ helpers. Plain bash, no framework: each test_* function
# runs in its own subshell; a non-zero exit marks it failed.
#
#   bash tests/test-lib.sh            # all tests
#   bash tests/test-lib.sh timeout    # only tests whose name contains "timeout"
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-test.XXXXXX")"
trap '/bin/rm -rf "$TMP_ROOT"' EXIT

# Load the libraries the way installers do, with gum hidden so UI output is
# plain text, and with a clean UI state.
load_libs() {
  export DRY_RUN=0
  unset _UI_STEP_CURRENT
  # shellcheck source=/dev/null
  source "$ROOT/lib/ui.sh"
  # shellcheck source=/dev/null
  source "$ROOT/lib/run.sh"
  # shellcheck source=/dev/null
  source "$ROOT/lib/brew.sh"
  # shellcheck source=/dev/null
  source "$ROOT/lib/xcodes.sh"
  set +e
}

fail() { echo "    FAIL: $*"; exit 1; }
assert_eq() { [[ "$1" == "$2" ]] || fail "expected '$2', got '$1'${3:+ ($3)}"; }
assert_contains() { [[ "$1" == *"$2"* ]] || fail "expected to contain '$2'${3:+ ($3)}: $1"; }

# A directory of fake commands, put first on PATH.
fake_bin() {
  local dir="$TMP_ROOT/bin.$RANDOM$RANDOM"
  mkdir -p "$dir"
  printf '%s' "$dir"
}
fake_cmd() { # fake_cmd DIR NAME BODY
  printf '#!/bin/sh\n%s\n' "$3" > "$1/$2"
  chmod +x "$1/$2"
}

# Write a minimal Xcode bundle with the given version.
fake_xcode() { # fake_xcode DIR NAME VERSION
  mkdir -p "$1/$2/Contents"
  /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $3" "$1/$2/Contents/Info.plist" >/dev/null
}

# ── run_timeout ─────────────────────────────────────────────────────────

test_timeout_passes_status() {
  load_libs
  run_timeout 5 sh -c 'exit 3'
  assert_eq "$?" "3"
}

test_timeout_kills_hang() {
  load_libs
  local start=$SECONDS marker="dotfiles-test-hang-$RANDOM"
  run_timeout 2 sh -c "sleep 30 # $marker"
  local rc=$?
  assert_eq "$rc" "124" "exit status on timeout"
  (( SECONDS - start <= 6 )) || fail "took $((SECONDS - start))s, expected about 2s"
  sleep 1
  if pgrep -f "$marker" >/dev/null; then fail "child process still running"; fi
}

# ── install failures become notes ───────────────────────────────────────

test_install_failure_becomes_note() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 1'
  PATH="$bin:/usr/bin:/bin"
  load_libs
  brew_install_formula fakepkg
  assert_eq "$?" "0" "brew_install_formula must not fail the run"
  assert_contains "${_UI_DEFERRED_NOTES[*]:-}" "fakepkg"
}

test_cask_hang_becomes_note() {
  local bin; bin="$(fake_bin)"
  # list -> not installed; install -> hang
  fake_cmd "$bin" brew 'case "$1" in install) sleep 30 ;; *) exit 1 ;; esac'
  PATH="$bin:/usr/bin:/bin"
  load_libs
  DOTFILES_CASK_TIMEOUT=2
  local start=$SECONDS
  brew_install_cask fakecask
  assert_eq "$?" "0"
  (( SECONDS - start <= 10 )) || fail "took $((SECONDS - start))s"
  assert_contains "${_UI_DEFERRED_NOTES[*]:-}" "fakecask"
}

# ── have_brew ───────────────────────────────────────────────────────────

test_have_brew_without_path() {
  [[ -x /opt/homebrew/bin/brew ]] || { echo "    skip: no /opt/homebrew/bin/brew"; return 0; }
  PATH="/usr/bin:/bin"
  unset HOMEBREW_PREFIX
  load_libs
  have_brew || fail "have_brew returned false with brew at /opt/homebrew/bin"
  command -v brew >/dev/null || fail "brew not on PATH after have_brew"
}

# ── runner ──────────────────────────────────────────────────────────────

FILTER="${1:-}"
passed=0; failed=0
for t in $(declare -F | awk '{print $3}' | grep '^test_'); do
  [[ -n "$FILTER" && "$t" != *"$FILTER"* ]] && continue
  if ( "$t" ) > "$TMP_ROOT/$t.log" 2>&1; then
    passed=$((passed + 1)); echo "ok   $t"
  else
    failed=$((failed + 1)); echo "FAIL $t"; sed 's/^/    /' "$TMP_ROOT/$t.log" | tail -15
  fi
done
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
