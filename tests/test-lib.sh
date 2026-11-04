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
  # shellcheck source=/dev/null
  source "$ROOT/lib/op.sh"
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

# ── Command Line Tools ──────────────────────────────────────────────────

test_clt_headless_install() {
  local bin state; bin="$(fake_bin)"; state="$TMP_ROOT/clt.$RANDOM"
  mkdir -p "$state"
  # xcode-select -p succeeds only after softwareupdate -i has "installed" CLT.
  fake_cmd "$bin" xcode-select "case \"\$1\" in -p) [ -f '$state/installed' ] && echo '$state' && exit 0; exit 2 ;; --install) touch '$state/dialog'; exit 0 ;; esac"
  mkdir -p "$state/usr/bin"
  fake_cmd "$bin" softwareupdate "case \"\$1\" in
    -l) printf '* Label: Command Line Tools for Xcode 26.4-26.4\n\tTitle: x\n* Label: Command Line Tools for Xcode 27.2-27.2\n\tTitle: y\n' ;;
    -i) echo \"\$2\" > '$state/label'; touch '$state/installed' ;;
  esac"
  fake_cmd "$bin" sudo 'exec "$@"'
  PATH="$bin:/usr/bin:/bin"
  load_libs
  brew_ensure_clt
  assert_eq "$?" "0"
  assert_eq "$(cat "$state/label" 2>/dev/null)" "Command Line Tools for Xcode 27.2-27.2" "installs newest label"
  [[ ! -f "$state/dialog" ]] || fail "fell back to the GUI dialog"
}

test_clt_retries_until_listed() {
  local bin state; bin="$(fake_bin)"; state="$TMP_ROOT/clt2.$RANDOM"
  mkdir -p "$state/usr/bin"; echo 0 > "$state/calls"
  fake_cmd "$bin" xcode-select "case \"\$1\" in -p) [ -f '$state/installed' ] && echo '$state' && exit 0; exit 2 ;; --install) touch '$state/dialog' ;; esac"
  # The catalog isn't ready on the first two listings (seen right after boot).
  fake_cmd "$bin" softwareupdate "case \"\$1\" in
    -l) n=\$(cat '$state/calls'); n=\$((n + 1)); echo \$n > '$state/calls'
        [ \$n -ge 3 ] && printf '* Label: Command Line Tools for Xcode 27.2-27.2\n' ;;
    -i) touch '$state/installed' ;;
  esac"
  fake_cmd "$bin" sudo 'exec "$@"'
  fake_cmd "$bin" sleep 'exit 0'
  PATH="$bin:/usr/bin:/bin"
  load_libs
  brew_ensure_clt
  assert_eq "$?" "0"
  [[ -f "$state/installed" ]] || fail "never installed (listed $(cat "$state/calls") times)"
  [[ ! -f "$state/dialog" ]] || fail "fell back to the GUI dialog"
}

# ── Xcode selection ─────────────────────────────────────────────────────

test_xcode_newest_app() {
  load_libs
  local dir="$TMP_ROOT/apps.$RANDOM"
  mkdir -p "$dir"
  fake_xcode "$dir" Xcode.app 27.2
  fake_xcode "$dir" Xcode-27.1.0-Release.Candidate.app 27.1
  fake_xcode "$dir" Xcode-26.4.1.app 26.4.1
  assert_eq "$(xcode_newest_app "$dir")" "$dir/Xcode.app" "27.2 beats 27.1 and 26.4.1"
  fake_xcode "$dir" Xcode-28.0.app 28.0
  assert_eq "$(xcode_newest_app "$dir")" "$dir/Xcode-28.0.app" "28.0 beats 27.2"
  local d2="/tmp/xcodetest$RANDOM"; mkdir -p "$d2"   # no dots in the path, like /Applications
  fake_xcode "$d2" Xcode-27.2.app 27.2
  fake_xcode "$d2" Xcode-27.2.1.app 27.2.1
  local got; got="$(xcode_newest_app "$d2")"; /bin/rm -rf "$d2"
  assert_eq "$got" "$d2/Xcode-27.2.1.app" "27.2.1 beats 27.2"
  local empty="$TMP_ROOT/empty.$RANDOM"; mkdir -p "$empty"
  assert_eq "$(xcode_newest_app "$empty")" "" "no Xcode prints nothing"
}

# ── installers ──────────────────────────────────────────────────────────

# Source an installer the way setup.sh does (errexit on), in a sandboxed HOME.
source_installer() { # source_installer FILE
  export HOME="${TEST_HOME:-$TMP_ROOT/home.$RANDOM}"; mkdir -p "$HOME"
  set -e
  # shellcheck source=/dev/null
  source "$1"
}

test_vscode_extension_hang_becomes_note() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" code 'sleep 30'
  PATH="$bin:/usr/bin:/bin"
  export DOTFILES_VSCODE_TIMEOUT=1
  local start=$SECONDS
  ( source_installer "$ROOT/install/76-vscode-config.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/vscode.out" 2>&1
  local rc=$?
  assert_eq "$rc" "0" "installer must not abort: $(tail -3 "$TMP_ROOT/vscode.out")"
  (( SECONDS - start <= 90 )) || fail "took $((SECONDS - start))s"
  assert_contains "$(cat "$TMP_ROOT/vscode.out")" "vscode-extension"
}

