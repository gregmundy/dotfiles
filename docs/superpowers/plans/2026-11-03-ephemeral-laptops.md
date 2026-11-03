# Ephemeral Laptops Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `setup.sh` finish unattended on a fresh Mac and restore everything Greg needs, and add a pre-wipe check, a private companion repo, a checklist, and a reproducible VM test workflow.

**Architecture:** This builds on the existing structure (numbered installers sourced in order, plus `lib/` helpers and dry-run plumbing). It adds a timeout helper and a "fail into a note" path to the install helpers, a preflight in `setup.sh`, and a final Apple phase. New top-level scripts are `wipe-check.sh`, `bootstrap.sh`, `tests/vm.sh` and `tools/settings-diff.sh`. Personal state lives in a new private repo, `gregmundy/dotfiles-private`, which setup clones when `gh` is signed in.

**Tech Stack:** bash 3.2-compatible shell (macOS `/bin/bash`), Homebrew 7, xcodes, Tart 2.41.1, 1Password CLI 2.x, direnv, jq.

**Spec:** `docs/superpowers/specs/2026-11-03-ephemeral-laptops-design.md`

## Global Constraints

- **Bash 3.2.** Scripts must run under macOS's `/bin/bash` 3.2: no `mapfile`, no associative arrays, no `${var,,}`.
- **Dry run stays truthful.** Every side effect in `install/*.sh`, `uninstall.sh` and `upgrade.sh` goes through `run`, `deploy_file`, `defaults_write`, `append_line`, `write_file`, `ensure_dir`, `brew_install_*` or `ui_spin*`, or is marked `# dry-run: safe`. `tests/lint-side-effects.sh` must pass.
- **The uninstaller derives its lists by grep.** Use `brew_install_formula NAME` / `brew_install_cask NAME` literally, one per line. `mas_install_app ID` lives only in the Apple apps installer, and the uninstaller's grep path must point at it.
- **Public repo.** No personal values: no emails, 1Password account URLs, vault names, team IDs or key IDs. These go in `~/.config/dotfiles/local.env` or `dotfiles-private`.
- **Every `op` call passes `--account "$DOTFILES_OP_ACCOUNT"`** (from `local.env`).
- **Scripts use `command rm` or `/bin/rm`.** Greg aliases `rm` to `rm -i`.
- **American English** in comments, docs and messages.
- **Commit after each task** on branch `ephemeral-laptops`. Don't push the public repo; Greg reviews first.

## Review Focus

1. **A cask or formula that hangs or fails** must become a deferred note, and the run continues. Tested by `tests/test-lib.sh::test_install_failure_becomes_note` and `test_timeout_kills_hang` (Task 1).
2. **Setup started from a shell where Homebrew isn't on `PATH`** must not reinstall Homebrew. Tested by `test_have_brew_without_path` (Task 1).
3. **A re-run on an already-configured laptop** must change nothing unexpected: preflight asks only for what's missing, and the dry run lists only real drift. Verified by running `./setup.sh --dry-run` on this laptop (Task 13).
4. **Running `wipe-check.sh` on this laptop** must show red for the known unpushed repos and loose files, and must not crash on folders with spaces or with no commits. Tested by `tests/test-wipe-check.sh` with temp repos (Task 10).
5. **The 2FA prompt left unanswered** or `op` not signed in must skip Xcode with a note, not hang. Tested by a fake `op` and `xcodes` on `PATH` in `test_xcode_skips_without_op` (Task 5).

---

### Task 1: Timeout helper, install failures become notes, and the `have_brew` fallback

**Files:**
- Modify: `lib/run.sh` (add `run_timeout`)
- Modify: `lib/brew.sh` (`have_brew`, `brew_install_formula`, `brew_install_cask`)
- Create: `tests/test-lib.sh`

**Interfaces:**
- Produces: `run_timeout SECONDS CMD...`. It returns the command's exit status, or 124 when the time limit is hit, after killing the whole process group. It's implemented with a perl `alarm` plus `setpgrp`, because macOS has no `timeout` command.
- Produces: `install_failed KIND NAME RETRY_HINT`. It records `ui_error` plus `ui_defer_note "<kind> <name> failed or timed out — retry: <hint>"` and returns 0.
- Produces: the environment knobs `DOTFILES_FORMULA_TIMEOUT` (default 900) and `DOTFILES_CASK_TIMEOUT` (default 1800).
- `have_brew` succeeds when `brew` is on `PATH` or `/opt/homebrew/bin/brew` is executable. In the second case it also runs `eval "$(/opt/homebrew/bin/brew shellenv)"`.

