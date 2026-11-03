#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# Rebuild the Dock from dotfiles/dock/items.txt, but only when its items
# differ from the list, so re-runs leave it alone.
log "Configuring the Dock..."
brew_install_formula dockutil

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ITEMS_FILE="${REPO_ROOT}/dotfiles/dock/items.txt"

# Desired item paths, in order (with ~ expanded, no trailing slash).
dock_wanted_paths() {
  local kind path _opts
  while IFS='|' read -r kind path _opts; do
    [[ -z "$kind" || "$kind" == \#* ]] && continue
    printf '%s\n' "${path/#\~/$HOME}"
  done < "$ITEMS_FILE"
}

# Current item paths from `dockutil --list` (URL-decoded, no trailing slash).
dock_current_paths() {
  command -v dockutil >/dev/null 2>&1 || return 0
  dockutil --list 2>/dev/null | cut -f2 | sed -e 's#^file://##' -e 's#/$##' -e 's/%20/ /g'
}

dock_rebuild() {
  local kind path opts
  dockutil --remove all --no-restart >/dev/null
  while IFS='|' read -r kind path opts; do
    [[ -z "$kind" || "$kind" == \#* ]] && continue
    # shellcheck disable=SC2086  # opts is a list of dockutil flags
    dockutil --add "${path/#\~/$HOME}" ${opts} --no-restart >/dev/null
  done < "$ITEMS_FILE"
  killall Dock 2>/dev/null || true  # dry-run: safe (dock_rebuild is called via run)
}

if [[ "$(dock_current_paths)" == "$(dock_wanted_paths)" ]]; then
  log "✓ Dock already matches dotfiles/dock/items.txt"
else
  log "Rebuilding the Dock from dotfiles/dock/items.txt..."
  run dock_rebuild
  log "✓ Dock rebuilt"
fi