test_docker_login_without_applescript() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'            # cask already installed
  fake_cmd "$bin" pgrep 'exit 0'           # Docker already running
  fake_cmd "$bin" osascript "touch '$TMP_ROOT/osascript-called'; sleep 30"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/70-docker.sh"; ls "$HOME/Library/LaunchAgents" ) > "$TMP_ROOT/docker.out" 2>&1 &
  local pid=$! waited=0
  while kill -0 $pid 2>/dev/null && (( waited < 20 )); do sleep 1; waited=$((waited + 1)); done
  kill $pid 2>/dev/null
  [[ ! -f "$TMP_ROOT/osascript-called" ]] || fail "used AppleScript (needs a permission click)"
  assert_contains "$(cat "$TMP_ROOT/docker.out")" "dotfiles.docker-desktop.plist"
}

test_erlang_build_uses_openssl3_and_failure_is_note() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'case "$1" in --prefix) echo "/fake/opt/$2" ;; *) exit 0 ;; esac'
  fake_cmd "$bin" asdf "case \"\$1 \$2\" in
    'plugin list') printf 'erlang\nelixir\n' ;;
    'list all') if [ \"\$3\" = erlang ]; then echo 29.1.2; else echo 1.20.0-otp-29; fi ;;
    'install erlang') echo \"\$KERL_CONFIGURE_OPTIONS\" > '$TMP_ROOT/kerl-opts'; exit 1 ;;
    *) exit 0 ;;
  esac"
  PATH="$bin:/usr/bin:/bin"
  unset KERL_CONFIGURE_OPTIONS
  ( source_installer "$ROOT/install/90-elixir.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/elixir.out" 2>&1
  assert_eq "$?" "0" "installer must not abort: $(tail -3 "$TMP_ROOT/elixir.out")"
  assert_contains "$(cat "$TMP_ROOT/kerl-opts" 2>/dev/null)" "--with-ssl=/fake/opt/openssl@3"
  assert_contains "$(cat "$TMP_ROOT/kerl-opts" 2>/dev/null)" "--without-odbc"
  assert_contains "$(cat "$TMP_ROOT/elixir.out")" "./setup.sh elixir"
}

test_1password_first_does_not_wait() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" op 'exit 1'                               # not signed in
  fake_cmd "$bin" open "echo \"\$@\" > '$TMP_ROOT/open-args'"
  PATH="$bin:/usr/bin:/bin"
  export DOTFILES_OP_ACCOUNT="example.1password.com"
  local start=$SECONDS
  ( source_installer "$ROOT/install/03-1password.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/op.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/op.out")"
  (( SECONDS - start <= 5 )) || fail "waited $((SECONDS - start))s"
  assert_contains "$(cat "$TMP_ROOT/open-args" 2>/dev/null)" "1Password"
  assert_contains "$(cat "$TMP_ROOT/op.out")" "Integrate with 1Password CLI"
}

xcode_fakes() { # xcode_fakes BIN OP_BODY
  /bin/rm -f "$TMP_ROOT/xcodes-called"   # markers are shared across tests
  fake_cmd "$1" brew 'exit 0'
  fake_cmd "$1" op "$2"
  fake_cmd "$1" xcodes "touch '$TMP_ROOT/xcodes-called'; sleep 30"
  fake_cmd "$1" sudo 'exec "$@"'
  export XCODE_APPS_DIR="$TMP_ROOT/apps.$RANDOM"; mkdir -p "$XCODE_APPS_DIR"
  export DOTFILES_OP_ACCOUNT="example.1password.com" DOTFILES_APPLE_ID_ITEM="op://Private/Apple ID"
}

test_xcode_skips_without_op() {
  local bin; bin="$(fake_bin)"
  xcode_fakes "$bin" 'exit 1'
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/97-xcode.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/x.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/x.out")"
  [[ ! -f "$TMP_ROOT/xcodes-called" ]] || fail "called xcodes without credentials"
  assert_contains "$(cat "$TMP_ROOT/x.out")" "./setup.sh xcode"
}

