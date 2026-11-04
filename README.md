# macOS Dotfiles

> A reproducible macOS setup for people who like to factory-reset their machines

**This is built for Apple Silicon. It might work on Intel — I haven't tried in a while.**

I factory-reset my Macs more than most people. Some of that's practical — I work across multiple laptops and a desktop and a reproducible setup is the only way to stay sane. Some of it's just preference. I like the new-car-smell of a clean install, and resetting periodically forces me to keep my tooling honest: if I can't easily reinstall something, I probably don't need it.

This repo is what gets me from a freshly-wiped Mac to my actual working environment in ~30 minutes, with maybe 2% manual intervention at the end (logging into iCloud, 1Password, the App Store).

On a clean install, run the bootstrap. A fresh Mac has no working `git` yet, so it downloads the repo as a tarball, runs `./setup.sh`, and then turns the folder into a git checkout. The whole thing is idempotent and you can re-run `./setup.sh` anytime to update or restore.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/gregmundy/dotfiles/main/bootstrap.sh)"
```

On a machine that already has git: `git clone https://github.com/gregmundy/dotfiles.git ~/Development/dotfiles && ~/Development/dotfiles/setup.sh`.

The laptops are meant to be disposable. [docs/new-machine.md](docs/new-machine.md) is the full wipe-and-restore checklist, and `./wipe-check.sh` tells you what a wipe would lose before you do it.

![Dotfiles CLI](docs/screenshot.png)

---

## What's included

### Development tools

| Category | Tools |
|----------|-------|
| **Languages** | Node.js (nvm), Python (uv), Go, Elixir/Erlang (asdf), Rust (rustup), Java (Temurin), OpenTofu |
| **Editors / IDEs** | VS Code, Cursor, PyCharm, Neovim, Vim |
| **Containers** | Docker |
| **API Testing** | Postman, Insomnia, HTTPie |
| **Database** | DBeaver, NoSQLBooster, MongoDB Atlas CLI, RedisInsight |
| **Mobile** | Watchman, CocoaPods |
| **Version Control** | Git, Git LFS, GitHub CLI |
| **Linting / Formatting** | Biome, ShellCheck |

### CLI tools

| Category | Tools |
|----------|-------|
| **Search & Navigation** | ripgrep, fzf, zoxide, eza |
| **Viewers** | bat, jless, tlrc (tldr pages) |
| **Data Wrangling** | jq, yq, httpie |
| **Git & GitHub** | gh, lazygit, delta |
| **System & Containers** | btop, lazydocker |
| **Shell & Sessions** | tmux, direnv, gum |
| **Version & Package** | asdf, mas, xcodes |
| **Media & Git surgery** | ffmpeg, git-filter-repo, actionlint, dockutil |
| **Downloads** | aria2 |

### Applications

| Category | Apps |
|----------|------|
| **Productivity** | Obsidian, Notion, Todoist, Linear, Figma, Grammarly, AppCleaner |
| **3D & Games** | Unity Hub (+ the Unity editor in `dotfiles/unity/editors.txt`), Blender, Bambu Studio, Autodesk Fusion |
| **Communication** | Slack, Discord, Zoom |
| **Browsers** | Chrome, DuckDuckGo |
| **AI** | Claude, Claude Code, ChatGPT, Codex (app + CLI), Cursor, Cursor CLI, opencode, LM Studio, Ollama, llamavm |
| **Media** | Spotify |
| **Security** | 1Password, 1Password CLI |

### System configuration

- **Terminal**: Ghostty with Gruvbox Dark theme, JetBrains Mono Nerd Font
- **Shell**: Zsh with Oh My Zsh, Starship prompt, custom aliases and functions
- **Multiplexer**: tmux
- **Xcode**: latest release via `xcodes`, Apple ID read from 1Password, installed last
- **App Store**: `mas` for installing Apple Developer and TestFlight
- **macOS Defaults**: dark mode, Finder, Dock (contents from `dotfiles/dock/items.txt`), trackpad, keyboard repeat and shortcuts, screenshots to the clipboard
- **Chrome**: no profile picker at launch, no built-in password manager (1Password handles it)
- **Secrets**: none on disk. Project `.envrc` files load them from 1Password with `use_op_env` (see `dotfiles/direnv/direnvrc`)

