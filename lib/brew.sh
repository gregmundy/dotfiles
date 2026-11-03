#!/usr/bin/env bash
set -euo pipefail

# True when Homebrew is installed. A shell that never loaded `brew shellenv`
# (ssh, launchd, a fresh Terminal before .zprofile exists) has no brew on PATH
# even though it is installed, so look in the standard prefixes and load it.
have_brew() {
  command -v brew >/dev/null 2>&1 && return 0
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$b" ]]; then
      eval "$("$b" shellenv)"
      return 0
    fi
  done
  return 1
}

# Time limits for installs (seconds). A hung installer becomes a note in the
# end-of-run summary instead of stalling everything after it.
DOTFILES_FORMULA_TIMEOUT="${DOTFILES_FORMULA_TIMEOUT:-900}"
DOTFILES_CASK_TIMEOUT="${DOTFILES_CASK_TIMEOUT:-1800}"

brew_ensure() {
  if have_brew; then
    return 0
  fi
  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    ui_plan "install Homebrew (everything below assumes it is present)"
    return 0
  fi

  # NONINTERACTIVE skips the "Press RETURN to continue" pause. The installer
  # uses the sudo ticket setup.sh cached, then runs `sudo -k` on exit, which
  # throws that ticket away — so re-validate once afterwards or every later
  # root step (mas, xcode-select, .pkg casks) prompts again.
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  if [[ "${SETUP_SUDO_CACHED:-0}" == "1" ]]; then
    ui_step "Homebrew's installer cleared the sudo session; enter your password once more."
    sudo -v
  fi

  # Add brew to PATH for future shells + current run
  local BREW_SHELLENV_A='eval "$(/opt/homebrew/bin/brew shellenv)"'
  local BREW_SHELLENV_I='eval "$(/usr/local/bin/brew shellenv)"'

  touch "${HOME}/.zprofile"

  if [[ -x /opt/homebrew/bin/brew ]]; then
    grep -Fqs "$BREW_SHELLENV_A" "${HOME}/.zprofile" || {
      echo "" >> "${HOME}/.zprofile"
      echo "$BREW_SHELLENV_A" >> "${HOME}/.zprofile"
    }
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    grep -Fqs "$BREW_SHELLENV_I" "${HOME}/.zprofile" || {
      echo "" >> "${HOME}/.zprofile"
      echo "$BREW_SHELLENV_I" >> "${HOME}/.zprofile"
    }
    eval "$(/usr/local/bin/brew shellenv)"
  else
    echo "ERROR: Homebrew installed but brew binary not found at expected paths." >&2
    exit 1
  fi
}

brew_has_formula() { brew list --formula "$1" >/dev/null 2>&1; }
brew_has_cask()    { brew list --cask "$1" >/dev/null 2>&1; }

# Formulas install quietly: nothing can prompt (setup.sh exports
# HOMEBREW_NO_ASK=1, 00-homebrew.sh ensures the Command Line Tools and runs the
# one-time `brew update`), so brew's output is held back and shown only when
# the install fails. A failure or timeout becomes a note; the run continues.
brew_install_formula() {
  local name="$1"
  if brew_has_formula "$name"; then
    ui_skip "$name"
  elif [[ "${DRY_RUN:-0}" == "1" ]]; then
    ui_plan "install formula $name"
  else
    ui_step "Installing $name..."
    local log
    log="$(mktemp)"
    if run_timeout "$DOTFILES_FORMULA_TIMEOUT" brew install "$name" >"$log" 2>&1; then
      ui_success "$name"
    else
      tail -20 "$log"
      install_failed formula "$name" "brew install $name"
    fi
    /bin/rm -f "$log"
  fi
}