- [ ] Step 1: Write `tests/test-lib.sh`, a small bash harness: `assert_eq`, plus test functions run in subshells with `DRY_RUN=0` and gum hidden by `PATH`. Tests:
  - `test_timeout_passes_status`: `run_timeout 5 sh -c 'exit 3'`, expect status 3.
  - `test_timeout_kills_hang`: `run_timeout 2 sleep 30`, expect status 124 within 5 seconds, and no `sleep 30` left running (checked with `pgrep -f 'sleep 30'`).
  - `test_install_failure_becomes_note`: put a fake `brew` on `PATH` that exits 1 for `install`, call `brew_install_formula fakepkg`, expect status 0 and `_UI_DEFERRED_NOTES` to contain `fakepkg`.
  - `test_have_brew_without_path`: `PATH=/usr/bin:/bin`, with `/opt/homebrew/bin/brew` present. Expect `have_brew` to succeed and `command -v brew` to work afterwards.
- [ ] Step 2: Run `bash tests/test-lib.sh`. Expect the new tests to fail.
- [ ] Step 3: Implement `run_timeout`, `install_failed` and the `have_brew` fallback. Make `brew_install_formula` call `run_timeout "$DOTFILES_FORMULA_TIMEOUT" brew install` (no gum spinner around the timeout; print a step line instead), with failure going to `install_failed formula`. Make `brew_install_cask` wrap both of its `brew install --cask` attempts in `run_timeout "$DOTFILES_CASK_TIMEOUT"`, with failure going to `install_failed cask`.
- [ ] Step 4: Run `bash tests/test-lib.sh && bash tests/lint-side-effects.sh`. Expect everything to pass.
- [ ] Step 5: Commit: `feat: time-limit installs and turn failures into notes`.

### Task 2: Fresh-Mac fixes (Command Line Tools, tlrc, Erlang/OpenSSL, Docker, VS Code, Xcode selection)

**Files:**
- Modify: `lib/brew.sh` (`brew_ensure_clt`)
- Modify: `install/06-cli-tools.sh`, `install/05-misc-deps.sh`, `install/90-elixir.sh`, `install/70-docker.sh`, `install/76-vscode-config.sh`
- Modify: `lib/xcodes.sh` (add `xcode_newest_app`)
- Test: `tests/test-lib.sh`

**Interfaces:**
- Produces: `xcode_newest_app [DIR]`. It prints the path of the Xcode app in `DIR` (default `/Applications`) with the highest `CFBundleShortVersionString`, comparing versions with `sort -t. -k1,1n -k2,2n -k3,3n`.

- [ ] Step 1: Add `test_xcode_newest_app` to `tests/test-lib.sh`. It creates a temp folder with `Xcode.app` (Info.plist version 27.2) and `Xcode-27.1.0-Release.Candidate.app` (27.1), and expects `Xcode.app`. A second case adds `Xcode-28.0.app` (28.0) and expects that one.
- [ ] Step 2: Run the tests. Expect a fail.
- [ ] Step 3: Implement these changes:
  - `brew_ensure_clt` first tries the headless install: touch `/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress`, pick the newest "Command Line Tools" label from `softwareupdate -l`, run `sudo softwareupdate -i "$label"` under `run_timeout 1800`, then remove the marker. It falls back to the existing dialog loop, capped at 1800 seconds; after that it reports an error with a clear message and returns 1.
  - In `06-cli-tools.sh`, replace `tldr` with `tlrc`.
  - In `05-misc-deps.sh`, add `brew_install_formula openssl@3` next to `openssl`.
  - In `90-elixir.sh`, before `asdf install erlang`, export `KERL_CONFIGURE_OPTIONS="--with-ssl=$(brew --prefix openssl@3) --without-odbc"` unless the user already set it. Erlang and Elixir install failures go through `install_failed runtime erlang "./setup.sh elixir"` and `return 0`.
  - In `70-docker.sh`, drop the System Events login-item AppleScript. Set Docker's own auto-start instead: in `~/Library/Group Containers/group.com.docker/settings-store.json`, set `"AutoStart": true` with `jq` through a `run`-wrapped function, but only if the file exists. Otherwise leave a deferred note: "Open Docker Desktop once; turn on Settings → General → Start Docker Desktop when you sign in".
  - In `76-vscode-config.sh`, wrap `--list-extensions` and each `--install-extension` in `run_timeout 120`. A timed-out list means "install everything"; a failed install goes to `install_failed vscode-extension <ext> "./setup.sh vscode"`.
  - Replace the file-name sort in `xcodes_select_latest_installed` with `xcode_newest_app`.