---

## Dotfiles managed

```
dotfiles/
├── claude/          # Global Claude Code settings (plugins + allows)
├── editorconfig/    # Project-agnostic editor defaults
├── ghostty/         # Terminal emulator config
├── git/             # gitconfig, gitignore_global
├── nvim/            # Neovim configuration (init.lua)
├── nvm/             # Default npm packages for new Node versions
├── ssh/             # SSH config (1Password agent)
├── starship/        # Starship prompt config (Gruvbox Dark)
├── tmux/            # tmux configuration
├── vim/             # Vim configuration (.vimrc)
├── vscode/          # VS Code settings and keybindings
└── zsh/             # Aliases, functions, PATH additions
```

---

## On the choices

This is an opinionated setup. The tools here aren't a survey of what's available — they're what I've landed on after years of swapping things in and out. If you fork this, expect to disagree with at least a third of the choices.

A few of the picks worth defending:

**Ghostty over iTerm2.** I used iTerm2 for many years and Ghostty made the switch worth it. The config is plain text, the speed is unreal on Apple Silicon, and the defaults are saner than iTerm's accumulated complexity.

**Spotlight over Raycast, Alfred, and LaunchBar.** Spotlight caught up (actions, clipboard history, Shortcuts), and one less app is one less thing to restore and grant Accessibility to after every wipe. The same goes for Rectangle: macOS tiles windows itself now.

**uv over pip, pipenv, and poetry.** uv won. The other tools haven't fully realized it yet. Speed alone justifies it; the lock file format and resolver are a bonus.

**Starship over Oh My Zsh themes.** I want my prompt to be fast and config-driven, not a community Frankenstein I have to debug when something breaks. Starship is one TOML file and it works.

**Neovim *and* VS Code, not one or the other.** I keep trying to commit to one and keep coming back to using both. Neovim for terminal-context work and quick edits, VS Code (and increasingly Cursor) for longer sessions and anything visual. I've stopped trying to pick.

**Local AI tools alongside cloud ones.** LM Studio and Ollama for local inference, Claude and ChatGPT for frontier work. The setup reflects how I actually use AI — local by default for the things that should stay local, cloud when the capability earns it.

---

## Why shell scripts and not Nix?

This is a totally fair question, especially in 2026. I considered Nix seriously and decided against it for this specific job.

Nix's promise — fully declarative, reproducible, atomic — is real, and the people who get over the learning curve genuinely love it. The trade-off is that everything you do has to go through Nix's abstractions, and the curve is steep enough that I lose the property I actually care most about: *being able to read every line of my setup and know exactly what it does*. Shell scripts are transparent. If something breaks during setup, I can read the script that broke and fix it without consulting documentation.

I also looked at Ansible (heavier than I want for personal use), chezmoi (well-designed for templated multi-machine configs, but my setup is uniform across machines), and dotbot (too thin for what I needed). Plain shell scripts plus Homebrew Bundle hits the sweet spot of *enough automation, no abstractions I don't understand*.

If you're already happy with Nix, you should keep using Nix. This isn't an argument against it — it's a different set of priorities.

---

## Architecture

### Installer scripts

Scripts in `install/` run in numeric order:

| Range | Category |
|-------|----------|
| `00-09` | Bootstrap (Homebrew, 1Password, CLI tools) |
| `10-19` | System configuration (macOS defaults) |
| `30-39` | Terminal & shell (Ghostty, Zsh, Neovim, direnv) |
| `40-49` | Git, SSH, networking |
| `50-59` | Browsers, then the Dock (after the apps it pins exist) |
| `60-69` | Productivity, communication, 3D, AI tools |
| `70-79` | Dev tools (Docker, IDEs, Claude/Codex config, databases) |
| `80-89` | Mobile, Unity, and the private repo (`88-private`) |
| `90-96` | Language runtimes |
| `97-98` | Apple, last: Xcode via xcodes, then TestFlight and Developer via mas |

