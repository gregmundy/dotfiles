# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This is a macOS dotfiles/machine bootstrap repository. It automates the setup of a new Mac with preferred applications, development tools, and system configurations.

## Running the Setup

```bash
./setup.sh                 # everything, in numeric order
./setup.sh node zsh        # only installers whose name contains "node" or "zsh"
./setup.sh --list          # show which installers would run
./setup.sh --dry-run       # report what would change (installs, file deploys, defaults) without doing it
./setup.sh --clean-backups # delete *.bak.<timestamp> files from earlier runs
```

This runs installer scripts in `install/` in numeric order (00-*, 05-*, 10-*, etc.). Each script is sourced, not executed as a subprocess. Filters match against the file name, so `91`, `node`, and `91-node` all select `install/91-node.sh`.

## Upgrading

`./upgrade.sh` updates what setup installed (setup itself never upgrades; a brand-new install always gets the newest stable release of everything, Node and Unity included, never prereleases; Python is per project via uv, no global install). Sections: `brew mas node elixir rust python npm claude codex vscode cleanup` (default) plus `xcode` on request; `--dry-run` and `--greedy`. The node and elixir sections source the corresponding installers, so the "install latest and repin" logic lives in one place. Same `run`/`dry_run` helpers, covered by `tests/lint-side-effects.sh`.

## Uninstalling

`./uninstall.sh` reverses setup. Dry run by default; `--apply` executes after a typed confirmation. Tiers: `--configs --runtimes --apps --packages --defaults --homebrew` (all when none given). Formula, cask, tap, mas, and defaults lists are grepped from `install/*.sh`, so adding a package to an installer automatically adds it to the uninstaller. Config files move to `~/.dotfiles-uninstall-<ts>/`; regenerable trees (nvm, asdf, ...) are deleted; `remove_tree` refuses paths outside `$HOME`. Uses the same `run`/`dry_run` helpers as the installers and is covered by `tests/lint-side-effects.sh`.

## Architecture

### Directory Structure

- `bootstrap.sh` - First step on a fresh Mac (no git yet): downloads a tarball, runs setup.sh, then makes the folder a git checkout
- `setup.sh` - Main entry point: preflight questions (lib/preflight.sh), then sources all installers in order
- `wipe-check.sh` - Read-only pre-wipe report of anything a wipe would lose; known-safe home entries in `wipe-check.safe`
- `upgrade.sh` - Updates everything setup installed (see below)
- `uninstall.sh` - Reverses setup (dry run by default, see below)
- `install/` - Numbered installer scripts (XX-name.sh) run sequentially
- `lib/` - Shared helper functions sourced by installers
- `dotfiles/` - Config files deployed to `$HOME` by installers
- `templates/` - Reference templates (e.g. `docker-compose/`) not auto-deployed
- `tests/` - `test-lib.sh` (unit tests with fake commands and a sandboxed HOME), `test-wipe-check.sh`, `test-bootstrap.sh`, `lint-side-effects.sh`, `vm.sh` (whole-setup test in a Tart VM)
- `docs/` - `new-machine.md` (wipe/restore checklist), `testing.md` (VM workflow), `superpowers/` (design and plan)

Personal values never go in this public repo: they live in `~/.config/dotfiles/local.env` (written by the preflight; `DOTFILES_OP_ACCOUNT`, `DOTFILES_APPLE_ID_ITEM`, `DOTFILES_PRIVATE_REPO`) or in the private companion repo that `install/88-private.sh` clones.

### Library Functions (lib/)

**bootstrap.sh** - Standard bootstrap for installers. Sources `ui.sh`, `brew.sh`, `fs.sh`, `xcodes.sh` and defines `log()`, which dispatches messages to the right `ui_*` helper based on prefix (`✓`, `ERROR:`, `NOTE:`). Installer scripts should source this first:
```bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"
```

**ui.sh** - Gum-powered UI helpers (falls back to plain text if `gum` is missing). Provides section headers, step/success/skip/error styling, spinners (`ui_spin`, `ui_spin_download`, `ui_spin_config`, `ui_spin_build`), styled input (`ui_input`), deferred post-install notes (`ui_defer_note` + `ui_show_notes`), and the welcome/completion banners. `log()` routes through these — call `ui_*` directly only when you need styling `log()` doesn't cover.

