#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing git configs..."

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

deploy_file "${REPO_ROOT}/dotfiles/git/gitconfig" "${HOME}/.gitconfig"
deploy_file "${REPO_ROOT}/dotfiles/git/gitignore_global" "${HOME}/.gitignore_global"

# Personal details live in ~/.gitconfig.local (not in the repo). setup.sh's
# preflight asks for them up front, so nothing here ever prompts mid-run.
DEST_LOCAL="${HOME}/.gitconfig.local"

if [[ -f "${DEST_LOCAL}" ]]; then
  log "✓ gitconfig.local already exists"
else
  log "NOTE: No ~/.gitconfig.local yet (no terminal to ask in). Run ./setup.sh git in a terminal, or create it with your [user] name and email."
fi

log "✓ Git configs installed"
