#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# uv only. No global Python is installed and the system's python3 is left
# alone: each project gets its own environment (`uv venv`, `uv run`), and uv
# downloads the Python it needs, the newest by default, on first use.
log "Installing uv (Python package/version manager)..."
brew_install_formula uv
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
deploy_file "${REPO_ROOT}/dotfiles/uv/uv.toml" "${HOME}/.config/uv/uv.toml"
log "✓ Python/uv setup complete (Python comes per project: uv venv / uv run)"
