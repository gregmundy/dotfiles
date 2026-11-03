# Ephemeral laptops: design

Date: 2026-11-03
Status: draft for review
Repo: `gregmundy/dotfiles` (public). A new private companion repo is part of this design.

## Intent

Greg wants every laptop to be disposable. Wiping a Mac should be a clean save followed by a clean restore that gets him back to where he was: his tools, apps, settings, secrets and AI assistants' memory, with no hand-rebuilding and nothing lost that he meant to keep.

`setup.sh` already turns an empty Mac into a working machine, and it does that well. What's missing is everything outside it:

- state that exists only on one laptop;
- a reliable way to know, before wiping, that nothing important is still there;
- a setup run that finishes unattended on a truly fresh Mac. A trial run in a fresh macOS VM failed in six places.

**Why now:** Greg just finished organizing his home folders ([context] Documents is synced through iCloud, code lives in `~/Development`, secrets live in 1Password). That cleanup makes this the right moment to make the machines themselves disposable.

## The principle

Every piece of state belongs in exactly one of five places. A laptop holds nothing else that matters.

| Home | What lives there |
|---|---|
| GitHub | Code, config, docs: the public `dotfiles` and the new private `dotfiles-private` |
| 1Password | Every secret: keys, certificates, `.env` values, API keys |
| iCloud Documents | Files, using the existing Documents layout |
| The app's own sync | Apps that restore themselves after sign-in (Chrome, Slack, Notion, VS Code Settings Sync, …) |
| Nowhere (disposable) | Caches, build output, session transcripts, old backups |

## Goals

1. **Pre-wipe check.** One command reports everything on the laptop that isn't in one of the five places. Greg reads the report, fixes or accepts each item, then wipes.
2. **Unattended restore.** After signing in to iCloud, 1Password and the App Store, `./setup.sh` runs to the end on a fresh Mac without hanging. Anything it can't do becomes a note in a summary at the end, with the command to finish it.
3. **Back where he was:**
   - Claude Code and Codex come back with their settings, global instructions, skills and per-project memory.
   - macOS comes back with Greg's settings, Dock and keyboard shortcuts.
   - Xcode and Unity come back at the versions he works with.
   - Secrets are available on demand.
4. **Documented leftovers.** Whatever can't be automated is on a short new-machine checklist.

## Non-goals

- Live syncing between laptops. Greg chose "back where I was after a wipe," not "move mid-task between machines."
- Backing up unpushed work. If Greg wipes with unpushed commits, that's his call. The check only makes sure he knows.
- Cloning `~/Development`. Greg clones projects one at a time as he needs them; setup clones none.
- Moving the CI runner to the Mac mini. That's later work. This design only moves its documentation off the laptop.
- Trimming the app list. Greg reviewed it and chose to keep everything except Raycast and Rectangle.
- Switching to Nix, chezmoi or Ansible. The README explains why plain shell scripts stay.

## Anti-goals (failure even if it technically works)

- **Setup hanging, or stopping early, on one bad step.** Today a single failed formula, a GUI dialog or a stuck installer stops everything after it. That's the main failure this design removes.
- **Personal data in the public repo.** This includes Claude memory, account names, team or key IDs, vault names and runner details.
- **Secrets on disk outside 1Password** that a wipe would lose.
- **A "trustworthy" dry run that stops being trustworthy.** Every new side effect goes through the existing `run` / `deploy_file` / `defaults_write` helpers, and `tests/lint-side-effects.sh` keeps passing.
- **The uninstaller drifting from setup.** It derives its package lists by grepping installers, so new installs must keep using the greppable helpers.

## Constraints

- **Hardware and OS:** Apple Silicon, macOS 27.x, Homebrew 7.x.
- **Repo conventions:** keep the existing structure and rules in `CLAUDE.md`. Installers are sourced in numeric order, are idempotent, log through `log`, and `return 1` on errors.
- **The repo is public.** Anything personal goes in `dotfiles-private`, which setup clones when available.
- **1Password CLI:** it sees more than one account, so every `op` call must name the account explicitly. Read which account from config, not a hard-coded value in the public repo.
- **Greg's shell aliases** `rm` to `rm -i`. Scripts use `command rm` or `/bin/rm`.

