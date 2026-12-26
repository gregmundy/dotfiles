#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing browsers..."
brew_install_cask google-chrome
brew_install_cask duckduckgo

# Chrome settings, written as Chrome policies. Without device management they
# apply as "recommended" defaults (changeable in Chrome), which is the intent;
# check them at chrome://policy.
# No "Who's using Chrome?" picker at launch; open the last-used profile.
defaults_write com.google.Chrome ProfilePickerOnStartupAvailability -int 1
# 1Password handles passwords, so Chrome never offers to save them.
defaults_write com.google.Chrome PasswordManagerEnabled -bool false
# Don't download Chrome's 4 GB on-device AI model.
defaults_write com.google.Chrome GenAILocalFoundationalModelSettings -int 1
log "✓ Browsers installed"
