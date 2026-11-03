#!/bin/sh
# Export every user settings domain (and the -currentHost ones) as XML plists
# into DIR/user and DIR/host. Used by tools/settings-diff.sh on this Mac and,
# over ssh, inside a clean VM (tests/vm.sh baseline). POSIX sh on purpose.
#   tools/export-defaults.sh DIR
out="$1"; mkdir -p "$out/user" "$out/host"
defaults export -g "$out/user/NSGlobalDomain.plist" 2>/dev/null
defaults -currentHost export -g "$out/host/NSGlobalDomain.plist" 2>/dev/null
defaults domains | tr ',' '\n' | sed 's/^ *//' | while read -r d; do
  [ -n "$d" ] && defaults export "$d" "$out/user/$d.plist" 2>/dev/null
done
defaults -currentHost domains | tr ',' '\n' | sed 's/^ *//' | while read -r d; do
  [ -n "$d" ] && defaults -currentHost export "$d" "$out/host/$d.plist" 2>/dev/null
done
echo "exported $(ls "$out/user" | wc -l | tr -d ' ') user and $(ls "$out/host" | wc -l | tr -d ' ') host domains to $out"
