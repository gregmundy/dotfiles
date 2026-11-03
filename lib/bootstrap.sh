#!/usr/bin/env bash
set -euo pipefail

# Compute repo root from the currently running installer script (source'd file)
# BASH_SOURCE[0] = this bootstrap.sh
# BASH_SOURCE[1] = the installer script that sourced bootstrap.sh
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[1]}")/.." && pwd)"

# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/ui.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/brew.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/fs.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/xcodes.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/run.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/op.sh"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/preflight.sh"

# Put Homebrew on PATH if it's installed but this shell never loaded it (ssh,
# launchd, a filtered re-run), so brew_has_formula/cask see what's installed.
have_brew >/dev/null 2>&1 || true

# Personal, non-secret settings written by setup's preflight (never committed).
# shellcheck source=/dev/null
[[ -f "${HOME}/.config/dotfiles/local.env" ]] && source "${HOME}/.config/dotfiles/local.env"
: "${DOTFILES_OP_ACCOUNT:=}" "${DOTFILES_APPLE_ID_ITEM:=}" "${DOTFILES_PRIVATE_REPO:=}"

# Route log() through ui helpers.
# Parses prefixes to pick the right style:
#   ✓ ... already ...  → dimmed (skipped)
#   ✓ ...              → green success
#   ERROR: ...         → red error
#   NOTE: ...          → dimmed note
#   (anything else)    → step in progress
log() {
  local msg="$*"
  case "$msg" in
    "✓ "*already*|"✓ "*"already"*|"✓ "*"up to date"*|"✓ "*"not needed"*)
      ui_skip "${msg#✓ }" ;;
    "✓ "*)
      ui_success "${msg#✓ }" ;;
    "ERROR:"*)
      ui_error "${msg#ERROR: }" ;;
    "NOTE:"*)
      ui_defer_note "${msg#NOTE: }" ;;
    "")
      echo "" ;;
    *)
      ui_step "$msg" ;;
  esac
}
