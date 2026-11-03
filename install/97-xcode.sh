#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# Xcode, installed last so nothing else waits on it (Homebrew only needs the
# Command Line Tools). Always through xcodes, at the latest release; betas and
# RCs are added by hand (`xcodes install <version>`). Never blocks: without
# 1Password, without a terminal for Apple's 2FA code, or if nobody enters the
# code within DOTFILES_XCODE_2FA_TIMEOUT seconds, it skips with a note.
# Apple can lock an Apple ID after repeated failed sign-ins, so it never
# retries on its own.

XCODE_APPS_DIR="${XCODE_APPS_DIR:-/Applications}"
XCODE_2FA_TIMEOUT="${DOTFILES_XCODE_2FA_TIMEOUT:-600}"
XCODE_TIMEOUT="${DOTFILES_XCODE_TIMEOUT:-10800}"
XIP_HINT="If Apple's sign-in keeps failing, download the .xip from developer.apple.com/download and run: xcodes install --path <file.xip>"

log "Installing Xcode..."
xcodes_ensure
brew_install_formula aria2   # xcodes uses it for faster downloads

# xcodes with a 2FA watchdog: if no download progress shows up within the
# 2FA window, nobody entered the code, so stop. `script` keeps a real terminal
# for the prompt while logging what xcodes prints.
xcodes_install_latest_guarded() {
  local log; log="$(mktemp)"
  (
    sleep "$XCODE_2FA_TIMEOUT"
    if ! grep -qiE 'download|unxip|%' "$log" 2>/dev/null; then
      # Matches xcodes and its run_timeout supervisor; kill_tree takes each
      # down children-first.
      for p in $(pgrep -f 'xcodes install' || true); do kill_tree "$p"; done
    fi
  ) &
  local watcher=$! rc=0
  if [[ -t 0 ]]; then
    run_timeout "$XCODE_TIMEOUT" script -q "$log" xcodes install --latest --experimental-unxip --no-superuser || rc=$?
  else
    run_timeout "$XCODE_TIMEOUT" xcodes install --latest --experimental-unxip --no-superuser > >(tee "$log") 2>&1 || rc=$?
  fi
  kill "$watcher" 2>/dev/null || true
  /bin/rm -f "$log"
  return "$rc"
}

LATEST_APP="$(xcode_newest_app "$XCODE_APPS_DIR")"
XCODE_INSTALLED_NOW=0

if [[ -n "${LATEST_APP}" ]]; then
  log "✓ Xcode already present: ${LATEST_APP}"
elif dry_run; then
  ui_plan "install the latest Xcode release via xcodes (Apple ID from 1Password), select it, run first-launch tasks"
  return 0
elif ! xcodes_credentials_from_op; then
  log "NOTE: Xcode skipped: 1Password isn't signed in, or DOTFILES_APPLE_ID_ITEM isn't set in ~/.config/dotfiles/local.env. Sign in, then run ./setup.sh xcode"
  return 0
elif ! preflight_interactive; then
  log "NOTE: Xcode skipped: Apple asks for a 2FA code and there's no terminal to type it in. Run ./setup.sh xcode in a terminal."
  return 0
else
  log "Installing the latest Xcode via xcodes. Apple will ask for a 2FA code (you have $((XCODE_2FA_TIMEOUT / 60)) minutes)..."
  if xcodes_install_latest_guarded; then  # dry-run: safe (dry run returned above)
    XCODE_INSTALLED_NOW=1
    LATEST_APP="$(xcode_newest_app "$XCODE_APPS_DIR")"
  else
    install_failed app Xcode "./setup.sh xcode (${XIP_HINT})"
    return 0
  fi
fi

if [[ -z "${LATEST_APP}" ]]; then
  log "✓ Xcode step finished (no Xcode installed; skipping selection)"
  return 0
fi

# Select the newest Xcode only when one was just installed or nothing valid
# is selected: a deliberately chosen Xcode (e.g. an RC for a new device) stays.
DEV_DIR="${LATEST_APP}/Contents/Developer"
CURRENT_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
if [[ "$CURRENT_DEV_DIR" == "$DEV_DIR" ]]; then
  log "✓ Xcode already selected: $DEV_DIR"
elif [[ "$XCODE_INSTALLED_NOW" == "0" && "$CURRENT_DEV_DIR" == */Xcode*.app/Contents/Developer && -d "$CURRENT_DEV_DIR" ]]; then
  log "✓ Keeping the selected Xcode: ${CURRENT_DEV_DIR%/Contents/Developer} (newest installed is ${LATEST_APP})"
else
  log "Selecting: ${LATEST_APP}"
  run sudo xcode-select --switch "$DEV_DIR"
fi

if [[ "$XCODE_INSTALLED_NOW" == "1" ]]; then
  log "Running first-launch tasks..."
  run sudo xcodebuild -runFirstLaunch || true
  run sudo xcodebuild -license accept || true
  log "Downloading iOS platform / simulator runtime..."
  run xcodebuild -downloadPlatform iOS || true
fi

log "✓ Xcode installed and configured"