- [ ] Step 4: Run `bash tests/test-lib.sh && bash tests/lint-side-effects.sh && ./setup.sh --dry-run cli misc elixir docker vscode`. Expect a pass, and the dry run to finish with no aborts.
- [ ] Step 5: Commit: `fix: fresh-Mac failures found in the VM trial`.

### Task 3: Preflight in `setup.sh` (every question asked at the start) and `local.env`

**Files:**
- Modify: `setup.sh`
- Create: `lib/preflight.sh`
- Modify: `install/43-git-config.sh`
- Create: `dotfiles/local.env.template`

**Interfaces:**
- Produces: `~/.config/dotfiles/local.env` (mode 600), sourced by `lib/bootstrap.sh` when present. Keys:
  - `DOTFILES_OP_ACCOUNT`, for example `my.1password.com`.
  - `DOTFILES_APPLE_ID_ITEM`, a 1Password item reference such as `op://Private/Apple ID`, with fields `username` and `password`.
  - `DOTFILES_PRIVATE_REPO`, default `gregmundy/dotfiles-private`.
- Produces: `SETUP_APPSTORE_SIGNED_IN` (0 or 1), exported by setup.
- Produces: `preflight_run`, which asks only for what's missing, in this order:
  1. The sudo password (existing behavior).
  2. Git name, email and signing key, if `~/.gitconfig.local` is missing. It writes that file, so `43-git-config.sh` never prompts mid-run.
  3. The `local.env` values, if the file is missing.
  4. "Signed in to the App Store?", only when the Apple apps are missing.

  With no terminal it asks nothing, and every answer falls back to its "skip" value.

- [ ] Step 1: Move the App Store question and its `read` out of `setup.sh` into `preflight_run`. Remove the mid-run `read -r _`; when Greg says no, setup records `SETUP_APPSTORE_SIGNED_IN=0` and moves on.
- [ ] Step 2: Make `43-git-config.sh` stop prompting. If `~/.gitconfig.local` is still missing (no terminal), it leaves a deferred note and continues.
- [ ] Step 3: Have `lib/bootstrap.sh` source `~/.config/dotfiles/local.env` when it exists.
- [ ] Step 4: Verify that `bash -n setup.sh lib/preflight.sh` passes and `./setup.sh --dry-run git` prints a plan with no prompts. Run `./setup.sh git < /dev/null` on this laptop: there should be no prompt and nothing changed, since both files already exist.
- [ ] Step 5: Commit: `feat: ask every setup question up front`.

### Task 4: 1Password first

**Files:**
- Create: `install/03-1password.sh`
- Modify: `install/45-ssh-config.sh`

- [ ] Step 1: Move `brew_install_cask 1password` and `1password-cli` into `03-1password.sh`.
  - If `op whoami --account "$DOTFILES_OP_ACCOUNT"` fails, run `open -a 1Password` (through `run`) and leave a deferred note: "Sign in to 1Password and turn on Settings → Developer → Integrate with 1Password CLI; the steps that need it check again later." Then continue without waiting.
- [ ] Step 2: Verify that `./setup.sh --list` shows `03-1password` before `05-misc-deps`, and that `./setup.sh --dry-run 1password ssh` has no aborts.
- [ ] Step 3: Commit: `feat: install 1Password before everything that needs it`.

### Task 5: Final Apple phase (xcodes from 1Password, App Store apps guarded)

**Files:**
- Delete: `install/20-xcode.sh`, `install/25-mas.sh`, `install/26-apple-dev.sh`
- Create: `install/97-xcode.sh`, `install/98-apple-apps.sh`
- Modify: `lib/xcodes.sh`, `uninstall.sh:115` (the grep path for `mas_install_app`), `upgrade.sh` (`section_xcode`)
- Test: `tests/test-lib.sh`

