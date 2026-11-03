#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Installing CLI tools..."

# JSON/YAML processing
brew_install_formula jq
brew_install_formula yq

# Search and navigation
brew_install_formula fzf
brew_install_formula ripgrep

# Fast find (fzf's Ctrl-T / Alt-C pick it up automatically)
brew_install_formula fd
brew_install_formula bat
brew_install_formula eza

# GitHub CLI
brew_install_formula gh

# System monitoring
brew_install_formula btop

# Code formatting/linting
brew_install_formula biome
brew_install_formula shellcheck

# Git TUI
brew_install_formula lazygit

# Docker TUI
brew_install_formula lazydocker

# Smarter cd with frecency
brew_install_formula zoxide

# Simplified man pages (tlrc is the official tldr client; Homebrew disabled `tldr` in 2025).
# Both provide the `tldr` command, so a machine that still has the old formula
# must drop it or tlrc can't be linked.
if brew_has_formula tldr; then
  run brew uninstall tldr
fi
brew_install_formula tlrc
if brew_has_formula tlrc && [[ ! -e "$(brew --prefix)/bin/tldr" ]]; then
  run brew link tlrc
fi

# HTTP client
brew_install_formula httpie

# Better git diffs
brew_install_formula git-delta

# PDF utilities (pdftotext, pdfimages)
brew_install_formula poppler

# Interactive JSON viewer
brew_install_formula jless

# Cross-shell prompt
brew_install_formula starship

# Media conversion
brew_install_formula ffmpeg

# GitHub Actions workflow linter
brew_install_formula actionlint

# Rewriting git history (repo splits)
brew_install_formula git-filter-repo

# Dock layout from a file (install/11-dock.sh)
brew_install_formula dockutil

# Font used by Ghostty and VS Code configs
brew_install_cask font-jetbrains-mono-nerd-font

log "✓ CLI tools installed"