test_xcode_skips_without_terminal() {
  local bin; bin="$(fake_bin)"
  xcode_fakes "$bin" 'echo secret'      # op works
  PATH="$bin:/usr/bin:/bin"
  ( export DOTFILES_INTERACTIVE=0; source_installer "$ROOT/install/97-xcode.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) < /dev/null > "$TMP_ROOT/x.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/x.out")"
  [[ ! -f "$TMP_ROOT/xcodes-called" ]] || fail "started xcodes with nobody to enter the 2FA code"
  assert_contains "$(cat "$TMP_ROOT/x.out")" "./setup.sh xcode"
}

test_xcode_2fa_unanswered_skips() {
  local bin; bin="$(fake_bin)"
  xcode_fakes "$bin" 'echo secret'
  # xcodes waits for a 2FA code that never comes (prints no download progress).
  fake_cmd "$bin" xcodes "touch '$TMP_ROOT/xcodes-called'; echo 'Enter the 6 digit code:'; sleep 61"
  PATH="$bin:/usr/bin:/bin"
  local start=$SECONDS
  ( export DOTFILES_INTERACTIVE=1 DOTFILES_XCODE_2FA_TIMEOUT=2; source_installer "$ROOT/install/97-xcode.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) < /dev/null > "$TMP_ROOT/x.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/x.out")"
  (( SECONDS - start <= 15 )) || fail "took $((SECONDS - start))s"
  [[ -f "$TMP_ROOT/xcodes-called" ]] || fail "never started xcodes"
  assert_contains "$(cat "$TMP_ROOT/x.out")" "./setup.sh xcode"
  assert_contains "$(cat "$TMP_ROOT/x.out")" ".xip"
  sleep 1
  if pgrep -f 'sleep 61' >/dev/null; then pkill -f 'sleep 61'; fail "left xcodes' child process running"; fi
}

test_xcode_selects_newest_installed() {
  # 27.1 RC was picked by hand earlier; 27.2 has since been installed.
  local bin; bin="$(fake_bin)"
  xcode_fakes "$bin" 'exit 1'
  fake_xcode "$XCODE_APPS_DIR" Xcode.app 27.2
  fake_xcode "$XCODE_APPS_DIR" Xcode-27.1.0-Release.Candidate.app 27.1
  mkdir -p "$XCODE_APPS_DIR/Xcode-27.1.0-Release.Candidate.app/Contents/Developer"
  fake_cmd "$bin" xcode-select "case \"\$1\" in -p) echo '$XCODE_APPS_DIR/Xcode-27.1.0-Release.Candidate.app/Contents/Developer' ;; *) echo \"\$@\" > '$TMP_ROOT/switched' ;; esac"
  /bin/rm -f "$TMP_ROOT/switched"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/97-xcode.sh" ) > "$TMP_ROOT/x.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/x.out")"
  assert_contains "$(cat "$TMP_ROOT/switched" 2>/dev/null)" "$XCODE_APPS_DIR/Xcode.app/Contents/Developer"
}

test_apple_apps_skip_when_not_signed_in() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  /bin/rm -f "$TMP_ROOT/mas-called"
  fake_cmd "$bin" mas "touch '$TMP_ROOT/mas-called'; sleep 30"
  PATH="$bin:/usr/bin:/bin"
  export APPS_DIR="$TMP_ROOT/apps.$RANDOM"; mkdir -p "$APPS_DIR"
  ( export SETUP_APPSTORE_SIGNED_IN=0; source_installer "$ROOT/install/98-apple-apps.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/a.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/a.out")"
  [[ ! -f "$TMP_ROOT/mas-called" ]] || fail "ran mas while not signed in"
  assert_contains "$(cat "$TMP_ROOT/a.out")" "./setup.sh apple"
}

test_unity_editor_install_args_and_failure_note() {
  printf '6000.6.2f1 770e33f6875c ios webgl documentation\n' > "$TMP_ROOT/editors-pinned.txt"
  export UNITY_EDITORS_FILE="$TMP_ROOT/editors-pinned.txt"
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" unity-hub "echo \"\$@\" > '$TMP_ROOT/hub-args'; exit 1"
  PATH="$bin:/usr/bin:/bin"
  export UNITY_HUB_BIN="$bin/unity-hub" UNITY_EDITORS_DIR="$TMP_ROOT/editors.$RANDOM"
  export UNITY_HUB_SUPPORT_DIR="$TMP_ROOT/hub-support"; mkdir -p "$UNITY_HUB_SUPPORT_DIR"
  ( source_installer "$ROOT/install/86-unity.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/u.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/u.out")"
  assert_eq "$(cat "$TMP_ROOT/hub-args" 2>/dev/null)" "-- --headless install --version 6000.6.2f1 --changeset 770e33f6875c --module ios --module webgl --module documentation"
  assert_contains "$(cat "$TMP_ROOT/u.out")" "./setup.sh unity"
}

test_unity_editor_skipped_until_hub_opened_once() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" unity-hub "touch '$TMP_ROOT/hub-called2'; sleep 30"
  /bin/rm -f "$TMP_ROOT/hub-called2"
  PATH="$bin:/usr/bin:/bin"
  export UNITY_HUB_BIN="$bin/unity-hub" UNITY_EDITORS_DIR="$TMP_ROOT/editors.$RANDOM"
  export UNITY_HUB_SUPPORT_DIR="$TMP_ROOT/never-opened.$RANDOM"
  ( source_installer "$ROOT/install/86-unity.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/u2.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/u2.out")"
  [[ ! -f "$TMP_ROOT/hub-called2" ]] || fail "started a headless install that would stall until Hub is opened"
  assert_contains "$(cat "$TMP_ROOT/u2.out")" "Open Unity Hub once"
}

test_unity_editor_already_installed_is_skipped() {
  printf '6000.6.2f1 770e33f6875c ios webgl documentation\n' > "$TMP_ROOT/editors-pinned.txt"
  export UNITY_EDITORS_FILE="$TMP_ROOT/editors-pinned.txt"
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" unity-hub "touch '$TMP_ROOT/hub-called'"
  /bin/rm -f "$TMP_ROOT/hub-called"
  PATH="$bin:/usr/bin:/bin"
  export UNITY_HUB_BIN="$bin/unity-hub" UNITY_EDITORS_DIR="$TMP_ROOT/editors.$RANDOM"
  export UNITY_HUB_SUPPORT_DIR="$TMP_ROOT/hub-support"; mkdir -p "$UNITY_HUB_SUPPORT_DIR"
  mkdir -p "$UNITY_EDITORS_DIR/6000.6.2f1/Unity.app"
  ( source_installer "$ROOT/install/86-unity.sh" ) > "$TMP_ROOT/u.out" 2>&1
  assert_eq "$?" "0"
  [[ ! -f "$TMP_ROOT/hub-called" ]] || fail "reinstalled an installed editor"
}

dock_fakes() { # dock_fakes BIN LIST_OUTPUT
  /bin/rm -f "$TMP_ROOT/dockutil-calls"
  printf '%s' "$2" > "$TMP_ROOT/dock-list"
  fake_cmd "$1" dockutil "echo \"\$*\" >> '$TMP_ROOT/dockutil-calls'; [ \"\$1\" = --list ] && cat '$TMP_ROOT/dock-list'; exit 0"
  fake_cmd "$1" brew 'exit 0'
  fake_cmd "$1" killall 'exit 0'
}

