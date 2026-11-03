#!/usr/bin/env bash
# Which macOS settings on this Mac differ from a clean install? Compares this
# Mac against a clean VM's export, so you can decide what to add to
# install/10-ui-defaults.sh.
#
#   tests/vm.sh baseline          # once per macOS version: export a clean Mac
#   tools/settings-diff.sh        # settings people choose (Dock, Finder, keyboard, ...)
#   tools/settings-diff.sh --all  # every Apple settings domain
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASELINE="${DOTFILES_SETTINGS_BASELINE:-${DOTFILES_VM_STATE:-$HOME/.cache/dotfiles-vm}/baseline}"
[[ -d "$BASELINE/user" ]] || { echo "No clean baseline at $BASELINE. Run: tests/vm.sh baseline" >&2; exit 1; }
MINE="$(mktemp -d)"
trap '/bin/rm -rf "$MINE"' EXIT
"$ROOT/tools/export-defaults.sh" "$MINE" >/dev/null
/usr/bin/python3 -I "$ROOT/tools/settings-diff.py" "$MINE" "$BASELINE" "$@"
