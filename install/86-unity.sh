#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# Unity Hub, plus the editor versions in dotfiles/unity/editors.txt (the
# version every Unity project pins). An editor download is several GB, so it
# gets a long time limit; a failure becomes a note and the run continues.
log "Installing Unity..."
brew_install_cask unity-hub

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EDITORS_FILE="${REPO_ROOT}/dotfiles/unity/editors.txt"
UNITY_HUB_BIN="${UNITY_HUB_BIN:-/Applications/Unity Hub.app/Contents/MacOS/Unity Hub}"
UNITY_EDITORS_DIR="${UNITY_EDITORS_DIR:-/Applications/Unity/Hub/Editor}"
UNITY_TIMEOUT="${DOTFILES_UNITY_TIMEOUT:-7200}"
# Unity Hub's headless installer sits idle forever until Hub has been opened
# once (license and sign-in screens); this folder appears after that.
UNITY_HUB_SUPPORT_DIR="${UNITY_HUB_SUPPORT_DIR:-${HOME}/Library/Application Support/UnityHub}"

while read -r version changeset modules; do
  [[ -z "${version}" || "${version}" == \#* ]] && continue
  if [[ -d "${UNITY_EDITORS_DIR}/${version}/Unity.app" ]]; then
    log "✓ Unity ${version} already installed"
    continue
  fi
  args=(-- --headless install --version "${version}" --changeset "${changeset}")
  for m in ${modules}; do args+=(--module "$m"); done
  if dry_run; then
    ui_plan "install Unity ${version} (${modules// /, }) via Unity Hub"
  elif [[ ! -x "${UNITY_HUB_BIN}" ]]; then
    log "NOTE: Unity Hub isn't installed, so Unity ${version} was skipped. Run ./setup.sh unity once it is."
  elif [[ ! -d "${UNITY_HUB_SUPPORT_DIR}" ]]; then
    log "NOTE: Unity ${version} skipped: Open Unity Hub once (accept the license and sign in), then run ./setup.sh unity"
  else
    log "Installing Unity ${version} (several GB)..."
    if run_timeout "${UNITY_TIMEOUT}" "${UNITY_HUB_BIN}" "${args[@]}"; then  # dry-run: safe (dry run handled above)
      log "✓ Unity ${version} installed"
    else
      install_failed editor "Unity ${version}" "./setup.sh unity"
    fi
  fi
done < <(grep -v '^[[:space:]]*$' "${EDITORS_FILE}")

log "✓ Unity installed"