**Interfaces:**
- Consumes: `run_timeout`, `install_failed` (Task 1); `xcode_newest_app` (Task 2); `DOTFILES_OP_ACCOUNT`, `DOTFILES_APPLE_ID_ITEM`, `SETUP_APPSTORE_SIGNED_IN` (Task 3).
- Produces: `xcodes_credentials_from_op`, which exports `XCODES_USERNAME` and `XCODES_PASSWORD` read with `op read`. It returns 1 when `op` isn't ready or either value is empty.

- [ ] Step 1: Add `test_xcode_skips_without_op` to `tests/test-lib.sh`. Put a fake `op` that exits 1 and a fake `xcodes` on `PATH`, with `XCODE_APPS_DIR` set to an empty temp folder. Sourcing `install/97-xcode.sh` should return 0, add a note containing `./setup.sh xcode`, and never call the fake `xcodes`, which writes a marker file if it runs.
- [ ] Step 2: Run the tests. Expect a fail, because the file doesn't exist yet.
- [ ] Step 3: Implement `97-xcode.sh`, in this order:
  1. Install the `xcodes` and `aria2` formulas.
  2. If an Xcode already exists, select `xcode_newest_app` and finish.
  3. If `xcodes_credentials_from_op` fails, skip with a note.
  4. If there's no terminal (`! -t 0`), skip with a note, because 2FA needs a person.
  5. Otherwise run `run_timeout 600 xcodes install --latest --experimental-unxip --no-superuser`. On a 124 or a failure, skip with a note that includes the `.xip` fallback (`xcodes install --path <file.xip>`). Never retry.
  6. Then select the newest, run first launch, accept the license and download the iOS platform (the existing logic).

  Implement `98-apple-apps.sh`: the `mas` formula plus the existing `mas_install_app` and `app_healthy`, run only when `SETUP_APPSTORE_SIGNED_IN=1`, with each `mas install` under `run_timeout 300`. Point the uninstaller's grep at `install/98-apple-apps.sh`. Make `upgrade.sh section_xcode` use `xcodes_credentials_from_op` when available.
- [ ] Step 4: Run `bash tests/test-lib.sh && bash tests/lint-side-effects.sh && ./setup.sh --dry-run xcode apple && ./uninstall.sh --apps | grep -E 'TestFlight|Developer'`. Expect a pass; the uninstaller should still list both apps.
- [ ] Step 5: Commit: `feat: Apple steps run last via xcodes and never block setup`.

### Task 6: App list changes and Unity

**Files:**
- Delete: `install/40-rectangle.sh`
- Modify: `install/60-productivity.sh` (remove Raycast; add `grammarly-desktop`), `install/62-cad-3d.sh` (add `blender`), `install/06-cli-tools.sh` (add `ffmpeg`, `actionlint`, `git-filter-repo`, `dockutil`), `install/77-api-tools.sh` (add `flyctl`)
- Create: `install/86-unity.sh`, `dotfiles/unity/editors.txt`

- [ ] Step 1: Make the list edits above. `editors.txt` holds one line, `6000.6.2f1 ios`, with a comment explaining the format: `<version> <module>...`.
- [ ] Step 2: `86-unity.sh` installs the `unity-hub` cask. Then, for each line in `editors.txt` that isn't already installed (checked with `ls "/Applications/Unity/Hub/Editor/<version>"`), it runs `run_timeout 3600 "/Applications/Unity Hub.app/Contents/MacOS/Unity Hub" -- --headless install --version <v> --module <m>...`. A failure goes to `install_failed unity-editor <v> "./setup.sh unity"`.
- [ ] Step 3: Verify that `./setup.sh --dry-run unity productivity cad cli api` plans only the new items on this laptop, and that `./uninstall.sh --apps | grep -ci raycast` prints 0.
- [ ] Step 4: Commit: `feat: add Unity, Blender, Grammarly and CLI tools; drop Raycast and Rectangle`.

### Task 7: macOS, Dock, keyboard shortcut and Chrome settings; `.zshrc` reconcile

**Files:**
- Modify: `install/10-ui-defaults.sh`, `install/50-browsers.sh`, `uninstall.sh:116` (also grep `50-browsers.sh`)
- Create: `install/11-dock.sh`, `dotfiles/dock/apps.txt`
- Modify: `dotfiles/zsh/zshrc`