test_dock_unchanged_when_it_matches() {
  local bin; bin="$(fake_bin)"
  dock_fakes "$bin" "$(printf 'Google Chrome\tfile:///Applications/Google%%20Chrome.app/\tpersistentApps\tx\tcom.google.Chrome\nDownloads\tfile://%s/Downloads/\tpersistentOthers\tx\t\n' "$TMP_ROOT/home.fixed")"
  PATH="$bin:/usr/bin:/bin"
  ( TEST_HOME="$TMP_ROOT/home.fixed" source_installer "$ROOT/install/55-dock.sh" ) > "$TMP_ROOT/d.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/d.out")"
  assert_eq "$(grep -cv '^--list' "$TMP_ROOT/dockutil-calls")" "0" "only --list expected: $(cat "$TMP_ROOT/dockutil-calls")"
}

test_dock_rebuilt_when_it_differs() {
  local bin; bin="$(fake_bin)"
  dock_fakes "$bin" "$(printf 'Safari\tfile:///Applications/Safari.app/\tpersistentApps\tx\tcom.apple.Safari\n')"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/55-dock.sh" ) > "$TMP_ROOT/d.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/d.out")"
  local calls; calls="$(cat "$TMP_ROOT/dockutil-calls")"
  assert_contains "$calls" "--remove all --no-restart"
  assert_contains "$calls" "--add /Applications/Google Chrome.app --no-restart"
  assert_contains "$calls" "/Downloads --view fan --display stack --sort dateadded --no-restart"
}

test_codex_keys_merge_preserves_the_rest() {
  local dir="$TMP_ROOT/codex.$RANDOM"; mkdir -p "$dir"
  cat > "$dir/config.toml" <<'TOML'
model = "old-model"
notify = ["/some/local/path", "turn-ended"]

[marketplaces.local]
source = "/Users/someone/.tmp/x"

[plugins."pdf@runtime"]
enabled = false

[projects."/Users/someone/Development"]
trust_level = "trusted"
TOML
  cat > "$dir/keys.toml" <<'TOML'
model = "new-model"
service_tier = "priority"

[plugins."pdf@runtime"]
enabled = true

[plugins."browser@bundled"]
enabled = true

[desktop]
projectlessWorkspaceRoot = "{HOME}/Development/Codex"
TOML
  local before; before="$(cat "$dir/config.toml")"
  HOME=/Users/tester /usr/bin/python3 -I "$ROOT/lib/toml-set.py" "$dir/keys.toml" "$dir/config.toml" > "$TMP_ROOT/m1.out"
  assert_eq "$?" "0"
  local out; out="$(cat "$dir/config.toml")"
  assert_contains "$out" 'model = "new-model"'
  assert_contains "$out" 'service_tier = "priority"'
  assert_contains "$out" 'notify = ["/some/local/path", "turn-ended"]'
  assert_contains "$out" 'source = "/Users/someone/.tmp/x"'
  assert_contains "$out" 'trust_level = "trusted"'
  assert_contains "$out" "$(printf '[plugins.\"pdf@runtime\"]\nenabled = true')"
  assert_contains "$out" "$(printf '[plugins.\"browser@bundled\"]\nenabled = true')"
  assert_contains "$out" 'projectlessWorkspaceRoot = "/Users/tester/Development/Codex"'
  [[ "$out" != *'old-model'* ]] || fail "old model left behind"
  # second run: nothing to change
  HOME=/Users/tester /usr/bin/python3 -I "$ROOT/lib/toml-set.py" "$dir/keys.toml" "$dir/config.toml" > "$TMP_ROOT/m2.out"
  assert_eq "$(cat "$TMP_ROOT/m2.out")" "unchanged"
  assert_eq "$(cat "$dir/config.toml")" "$out"
  # top-level keys stay above the first table
  assert_eq "$(awk '/^\[/{exit} /service_tier/{print "top"}' "$dir/config.toml")" "top"
}

test_claude_config_on_fresh_machine() {
  PATH="/usr/bin:/bin:/opt/homebrew/bin"
  ( source_installer "$ROOT/install/78-claude-config.sh"
    [[ -f "$HOME/.claude/CLAUDE.md" ]] || { echo "no CLAUDE.md"; exit 1; }
    grep -q '^model = ' "$HOME/.codex/config.toml" || { echo "no codex model"; exit 1; }
  ) > "$TMP_ROOT/cc.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/cc.out")"
}

test_private_repo_skips_quietly_for_forks() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" gh "touch '$TMP_ROOT/gh-called'; exit 1"
  /bin/rm -f "$TMP_ROOT/gh-called"
  PATH="$bin:/usr/bin:/bin"
  ( export DOTFILES_PRIVATE_REPO=""; source_installer "$ROOT/install/88-private.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/p.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/p.out")"
  [[ ! -f "$TMP_ROOT/gh-called" ]] || fail "touched gh without a private repo configured"
  assert_eq "$(grep -c 'NOTES:$' "$TMP_ROOT/p.out")" "1" "no notes expected: $(cat "$TMP_ROOT/p.out")"
}

test_private_repo_notes_when_gh_signed_out() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" gh 'exit 1'
  PATH="$bin:/usr/bin:/bin"
  ( export DOTFILES_PRIVATE_REPO="me/private"; source_installer "$ROOT/install/88-private.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/p.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/p.out")"
  assert_contains "$(cat "$TMP_ROOT/p.out")" "gh auth login"
}