## Decisions Greg made

1. Xcode is installed on every machine, using **xcodes only, at the latest release**. Betas and RCs are added by hand when needed. The App Store isn't used for Xcode.
2. **`mas` stays only for TestFlight and the Developer app.** It's skipped when Greg says he isn't signed in, and when there's no terminal to ask in.
3. **Apple steps run last and can never block** the rest of setup.
4. **Raycast and Rectangle are dropped.** They were already uninstalled from this laptop, with Spotlight given back ⌘Space. Remove them from setup.
5. **Keep every other app and tool setup installs. Add:**
   - Unity Hub and Unity editor 6000.6.2f1 with the iOS module. All six Unity projects use this version; "latest" for Unity means the version the projects use.
   - Blender and Grammarly.
   - `xcodes`, `ffmpeg`, `flyctl`, `actionlint`, `git-filter-repo`.
6. **Claude and Codex settings that aren't personal** go in the public repo. **Memory and skills** go in a new private repo, `dotfiles-private`.
7. **Secrets live in 1Password.** That covers project `.env` values and the App Store Connect API key, and is restored on demand.
8. **The 1Password export in `~/Development/_private`** becomes a 1Password item and leaves disk. **`~/Development/_backups` is disposable.** Greg does both by hand.
9. **The runner's handoff doc** (`~/actions-runner/HANDOFF.md`) moves into `dotfiles-private`. It becomes the guide for setting the runner up on the Mac mini later.
10. **Capture the macOS settings** found by comparing this laptop to a clean macOS install (listed below).
11. **Every question is asked at the start.** In one preflight batch, setup asks for the sudo password, App Store sign-in, git name, email and signing key, and the local settings. Greg can then walk away. The single exception is Xcode's Apple 2FA code, which Apple only requests when the download begins. If nobody enters it within about 10 minutes, setup skips Xcode with a note to run `./setup.sh xcode` later, and doesn't retry (see B4). Setup never waits indefinitely on anything else; any prompt that would come mid-run instead uses the answer given at the start.
12. **A reproducible VM workflow for testing and developing setup is part of the deliverable,** not a side tool. It covers installing Tart, downloading the image, creating, using and resetting VMs, and documenting it all (item J).
13. **Chrome:** turn off the startup profile picker and Chrome's password manager by script after Chrome is installed (item D). Greg cleans up his four leftover blank profiles by hand.

## Work items

### A. Make setup finish on a fresh Mac

These fix what the VM trial hit, plus the structural problem behind it.

1. **Bootstrap without git.** On a fresh Mac, `git` is a stub that pops up the developer tools installer, so the README's `git clone` can't be step one. Provide a one-line bootstrap, for example `curl … | bash`, that downloads a tarball of the repo and runs `setup.sh`. Once git exists, setup must leave a real git checkout in place, so `git pull` works later.
2. **Install Command Line Tools without a click.** Use `softwareupdate` with the `installondemand` marker file; this worked in about a minute in the trial. Keep the existing dialog-based path as a fallback, with a time limit.
3. **Give every external install a time limit.** Add a helper in `lib/run.sh` that runs a command with a timeout. macOS has no `timeout` command, so implement it in shell or perl. Use it for every `brew install`, every cask, `mas`, `xcodes`, the vendor `curl | sh` installers and Unity Hub. Time limits are the builder's call, set per kind of install; Xcode and Unity editors need long ones.
4. **Turn failures into notes.** A failed or timed-out formula, cask or vendor install records a deferred note through the existing `ui_defer_note`, and setup continues. The end-of-run summary lists every skipped item with the command to retry it, such as `./setup.sh cad`. Real bugs in setup's own logic still abort, with today's "Setup aborted in …" message.
5. **Fix specific failures from the trial:**
   - Replace `tldr`, which Homebrew disabled on 2025-10-24, with `tlrc`.
   - Docker's "start at login" step uses AppleScript to control System Events, which needs a permission click and aborted the whole run. Replace it with a method that needs no permission, or make it non-fatal with a note. Builder's choice.
   - `have_brew` only checks `PATH`. It must also look for `/opt/homebrew/bin/brew` and load its shell environment, so a shell without Homebrew on its `PATH` doesn't reinstall Homebrew.
   - Autodesk Fusion's installer hung twice in the VM at 0% CPU. With item 3 in place this becomes a note. Don't special-case it.
