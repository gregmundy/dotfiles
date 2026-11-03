#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# The personal half of the setup lives in a private repo (DOTFILES_PRIVATE_REPO
# in ~/.config/dotfiles/local.env): Claude Code memory, local.env defaults,
# runner docs. Clone it when `gh` is signed in and run its install.sh.
# Forks without a private repo skip this silently.
PRIVATE_DIR="${DOTFILES_PRIVATE_DIR:-${HOME}/Development/dotfiles-private}"

if [[ -z "${DOTFILES_PRIVATE_REPO:-}" ]]; then
  log "✓ No private repo configured (DOTFILES_PRIVATE_REPO); not needed"
  return 0
fi

log "Restoring personal state from ${DOTFILES_PRIVATE_REPO}..."

if [[ ! -d "${PRIVATE_DIR}/.git" && ! -x "${PRIVATE_DIR}/install.sh" ]]; then
  if ! gh auth status >/dev/null 2>&1; then
    log "NOTE: Private repo not restored: GitHub CLI isn't signed in. Run gh auth login, then ./setup.sh private"
    return 0
  fi
  if dry_run; then
    ui_plan "clone ${DOTFILES_PRIVATE_REPO} to $(pretty_path "${PRIVATE_DIR}")"
    return 0
  fi
  ensure_dir "$(dirname "${PRIVATE_DIR}")"
  if ! run gh repo clone "${DOTFILES_PRIVATE_REPO}" "${PRIVATE_DIR}" >/dev/null 2>&1; then
    install_failed repo "${DOTFILES_PRIVATE_REPO}" "./setup.sh private"
    return 0
  fi
fi

if dry_run; then
  DRY_RUN=1 "${PRIVATE_DIR}/install.sh"  # dry-run: safe (install.sh honors DRY_RUN)
else
  if ! run "${PRIVATE_DIR}/install.sh"; then
    install_failed restore "${DOTFILES_PRIVATE_REPO}" "./setup.sh private"
    return 0
  fi
fi
log "✓ Personal state restored"
