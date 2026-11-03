#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# TestFlight and Apple's Developer app, from the Mac App Store via mas. Runs
# last (with Xcode) and only when preflight confirmed an App Store sign-in:
# without one, mas hangs instead of failing (58 minutes in a VM test). Each
# install also has a time limit.
log "Installing Apple developer apps from the App Store..."
brew_install_formula mas
MAS_TIMEOUT="${DOTFILES_MAS_TIMEOUT:-600}"

# mas 7+ requests root for the steps that need it, reusing the sudo credentials
# setup.sh cached at start. Never run it under sudo: as root the App Store
# download lands in root's temp dir and the receipt copy fails with
# "Failed to copy receipt for <app> from '/var/folders/...'".
# Overridable so the health check can be exercised against a temp dir.
APPS_DIR="${APPS_DIR:-/Applications}"

# A correct App Store install has an _MASReceipt and a valid signature. A
# bundle missing either (e.g. left behind by an interrupted or root-run mas
# install) may not launch or update, so treat it as not installed and let
# mas reinstall over it.
app_healthy() {
  local app="${APPS_DIR}/$1.app"
  [[ -d "$app" && -f "$app/Contents/_MASReceipt/receipt" ]] || return 1
  codesign --verify --deep --strict "$app" >/dev/null 2>&1
}

mas_install_app() {
  local id="$1" name="$2"
  if app_healthy "$name"; then
    log "✓ ${name} already installed"
    return 0
  fi
  local app="${APPS_DIR}/${name}.app"
  if [[ -d "$app" ]]; then
    # mas identifies installed apps via Spotlight metadata on the bundle, so
    # it treats an incomplete bundle as installed and refuses to reinstall.
    # Move it aside (root-owned when a failed mas run left it) and install clean.
    log "${name} is present but incomplete (missing App Store receipt or bad signature) — replacing..."
    run sudo mv "$app" "${HOME}/.Trash/${name}.app.broken-$(date +%Y%m%d-%H%M%S)"
  fi
  if run run_timeout "$MAS_TIMEOUT" mas install "${id}" && { dry_run || app_healthy "$name"; }; then
    log "✓ ${name} installed"
  else
    log "ERROR: ${name} could not be installed or verified via mas"
    # The App Store app itself always works once signed in; open the listing.
    run open "macappstore://apps.apple.com/app/id${id}" || true
    log "NOTE: ${name}: App Store.app was opened on its listing — click Get/Install, then re-run './setup.sh apple' to verify."
  fi
}

if [[ "${SETUP_APPSTORE_SIGNED_IN:-0}" != "1" ]] && ! dry_run \
  && { ! app_healthy "Developer" || ! app_healthy "TestFlight"; }; then
  log "NOTE: TestFlight and Developer skipped (App Store sign-in not confirmed). Sign in to App Store.app, then run ./setup.sh apple"
  return 0
fi

# Second argument is the .app bundle name in /Applications.
mas_install_app 640199958 "Developer"
mas_install_app 899247664 "TestFlight"

log "✓ Apple developer apps installed"
