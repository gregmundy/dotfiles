#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing Claude Code global config..."

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${REPO_ROOT}/dotfiles/claude/settings.json"
DEST_DIR="${HOME}/.claude"
DEST="${DEST_DIR}/settings.json"

if [[ ! -f "${SRC}" ]]; then
  log "ERROR: Missing ${SRC}"
  return 1
fi

ensure_dir "${DEST_DIR}"

# settings.json: a function so its early returns don't end the installer
# (the CLAUDE.md and Codex steps below must run on a fresh machine too).
claude_settings() {
  # No existing config — straight copy.
  if [[ ! -f "${DEST}" ]]; then
    deploy_file "${SRC}" "${DEST}"
    return 0
  fi

  # Merge rather than overwrite. Claude Code writes machine-local keys into this
  # file at runtime (autoMode, onboarding state, per-project trust). A blind copy
  # would silently discard them on every setup run.
  #
  # Semantics of `.[0] * .[1]`: deep merge with the repo (second input) winning on
  # conflicts, and keys present only in the live file preserved untouched. Arrays
  # are replaced wholesale, so dotfiles/claude/settings.json must carry the full
  # desired permissions.allow list — it is the source of truth for that key.
  if ! command -v jq &>/dev/null; then
    log "ERROR: jq not found — cannot merge settings.json safely. Run 05-misc-deps.sh first."
    return 1
  fi

  MERGED="$(mktemp)"
  if ! jq -s '.[0] * .[1]' "${DEST}" "${SRC}" > "${MERGED}" 2>/dev/null; then
    rm -f "${MERGED}"  # dry-run: safe (temp file)
    log "ERROR: Failed to merge ${DEST} (is it valid JSON?)"
    return 1
  fi

  if jq -e --slurpfile a "${DEST}" --slurpfile b "${MERGED}" -n '$a[0] == $b[0]' >/dev/null 2>&1; then
    rm -f "${MERGED}"  # dry-run: safe (temp file)
    log "✓ Claude settings.json already up to date"
  elif dry_run; then
    rm -f "${MERGED}"  # dry-run: safe (temp file)
    ui_plan "merge repo settings into ~/.claude/settings.json (backup kept)"
  else
    TS="$(date +"%Y%m%d-%H%M%S")"
    cp -a "${DEST}" "${DEST}.bak.${TS}"  # dry-run: safe (dry run returns above)
    log "Backed up existing settings.json to ${DEST}.bak.${TS}"
    # Preserve destination permissions/ownership rather than mv'ing the mktemp file.
    cat "${MERGED}" > "${DEST}"  # dry-run: safe (dry run returns above)
    rm -f "${MERGED}"  # dry-run: safe (temp file)
    log "✓ Merged repo settings into ${DEST}"
  fi
}
claude_settings

# Global instructions for every project (preferences only, nothing personal).
deploy_file "${REPO_ROOT}/dotfiles/claude/CLAUDE.md" "${DEST_DIR}/CLAUDE.md"

# Codex: merge only the keys Greg chose (dotfiles/codex/config.keys.toml).
# The app writes machine-local paths and trusted projects into the same file,
# so it is never copied whole.
CODEX_KEYS="${REPO_ROOT}/dotfiles/codex/config.keys.toml"
CODEX_CONFIG="${HOME}/.codex/config.toml"
codex_merge_keys() {
  mkdir -p "$(dirname "${CODEX_CONFIG}")"  # dry-run: safe (called via run)
  touch "${CODEX_CONFIG}"  # dry-run: safe (called via run)
  /usr/bin/python3 -I "${REPO_ROOT}/lib/toml-set.py" "${CODEX_KEYS}" "${CODEX_CONFIG}" >/dev/null
}
if [[ -f "${CODEX_CONFIG}" ]] && /usr/bin/python3 -I "${REPO_ROOT}/lib/toml-set.py" "${CODEX_KEYS}" "${CODEX_CONFIG}" --check >/dev/null 2>&1; then
  log "✓ Codex settings already up to date"
else
  run codex_merge_keys
  dry_run || log "✓ Merged Codex settings into ~/.codex/config.toml"
fi