test_private_repo_clones_and_installs() {
  local bin; bin="$(fake_bin)"
  # A fake private repo whose install.sh leaves a marker.
  local src="$TMP_ROOT/private-src.$RANDOM"; mkdir -p "$src"
  printf '#!/bin/sh\ntouch "%s/installed"\n' "$TMP_ROOT" > "$src/install.sh"; chmod +x "$src/install.sh"
  fake_cmd "$bin" gh "case \"\$1 \$2\" in 'auth status') exit 0 ;; 'repo clone') cp -R '$src' \"\$4\" ;; esac"
  fake_cmd "$bin" brew 'exit 0'   # keeps have_brew from putting the real /opt/homebrew/bin first
  /bin/rm -f "$TMP_ROOT/installed"
  PATH="$bin:/usr/bin:/bin"
  ( export DOTFILES_PRIVATE_REPO="me/private"; source_installer "$ROOT/install/88-private.sh" ) > "$TMP_ROOT/p.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/p.out")"
  [[ -f "$TMP_ROOT/installed" ]] || fail "private install.sh not run: $(tail -5 "$TMP_ROOT/p.out")"
}

test_use_op_env_exports_item_fields() {
  local bin; bin="$(fake_bin)"
  cat > "$TMP_ROOT/item.json" <<'JSON'
{"fields":[
 {"id":"notesPlain","label":"notesPlain","purpose":"NOTES","value":"ignore me"},
 {"id":"a","label":"DATABASE_URL","value":"postgres://u:p@h/db?x=1&y='q'"},
 {"id":"b","label":"API_KEY","value":"sk-123 456"},
 {"id":"c","label":"not a var","value":"skip"}
]}
JSON
  fake_cmd "$bin" op "case \"\$1\" in whoami) exit 0 ;; item) cat '$TMP_ROOT/item.json' ;; esac"
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  log_error() { echo "direnv: $*" >&2; }
  export DOTFILES_OP_ACCOUNT="example.1password.com"
  # shellcheck source=/dev/null
  source "$ROOT/dotfiles/direnv/direnvrc"
  use_op_env "env/app" Private
  assert_eq "${DATABASE_URL:-}" "postgres://u:p@h/db?x=1&y='q'"
  assert_eq "${API_KEY:-}" "sk-123 456"
  [[ -z "${notesPlain:-}" ]] || fail "exported the notes field"
}

test_use_op_env_lets_1password_prompt() {
  # With the app integration, `op whoami` fails when the session has lapsed,
  # but `op item get` shows a Touch ID prompt and succeeds.
  local bin; bin="$(fake_bin)"
  printf '{"fields":[{"id":"a","label":"TOKEN","value":"t0k"}]}' > "$TMP_ROOT/item2.json"
  fake_cmd "$bin" op "case \"\$1\" in whoami) exit 1 ;; item) cat '$TMP_ROOT/item2.json' ;; esac"
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  log_error() { echo "direnv: $*" >&2; }
  export DOTFILES_OP_ACCOUNT="example.1password.com"
  # shellcheck source=/dev/null
  source "$ROOT/dotfiles/direnv/direnvrc"
  use_op_env "env/app" Private
  assert_eq "${TOKEN:-}" "t0k"
}

test_use_op_env_warns_when_signed_out() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" op 'exit 1'
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  log_error() { echo "direnv: $*" >&2; }
  export DOTFILES_OP_ACCOUNT="example.1password.com"
  # shellcheck source=/dev/null
  source "$ROOT/dotfiles/direnv/direnvrc"
  local err; err="$(use_op_env "env/app" Private 2>&1)"
  assert_eq "$?" "0"
  assert_contains "$err" "not signed in"
}

vm_log() { # vm_log FILE NOTE...
  { echo " [3/43] cli-tools"; echo " Post-install setup"
    local n; for n in "${@:2}"; do echo "   → $n"; done
    echo "│        ✓  Setup complete        │"; } > "$1"
}

test_vm_report_allows_expected_skips() {
  local log="$TMP_ROOT/vm-ok.log"
  vm_log "$log" "cask autodesk-fusion failed or timed out — retry: brew install --cask autodesk-fusion" \
                "vscode-extension ms-python.python failed or timed out — retry: ./setup.sh vscode" \
                "Xcode skipped: 1Password isn't signed in"
  DOTFILES_VM_STATE="$TMP_ROOT/vmstate" "$ROOT/tests/vm.sh" report "$log" > "$TMP_ROOT/r.out" 2>&1
  assert_eq "$?" "0" "$(cat "$TMP_ROOT/r.out")"
}

test_vm_report_fails_on_unexpected() {
  local log="$TMP_ROOT/vm-bad.log"
  vm_log "$log" "formula tlrc failed or timed out — retry: brew install tlrc"
  DOTFILES_VM_STATE="$TMP_ROOT/vmstate" "$ROOT/tests/vm.sh" report "$log" > "$TMP_ROOT/r.out" 2>&1
  assert_eq "$?" "1"
  assert_contains "$(cat "$TMP_ROOT/r.out")" "UNEXPECTED: formula tlrc"
}

