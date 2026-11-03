#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing VS Code configs..."

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VSCODE_USER_DIR="${HOME}/Library/Application Support/Code/User"

ensure_dir "${VSCODE_USER_DIR}"

deploy_file "${REPO_ROOT}/dotfiles/vscode/settings.json" "${VSCODE_USER_DIR}/settings.json"
deploy_file "${REPO_ROOT}/dotfiles/vscode/keybindings.json" "${VSCODE_USER_DIR}/keybindings.json"

# Install extensions listed in dotfiles/vscode/extensions.txt
SRC_EXTS="${REPO_ROOT}/dotfiles/vscode/extensions.txt"

# Resolve the `code` CLI. It is on PATH when the cask's shim is linked, but fall
# back to the binary inside the app bundle so a fresh install works before the
# user has opened VS Code once.
CODE_BIN=""
if command -v code &>/dev/null; then
  CODE_BIN="code"
elif [[ -x "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" ]]; then
  CODE_BIN="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
fi

if [[ -f "${SRC_EXTS}" && -n "${CODE_BIN}" ]]; then
  log "Installing VS Code extensions..."

  # The `code` CLI can hang right after a fresh install (seen in a clean VM),
  # so every call has a time limit. A timed-out listing means "assume none".
  VSCODE_TIMEOUT="${DOTFILES_VSCODE_TIMEOUT:-120}"

  # Query the installed set once — `code --install-extension` is slow enough
  # that per-extension probing noticeably drags out setup.
  INSTALLED_EXTS="$(run_timeout "${VSCODE_TIMEOUT}" "${CODE_BIN}" --list-extensions 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"

  while IFS= read -r ext || [[ -n "${ext}" ]]; do
    # Strip comments and surrounding whitespace; skip blanks.
    ext="${ext%%#*}"
    ext="$(echo "${ext}" | xargs || true)"
    [[ -z "${ext}" ]] && continue

    if grep -qxF "$(echo "${ext}" | tr '[:upper:]' '[:lower:]')" <<< "${INSTALLED_EXTS}"; then
      ui_skip "${ext}"
    else
      if dry_run; then
        ui_plan "install VS Code extension ${ext}"
      else
        # No gum spinner: gum can't exec the run_timeout shell function.
        ui_step "Installing ${ext}..."
        if run_timeout "${VSCODE_TIMEOUT}" "${CODE_BIN}" --install-extension "${ext}" --force >/dev/null 2>&1; then  # dry-run: safe (dry run handled above)
          ui_success "${ext}"
        else
          install_failed vscode-extension "${ext}" "./setup.sh vscode"
        fi
      fi
    fi
  done < "${SRC_EXTS}"

  log "✓ VS Code extensions installed"
elif [[ -f "${SRC_EXTS}" ]]; then
  log "NOTE: VS Code 'code' CLI not found — skipped extensions. Open VS Code and run 'Shell Command: Install code command in PATH', then re-run setup."
fi

log "✓ Editor configs installed"