**brew.sh** - Homebrew helpers:
- `brew_ensure` - Install Homebrew if missing
- `brew_install_formula <name>` - Install formula (idempotent)
- `brew_install_cask <name>` - Install cask (idempotent, no spinner so sudo prompts aren't swallowed)

**run.sh** - Dry-run plumbing. `setup.sh --dry-run` exports `DRY_RUN=1`; every side effect in an installer must go through one of these so a dry run prints instead of acting:
- `run <cmd...>` - Execute, or print "would run" in dry-run. Wrap multi-command steps in a function and `run` the function.
- `deploy_file <src> <dest> [mode]` - Copy a dotfile into place: skip if identical, back up then replace if different, create parent dirs.
- `defaults_write <domain> <key> <-bool|-int|-string> <value>` - Idempotent `defaults write` (reads first, skips if equal).
- `append_line <file> <line>` / `write_file <dest> <content>` - Idempotent file edits.
- `dry_run` - Predicate for steps that need a custom plan message (e.g. interactive prompts).

`tests/lint-side-effects.sh` greps `install/*.sh` for raw side-effecting commands (cp, sed -i, brew install, git clone, ...) that bypass these helpers. Run it after editing an installer. A line that is genuinely read-only or only reachable outside dry-run can be marked `# dry-run: safe`.

**run.sh** also has `run_timeout SECONDS CMD...` (exit 124 on timeout, kills the whole process tree; commands only, not shell functions, and so not usable under `ui_spin`/gum), `install_failed KIND NAME RETRY_HINT` (error line + end-of-run note; the run continues) and `kill_tree PID`. `brew_install_formula`/`brew_install_cask` already use them: a failed or hung install never aborts setup.

**preflight.sh** - Every question setup asks, up front (`preflight_run`); nothing mid-run. `preflight_interactive` (override with `DOTFILES_INTERACTIVE=0|1`).

**op.sh** - `op_ready`, `xcodes_credentials_from_op`. Always pass `--account "$DOTFILES_OP_ACCOUNT"`. Don't gate on `op whoami`: it fails after an idle timeout while `op read` would just show a Touch ID prompt.

**fs.sh** - Filesystem helpers:
- `ensure_dir <path>` - Create directory if missing

**xcodes.sh** - Xcode management via xcodes CLI

**apps.sh** - App bundle helpers:
- `app_installed <Name>` - True if `Name.app` exists in `/Applications` or `~/Applications`

### Installer Naming Convention

Scripts are prefixed with numbers to control execution order:
- 00-09: Bootstrap (Homebrew, 1Password, build dependencies, CLI tools)
- 10-19: System config (macOS defaults, directories, editorconfig)
- 30-39: Terminal & shell (Ghostty, tmux, zsh, direnv)
- 40-49: Git config, SSH, networking/VPN
- 50-59: Browsers (and Chrome policies), then the Dock (55, after the apps it pins are installed)
- 60-69: Productivity (apps, CAD/3D, AI tools)
- 70-79: Dev tools (Docker, IDEs, API tools, Claude Code/Codex config, database clients)
- 80-89: Mobile development, Unity (86), private repo (88)
- 90-96: Language runtimes (Elixir/Erlang, Node, Python, Go, Rust, Java, OpenTofu)
- 97-98: Apple, always last so nothing waits on it: Xcode via xcodes (97), TestFlight/Developer via mas (98)

### Writing New Installers

1. Create `install/XX-name.sh` with appropriate number prefix
2. Add `set -euo pipefail` at top
3. Source bootstrap.sh
4. Use `log` function for all output (prefixes with script name)
5. Use idempotent checks (installers may run multiple times)
6. Route every side effect through `run`, `deploy_file`, `defaults_write`, `append_line`, `write_file`, or the brew helpers so `--dry-run` stays truthful; run `tests/lint-side-effects.sh`
7. Use `return 1` only for bugs in setup itself; for an install that fails or hangs, use `install_failed` (or the brew helpers, which do) so the run continues
8. Never prompt mid-run: add questions to `lib/preflight.sh`
9. Add a test to `tests/test-lib.sh` (fake commands on PATH, `source_installer`); run `bash tests/test-lib.sh`

### Logging Conventions

Use the `log` function from bootstrap.sh for consistent output:
```bash
log "Installing something..."      # Action in progress
log "✓ Something installed"        # Success
log "ERROR: Something failed"      # Error (followed by return 1)
log "NOTE: Post-install info"      # User instructions
```
