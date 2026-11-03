#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# 1Password goes first: later steps (Xcode via xcodes, .env secrets, the App
# Store Connect key) read from it. Setup never waits here — Greg signs in while
# the run continues, and each step that needs `op` checks again when it gets
# there.
log "Installing 1Password..."
brew_install_cask 1password
brew_install_cask 1password-cli


if op_ready || op_account_configured; then
  log "✓ 1Password CLI already set up"
elif dry_run; then
  ui_plan "open 1Password for sign-in (setup continues without waiting)"
else
  run open -a 1Password || true
  log "NOTE: Sign in to 1Password and turn on Settings → Developer → Integrate with 1Password CLI (and Use the SSH Agent). Steps that need it check again later; re-run ./setup.sh xcode afterwards if Xcode was skipped."
fi

log "✓ 1Password installed"