6. **Fix Xcode selection in `20-xcode.sh`.** It picks the newest Xcode by sorting file names, so a plain `Xcode.app` always loses to any `Xcode-<version>.app`, whatever the versions. Choose by actual version, for example with `xcodes select` or by reading each app's version.
7. **Reconcile `.zshrc` drift.** The live `~/.zshrc` lazy-loads nvm and sources `~/.unity/env` (the Unity command-line tool). The repo's version loads nvm through the Oh My Zsh plugin. Bring whatever works into the repo; the Unity line should only run when the file exists.
8. **Fold in packages installed outside setup.** These are covered by decision 5.
9. **1Password comes first** [Claude's call]. Right after the Command Line Tools and Homebrew, setup installs the `1password` and `1password-cli` casks (moved out of `45-ssh-config.sh`) and opens 1Password with one note: "sign in and turn on Settings → Developer → Integrate with 1Password CLI." It doesn't wait; the rest of the run continues while Greg does that. The steps that need `op` (Xcode at the end, and later the `.env` and key restores) check `op` when they reach it, and skip with a note if it still isn't ready.
10. **Local settings file** [Claude's call]. Values that are personal but not secret, such as which 1Password account to use and the 1Password item that holds the Apple ID, live in `~/.config/dotfiles/local.env`. Setup creates this file by asking at the start, the same way it already creates `~/.gitconfig.local`. It's never committed. When `dotfiles-private` is cloned, its installer may supply defaults for this file, but the first run must not depend on the private repo.

### B. Apple: Xcode and the App Store

1. **A new final phase** of setup, numbered after the language runtimes, holds every Apple step. Today's `20-xcode.sh`, `25-mas.sh` and `26-apple-dev.sh` move there. Make sure nothing earlier needs full Xcode; today nothing does, since Homebrew only needs the Command Line Tools.
2. **Xcode through xcodes:**
   - Install the latest release.
   - Read the Apple ID and password from 1Password with `op`. If `op` isn't signed in, skip with a note.
   - Apple will still ask for a 2FA code once. That's acceptable when there's a terminal; with no terminal, skip with a note.
   - Use `aria2` (already installed) for faster downloads.
   - Then select the newest version, accept the license, run first launch, and download the iOS platform. The last three already happen today.
   - Fallback when Apple's sign-in breaks: the note tells Greg to download the `.xip` file in a browser and run `xcodes install --path`.
3. **`mas`, for TestFlight and Developer only:**
   - Run it only if Greg confirmed he's signed in to the App Store and there's a terminal.
   - Run it under a time limit. In the trial it hung 58 minutes when not signed in.
   - Keep today's receipt and signature checks and the fallback of opening the App Store.
4. **Apple's sign-in can lock an account** after repeated failed attempts. Don't retry xcodes authentication automatically.

### C. Unity, Blender and other additions

1. **Unity Hub** as a cask. The editor version and modules live in one small file in the repo, for example a line `6000.6.2f1 ios`. Install the editor with Unity Hub's headless command line, under a long time limit; a failure becomes a note.
2. **Changing Unity versions** is a one-line edit to that file.
3. **Other additions:** Blender and Grammarly as casks; `xcodes`, `ffmpeg`, `flyctl`, `actionlint` and `git-filter-repo` as formulae. Put them in the installers where they fit by category.
4. **Removals:** delete `40-rectangle.sh` and the Raycast cask line. The uninstaller's lists are derived automatically, so check it no longer mentions them.

### D. macOS settings

Add these to `10-ui-defaults.sh` with `defaults_write`, or to a nearby installer for Dock items and keyboard shortcuts. These are the settings Greg changed from a clean macOS 27.2 that setup doesn't apply yet:

| Area | Setting |
|---|---|
| Appearance | Dark mode (`AppleInterfaceStyle = Dark`) |
| Language | English (US) only (`AppleLanguages = [en-US]`). Builder: confirm this is safe to set with a script. |
| Typing | Automatic spell check off (`NSAllowContinuousSpellChecking = false`) |
| Trackpad | Three-finger tap (Look Up) off, in both trackpad domains and the current-host global domain |
| Dock | Pinned apps: Chrome. Pinned folders: two, read from the live Dock when building. Use `dockutil` (add it as a formula) to rebuild the Dock exactly. |
| Dock | Open-app indicators hidden (`show-process-indicators = false`) |
| Dock | Bottom-right hot corner set to Quick Note (`wvous-br-corner = 14`) |
| Finder | Sidebar and preview pane shown (`ShowSidebar`, `ShowPreviewPane`), preview width 480 |
| Desktop | "Click wallpaper to reveal desktop" off (`com.apple.WindowManager HideDesktop` and related keys; builder confirms which keys map to which switch) |
| Screenshots | To the clipboard (`com.apple.screencapture target = clipboard`); screen recordings still to files |
| Keyboard shortcuts | The system shortcuts Greg turned off (the Spaces and Mission Control group in `com.apple.symbolichotkeys`), and Spotlight on ⌘Space (shortcut 64) |
| Siri | Off (`com.apple.assistant.support "Assistant Enabled" = false`) |

**Can't be scripted; goes on the checklist:** iCloud Desktop & Documents, Control Center's layout (macOS rewrites a binary blob), and privacy permissions.

**Chrome settings** (decision 13). Apply these in `50-browsers.sh` right after Chrome is installed, with `defaults_write` on the `com.google.Chrome` domain:

| Setting | Value | Why |
|---|---|---|
| `ProfilePickerOnStartupAvailability` | `1` (off) | Greg doesn't want the "Who's using Chrome?" picker. Chrome opens the last-used profile instead. |
| `PasswordManagerEnabled` | `false` | Greg uses 1Password. This stops Chrome offering to save passwords, in every profile. |

Notes for the builder:
- **These apply as "recommended," not enforced,** because the Mac isn't managed by a device-management system. That's acceptable: they're defaults Greg wants, not locks. Verify both appear in `chrome://policy` after setup.
- **Company-managed profiles may override them.** That applies to the hcsciences.com and meetsteve.ai profiles. If one does, note it in the checklist; don't work around it.
- **Leave profile creation enabled.** Greg's company Google accounts need their own profiles.
- **The uninstaller's settings tier** greps only `10-ui-defaults.sh`. Either apply these from there (after a check that Chrome is installed), or extend the uninstaller's grep to include `50-browsers.sh`. Builder's choice.

**Keep the comparison tool.** Add a script, for example `tools/settings-diff.sh`, that exports every settings domain from this Mac and compares it with an export from a clean machine, skipping noise. Greg can rerun it to find new settings worth capturing. The clean export comes from a VM (item J).

### E. Claude Code and Codex

**Public repo, deployed by setup:**
- `~/.claude/settings.json`. This already works; keep the merge behavior.
- `~/.claude/CLAUDE.md`, Greg's global instructions. These contain only preferences, so they're fine in public.
- The parts of `~/.codex/config.toml` Greg chooses: model, reasoning effort, service tier and enabled plugins. The app writes local file paths into other keys, so merge only Greg's keys and never copy the whole file.

**`dotfiles-private`:**
- **Claude memory:** every `~/.claude/projects/<project>/memory/` folder, about 130 files across 25 projects.
  - Restore by **linking** each memory folder to its counterpart in the private repo rather than copying it. Claude writes new memories straight into the repo's working copy, and the pre-wipe check sees them as uncommitted changes.
  - Setup creates the links even when the project isn't cloned.
  - **Builder must verify** that Claude Code reads and writes a memory folder that's a symlink. If it doesn't, fall back to copying, with a sync-back step in the pre-wipe check.
- **Claude skills:** `~/.claude/skills/`, about 4.5 MB.
- **Codex memories:** `~/.codex/memories/`. Builder verifies whether Codex keeps memory there or in `memories_1.sqlite`. If it's the database, leave it out and note why.
- **Disposable, never saved:** session transcripts, `history.jsonl`, caches, file history, telemetry, and Codex's sessions, logs and other databases.
- **Logins aren't saved.** Claude and Codex are signed in again by hand (checklist).

**How setup gets the private repo:** after `gh` is installed and signed in, setup clones `dotfiles-private` to `~/Development/dotfiles-private` and runs its own small installer. If `gh` isn't signed in, skip with a note: "run `gh auth login`, then `./setup.sh private`". The public repo mustn't break or warn loudly for anyone else who forks it without a private repo.

### F. Secrets

1. **Project `.env` files.** Six files that git ignores exist today (hcsciences.com, smsstories, printforge, cirrus, gregmundy.com, elevated-u-prototype). Their values move into 1Password, and each project gets an `.envrc` that direnv runs on `cd`, loading the values with `op`. direnv is already installed. Builder's choices: whether the `.envrc` itself is committed to each project (it holds only 1Password references, no values), and the naming scheme for items. Migrating each project is part of this work, but the pattern matters more than finishing all six in one go.
2. **App Store Connect API key** (`~/.appstoreconnect/private_keys/*.p8`). It moves into 1Password, and a small command in the private repo writes it back to disk on demand for local builds.
3. **Apple signing certificate:** it's in the login keychain and already stored in 1Password. Re-importing it after a wipe goes on the checklist.
4. **`_private` 1Password export:** a manual step for Greg. It's listed on the checklist so the pre-wipe check stops flagging it.

### G. Pre-wipe check (`./wipe-check.sh`)

A read-only report. It never pushes, moves or deletes anything. Each line is green or red with a short reason, and it exits non-zero if anything is red.

| Checks | Red when |
|---|---|
| Every folder under `~/Development` | It's not a git repo; has no remote; has uncommitted changes; has commits not pushed to any remote; or has stashes |
| `dotfiles-private` | It has uncommitted or unpushed changes (this is how new Claude memories get caught) |
| Files that look like secrets: `.env*`, `.envrc` holding real values (not 1Password references), `*.p8`, `*.p12`, `*.pem`, `id_*` keys, outside node_modules and similar | It finds one. Look in `~/Development` and the home folder's top level and dot-folders. |
| The home folder | It has folders not on a known-safe list. The list lives in the repo and is easy to edit. |
| Known disposable folders (`_backups`, Claude transcripts) | Never red; reported as "will be lost, OK" so Greg sees them. |

An optional `--quick` flag skips the slow parts. Builder's choice whether to add it.

**Scope of the home-folder scan** [Claude's call]:
- **Included:** top-level folders and dot-folders in `~`, plus any loose file in `~/Development`. For example, `lacie-repos-survey.md` is flagged today.
- **Excluded:** `~/Library`. App data there is either disposable or restored by the app's own sync. Secrets that apps keep there are covered by the secret-file scan and the checklist.
- **Known-safe list:** seed it from this laptop's current home folder, mark each entry with which of the five places covers it (for example `.nvm` is disposable and `.ssh` is 1Password), and have Greg review it once. Anything new that appears later turns red until it's added.

### H. New-machine checklist (`docs/new-machine.md` in the public repo)

The manual steps, in order:
1. Sign in to iCloud, 1Password, and the App Store.
2. Run the bootstrap command.
3. Sign in to `gh` and rerun setup's private step.
4. Sign in to Claude, Codex, Slack, Linear, Notion and other apps.
   - In Chrome, sign in once to each of the three profiles: personal, plus one per company account. Bookmarks, extensions and settings come back through Google's sync.
   - When Chrome offers to "continue in a new profile" for a company account that already has one, pick the existing profile. Otherwise blank duplicate profiles pile up.
5. Grant privacy permissions: Accessibility, Screen Recording, Full Disk Access.
6. Turn on iCloud Desktop & Documents.
7. Turn on VS Code Settings Sync.
8. Import the Apple signing certificate from 1Password.
9. Turn on the 1Password SSH agent.

No personal values go in this public file.

### I. Runner docs

Move `~/actions-runner/HANDOFF.md` into `dotfiles-private` as `docs/runner.md`, unchanged apart from a short note that the Mac mini is the target. The laptop copy can stay as is. Setting up the Mac mini is out of scope.

### J. VM test and development environment

Greg wants a reproducible way to download, install and use a macOS VM, both for testing setup and for developing it. Anyone (Greg, or an agent) should be able to start from a Mac with nothing installed and get a working test VM by following one document and running one script.

**J1. `tests/vm.sh`:** one script with subcommands. The names are the builder's choice; these are the jobs it must do.

| Job | What it does |
|---|---|
| `install` | Installs Tart. Today that means downloading the pinned Tart release from GitHub and checking it against the published checksum and Apple notarization (`spctl`), because Tart's Homebrew tap is broken under Homebrew 7 (cirruslabs/homebrew-cli#21). Once the tap is fixed, switch to Homebrew; the script should make that a one-line change. |
| `base` | Downloads the pinned macOS image and keeps an untouched copy (`clean-mac`) that is never booted. The image name and tag (today `ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2`) live in one variable. Moving to a new macOS is a one-line change. |
| `new` | Makes a throwaway clone of the base copy and gives it a larger disk (about 100 GB) and 8 GB of memory. Boots it headless, waits for SSH, and installs a throwaway SSH key (the image's login is `admin`/`admin`). |
| `ssh` | Opens a shell in the VM, or runs one command there. Uses only the throwaway key and none of Greg's SSH config or 1Password agent. |
| `push` | Copies the current working tree, including uncommitted changes, into the VM. |
| `test` | `new` + `push` + run setup unattended with a placeholder git identity. Streams or saves the log, prints the end-of-run summary, and exits non-zero if setup aborted or skipped anything not on the expected-skips list. |
| `gui` | Opens the VM with a window, for clicking through something by hand. |
| `baseline` | Exports every settings domain from a fresh clone of `clean-mac`, as input for item D's comparison script. |
| `destroy` / `clean` | Deletes throwaway VMs, and optionally the image cache, which takes about 35 GB. `clean-mac` is kept unless explicitly asked. |

**J2. `docs/testing.md`:** the how-to. It covers:
- What it needs: about 100 GB free, at least 16 GB of memory, and macOS 15 or later on the host.
- The commands for each job above.
- Typical loops: "change an installer, then `vm.sh test`"; "poke around a fresh Mac, then `vm.sh new` and `vm.sh ssh`".
- What a VM can't test. **The Mac App Store doesn't work in macOS VMs**, so the `mas` steps always skip there. Real Apple ID sign-in only works in VMs created from a macOS 15+ image.
- Apple's license allows at most 2 macOS VMs running at once.

**J3. Gotchas from the trial to handle in the script and document in J2:**
- **The image has no Tart guest agent,** so `tart exec` doesn't work. Use SSH.
- **No route to host.** If every local address fails with "No route to host" while the internet works, the process running the script has lost macOS's Local Network permission. This happened to Claude Code after it updated itself. The fix is to turn the app off and on under System Settings → Privacy & Security → Local Network. The script should detect this and print that fix rather than time out.
- **Don't match processes by script name from a remote shell.** `pkill -f setup.sh` inside `ssh vm '…setup.sh…'` kills the remote shell itself. Track the setup run by its process ID.
- **Run setup from a login shell in the VM** (`zsh -l -c ./setup.sh`), so Homebrew's `PATH` is loaded the way a new Terminal window would load it.
- **The image's Gatekeeper and settings differ from a retail Mac.** Gatekeeper is disabled, there's no Apple ID, auto-login is on, sleep and the screensaver are off, and sudo needs no password. Results that depend on these, such as permission prompts and App Store behavior, need a real Mac.

**J4. Acceptance test for item A.** The steps are:
1. Clone a clean macOS image.
2. Copy the working tree in.
3. Run setup unattended with a placeholder git identity.
4. Report the summary of skipped items, then throw the VM away.
1. Clone a clean macOS image.
2. Copy the working tree in.
3. Run setup unattended with a placeholder git identity.
4. Report the summary of skipped items, then throw the VM away.

**Use it as the acceptance test for item A.** On a fresh VM, setup must reach the end, and the only skipped items may be the App Store apps (which a VM can't install) and anything listed as an expected skip.

The trial used:
- **Tart 2.41.1 from its GitHub release.** Tart's Homebrew tap is broken under Homebrew 7 (cirruslabs/homebrew-cli#21).
- **The image `ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2`**, with user `admin`/`admin`, SSH and passwordless sudo.

Two harness gotchas:
- The image has no guest agent, so use SSH with a throwaway key.
- A clean image is also where item D's settings comparison gets its baseline.

### K. Greg's own Homebrew tap

In `gregmundy/homebrew-tap`, the `llamactl` and `llamavm` casks use `postflight`, which Homebrew has deprecated. Homebrew will eventually turn that into an error, the way it already did for Tart's tap, and setup would then fail on them. Move them to the replacement Homebrew suggests.

## Left to the builder

- Time-limit values.
- How the timeout helper is implemented.
- How `setup.sh` numbers or groups the final Apple phase.
- The bootstrap URL and how it's served.
- Item naming in 1Password.
- The details of the `.envrc` pattern.
- How the settings comparison filters noise.
- The format of the wipe check's known-safe list.
- Whether Docker's login item uses a no-permission method or becomes a note.
- Anything marked "builder verifies" above. When a verification fails, use the stated fallback.

## Trial findings (fresh macOS 27.2 VM, 2026-11-03)

| # | What happened | Where in this design |
|---|---|---|
| 1 | `git clone` on a fresh Mac pops up the developer tools installer | A1 |
| 2 | The Command Line Tools step waited forever for a dialog click; `softwareupdate` installed them headlessly in about 1 minute | A2 |
| 3 | `tldr` is gone from Homebrew, and that one failure aborted all of setup | A4, A5 |
| 4 | `mas install` hung for 58 minutes when not signed in | B3, A3 |
| 5 | Autodesk Fusion's installer hung twice (0% CPU) | A3 |
| 6 | Docker's AppleScript login-item step timed out on a permission prompt and aborted setup | A5 |
| 7 | A shell without Homebrew on its `PATH` made setup reinstall Homebrew | A5 |
| 8 | Xcode selection by file name picks the wrong Xcode (seen on this laptop: 27.1 RC selected while 27.2 is installed) | A6 |

| 9 | VS Code's `code --list-extensions` hung (0% CPU, no Electron child process) right after VS Code was first installed. It may be VM-specific (no one had ever opened VS Code); A3's time limits cover it either way. Its `code --install-extension` calls hung the same way; when one was stopped, the failure aborted all of setup (`76-vscode-config`), so extension installs need A4's failure-to-note handling too | A3, A4 |

| 10 | Erlang (`90-elixir`) failed to build on a fresh Mac. `brew install openssl` now installs OpenSSL 4, but the asdf Erlang plugin passes `--with-ssl=/opt/homebrew/opt/openssl@3`. It also adds an ODBC flag for `unixodbc`, which isn't installed. Greg's laptop only works because OpenSSL 3 is left over from earlier. Fix: install `openssl@3` explicitly (or point the Erlang build at whichever OpenSSL is installed), and either install `unixodbc` or build without ODBC | A5 |

With those worked around by hand, every one of the 43 installers was exercised. Apart from the rows above, they all installed cleanly. That includes API tools, Claude config, database clients, mobile tools, and the Node, Python, Go, Rust, Java and OpenTofu runtimes, which finished in about 3 minutes. Two things never completed in the trial: the VS Code extension installs (row 9) and Erlang/Elixir (row 10). The acceptance test (J4) should confirm both once they're fixed.
