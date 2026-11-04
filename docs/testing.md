# Testing setup

Two layers: fast unit tests that run anywhere, and a full run of `setup.sh` in
a throwaway macOS VM, which is the only honest test of "fresh Mac".

## Fast tests (seconds)

```bash
bash tests/test-lib.sh            # lib/ helpers and installers, with fake commands on PATH and a sandboxed HOME
bash tests/test-lib.sh xcode      # only tests whose name contains "xcode"
bash tests/test-wipe-check.sh     # wipe-check.sh against a throwaway home folder
bash tests/test-bootstrap.sh      # bootstrap.sh with a local tarball and bare repo (no network)
bash tests/lint-side-effects.sh   # every side effect goes through the dry-run helpers
./setup.sh --dry-run              # on your own Mac: lists only real drift
```

## The VM (about an hour for a full run)

`tests/vm.sh` drives [Tart](https://tart.run), which runs macOS VMs with
Apple's Virtualization framework.

**Needs:** Apple Silicon, macOS 15 or later on the host, about 100 GB free
(35 GB image cache + 35 GB base VM + a test VM that grows to ~40 GB during
setup), 16 GB of memory or more (a VM gets 8 GB).

### First time

```bash
tests/vm.sh install   # Tart 2.41.1 from GitHub, checksum and Apple notarization verified
tests/vm.sh base      # downloads the macOS 27.2 image (~35 GB) and keeps an untouched copy, clean-mac
```

Tart is installed to `~/.cache/dotfiles-vm/tart.app`, not Homebrew: the
`cirruslabs/cli` tap is broken under Homebrew 7
([cirruslabs/homebrew-cli#21](https://github.com/cirruslabs/homebrew-cli/issues/21)).
The image (`ghcr.io/cirruslabs/macos-golden-gate-vanilla`, set in `IMAGE` at
the top of `tests/vm.sh`) has a user `admin` with password `admin`, SSH on,
and passwordless sudo.

### Typical loops

```bash
# Change an installer, then run all of setup on a fresh Mac:
tests/vm.sh test                  # new VM + your working tree + unattended setup; exit 1 on unexpected failures
tests/vm.sh report                # re-read the last run's log (~/.cache/dotfiles-vm/last-test.log)

# Watch setup run live, in a window:
tests/vm.sh live                  # fresh VM on screen, ./setup.sh running in its Terminal

# Poke around a fresh Mac:
tests/vm.sh new                   # fresh clone of clean-mac, booted headless, SSH ready
tests/vm.sh ssh                   # shell in it (or: tests/vm.sh ssh 'sw_vers')
tests/vm.sh push                  # copy the working tree (uncommitted changes too) to ~/dotfiles in the VM
tests/vm.sh ssh 'cd dotfiles && zsh -l -c "./setup.sh cli"'
tests/vm.sh gui                   # see it in a window
tests/vm.sh destroy               # throw it away

# Find macOS settings worth capturing:
tests/vm.sh baseline              # once per macOS version: export a clean Mac's settings
tools/settings-diff.sh            # what differs on this Mac (--all for every domain)

# Disk space:
tests/vm.sh clean                 # delete VMs and the image cache, keep clean-mac
tests/vm.sh clean --all           # ... and clean-mac too
```

`tests/vm.sh test` passes when setup reaches "Setup complete", nothing
aborted, and every "failed or timed out" note matches
`tests/vm-expected-skips.txt`. Notes that only mean "do this by hand" (sign in
to 1Password, Xcode skipped without it, App Store apps skipped) aren't
failures.

## What a VM can't tell you

- **The Mac App Store doesn't work in macOS VMs** (Apple doesn't allow it), so
  TestFlight and the Developer app are always skipped there. Apple ID sign-in
  only works in VMs created from a macOS 15+ image.
- **The image isn't a retail Mac:** Gatekeeper is off, there's no Apple ID,
  it logs in automatically, sleep and the screensaver are off, and sudo needs
  no password. Anything that depends on those (permission prompts, App Store
  behavior, first-launch dialogs) still needs a real Mac.
- **Some installers behave differently in a VM:** Autodesk Fusion's installer
  and VS Code's command-line tool hang there (listed in the expected skips).

## Gotchas

- **"No route to host" to the VM while the internet works:** the app running
  the script (your terminal, or Claude Code) has lost macOS's Local Network
  permission, which can happen after the app updates itself. System Settings →
  Privacy & Security → Local Network → turn it off and on, or restart the app.
  `tests/vm.sh` detects this and says so.
- **No `tart exec`:** the image has no Tart guest agent, so everything goes
  over SSH with a throwaway key (`~/.cache/dotfiles-vm/id_ed25519`), never
  your own keys or 1Password agent.
- **Run setup from a login shell in the VM** (`zsh -l -c ./setup.sh`), the way a
  new Terminal window would, so Homebrew's `PATH` is loaded.
- **Don't `pkill -f setup.sh` over SSH:** the remote shell's own command line
  contains "setup.sh", so it kills itself. `tests/vm.sh` tracks the run by PID.
- **Apple allows at most two macOS VMs running at once.**
