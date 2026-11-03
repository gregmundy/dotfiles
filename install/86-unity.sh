#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

# Unity Hub, plus the editors in dotfiles/unity/editors.txt: by default the
# newest stable release at install time. An editor download is several GB, so
# it gets a long time limit; a failure becomes a note and the run continues.
log "Installing Unity..."
brew_install_cask unity-hub

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EDITORS_FILE="${UNITY_EDITORS_FILE:-${REPO_ROOT}/dotfiles/unity/editors.txt}"
UNITY_HUB_BIN="${UNITY_HUB_BIN:-/Applications/Unity Hub.app/Contents/MacOS/Unity Hub}"
UNITY_EDITORS_DIR="${UNITY_EDITORS_DIR:-/Applications/Unity/Hub/Editor}"
UNITY_TIMEOUT="${DOTFILES_UNITY_TIMEOUT:-7200}"
# Unity Hub's headless installer sits idle forever until Hub has been opened
# once (license and sign-in screens); this folder appears after that.
UNITY_HUB_SUPPORT_DIR="${UNITY_HUB_SUPPORT_DIR:-${HOME}/Library/Application Support/UnityHub}"

# Newest stable (f) editor release Unity Hub offers; prints nothing if none.
unity_latest_release() {
  run_timeout 180 "${UNITY_HUB_BIN}" -- --headless editors -r 2>/dev/null \
    | awk '{print $1}' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+f[0-9]+$' | sort -V | tail -n 1 || true
}

while read -r version rest; do
  [[ -z "${version}" || "${version}" == \#* ]] && continue
  changeset=""; modules="${rest}"
  hub_ready=1
  [[ -x "${UNITY_HUB_BIN}" && -d "${UNITY_HUB_SUPPORT_DIR}" ]] || hub_ready=0

  if [[ "${version}" == "latest" ]]; then
    if [[ "${hub_ready}" == "0" ]]; then
      if dry_run; then
        ui_plan "install the newest Unity editor (${modules// /, }) via Unity Hub"
      elif [[ ! -x "${UNITY_HUB_BIN}" ]]; then
        log "NOTE: Unity Hub isn't installed, so the Unity editor was skipped. Run ./setup.sh unity once it is."
      else
        log "NOTE: Unity editor skipped: Open Unity Hub once (accept the license and sign in), then run ./setup.sh unity"
      fi
      continue
    fi
    version="$(unity_latest_release)"
    if [[ -z "${version}" ]]; then
      install_failed editor "Unity (newest)" "./setup.sh unity (couldn't list Unity releases)"
      continue
    fi
  else
    changeset="${rest%% *}"
    modules="${rest#"${changeset}"}"
  fi

  if [[ -d "${UNITY_EDITORS_DIR}/${version}/Unity.app" ]]; then
    log "✓ Unity ${version} already installed"
    continue
  fi
  args=(-- --headless install --version "${version}")
  [[ -n "${changeset}" ]] && args+=(--changeset "${changeset}")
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