Every install has a time limit, and a failed or hung install becomes a note in the summary at the end (with the command to retry it) instead of stopping the run. Every question is asked in the first minute (`lib/preflight.sh`); with no terminal, nothing is asked and anything that needs an answer is skipped with a note.

### Library functions

Helper functions in `lib/` are sourced by installers:

- **bootstrap.sh** — Sources the other libs and provides the `log()` dispatcher
- **ui.sh** — Gum-powered UI helpers (sections, spinners, deferred notes)
- **brew.sh** — `brew_ensure` (with a no-click Command Line Tools install), `brew_install_formula`, `brew_install_cask`
- **run.sh** — dry-run helpers, `run_timeout`, `install_failed`, `kill_tree`
- **preflight.sh** — every setup question, asked up front
- **op.sh** — 1Password CLI helpers (`op_ready`, `xcodes_credentials_from_op`)
- **toml-set.py** — sets chosen keys in Codex's `config.toml`
- **fs.sh** — `ensure_dir`
- **apps.sh** — `app_installed` (checks `/Applications` and `~/Applications`)
- **xcodes.sh** — Xcode version management (`xcode_newest_app` picks by version, not file name)

---

## Before you run it

1. **Sign in to App Store.app** if you want TestFlight and the Developer app. Setup asks once at the start; if you say no, they're skipped with a note (`./setup.sh apple` later).
2. **Have your password ready.** Setup asks for it once at the start (twice on a machine with no Homebrew yet, because Homebrew's installer clears the sudo session).
3. **Have your phone nearby** for Apple's 2FA code: the Xcode step near the end asks for it and waits 10 minutes.

---

## Post-install setup

Some tools require manual configuration after install:

### 1Password
Setup installs 1Password first and opens it. Sign in, then turn on **Settings → Developer → Integrate with 1Password CLI** and **Use the SSH Agent**. Xcode's Apple ID, project secrets and the App Store Connect key are read from it.

### Personal settings and the private repo
Setup's preflight writes `~/.config/dotfiles/local.env` (never committed): which 1Password account to use, which item holds your Apple ID, and the private repo. When `gh` is signed in, `install/88-private.sh` clones that private repo and runs its `install.sh` (for me: Claude Code memory and runner docs). Without one, it's skipped.

### Git identity and commit signing
The preflight asks for your name and email, stored in `~/.gitconfig.local` (not committed), and optionally an SSH public key to sign commits with via the 1Password agent.

### Claude Code and Codex
Both use their vendors' own installers (not Homebrew or npm) and update themselves; `claude update` and `codex update` force it.

### Node
Node is managed by nvm: setup installs the newest stable release (Current, not LTS) and pins the default alias to it. If `node` ever resolves to `/opt/homebrew/bin/node` (a dependency of mongosh and opencode), re-run `./setup.sh node` to repin.

### Versions
A brand-new install always gets the newest stable release of everything: Homebrew packages, Xcode, Node (Current, not LTS), Erlang/Elixir, Rust, Go, Java, and the Unity editor (`latest` in `dotfiles/unity/editors.txt`). Alphas, betas, RCs and nightlies are skipped. Python is the exception on purpose: setup installs only `uv` and leaves the system's Python alone; each project gets a virtual environment (`uv venv`, `uv run`), and uv downloads the newest Python for it on first use. Setup never upgrades what's already installed; `./upgrade.sh` does (Xcode only with `./upgrade.sh xcode`).

### Xcode and App Store apps
Xcode installs last, through `xcodes`, at the latest release (add betas or RCs by hand with `xcodes install <version>`). The Apple ID comes from 1Password; if 1Password isn't ready, there's no terminal, or nobody enters the 2FA code within 10 minutes, it's skipped with a note (`./setup.sh xcode`). If Apple's sign-in keeps failing, download the `.xip` from developer.apple.com and run `xcodes install --path <file.xip>`. Setup always selects the newest installed Xcode (by version), so a newly installed or upgraded one becomes the active one. TestFlight and the Developer app come from the App Store via `mas`, only after you've confirmed you're signed in.

### Administrator password
Setup asks for your password once at the start and keeps the sudo session alive for the run, so `xcode-select`, `mas`, and `.pkg` casks don't each stop to prompt.

---

## Upgrading

Setup only installs what's missing; it never upgrades. To bring the machine up to date:

```bash
./upgrade.sh              # brew, App Store, newest Node, Erlang/Elixir, Rust, uv Pythons, npm globals, Claude Code, Codex, VS Code extensions, brew cleanup
./upgrade.sh --dry-run    # list what would be upgraded
./upgrade.sh brew mas     # only some sections
./upgrade.sh --greedy     # also upgrade self-updating casks (Chrome, Slack, ...)
```

Xcode is only upgraded when you ask (`./upgrade.sh xcode`, via xcodes, with the Apple ID from 1Password).

---

## Before wiping a machine

```bash
./wipe-check.sh           # what would a wipe lose? (read-only; exit 1 if anything)
./wipe-check.sh --quick   # skip the secret-file scan
```

It flags repos with uncommitted, unpushed or stashed work or no remote, folders not in git, loose files, `.env` and key files on disk, and home-folder entries that aren't on the known-safe list (`wipe-check.safe`). It also copies Claude's memory into the private repo first, so new memories show up as changes to commit.

## Testing

```bash
bash tests/test-lib.sh          # unit tests for lib/ and installers (fake commands, sandboxed HOME)
bash tests/test-wipe-check.sh   # wipe-check against a throwaway home folder
bash tests/test-bootstrap.sh    # bootstrap.sh with a local tarball
bash tests/lint-side-effects.sh # dry-run stays truthful
tests/vm.sh test                # the whole setup in a throwaway macOS VM (see docs/testing.md)
```

---

## Uninstalling

```bash
./uninstall.sh                  # dry run: shows everything --apply would remove
./uninstall.sh --apply          # do it (asks you to type "uninstall")
./uninstall.sh --configs --runtimes   # only some tiers
```

Tiers, applied in this order: `--configs` (deployed dotfiles, Oh My Zsh, VS Code extensions, Claude Code, Docker login agent, setup backups), `--runtimes` (nvm, asdf, rustup, uv Pythons, Go workspace), `--apps` (every cask setup installs, zapped; App Store apps; Xcode), `--packages` (every formula setup installs; taps), `--defaults` (macOS defaults back to system defaults), `--homebrew` (Homebrew and the Command Line Tools).

Package and app lists are derived from the installers, so they can't drift. Config files are moved into `~/.dotfiles-uninstall-<timestamp>/` rather than deleted, and a dotfile you've edited by hand is left in place with a note. It never touches `~/Development`, SSH keys, Claude Code sessions, or your documents. For a true wipe, use macOS's Erase All Content and Settings; this is for removing what setup put there while keeping the machine.

---

## Running part of the setup

```bash
./setup.sh node zsh        # only installers whose name contains "node" or "zsh"
./setup.sh --list          # show which installers would run (with filters)
./setup.sh --dry-run       # report what would change without changing anything
./setup.sh --clean-backups # remove *.bak.<timestamp> files left by earlier runs
```

`--dry-run` is trustworthy because every side effect in the installers goes through a small set of helpers (`run`, `deploy_file`, `defaults_write`, ...) that print instead of act, and `tests/lint-side-effects.sh` fails if an installer bypasses them. On an already-configured machine it lists only real drift: packages not installed, dotfiles that differ from the repo, macOS defaults that don't match.

---

## Customization

### Adding a new installer

1. Create `install/XX-name.sh` with appropriate number prefix
2. Add standard header:
   ```bash
   #!/usr/bin/env bash
   set -euo pipefail
   source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"
   ```
3. Use `log` for all output
4. Use `brew_install_formula` or `brew_install_cask`
5. Route side effects through `run` / `deploy_file` / `defaults_write` so `--dry-run` works, then run `tests/lint-side-effects.sh`
6. Make idempotent (check before installing)

### Adding dotfiles

1. Add config files to `dotfiles/appname/`
2. Create an installer that calls `deploy_file "$REPO/dotfiles/app/file" "$HOME/.file"` (see `install/16-editorconfig.sh`)
3. `deploy_file` handles the up-to-date check, backup, and dry-run for you
