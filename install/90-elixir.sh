#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing asdf version manager..."
brew_install_formula asdf

# asdf v0.16+ is a Go binary — no shell init script to source, just verify it's on PATH
if ! command -v asdf >/dev/null 2>&1; then
  log "ERROR: asdf not found on PATH after brew install"
  return 1
fi

log "Ensuring asdf plugins (erlang, elixir)..."
if asdf plugin list | grep -Fxq "erlang"; then
  log "✓ asdf plugin already installed: erlang"
else
  run asdf plugin add erlang https://github.com/asdf-vm/asdf-erlang.git
  log "✓ Installed asdf plugin: erlang"
fi

if asdf plugin list | grep -Fxq "elixir"; then
  log "✓ asdf plugin already installed: elixir"
else
  run asdf plugin add elixir https://github.com/asdf-vm/asdf-elixir.git
  log "✓ Installed asdf plugin: elixir"
fi

if dry_run && ! { asdf plugin list | grep -Fxq erlang && asdf plugin list | grep -Fxq elixir; }; then
  ui_plan "install latest stable Erlang and Elixir via asdf and set them as global defaults"
  return 0
fi

log "Updating asdf plugin indexes..."
run asdf plugin update erlang
run asdf plugin update elixir

log "Resolving latest stable Erlang..."
LATEST_ERLANG="$(
  asdf list all erlang \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
    | tail -n 1 || true
)"

if [[ -z "${LATEST_ERLANG:-}" ]]; then
  log "ERROR: Could not determine latest stable Erlang version."
  return 1
fi

log "Resolving latest stable Elixir matching OTP major..."
ERLANG_MAJOR="${LATEST_ERLANG%%.*}"

# Prefer Elixir builds that explicitly match OTP major: e.g. 1.17.3-otp-27
LATEST_ELIXIR="$(
  asdf list all elixir \
    | grep -E "^[0-9]+\.[0-9]+\.[0-9]+-otp-${ERLANG_MAJOR}$" \
    | tail -n 1 || true
)"

# Fallback if the plugin doesn't expose otp-suffixed variants
if [[ -z "${LATEST_ELIXIR:-}" ]]; then
  LATEST_ELIXIR="$(
    asdf list all elixir \
      | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
      | tail -n 1 || true
  )"
fi

if [[ -z "${LATEST_ELIXIR:-}" ]]; then
  log "ERROR: Could not determine latest stable Elixir version."
  return 1
fi

log "✓ Latest stable Erlang: ${LATEST_ERLANG}"
log "✓ Latest stable Elixir: ${LATEST_ELIXIR}"

log "Installing Erlang (if needed)..."
# Homebrew's `openssl` now means OpenSSL 4, but Erlang builds against
# OpenSSL 3; and the asdf-erlang plugin enables ODBC even when unixodbc is
# missing. Both broke the build on a fresh Mac. Respect a user override.
if [[ -z "${KERL_CONFIGURE_OPTIONS:-}" ]]; then
  export KERL_CONFIGURE_OPTIONS="--with-ssl=$(brew --prefix openssl@3) --without-odbc"
fi
if asdf list erlang 2>/dev/null | grep -Fq "${LATEST_ERLANG}"; then
  log "✓ Erlang already installed: ${LATEST_ERLANG}"
elif ! run asdf install erlang "${LATEST_ERLANG}"; then
  install_failed runtime "erlang ${LATEST_ERLANG}" "./setup.sh elixir"
  return 0
fi

log "Installing Elixir (if needed)..."
if asdf list elixir 2>/dev/null | grep -Fq "${LATEST_ELIXIR}"; then
  log "✓ Elixir already installed: ${LATEST_ELIXIR}"
elif ! run asdf install elixir "${LATEST_ELIXIR}"; then
  install_failed runtime "elixir ${LATEST_ELIXIR}" "./setup.sh elixir"
  return 0
fi

log "Setting global defaults..."
TOOL_VERSIONS="${HOME}/.tool-versions"
if grep -qsx "erlang ${LATEST_ERLANG}" "${TOOL_VERSIONS}"; then
  log "✓ Global erlang already ${LATEST_ERLANG}"
else
  run asdf set -u erlang "${LATEST_ERLANG}"
  run asdf reshim erlang
fi
if grep -qsx "elixir ${LATEST_ELIXIR}" "${TOOL_VERSIONS}"; then
  log "✓ Global elixir already ${LATEST_ELIXIR}"
else
  run asdf set -u elixir "${LATEST_ELIXIR}"
  run asdf reshim elixir
fi

log "✓ Erlang/Elixir installed and configured"
log "   Erlang: ${LATEST_ERLANG}"
log "   Elixir: ${LATEST_ELIXIR}"
