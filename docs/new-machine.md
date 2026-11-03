# New machine checklist

What it takes to get from a wiped Mac back to a working one. `setup.sh` does
almost everything; this is the part it can't do for you, in order.

## Before you wipe

1. Run `~/Development/dotfiles/wipe-check.sh`. Everything it lists in red
   would be lost: push the repos, move secrets to 1Password, file or delete
   the rest, or decide to let it go. Commit and push `dotfiles-private` (it
   picks up new Claude memories).
2. Make sure 1Password, iCloud and GitHub are reachable from your phone, in
   case you need a 2FA code during setup.

## After the wipe

1. **Sign in to iCloud** in the macOS setup screens. Turn on *Desktop & Documents
   Folders* (System Settings → Apple Account → iCloud → iCloud Drive).
2. **Sign in to the App Store** (App Store.app → Sign In). TestFlight and
   Apple's Developer app install from there.
3. **Run the bootstrap** in Terminal:

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/gregmundy/dotfiles/main/bootstrap.sh)"
   ```

   Setup asks its questions in the first minute (password, git name and
   email, personal settings, App Store sign-in) and then runs on its own.
4. **Sign in to 1Password** when it opens, and turn on *Settings → Developer →
   Integrate with 1Password CLI* and *Use the SSH Agent*. Setup keeps going
   while you do this.
5. **Enter the Apple 2FA code** when the Xcode step asks (near the end; you
   have 10 minutes). If you miss it, run `./setup.sh xcode` later.
6. **Sign in to GitHub**: `gh auth login`, then `./setup.sh private` to
   restore Claude memory and personal settings from `dotfiles-private`.
7. **Open Unity Hub once** (accept the license, sign in), then
   `./setup.sh unity` to install the Unity editor. Hub's headless installer
   won't start until it has been opened.
8. **Read the summary** at the end of setup: anything skipped is listed with
   the command to retry it.

## Sign-ins and settings no script can do

- **Chrome:** sign in once to each profile (personal, plus one per work
  Google account). Bookmarks, extensions and settings come back through
  Google's sync. When Chrome offers to "continue in a new profile" for a work
  account that already has one, pick the existing profile; otherwise blank
  duplicates pile up.
- **Apps:** Claude, Codex, ChatGPT, Slack, Linear, Notion, Todoist, Obsidian,
  Figma, Spotify, Discord, Zoom, Docker, Tailscale, ProtonVPN, Unity Hub,
  Autodesk Fusion (`ngrok config add-authtoken` for ngrok).
- **Command-line logins:** `claude` and `codex` (first run), `fly auth login`,
  `supabase login`, `vercel login`, `docker login` as needed.
- **VS Code:** turn on Settings Sync (Accounts menu → Backup and Sync Settings).
- **Privacy permissions** (System Settings → Privacy & Security), which Apple
  doesn't let scripts grant: Accessibility, Screen Recording and Full Disk
  Access for the apps that ask (Ghostty, Claude, Codex, Docker, Zoom).
- **Apple signing certificate:** import it from 1Password (the signing files
  are Document items there; dotfiles-private's docs say which vault) into the login keychain, by
  double-clicking the .p12.
- **App Store Connect API key:** `~/Development/dotfiles-private/bin/asc-key`
  when a project needs it on disk.
- **Project secrets** load by themselves: `cd` into a project and direnv reads
  them from 1Password (`direnv allow` the first time).
- **Control Center layout** (which icons show in the menu bar): set by hand;
  macOS stores it in a form scripts can't safely write.

## Testing setup without wiping

See [testing.md](testing.md): `tests/vm.sh test` runs the whole setup in a
throwaway macOS VM.
