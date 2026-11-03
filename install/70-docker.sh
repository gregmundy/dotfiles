#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing Docker Desktop..."
brew_install_cask docker-desktop

# Launch Docker Desktop (first-run setup)
if ! pgrep -f "Docker.app" >/dev/null 2>&1; then
  log "Launching Docker Desktop..."
  run open -a Docker --background
else
  log "✓ Docker Desktop already running"
fi

# Start on login with a LaunchAgent. A System Events login item needs an
# Automation permission click, which hangs an unattended run; a LaunchAgent in
# ~/Library/LaunchAgents needs no permission (macOS only shows a
# "background item added" notice). It takes effect at the next login.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
deploy_file "${REPO_ROOT}/dotfiles/launchagents/dotfiles.docker-desktop.plist" \
  "${HOME}/Library/LaunchAgents/dotfiles.docker-desktop.plist"

log "✓ Docker Desktop installed and configured"