# Homebrew needs the Command Line Tools to install anything. Its own installer
# sets them up, but a pre-installed brew (or a macOS upgrade that invalidated
# them) can leave a machine where the first formula install silently stalls on
# the CLT prompt. Kick off the install and wait for it before continuing.
brew_ensure_clt() {
  if xcode-select -p >/dev/null 2>&1 && [[ -d "$(xcode-select -p)/usr/bin" ]]; then
    ui_skip "Command Line Tools present"
    return 0
  fi

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    ui_plan "install Xcode Command Line Tools"
    return 0
  fi
  # Headless first: the marker file makes softwareupdate list the CLT package
  # (the same trick Homebrew's installer uses), so no dialog needs a click.
  ui_step "Installing Xcode Command Line Tools..."
  local marker=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress label="" attempt
  touch "$marker"
  # Right after a (VM) boot the Software Update catalog can come back without
  # the package for a while, so list a few times before giving up.
  for attempt in 1 2 3 4 5 6; do
    label="$(softwareupdate -l 2>/dev/null \
      | sed -n 's/^[[:space:]]*\* Label: \(Command Line Tools.*\)$/\1/p' \
      | sort -V | tail -n 1)"
    [[ -n "$label" ]] && break
    [[ "$attempt" -lt 6 ]] && { ui_step "Command Line Tools not listed by Software Update yet; retrying..."; sleep 20; }
  done
  if [[ -n "$label" ]]; then
    run_timeout 1800 sudo softwareupdate -i "$label" || true
  fi
  /bin/rm -f "$marker"
  if xcode-select -p >/dev/null 2>&1; then
    ui_success "Command Line Tools installed"
    return 0
  fi

  # Fallback: the macOS dialog, with a time limit instead of waiting forever.
  ui_step "Installing Xcode Command Line Tools (approve the macOS dialog)..."
  xcode-select --install >/dev/null 2>&1 || true
  local waited=0
  until xcode-select -p >/dev/null 2>&1; do
    if (( waited >= 1800 )); then
      ui_error "Command Line Tools not installed after 30 minutes. Run 'xcode-select --install', then re-run setup."
      return 1
    fi
    sleep 10
    waited=$(( waited + 10 ))
    if (( waited % 60 == 0 )); then
      ui_step "Still waiting for Command Line Tools (${waited}s)..."
    fi
  done
  ui_success "Command Line Tools installed"
}

# Add a third-party tap and mark it trusted. Homebrew now refuses to load
# formulae/casks from non-official taps until `brew trust --tap` has been run
# (HOMEBREW_REQUIRE_TAP_TRUST defaults on), so a plain `brew tap` followed by
# an install fails with "untrusted tap".
brew_tap_trusted() {
  local tap="$1" info
  # Capture rather than pipe into `grep -q`: under pipefail an early grep exit
  # SIGPIPEs brew and the whole test reads as false.
  info="$(brew tap-info "$tap" 2>&1 || true)"
  if [[ "$info" == *"Not installed"* ]]; then
    if [[ "${DRY_RUN:-0}" == "1" ]]; then
      ui_plan "tap and trust $tap"
      return 0
    fi
    ui_step "Tapping $tap..."
    if ! run_timeout 600 brew tap "$tap"; then
      install_failed tap "$tap" "brew tap $tap"
      return 0
    fi
    info="$(brew tap-info "$tap" 2>&1 || true)"
  fi
  if [[ $'\n'"$info"$'\n' == *$'\nTrusted\n'* ]]; then
    ui_skip "$tap trusted"
  elif [[ "${DRY_RUN:-0}" == "1" ]]; then
    ui_plan "trust tap $tap"
  else
    brew trust --tap "$tap" >/dev/null
    ui_success "$tap trusted"
  fi
}

brew_install_cask() {
  local name="$1"
  if brew_has_cask "$name"; then
    ui_skip "$name"
  elif [[ "${DRY_RUN:-0}" == "1" ]]; then
    ui_plan "install cask $name"
  else
    # No spinner — some casks prompt for sudo (e.g. Zoom, 1Password)
    # and gum spin swallows the password prompt
    ui_step "Installing $name..."
    # --adopt takes over an existing app bundle at the target path (e.g. a
    # manually installed LM Studio) — but only when it is the exact version
    # the cask ships. A hand-installed app at any other version makes adopt
    # fail ("existing App is different"), so fall back to --force, which
    # replaces the app with Homebrew's copy and brings it under management.
    # The adopt attempt's output is held back: its refusal reads like a
    # failure even though the --force retry usually succeeds. It is only
    # shown if the retry fails too.
    local adopt_log
    adopt_log="$(mktemp)"
    if run_timeout "$DOTFILES_CASK_TIMEOUT" brew install --cask --adopt "$name" >"$adopt_log" 2>&1; then
      ui_success "$name"
    elif grep -q "existing App is different" "$adopt_log" \
      && run_timeout "$DOTFILES_CASK_TIMEOUT" brew install --cask --force "$name"; then
      ui_success "$name (existing copy was a different version; replaced with the cask version)"
    else
      # One GUI app failing or hanging must not abort the whole run.
      tail -20 "$adopt_log"
      install_failed cask "$name" "brew install --cask $name"
    fi
    /bin/rm -f "$adopt_log"
  fi
}
