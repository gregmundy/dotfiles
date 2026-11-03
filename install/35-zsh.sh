#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

ZSHRC="${HOME}/.zshrc"
ZSH_DIR="${HOME}/.oh-my-zsh"
ZSH_CUSTOM="${ZSH_CUSTOM:-${ZSH_DIR}/custom}"
ZSH_PLUGINS_DIR="${ZSH_CUSTOM}/plugins"

ensure_login_shell_is_zsh() {
  local current_shell
  current_shell="$(dscl . -read "${HOME}" UserShell 2>/dev/null | awk '{print $2}' || true)"

  if [[ "$current_shell" == "/bin/zsh" ]]; then
    log "✓ Login shell is already zsh (/bin/zsh)"
    return 0
  fi

  log "Your login shell is: ${current_shell:-"(unknown)"}"
  log "If you want to switch to zsh, run: chsh -s /bin/zsh"
}

ensure_zsh_theme() {
  local theme="$1"
  if dry_run && [[ ! -f "$ZSHRC" ]]; then
    ui_plan "set ZSH_THEME=\"${theme}\" in ~/.zshrc"
    return 0
  fi
  touch "$ZSHRC"  # dry-run: safe (guarded above; no-op on existing file)

  # Check if theme is already set correctly
  if grep -Eq "^ZSH_THEME=\"${theme}\"" "$ZSHRC"; then
    log "✓ ZSH_THEME already set to ${theme}"
    return 0
  fi

  if grep -Eq '^ZSH_THEME=' "$ZSHRC"; then
    run sed -i '' "s/^ZSH_THEME=.*/ZSH_THEME=\"${theme}\"/" "$ZSHRC"
    log "✓ Updated ZSH_THEME to ${theme}"
  else
    append_line "$ZSHRC" "ZSH_THEME=\"${theme}\""
  fi
}

# Check if plugins line contains all required plugins in correct order
plugins_need_update() {
  local existing="$1"
  # Check for required plugins
  for plugin in git direnv asdf zsh-autosuggestions; do
    if [[ "$existing" != *"$plugin"* ]]; then
      return 0  # needs update
    fi
  done
  # Check that zsh-syntax-highlighting is present and last
  if [[ "$existing" != *"zsh-syntax-highlighting)" ]]; then
    return 0  # needs update
  fi
  return 1  # no update needed
}

# Extract first plugins=(...) line content (best effort, single-line)
get_plugins_line() {
  grep -E '^[[:space:]]*plugins=\(' "$ZSHRC" | head -n 1 || true
}

# Build a normalized plugins line ensuring:
# - includes direnv (OMZ built-in)
# - includes asdf (OMZ built-in)
# - includes zsh-autosuggestions (custom plugin)
# - includes zsh-syntax-highlighting (custom plugin) LAST
normalize_plugins_line() {
  local line="$1"

  # Strip prefix/suffix to get the inside of (...)
  local inside
  inside="$(echo "$line" | sed -E 's/^[[:space:]]*plugins=\(//; s/\)[[:space:]]*$//')"

  # shellcheck disable=SC2206
  local tokens=($inside)

  local out=()
  local seen=" "
  local t

  for t in "${tokens[@]}"; do
    [[ -z "$t" ]] && continue
    [[ "$t" == "#"* ]] && continue

    # handle highlighting last
    if [[ "$t" == "zsh-syntax-highlighting" ]]; then
      continue
    fi

    # dedupe
    if [[ "$seen" != *" $t "* ]]; then
      out+=("$t")
      seen+=" $t "
    fi
  done

  # Ensure required plugins exist
  for t in direnv asdf zsh-autosuggestions; do
    if [[ "$seen" != *" $t "* ]]; then
      out+=("$t")
      seen+=" $t "
    fi
  done

  # Ensure highlighting is last
  out+=("zsh-syntax-highlighting")

  echo "plugins=(${out[*]})"
}

