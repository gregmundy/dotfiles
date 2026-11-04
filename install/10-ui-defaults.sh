#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/bootstrap.sh"

log "Applying macOS UI defaults..."

# defaults_write reads the current value first, so re-runs (and dry runs)
# only touch keys that actually differ.
BEFORE="$_UI_COUNT_INSTALLED"

# Dock
defaults_write com.apple.dock tilesize -int 36
defaults_write com.apple.dock magnification -bool true          # hover zoom
defaults_write com.apple.dock largesize -int 54
defaults_write com.apple.dock autohide -bool true
defaults_write com.apple.dock orientation -string bottom
defaults_write com.apple.dock minimize-to-application -bool true
defaults_write com.apple.dock mru-spaces -bool false            # don't reorder Spaces

# Menu bar
defaults_write NSGlobalDomain _HIHideMenuBar -bool true

# Finder
defaults_write com.apple.finder AppleShowAllFiles -bool true
defaults_write NSGlobalDomain AppleShowAllExtensions -bool false   # hide extensions ("Ghostty", not "Ghostty.app")
defaults_write com.apple.finder FXPreferredViewStyle -string "Nlsv"   # list view
defaults_write com.apple.finder ShowPathbar -bool true
defaults_write com.apple.finder ShowStatusBar -bool true
defaults_write com.apple.finder FXDefaultSearchScope -string "SCcf"   # search current folder

# Keyboard repeat: macOS's own defaults. Earlier versions of this setup forced
# the fastest repeat (KeyRepeat 1, InitialKeyRepeat 15); remove those keys if
# they're still set (takes effect after logging out and back in).
for key in KeyRepeat InitialKeyRepeat; do
  if defaults read NSGlobalDomain "$key" >/dev/null 2>&1; then
    run defaults delete NSGlobalDomain "$key"
  fi
done

# Trackpad: tap to click, three-finger drag
defaults_write com.apple.AppleMultitouchTrackpad Clicking -bool true
defaults_write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -bool true
defaults_write com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag -bool true
defaults_write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadThreeFingerDrag -bool true

# Appearance and typing
defaults_write NSGlobalDomain AppleInterfaceStyle -string Dark
defaults_write NSGlobalDomain NSAllowContinuousSpellChecking -bool false

# Trackpad: three-finger tap (Look Up) off
defaults_write com.apple.AppleMultitouchTrackpad TrackpadThreeFingerTapGesture -int 0
defaults_write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadThreeFingerTapGesture -int 0

# Dock: no open-app dots; bottom-right hot corner = Quick Note
defaults_write com.apple.dock show-process-indicators -bool false
defaults_write com.apple.dock wvous-br-corner -int 14
defaults_write com.apple.dock show-recents -bool false   # no "recent apps" section

# Finder: sidebar and preview pane
defaults_write com.apple.finder ShowSidebar -bool true
defaults_write com.apple.finder ShowPreviewPane -bool true
defaults_write com.apple.finder PreviewPaneWidth -int 480
defaults_write com.apple.finder NewWindowTarget -string PfAF   # new windows open to Recents

# Desktop & Stage Manager (copied from Greg's settings as they differ from a
# clean macOS 27: desktop items hidden, widgets shown, Stage Manager strip
# auto-hidden)
defaults_write com.apple.WindowManager HideDesktop -bool true
defaults_write com.apple.WindowManager AutoHide -bool true
defaults_write com.apple.WindowManager StandardHideWidgets -bool false
defaults_write com.apple.WindowManager StageManagerHideWidgets -bool false
defaults_write com.apple.WindowManager AppWindowGroupingBehavior -int 1    # group windows by application
defaults_write com.apple.WindowManager EnableTiledWindowMargins -bool false # tiled windows have no margins

# Screenshots to the clipboard (screen recordings still go to files)
defaults_write com.apple.screencapture target -string clipboard

# Settings defaults_write can't express (array values, -currentHost, keys
# with spaces). Each is read first so re-runs and dry runs stay quiet.
set_current_host_tap_gesture_off() { defaults -currentHost write -g com.apple.trackpad.threeFingerTapGesture -int 0; }  # dry-run: safe (called via run)
if [[ "$(defaults -currentHost read -g com.apple.trackpad.threeFingerTapGesture 2>/dev/null || true)" != "0" ]]; then
  run set_current_host_tap_gesture_off
fi
set_languages_en_us() { defaults write NSGlobalDomain AppleLanguages -array en-US; }  # dry-run: safe (called via run)
if [[ "$(defaults read NSGlobalDomain AppleLanguages 2>/dev/null | tr -d ' \n')" != '("en-US")' ]]; then
  run set_languages_en_us
fi
disable_siri() { defaults write com.apple.assistant.support "Assistant Enabled" -bool false; }  # dry-run: safe (called via run)
if [[ "$(defaults read com.apple.assistant.support "Assistant Enabled" 2>/dev/null || true)" != "0" ]]; then
  run disable_siri
fi

# Keyboard shortcuts (System Settings → Keyboard → Keyboard Shortcuts).
# IDs are macOS's own: 15-26 Mission Control and Spaces, 60/61 input
# sources, 65 Spotlight's Finder window, 164 Notification Center; 64 is
# Spotlight on Command-Space (on, since Raycast is gone); 79-82 move between
# Spaces.
HOTKEYS_PLIST="${HOME}/Library/Preferences/com.apple.symbolichotkeys.plist"
hotkey_enabled() { /usr/libexec/PlistBuddy -c "Print :AppleSymbolicHotKeys:$1:enabled" "$HOTKEYS_PLIST" 2>/dev/null || echo unset; }
hotkey_set() { # hotkey_set ID true|false
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$1" "{ enabled = $([[ $2 == true ]] && echo 1 || echo 0); }"  # dry-run: safe (called via run)
}
spotlight_hotkey_on() {
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 '{ enabled = 1; value = { parameters = (32, 49, 1048576); type = standard; }; }'  # dry-run: safe (called via run)
}
HOTKEYS_CHANGED=0
for id in 15 16 17 18 19 20 21 22 23 24 25 26 60 61 65 164; do
  case "$(hotkey_enabled "$id")" in false|0) ;; *) run hotkey_set "$id" false; HOTKEYS_CHANGED=1 ;; esac
done
for id in 79 80 81 82; do
  case "$(hotkey_enabled "$id")" in true|1) ;; *) run hotkey_set "$id" true; HOTKEYS_CHANGED=1 ;; esac
done
case "$(hotkey_enabled 64)" in true|1) ;; *) run spotlight_hotkey_on; HOTKEYS_CHANGED=1 ;; esac
if [[ "$HOTKEYS_CHANGED" == "1" ]]; then
  run /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
fi

if [[ "$_UI_COUNT_INSTALLED" -ne "$BEFORE" ]] || { dry_run && [[ "$_UI_COUNT_PLANNED" -gt 0 ]]; }; then
  log "Restarting UI services..."
  run killall Dock || true
  run killall Finder || true
  run killall SystemUIServer || true
  log "NOTE: Keyboard repeat changes take effect after you log out and back in."
fi

log "✓ UI defaults applied"
