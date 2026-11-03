#!/bin/bash
# First step on a fresh Mac, before git exists:
#
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/gregmundy/dotfiles/main/bootstrap.sh)"
#
# (Run it this way, not `curl | bash`, so setup can ask its questions.)
#
# On a fresh Mac `git` is only a stub that pops up the developer tools
# installer, so this downloads the repo as a tarball, runs ./setup.sh (which
# installs the Command Line Tools without a dialog), and then turns the folder
# into a real git checkout so `git pull` works from then on.
# Arguments are passed to setup.sh (e.g. --dry-run, or installer filters).
set -euo pipefail

REPO_URL="${BOOTSTRAP_REPO_URL:-https://github.com/gregmundy/dotfiles.git}"
TARBALL_URL="${BOOTSTRAP_TARBALL_URL:-https://codeload.github.com/gregmundy/dotfiles/tar.gz/refs/heads/main}"
DIR="${BOOTSTRAP_DIR:-$HOME/Development/dotfiles}"
SETUP="${BOOTSTRAP_SETUP:-./setup.sh}"

if [[ -e "$DIR" ]]; then
  echo "$DIR already exists. Run its ./setup.sh instead (or move it aside first)." >&2
  exit 1
fi

echo "Downloading dotfiles to $DIR..."
mkdir -p "$DIR"
curl -fsSL "$TARBALL_URL" | tar -xz -C "$DIR" --strip-components 1
cd "$DIR"

status=0
# shellcheck disable=SC2086  # SETUP may carry arguments (tests)
$SETUP "$@" || status=$?

# Now that the Command Line Tools exist, make this a git checkout of main.
if [[ ! -d .git ]] && xcode-select -p >/dev/null 2>&1 && git --version >/dev/null 2>&1; then
  git init -q -b main
  git remote add origin "$REPO_URL"
  if git fetch -q origin main; then
    git reset -q origin/main          # keeps the files; index now matches main
    git branch -q --set-upstream-to=origin/main main
    echo "$DIR is now a git checkout of main."
  else
    echo "Couldn't fetch $REPO_URL; $DIR stays a plain folder (git clone it later)." >&2
  fi
fi

exit "$status"
