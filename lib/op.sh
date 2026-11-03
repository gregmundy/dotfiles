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

# True when the CLI already knows DOTFILES_OP_ACCOUNT (works while 1Password
# is locked, unlike `op whoami`, which fails after an idle timeout).
op_account_configured() {
  [[ -n "${DOTFILES_OP_ACCOUNT:-}" ]] || return 1
  command -v op >/dev/null 2>&1 || return 1
  local accounts
  accounts="$(op account list --format json 2>/dev/null || true)"
  [[ "$accounts" == *"\"${DOTFILES_OP_ACCOUNT}\""* || "$accounts" == *"\"https://${DOTFILES_OP_ACCOUNT}"* ]]
}

# Export XCODES_USERNAME / XCODES_PASSWORD from the 1Password item named by
# DOTFILES_APPLE_ID_ITEM (fields "username" and "password"). Returns 1 when
# 1Password isn't ready or either value is empty.
# No `op whoami` gate: when the CLI session has lapsed, 1Password's app
# integration shows a Touch ID prompt on `op read` and then succeeds. The
# time limit keeps an unanswered prompt from stalling setup.
xcodes_credentials_from_op() {
  [[ -n "${DOTFILES_APPLE_ID_ITEM:-}" && -n "${DOTFILES_OP_ACCOUNT:-}" ]] || return 1
  command -v op >/dev/null 2>&1 || return 1
  local user pass
  user="$(run_timeout 120 op read --account "${DOTFILES_OP_ACCOUNT}" "${DOTFILES_APPLE_ID_ITEM}/username" 2>/dev/null || true)"
  pass="$(run_timeout 120 op read --account "${DOTFILES_OP_ACCOUNT}" "${DOTFILES_APPLE_ID_ITEM}/password" 2>/dev/null || true)"
  [[ -n "$user" && -n "$pass" ]] || return 1
  export XCODES_USERNAME="$user" XCODES_PASSWORD="$pass"
}