test_cli_tools_replaces_disabled_tldr() {
  local bin; bin="$(fake_bin)"
  /bin/rm -f "$TMP_ROOT/brew-calls"
  # tldr is installed; tlrc isn't; everything else is.
  fake_cmd "$bin" brew "echo \"\$*\" >> '$TMP_ROOT/brew-calls'
    case \"\$*\" in
      'list --formula tlrc') exit 1 ;;
      'list --formula '*|'list --cask '*) exit 0 ;;
    esac; exit 0"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/06-cli-tools.sh" ) > "$TMP_ROOT/cli.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/cli.out")"
  local calls; calls="$(cat "$TMP_ROOT/brew-calls")"
  assert_contains "$calls" "uninstall tldr"
  # uninstall must come before the tlrc install
  local u i
  u="$(grep -n 'uninstall tldr' "$TMP_ROOT/brew-calls" | cut -d: -f1)"
  i="$(grep -n '^install tlrc' "$TMP_ROOT/brew-calls" | cut -d: -f1)"
  [[ -n "$u" && -n "$i" && "$u" -lt "$i" ]] || fail "tldr not removed before installing tlrc: $calls"
}

test_cli_tools_links_unlinked_tlrc() {
  # tlrc installed but not linked (left behind when tldr owned the command).
  local bin; bin="$(fake_bin)"
  /bin/rm -f "$TMP_ROOT/brew-calls"
  mkdir -p "$TMP_ROOT/prefix/bin"
  fake_cmd "$bin" brew "echo \"\$*\" >> '$TMP_ROOT/brew-calls'
    case \"\$*\" in
      'list --formula tldr') exit 1 ;;
      '--prefix') echo '$TMP_ROOT/prefix' ;;
      'list --formula '*|'list --cask '*) exit 0 ;;
    esac; exit 0"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/06-cli-tools.sh" ) > "$TMP_ROOT/cli.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/cli.out")"
  assert_contains "$(cat "$TMP_ROOT/brew-calls")" "link tlrc"
}

test_1password_configured_but_locked_is_left_alone() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  # Session lapsed (whoami fails) but the account is set up in the CLI.
  fake_cmd "$bin" op 'case "$1 $2" in "whoami "*) exit 1 ;; "account list") echo "[{\"url\":\"example.1password.com\"}]" ;; esac'
  fake_cmd "$bin" open "touch '$TMP_ROOT/opened'"
  /bin/rm -f "$TMP_ROOT/opened"
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  export DOTFILES_OP_ACCOUNT="example.1password.com"
  ( source_installer "$ROOT/install/03-1password.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/op2.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/op2.out")"
  [[ ! -f "$TMP_ROOT/opened" ]] || fail "opened 1Password although it's already set up"
  assert_eq "$(grep -c 'NOTES:$' "$TMP_ROOT/op2.out")" "1" "no note expected: $(tail -2 "$TMP_ROOT/op2.out")"
}

# ── preflight ───────────────────────────────────────────────────────────

load_preflight() {
  export HOME="$TMP_ROOT/home.$RANDOM"; mkdir -p "$HOME"
  export PREFLIGHT_APPS_DIR="$TMP_ROOT/apps.$RANDOM"; mkdir -p "$PREFLIGHT_APPS_DIR"
  PATH="/usr/bin:/bin"
  load_libs
  # shellcheck source=/dev/null
  source "$ROOT/lib/preflight.sh"
}

test_preflight_noninteractive_asks_nothing() {
  load_preflight
  DOTFILES_INTERACTIVE=0 preflight_run < /dev/null
  assert_eq "$?" "0"
  assert_eq "${SETUP_APPSTORE_SIGNED_IN:-unset}" "0"
  [[ ! -e "$HOME/.gitconfig.local" ]] || fail "wrote gitconfig.local without asking"
  [[ ! -e "$HOME/.config/dotfiles/local.env" ]] || fail "wrote local.env without asking"
}

test_preflight_asks_everything_up_front() {
  load_preflight
  # name, email, signing key (blank), op account, Apple ID item, private repo, App Store? (y)
  DOTFILES_INTERACTIVE=1 preflight_run > "$TMP_ROOT/pf.out" 2>&1 \
    < <(printf 'Jane Doe\njane@example.com\n\nexample.1password.com\nop://Private/Apple ID\nme/dotfiles-private\ny\n')
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/pf.out")"
  assert_eq "$(git config --file "$HOME/.gitconfig.local" user.name)" "Jane Doe"
  assert_eq "$(git config --file "$HOME/.gitconfig.local" user.email)" "jane@example.com"
  assert_eq "$(git config --file "$HOME/.gitconfig.local" commit.gpgsign)" "false"
  local env="$HOME/.config/dotfiles/local.env"
  assert_eq "$(stat -f '%Lp' "$env")" "600"
  assert_contains "$(cat "$env")" 'DOTFILES_OP_ACCOUNT="example.1password.com"'
  assert_contains "$(cat "$env")" 'DOTFILES_APPLE_ID_ITEM="op://Private/Apple ID"'
  assert_contains "$(cat "$env")" 'DOTFILES_PRIVATE_REPO="me/dotfiles-private"'
  assert_eq "$SETUP_APPSTORE_SIGNED_IN" "1"
}

test_preflight_works_without_git() {
  # On a fresh Mac /usr/bin/git is a stub that pops a dialog and exits 1.
  load_preflight
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" git "touch '$TMP_ROOT/git-called'; exit 1"
  /bin/rm -f "$TMP_ROOT/git-called"
  PATH="$bin:/usr/bin:/bin"
  DOTFILES_INTERACTIVE=1 preflight_run > "$TMP_ROOT/pf.out" 2>&1 \
    < <(printf 'Jane Doe\njane@example.com\n\n\n\n\nn\n')
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/pf.out")"
  [[ ! -f "$TMP_ROOT/git-called" ]] || fail "preflight ran git before the Command Line Tools exist"
  assert_contains "$(cat "$HOME/.gitconfig.local")" "name = Jane Doe"
  assert_contains "$(cat "$HOME/.gitconfig.local")" "email = jane@example.com"
}

