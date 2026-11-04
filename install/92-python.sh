#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing uv (Python package/version manager)..."
brew_install_formula uv

# Always the newest stable CPython (no alphas/betas, no free-threaded builds).
# Projects that need an older one get it from uv on demand.
log "Installing the newest Python via uv..."
PY_LATEST="$(uv python list --only-downloads 2>/dev/null | awk '{print $1}' \
  | sed -n 's/^cpython-\([0-9]*\.[0-9]*\.[0-9]*\)-macos-.*/\1/p' | sort -V | tail -n 1)"
if [[ -z "${PY_LATEST}" ]]; then
  log "NOTE: Couldn't find the newest Python release (offline?). Re-run ./setup.sh python"
# --managed-python: only uv's own installs count. A CPython that Homebrew
# pulled in as some formula's dependency doesn't, since it disappears when
# nothing needs it any more.
elif uv python list --only-installed --managed-python 2>/dev/null | grep -q "cpython-${PY_LATEST}-"; then
  log "✓ Python ${PY_LATEST} already installed"
elif run uv python install "${PY_LATEST}" --default; then
  log "✓ Python ${PY_LATEST} installed (python3 on PATH via ~/.local/bin)"
else
  install_failed runtime "python ${PY_LATEST}" "./setup.sh python"
fi

log "✓ Python/uv setup complete"
