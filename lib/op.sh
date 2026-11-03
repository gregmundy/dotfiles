#!/usr/bin/env bash
# 1Password CLI helpers. Every call names the account explicitly, because the
# CLI can see more than one (DOTFILES_OP_ACCOUNT comes from local.env).
set -euo pipefail

# True when `op` is installed, an account is configured, and it is signed in.
op_ready() {
  [[ -n "${DOTFILES_OP_ACCOUNT:-}" ]] || return 1
  command -v op >/dev/null 2>&1 || return 1
  op whoami --account "${DOTFILES_OP_ACCOUNT}" >/dev/null 2>&1
}

# Export XCODES_USERNAME / XCODES_PASSWORD from the 1Password item named by
# DOTFILES_APPLE_ID_ITEM (fields "username" and "password"). Returns 1 when
# 1Password isn't ready or either value is empty.
xcodes_credentials_from_op() {
  [[ -n "${DOTFILES_APPLE_ID_ITEM:-}" ]] || return 1
  op_ready || return 1
  local user pass
  user="$(op read --account "${DOTFILES_OP_ACCOUNT}" "${DOTFILES_APPLE_ID_ITEM}/username" 2>/dev/null || true)"
  pass="$(op read --account "${DOTFILES_OP_ACCOUNT}" "${DOTFILES_APPLE_ID_ITEM}/password" 2>/dev/null || true)"
  [[ -n "$user" && -n "$pass" ]] || return 1
  export XCODES_USERNAME="$user" XCODES_PASSWORD="$pass"
}