test_preflight_skips_what_exists() {
  load_preflight
  printf '[user]\n    name = X\n' > "$HOME/.gitconfig.local"
  mkdir -p "$HOME/.config/dotfiles"; echo 'DOTFILES_OP_ACCOUNT=""' > "$HOME/.config/dotfiles/local.env"
  # Only the App Store question remains; answer no.
  DOTFILES_INTERACTIVE=1 preflight_run > "$TMP_ROOT/pf.out" 2>&1 < <(printf 'n\n')
  assert_eq "$?" "0"
  assert_eq "$SETUP_APPSTORE_SIGNED_IN" "0"
  assert_eq "$(cat "$HOME/.gitconfig.local")" "$(printf '[user]\n    name = X')"
}

test_git_config_never_prompts() {
  local bin; bin="$(fake_bin)"
  PATH="$bin:/usr/bin:/bin"
  ( source_installer "$ROOT/install/43-git-config.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) < /dev/null > "$TMP_ROOT/git.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/git.out")"
  assert_contains "$(cat "$TMP_ROOT/git.out")" "gitconfig.local"
}

test_installers_find_brew_without_path() {
  [[ -x /opt/homebrew/bin/brew ]] || { echo "    skip: no /opt/homebrew/bin/brew"; return 0; }
  /opt/homebrew/bin/brew list --formula jq >/dev/null 2>&1 || { echo "    skip: jq not installed"; return 0; }
  PATH="/usr/bin:/bin"; unset HOMEBREW_PREFIX
  ( export DRY_RUN=1; source_installer "$ROOT/install/05-misc-deps.sh" ) > "$TMP_ROOT/nb.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/nb.out")"
  if grep -q 'would install formula jq' "$TMP_ROOT/nb.out"; then fail "treated installed jq as missing (brew not on PATH)"; fi
}

test_vendor_installer_hang_becomes_note() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" curl 'sleep 30'
  PATH="$bin:/usr/bin:/bin"
  local start=$SECONDS
  ( export DOTFILES_VENDOR_TIMEOUT=2; source_installer "$ROOT/install/75-dev-ides.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/v.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/v.out")"
  (( SECONDS - start <= 20 )) || fail "took $((SECONDS - start))s"
  assert_contains "$(cat "$TMP_ROOT/v.out")" "installer claude-code failed or timed out"
  assert_contains "$(cat "$TMP_ROOT/v.out")" "installer codex failed or timed out"
}

test_tap_failure_becomes_note() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'case "$1" in tap-info) echo "me/tap: Not installed" ;; tap) exit 1 ;; *) exit 0 ;; esac'
  PATH="$bin:/usr/bin:/bin"
  load_libs
  brew_tap_trusted me/tap
  assert_eq "$?" "0"
  assert_contains "${_UI_DEFERRED_NOTES[*]:-}" "me/tap"
}

test_dock_runs_after_apps_are_installed() {
  local order; order="$(cd "$ROOT" && ./setup.sh --list | tr '\n' ' ')"
  [[ "$order" =~ browsers.*[0-9]-dock\  ]] || fail "the Dock is built before Chrome is installed: $order"
}

test_zshrc_last_line_leaves_success_status() {
  local rc
  HOME="$TMP_ROOT/empty-home.$RANDOM" zsh -f -c "$(tail -1 "$ROOT/dotfiles/zsh/zshrc")"; rc=$?
  assert_eq "$rc" "0" "a new shell would start with exit status $rc"
}

test_private_install_failure_becomes_note() {
  local bin; bin="$(fake_bin)"
  local src="$TMP_ROOT/private-fail.$RANDOM"; mkdir -p "$src/.git"
  printf '#!/bin/sh\nexit 3\n' > "$src/install.sh"; chmod +x "$src/install.sh"
  PATH="$bin:/usr/bin:/bin"
  ( export DOTFILES_PRIVATE_REPO="me/private" DOTFILES_PRIVATE_DIR="$src"
    source_installer "$ROOT/install/88-private.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/pf2.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/pf2.out")"
  assert_contains "$(cat "$TMP_ROOT/pf2.out")" "./setup.sh private"
}

test_python_leaves_global_python_alone() {
  # uv only: Python comes per project (uv venv / uv run), never globally.
  local bin; bin="$(fake_bin)"
  /bin/rm -f "$TMP_ROOT/uv-calls" "$TMP_ROOT/brew-calls"
  fake_cmd "$bin" brew "echo \"\$*\" >> '$TMP_ROOT/brew-calls'; case \"\$1\" in list) exit 1 ;; esac; exit 0"
  fake_cmd "$bin" uv "echo \"\$*\" >> '$TMP_ROOT/uv-calls'
    case \"\$*\" in 'python list --only-downloads'*) printf 'cpython-3.14.7-macos-aarch64-none   <download available>\n' ;; esac; exit 0"
  PATH="$bin:/usr/bin:/bin"
  local h="$TMP_ROOT/pyhome.$RANDOM"
  ( TEST_HOME="$h" source_installer "$ROOT/install/92-python.sh" ) > "$TMP_ROOT/py.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/py.out")"
  assert_contains "$(cat "$TMP_ROOT/brew-calls")" "install uv"
  if grep -q 'python install' "$TMP_ROOT/uv-calls" 2>/dev/null; then fail "installed a global Python: $(cat "$TMP_ROOT/uv-calls")"; fi
  # Environments use uv's own (newest) Pythons, never the system's.
  assert_contains "$(cat "$h/.config/uv/uv.toml" 2>/dev/null)" 'python-preference = "only-managed"'
}