- [ ] Step 1: Add these `defaults_write` lines to `10-ui-defaults.sh`, with the values from spec item D:
  - `NSGlobalDomain AppleInterfaceStyle -string Dark`
  - `NSGlobalDomain NSAllowContinuousSpellChecking -bool false`
  - `com.apple.AppleMultitouchTrackpad TrackpadThreeFingerTapGesture -int 0`, and the same key under `com.apple.driver.AppleBluetoothMultitouch.trackpad`
  - `com.apple.dock show-process-indicators -bool false`
  - `com.apple.dock wvous-br-corner -int 14`
  - `com.apple.finder ShowSidebar -bool true`
  - `com.apple.finder ShowPreviewPane -bool true`
  - `com.apple.WindowManager EnableStandardClickToShowDesktop -bool false`, after checking on this laptop which key maps to "click wallpaper to reveal desktop"
  - `com.apple.screencapture target -string clipboard`
  - `com.apple.assistant.support "Assistant Enabled" -bool false`

  Write `AppleLanguages` with `run defaults write NSGlobalDomain AppleLanguages -array en-US`, only when it differs. For keyboard shortcuts, read the disabled hotkey IDs from this laptop's `com.apple.symbolichotkeys` and apply each with `run /usr/libexec/PlistBuddy`, including shortcut 64 (Spotlight on ⌘Space) enabled. Then run `activateSettings -u` through `run`.
- [ ] Step 2: `11-dock.sh` rebuilds the Dock with `dockutil` from `dotfiles/dock/apps.txt`. Each line is `app /Applications/Google Chrome.app` or `folder ~/Downloads view=fan display=stack`, copied from this laptop's current Dock. It does nothing if the Dock already matches, compared through `dockutil --list`.
- [ ] Step 3: In `50-browsers.sh`, after the Chrome cask, add `defaults_write com.google.Chrome ProfilePickerOnStartupAvailability -int 1` and `defaults_write com.google.Chrome PasswordManagerEnabled -bool false`. Extend the uninstaller's `DEFAULT_KEYS` grep to include `install/50-browsers.sh`.
- [ ] Step 4: Reconcile `dotfiles/zsh/zshrc` with the live `~/.zshrc`. Keep the repo's Oh My Zsh nvm plugin approach, and add `[[ -f "$HOME/.unity/env" ]] && . "$HOME/.unity/env"`.
- [ ] Step 5: Verify that `./setup.sh --dry-run ui-defaults dock browsers zsh` on this laptop shows no changes for settings Greg already has, and that the lint passes.
- [ ] Step 6: Commit: `feat: capture Greg's macOS, Dock and Chrome settings`.

### Task 8: Claude Code and Codex config (public part)

**Files:**
- Create: `dotfiles/claude/CLAUDE.md` (copied from `~/.claude/CLAUDE.md`), `dotfiles/codex/config.keys.toml`
- Modify: `install/78-claude-config.sh` (deploy `CLAUDE.md`; merge Codex keys)

- [ ] Step 1: `config.keys.toml` lists only `model`, `model_reasoning_effort`, `service_tier` and the `[plugins."…"]` enabled tables, with values from the live `~/.codex/config.toml`.
- [ ] Step 2: The merge sets each of those keys in `~/.codex/config.toml` with a small awk or perl replacement, leaving every other key untouched. It goes through `run` and is idempotent. Verify by running it twice on a copy of the live file in a temp folder: the second run reports no change, and `diff` shows only those keys.
- [ ] Step 3: Commit: `feat: deploy Claude global instructions and Codex settings`.

### Task 9: `dotfiles-private` (memory, skills, runner docs, secrets helpers) and its hook

**Files (in the new repo `~/Development/dotfiles-private`):**
- `install.sh`, `claude/memory/<project-slug>/…`, `claude/skills/…`, `codex/memories/…` (only if Codex keeps memory in plain files), `docs/runner.md`, `bin/asc-key` (writes the App Store Connect key from 1Password to `~/.appstoreconnect/private_keys/`), `README.md`

**Files (public repo):**
- Create: `install/88-private.sh`, `dotfiles/direnv/direnvrc`

