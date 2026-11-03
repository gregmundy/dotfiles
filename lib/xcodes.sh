#!/usr/bin/env bash
set -euo pipefail

xcodes_ensure() {
  brew_ensure
  brew_install_formula xcodes
}

# Print the path of the newest Xcode in DIR (default /Applications), judged by
# each app's CFBundleShortVersionString, not its file name: a plain Xcode.app
# from the App Store can be newer than any Xcode-<version>.app from xcodes.
# Prints nothing when there is none.
#   xcode_newest_app [DIR]
xcode_newest_app() {
  local dir="${1:-/Applications}" app ver
  for app in "$dir"/Xcode.app "$dir"/Xcode-*.app; do
    [[ -d "$app" ]] || continue
    ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)"
    [[ -n "$ver" ]] || continue
    printf '%s\t%s\n' "$ver" "$app"
  done | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1 | cut -f2-
  return 0
}

xcodes_select_latest_installed() {
  local latest_app
  latest_app="$(xcode_newest_app)"

  if [[ -z "${latest_app:-}" ]]; then
    echo "ERROR: No Xcode app found in /Applications after install." >&2
    return 1
  fi

  sudo xcode-select --switch "${latest_app}/Contents/Developer"
  sudo xcodebuild -runFirstLaunch || true
  sudo xcodebuild -license accept || true
}