test_node_installs_newest_stable_not_prerelease() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" node 'echo v26.14.0'
  fake_cmd "$bin" npm 'echo "{}"'
  export HOME="$TMP_ROOT/nodehome.$RANDOM"; mkdir -p "$HOME/.nvm/alias"
  printf 'plugins=(git nvm)\nzstyle ":omz:plugins:nvm" autoload true\nsource $ZSH/oh-my-zsh.sh\n' > "$HOME/.zshrc"
  cat > "$HOME/.nvm/nvm.sh" <<NVM
nvm() {
  echo "\$*" >> '$TMP_ROOT/nvm-calls'
  case "\$1" in
    ls-remote) : "\$NVM_UNSET_LIKE_REAL_NVM"   # real nvm trips over set -u here
               printf '        v24.11.0   (LTS: Krypton)\n->     v26.13.0   (Latest LTS)\n       v26.14.0\n       v27.0.0-alpha.0.0.0\n' ;;
    version-remote) echo v26.13.0 ;;
    ls) return 1 ;;
  esac
  return 0
}
NVM
  /bin/rm -f "$TMP_ROOT/nvm-calls"
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  ( TEST_HOME="$HOME" source_installer "$ROOT/install/91-node.sh" ) > "$TMP_ROOT/node.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/node.out")"
  assert_contains "$(cat "$TMP_ROOT/nvm-calls")" "install v26.14.0"
  [[ "$(cat "$TMP_ROOT/nvm-calls")" != *alpha* ]] || fail "installed a prerelease Node"
}

test_corepack_is_installed_and_failure_is_reported() {
  # Node 25+ doesn't bundle Corepack, so it has to come from default-packages.
  grep -qxF corepack "$ROOT/dotfiles/nvm/default-packages" || fail "corepack missing from default-packages"
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" node 'echo v26.14.0'
  fake_cmd "$bin" npm 'echo "{}"'
  fake_cmd "$bin" corepack 'exit 1'
  export HOME="$TMP_ROOT/nodehome.$RANDOM"; mkdir -p "$HOME/.nvm/alias"
  printf 'plugins=(git nvm)\nzstyle ":omz:plugins:nvm" autoload true\nsource $ZSH/oh-my-zsh.sh\n' > "$HOME/.zshrc"
  cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() {
  case "$1" in
    ls-remote) echo '       v26.14.0' ;;
    ls) return 0 ;;
  esac
  return 0
}
NVM
  PATH="$bin:/usr/bin:/bin:/opt/homebrew/bin"
  ( TEST_HOME="$HOME" source_installer "$ROOT/install/91-node.sh"; echo "NOTES:${_UI_DEFERRED_NOTES[*]:-}" ) > "$TMP_ROOT/cp.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/cp.out")"
  if grep -q 'Corepack enabled' "$TMP_ROOT/cp.out"; then fail "claimed Corepack was enabled when it failed"; fi
  assert_contains "$(cat "$TMP_ROOT/cp.out")" "corepack failed or timed out"
}

test_unity_installs_newest_stable_editor() {
  local bin; bin="$(fake_bin)"
  fake_cmd "$bin" brew 'exit 0'
  fake_cmd "$bin" unity-hub "case \"\$*\" in
    *'editors -r'*) printf '7000.0.0a12 (Apple silicon)\n6000.7.0b7  (Apple silicon)\n6000.3.28f1 (Apple silicon)\n6000.6.8f1  (Apple silicon)\n6000.0.85f2 (Apple silicon)\n' ;;
    *install*) echo \"\$@\" > '$TMP_ROOT/hub-install' ;;
  esac"
  /bin/rm -f "$TMP_ROOT/hub-install"
  PATH="$bin:/usr/bin:/bin"
  export UNITY_HUB_BIN="$bin/unity-hub" UNITY_EDITORS_DIR="$TMP_ROOT/editors.$RANDOM"
  export UNITY_HUB_SUPPORT_DIR="$TMP_ROOT/hub-support"; mkdir -p "$UNITY_HUB_SUPPORT_DIR"
  ( source_installer "$ROOT/install/86-unity.sh" ) > "$TMP_ROOT/u3.out" 2>&1
  assert_eq "$?" "0" "$(tail -3 "$TMP_ROOT/u3.out")"
  assert_eq "$(cat "$TMP_ROOT/hub-install" 2>/dev/null)" "-- --headless install --version 6000.6.8f1 --module ios --module webgl --module documentation"
}

# ── runner ──────────────────────────────────────────────────────────────

FILTER="${1:-}"
passed=0; failed=0
for t in $(declare -F | awk '{print $3}' | grep '^test_'); do
  [[ -n "$FILTER" && "$t" != *"$FILTER"* ]] && continue
  # Not inside `if`: bash disables errexit in conditional contexts, which would
  # hide installer aborts that the tests are meant to catch.
  ( "$t" ) > "$TMP_ROOT/$t.log" 2>&1
  rc=$?
  if [[ $rc -eq 0 ]]; then
    passed=$((passed + 1)); echo "ok   $t"
  else
    failed=$((failed + 1)); echo "FAIL $t"; sed 's/^/    /' "$TMP_ROOT/$t.log" | tail -15
  fi
done
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