- [ ] Step 1: Check whether Claude Code reads and writes a memory folder that's a symlink:
  1. Make a throwaway project folder whose memory folder is a symlink to a temp folder.
  2. Run `claude -p "remember that the test word is pelican" --permission-mode acceptEdits` in it.
  3. Check that the memory file appears in the target folder.

  If it does, use links; otherwise copy, and add a sync-back step to `wipe-check.sh` (Task 10).
- [ ] Step 2: Create the private repo and move in:
  - every `~/.claude/projects/*/memory` folder with files;
  - `~/.claude/skills`;
  - `~/actions-runner/HANDOFF.md`, as `docs/runner.md` with a note at the top that the Mac mini is the target.

  `install.sh`:
  - links each `memory` folder back into place, creating `~/.claude/projects/<slug>/` as needed and backing up any real folder that's already there;
  - links `~/.claude/skills`;
  - writes `local.env` defaults when the file is missing.

  Then run `gh repo create gregmundy/dotfiles-private --private`, push, and run `install.sh` on this laptop.
- [ ] Step 3: `88-private.sh`:
  - If `gh auth status` fails, leave a note ("gh auth login, then ./setup.sh private") and return 0.
  - If `~/Development/dotfiles-private` is missing, `run gh repo clone "$DOTFILES_PRIVATE_REPO" …`.
  - Then `run "$PRIVATE/install.sh"`.

  For someone without `DOTFILES_PRIVATE_REPO` (a fork), it skips quietly.
- [ ] Step 4: `dotfiles/direnv/direnvrc` defines `use_op_env ITEM`. It reads every field of 1Password item `ITEM` with `op item get --format json` and exports each one as an environment variable named after the field's label. If `op` isn't signed in, it prints one warning and continues. Deploy it to `~/.config/direnv/direnvrc` from `38-direnv.sh`.
- [ ] Step 5: Verify that `ls -l ~/.claude/projects/-Users-greg-Development/memory` is a link into the private repo, that Claude still sees this session's memory index, and that `./setup.sh --dry-run private direnv` is clean.
- [ ] Step 6: Commit in both repos: `feat: private companion repo for memory, skills and runner docs`.

### Task 10: `wipe-check.sh`

**Files:**
- Create: `wipe-check.sh`, `wipe-check.safe` (the known-safe home entries, each with the place that covers it), `tests/test-wipe-check.sh`

**Interfaces:**
- `wipe-check.sh [--quick]` exits 0 when everything is green and 1 when anything is red. It prints `RED <path>: <reason>`, `OK <path>: <reason>`, or `LOST <path>: <reason>` for known disposables.
- The roots are overridable through `WIPE_CHECK_HOME` and `WIPE_CHECK_DEV`, for tests.

- [ ] Step 1: Write `tests/test-wipe-check.sh`. It builds a temp home with a `Development/` folder containing:
  - a clean repo with a bare remote;
  - a repo with an uncommitted file;
  - a repo with an unpushed commit;
  - a repo with no remote;
  - a repo with no commits at all;
  - a non-git folder named with spaces (`My Folder`);
  - a loose file `notes.md`;
  - `app/.env.local`.

  It also adds an unknown dot-folder `~/.weird`. It asserts exit code 1, a `RED` line for each problem case, `OK` for the clean repo, and no crash.
