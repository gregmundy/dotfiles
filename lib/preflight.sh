#!/usr/bin/env bash
# Every question setup needs is asked here, once, before any installer runs,
# so a run can be left alone after the first minute. Only what's missing is
# asked. With no terminal (ssh, CI, a VM test) nothing is asked and every
# answer falls back to "skip".
#
# Produces:
#   ~/.gitconfig.local                 git name, email, optional signing key
#   ~/.config/dotfiles/local.env       personal, non-secret settings (mode 600)
#   SETUP_APPSTORE_SIGNED_IN=0|1       exported for the Apple apps installer
#
# The sudo password is asked by setup.sh itself (sudo_keepalive_start).
set -euo pipefail

DOTFILES_LOCAL_ENV="${HOME}/.config/dotfiles/local.env"

# 1 when someone can answer questions. Overridable for tests.
preflight_interactive() {
  [[ "${DOTFILES_INTERACTIVE:-$([[ -t 0 ]] && echo 1 || echo 0)}" == "1" ]]
}

preflight_git_identity() {
  local dest="${HOME}/.gitconfig.local" name email key
  [[ -f "$dest" ]] && return 0
  ui_step "Git identity for commits (saved to ~/.gitconfig.local, not committed)"
  name="$(ui_input "Full name for git commits:")"
  email="$(ui_input "Email for git commits:")"
  key="$(ui_input "SSH public key for commit signing (blank to skip):")"
  if [[ -z "$name" || -z "$email" ]]; then
    ui_note "No name or email given; git identity skipped (re-run setup to set it)."
    return 0
  fi
  # Written with printf, not `git config`: preflight runs before the Command
  # Line Tools exist, and on a fresh Mac /usr/bin/git is a stub that pops a
  # dialog and fails.
  {
    printf '# Local git config (not committed to the dotfiles repo)\n'
    printf '[user]\n    name = %s\n    email = %s\n' "$name" "$email"
    if [[ -n "$key" ]]; then
      printf '    signingkey = %s\n[commit]\n    gpgsign = true\n[tag]\n    gpgsign = true\n' "$key"
    else
      printf '[commit]\n    gpgsign = false\n'
    fi
  } > "$dest"
  ui_success "Wrote ~/.gitconfig.local"
}

preflight_local_env() {
  [[ -f "$DOTFILES_LOCAL_ENV" ]] && return 0
  ui_step "Personal settings (saved to ~/.config/dotfiles/local.env; blank skips the feature)"
  local account item repo
  account="$(ui_input "1Password account for the CLI (e.g. my.1password.com):")"
  item="$(ui_input "1Password item holding your Apple ID, as op://Vault/Item:")"
  repo="$(ui_input "Private dotfiles repo (owner/name):")"
  mkdir -p "$(dirname "$DOTFILES_LOCAL_ENV")"
  ( umask 077
    cat > "$DOTFILES_LOCAL_ENV" <<EOF
# Personal, non-secret settings for the dotfiles setup. Never committed.
DOTFILES_OP_ACCOUNT="${account}"
DOTFILES_APPLE_ID_ITEM="${item}"
DOTFILES_PRIVATE_REPO="${repo}"
EOF
  )
  chmod 600 "$DOTFILES_LOCAL_ENV"
  ui_success "Wrote ~/.config/dotfiles/local.env"
}

# True when an App Store app setup installs is missing.
preflight_app_store_apps_missing() {
  local dir="${PREFLIGHT_APPS_DIR:-/Applications}"
  [[ ! -d "$dir/Developer.app" || ! -d "$dir/TestFlight.app" ]]
}

preflight_app_store() {
  SETUP_APPSTORE_SIGNED_IN=0
  if preflight_app_store_apps_missing; then
    ui_step "TestFlight and Developer install from the Mac App Store, which needs a signed-in Apple Account."
    if ui_confirm "Are you signed in to App Store.app? (No skips those two apps)"; then
      SETUP_APPSTORE_SIGNED_IN=1
    fi
  fi
  export SETUP_APPSTORE_SIGNED_IN
}

preflight_run() {
  if ! preflight_interactive; then
    SETUP_APPSTORE_SIGNED_IN=0
    export SETUP_APPSTORE_SIGNED_IN
    return 0
  fi
  preflight_git_identity
  preflight_local_env
  preflight_app_store
  # Load what was just written so this run's installers see it.
  # shellcheck source=/dev/null
  [[ -f "$DOTFILES_LOCAL_ENV" ]] && source "$DOTFILES_LOCAL_ENV"
  return 0
}