ensure_plugins_in_zshrc() {
  if dry_run && [[ ! -f "$ZSHRC" ]]; then
    ui_plan "configure plugins in ~/.zshrc"
    return 0
  fi
  touch "$ZSHRC"  # dry-run: safe (guarded above; no-op on existing file)

  local existing
  existing="$(get_plugins_line)"

  if [[ -z "$existing" ]]; then
    append_line "$ZSHRC" "plugins=(git direnv asdf zsh-autosuggestions zsh-syntax-highlighting)"
    return 0
  fi

  # Check if update is needed
  if ! plugins_need_update "$existing"; then
    log "✓ Plugins already configured correctly"
    return 0
  fi

  local normalized
  normalized="$(normalize_plugins_line "$existing")"

  if dry_run; then
    ui_plan "rewrite plugins line in ~/.zshrc to: $normalized"
    return 0
  fi
  awk -v new="$normalized" '
    BEGIN { replaced=0 }
    !replaced && $0 ~ /^[[:space:]]*plugins=\(/ { print new; replaced=1; next }
    { print }
  ' "$ZSHRC" > "${ZSHRC}.tmp"  # dry-run: safe (guarded above)
  mv "${ZSHRC}.tmp" "$ZSHRC"  # dry-run: safe (guarded above)
  log "✓ Updated plugins in .zshrc"
}

# Restore .zshrc from the canonical baseline if it's missing the OMZ
# bootstrap line (i.e. the file was deleted, truncated, or otherwise
# stripped of the lines that make OMZ + nvm + custom loaders actually
# work). Healthy .zshrc files are left alone so tool-added blocks
# (Docker completions, LM Studio CLI, brew shellenv, etc.) survive.
ensure_zshrc_baseline() {
  local repo_root="$1"
  if dry_run && [[ ! -f "$ZSHRC" ]]; then
    ui_plan "install ~/.zshrc from the canonical baseline"
    return 0
  fi
  local src="${repo_root}/dotfiles/zsh/zshrc"

  if [[ ! -f "$src" ]]; then
    log "ERROR: Missing canonical zshrc at ${src}"
    return 1
  fi

  if [[ -f "$ZSHRC" ]] && grep -Fq 'source $ZSH/oh-my-zsh.sh' "$ZSHRC"; then
    log "✓ .zshrc baseline looks healthy"
    return 0
  fi

  # deploy_file backs up the broken file and installs the canonical one.
  deploy_file "$src" "$ZSHRC"
}

# --- begin ----------------------------------------------------------------

log "Checking login shell..."
ensure_login_shell_is_zsh

log "Installing oh-my-zsh (if needed)..."
if [[ -d "$ZSH_DIR" ]]; then
  log "✓ oh-my-zsh already installed"
else
  # Pin ZSH to this HOME's install dir: an inherited $ZSH from the calling
  # shell makes the OMZ installer refuse to run ("$ZSH folder already exists").
  # A failed install becomes a note; the .zshrc baseline below still gets
  # written, so the later shell steps work and a re-run can finish OMZ.
  if run run_timeout "${DOTFILES_VENDOR_TIMEOUT:-900}" bash -c "ZSH='$ZSH_DIR' RUNZSH=no CHSH=no sh -c \"\$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)\""; then
    log "✓ oh-my-zsh installed"
  else
    install_failed installer oh-my-zsh "./setup.sh zsh"
  fi
fi

log "Ensuring .zshrc baseline..."
ensure_zshrc_baseline "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

log "Installing zsh plugins (if needed)..."
ensure_dir "$ZSH_PLUGINS_DIR"

if [[ -d "${ZSH_PLUGINS_DIR}/zsh-autosuggestions" ]]; then
  log "✓ zsh-autosuggestions already installed"
else
  run git clone https://github.com/zsh-users/zsh-autosuggestions.git \
    "${ZSH_PLUGINS_DIR}/zsh-autosuggestions"
  log "✓ zsh-autosuggestions installed"
fi

if [[ -d "${ZSH_PLUGINS_DIR}/zsh-syntax-highlighting" ]]; then
  log "✓ zsh-syntax-highlighting already installed"
else
  run git clone https://github.com/zsh-users/zsh-syntax-highlighting.git \
    "${ZSH_PLUGINS_DIR}/zsh-syntax-highlighting"
  log "✓ zsh-syntax-highlighting installed"
fi

log "Configuring plugins in ~/.zshrc..."
ensure_plugins_in_zshrc

log "Disabling OMZ theme (Starship handles the prompt)..."
ensure_zsh_theme ""

log "✓ Zsh setup complete"