- [ ] Step 2: Run it. Expect a fail.
- [ ] Step 3: Implement the checks from spec item G and the scan scope ([Claude's call]). Seed `wipe-check.safe` from this laptop's current `ls -A ~` output, marking each entry `github|1password|icloud|app-sync|disposable`, with `_backups` and `.claude/projects/*/*.jsonl` reported as `LOST`. The private repo is checked like any other repo.
- [ ] Step 4: Run `bash tests/test-wipe-check.sh` and expect a pass. Then run `./wipe-check.sh` on this laptop: it should exit 1 and list the repos with unpushed work, the folders not in git, `lacie-repos-survey.md` and the six `.env` files.
- [ ] Step 5: Commit: `feat: pre-wipe check`.

### Task 11: Secrets into 1Password

**Files:** six projects' `.envrc` files; App Store Connect key item.

- [ ] Step 1: Check `op whoami --account my.1password.com`. If it isn't signed in, run `op signin --account my.1password.com`, which shows a 1Password prompt for Greg. If that isn't answered within 2 minutes, stop this task, record "secrets migration pending Greg's unlock" in the final report, and continue with Task 12.
- [ ] Step 2: For each `.env` file:
  1. Create a 1Password Secure Note item, `env/<project>`, in the Private vault, with one field per variable (`op item create --category "Secure Note" --vault Private --title "env/<project>" 'KEY[password]=value'…`).
  2. Write `use_op_env "op://Private/env/<project>"` to the project's `.envrc`.
  3. Run `direnv allow`.
  4. Check that `direnv exec <project> env` contains every key with the same value.
  5. Rename the old file to `.env.local.migrated`. Greg deletes these after checking; nothing is deleted automatically.
- [ ] Step 3: Store `~/.appstoreconnect/private_keys/*.p8` and `issuer_id` as a Document item and a field. Check that `dotfiles-private/bin/asc-key` writes back a byte-identical file to a temp folder.
- [ ] Step 4: Commit the `.envrc` files only in projects whose `.gitignore` doesn't already ignore `.envrc` (no values, only references). Don't push.

### Task 12: Bootstrap, checklist and docs

**Files:**
- Create: `bootstrap.sh`, `docs/new-machine.md`
- Modify: `README.md`, `CLAUDE.md`

- [ ] Step 1: `bootstrap.sh` (served as `https://raw.githubusercontent.com/gregmundy/dotfiles/main/bootstrap.sh`):
  1. Download `https://codeload.github.com/gregmundy/dotfiles/tar.gz/refs/heads/main` to `~/Development/dotfiles` using `curl`, with no git.
  2. Run `./setup.sh "$@"`.
  3. After setup, once git exists, run `git init` with the remote, fetch, and `git reset --soft origin/main` so the folder becomes a real checkout.

  Refuse to overwrite an existing checkout.
- [ ] Step 2: Write `docs/new-machine.md` with the ordered checklist from spec item H, including the Chrome profile steps. Update the README: the bootstrap one-liner as the first step, plus `wipe-check.sh`, `tests/vm.sh`, the Apple phase, and the removal of Raycast and Rectangle from the tables. Update the `CLAUDE.md` installer ranges and the new libraries.
- [ ] Step 3: Verify the bootstrap in Task 13's VM test.
- [ ] Step 4: Commit: `docs: bootstrap, new-machine checklist, README`.

### Task 13: VM harness, settings comparison tool, tap fix, and acceptance

**Files:**
- Create: `tests/vm.sh`, `docs/testing.md`, `tools/settings-diff.sh`
- Modify (other repo): `~/Development/homebrew-tap/Casks/llamactl.rb`, `llamavm.rb`

- [ ] Step 1: Write `tests/vm.sh` with the subcommands `install base new ssh push test gui baseline destroy clean` from spec item J1. Pin `TART_VERSION=2.41.1` and `IMAGE=ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2`. Keep its state in `~/.cache/dotfiles-vm/`: the Tart app, the key, and the current VM's IP. Before SSH, check local network access by connecting to the gateway port 22/80 with `nc`; on "No route to host," print the Local Network fix from J3. `test` uses `zsh -l -c`, tracks the run by its process ID, and compares skipped items against `tests/vm-expected-skips.txt`, which lists the two App Store apps and Xcode (no 1Password in the VM).
- [ ] Step 2: Write `docs/testing.md` (spec J2 and J3) and `tools/settings-diff.sh`, which ports `$CLAUDE_JOB_DIR/tmp/diffdefs.py` logic to `/usr/bin/python3 -I` plus the export script, comparing this Mac against `tests/vm.sh baseline`.
- [ ] Step 3: Tap fix: replace `postflight do … end` with the form Homebrew 7 asks for, checked against `brew style` and `brew audit --cask` in the tap. Commit in that repo, and don't push.
- [ ] Step 4: Acceptance:
  1. Run `tests/vm.sh install && tests/vm.sh test`. Expect setup to reach "Setup complete", with only expected skips.
  2. Run `./setup.sh --dry-run` on this laptop and expect only intended drift.
  3. Run `bash tests/test-lib.sh && bash tests/test-wipe-check.sh && bash tests/lint-side-effects.sh` and expect them all to pass.
- [ ] Step 5: Commit: `test: VM harness and acceptance`.

### Task 14: Whole-branch review

- [ ] Dispatch one fresh reviewer on the most capable model over `git diff main...ephemeral-laptops` against the spec. Fix confirmed findings, rerun the Task 13 checks, and commit.
