#!/usr/bin/env bash
# Throwaway macOS VMs for testing and developing setup.sh (Tart).
# See docs/testing.md.
#
#   tests/vm.sh install     download Tart (pinned, checksum + notarization checked)
#   tests/vm.sh base        download the pinned macOS image; keep an untouched copy
#   tests/vm.sh new         fresh throwaway VM from the base, booted, SSH ready
#   tests/vm.sh ssh [cmd]   shell in the VM, or run one command
#   tests/vm.sh push        copy this working tree (uncommitted changes too) to ~/dotfiles
#   tests/vm.sh test        new + push + run setup unattended; non-zero on unexpected failures
#   tests/vm.sh live        new VM in a window, setup running in its Terminal: watch it live
#   tests/vm.sh gui         show the VM in a window
#   tests/vm.sh baseline    export a clean Mac's settings (for tools/settings-diff.sh)
#   tests/vm.sh destroy     delete the throwaway VM
#   tests/vm.sh clean       destroy, and delete the downloaded image cache (keeps the base)
#   tests/vm.sh clean --all ... and the base VM too
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="${DOTFILES_VM_STATE:-$HOME/.cache/dotfiles-vm}"
TART_VERSION="2.41.1"
IMAGE="ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2"   # macOS 27.2; bump to move on
BASE="clean-mac"
VM="${DOTFILES_VM_NAME:-dotfiles-test}"
KEY="$STATE/id_ed25519"
EXPECTED_SKIPS="$ROOT/tests/vm-expected-skips.txt"
mkdir -p "$STATE"

say()  { printf '\033[1m›\033[0m %s\n' "$*"; }
die()  { printf '\033[31m✗\033[0m %s\n' "$*" >&2; exit 1; }

# Tart: a tart already on PATH, or the copy `install` put in $STATE.
# (Homebrew's cirruslabs tap is broken under Homebrew 7: cirruslabs/homebrew-cli#21.
#  When it's fixed, `brew install cirruslabs/cli/tart` replaces `install`.)
tart_bin() {
  if [[ -x "$STATE/tart.app/Contents/MacOS/tart" ]]; then echo "$STATE/tart.app/Contents/MacOS/tart"
  elif command -v tart >/dev/null 2>&1; then command -v tart
  else die "Tart isn't installed: run tests/vm.sh install"; fi
}
tart() { "$(tart_bin)" "$@"; }

cmd_install() {
  if [[ -x "$STATE/tart.app/Contents/MacOS/tart" ]] && [[ "$(tart --version)" == "$TART_VERSION" ]]; then
    say "Tart $TART_VERSION already installed ($STATE/tart.app)"; return
  fi
  local tmp; tmp="$(mktemp -d)"
  local url="https://github.com/cirruslabs/tart/releases/download/$TART_VERSION"
  say "Downloading Tart $TART_VERSION..."
  curl -fsSL -o "$tmp/tart.tar.gz" "$url/tart.tar.gz"
  curl -fsSL -o "$tmp/sums.txt" "$url/tart_${TART_VERSION}_checksums.txt"
  local want got
  want="$(awk '$2 == "tart.tar.gz" {print $1}' "$tmp/sums.txt")"
  got="$(shasum -a 256 "$tmp/tart.tar.gz" | awk '{print $1}')"
  [[ -n "$want" && "$want" == "$got" ]] || die "checksum mismatch for tart.tar.gz"
  tar -xzf "$tmp/tart.tar.gz" -C "$tmp"
  codesign --verify --deep --strict "$tmp/tart.app" || die "tart.app signature invalid"
  spctl -a -t exec "$tmp/tart.app" 2>/dev/null || die "tart.app is not notarized"
  /bin/rm -rf "$STATE/tart.app"
  mv "$tmp/tart.app" "$STATE/tart.app"
  /bin/rm -rf "$tmp"
  say "Installed Tart $(tart --version) to $STATE/tart.app (checksum and notarization verified)"
}

vm_exists() { tart list --quiet 2>/dev/null | grep -qx "$1" || tart list 2>/dev/null | awk '{print $2}' | grep -qx "$1"; }

cmd_base() {
  if vm_exists "$BASE"; then say "Base VM $BASE already exists"; return; fi
  say "Downloading $IMAGE (about 35 GB the first time)..."
  tart clone "$IMAGE" "$BASE"
  say "Base VM $BASE ready (never booted; tests use clones of it)"
}

# True when this process can reach the default gateway (TCP 53/80/443 or ICMP).
local_network_ok() {
  local gw port out
  gw="$(route -n get default 2>/dev/null | awk '/gateway:/ {print $2}')"
  [[ -n "$gw" ]] || return 0
  for port in 53 80 443; do
    out="$(nc -v -z -G 2 "$gw" "$port" 2>&1)" && return 0
    [[ "$out" == *"No route to host"* ]] || return 0   # refused/timeout = reachable network
  done
  return 1
}

# Boot NAME (headless, or in a window with --gui) if not running, and wait
# for SSH; prints the IP.
boot_and_wait() {
  local name="$1" ip graphics=(--no-graphics)
  [[ "${2:-}" == "--gui" ]] && graphics=()
  if ! tart list 2>/dev/null | awk -v n="$name" '$2 == n && $NF == "running" {f=1} END {exit !f}'; then
    nohup "$(tart_bin)" run "$name" ${graphics[@]+"${graphics[@]}"} > "$STATE/run-$name.log" 2>&1 &
  fi
  ip="$(tart ip "$name" --wait 240)" || die "VM $name didn't get an IP address"
  local _ err
  for _ in $(seq 1 30); do
    if err="$(nc -v -z -G 3 "$ip" 22 2>&1)"; then echo "$ip"; return; fi
    # "No route to host" to the VM *and* to the router means this process has
    # lost macOS's Local Network permission (macOS blocks every local address
    # for it; the internet still works). A VM still booting fails differently.
    if [[ "$err" == *"No route to host"* ]] && ! local_network_ok; then
      die "Can't reach the VM ($ip) or your router: No route to host.
  The app running this script has lost macOS's Local Network permission
  (this can happen after the app updates itself).
  Fix: System Settings → Privacy & Security → Local Network → turn your terminal
  app (or Claude Code) off and on again, or restart it. Then rerun."
    fi
    sleep 5
  done
  die "VM $name ($ip) never opened SSH"
}

ensure_key() { [[ -f "$KEY" ]] || ssh-keygen -q -t ed25519 -N '' -C dotfiles-vm -f "$KEY"; }

# Install the throwaway key into the image's admin account (password "admin").
authorize_key() {
  local ip="$1"
  ensure_key
  ssh_opts=(-F /dev/null -o IdentityAgent=none -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
            -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10 -o ServerAliveInterval=30)
  if ssh "${ssh_opts[@]}" -o BatchMode=yes -i "$KEY" "admin@$ip" true 2>/dev/null; then return; fi
  /usr/bin/expect >/dev/null <<EOF
set timeout 30
spawn ssh-copy-id -f -F /dev/null -o IdentityAgent=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $KEY.pub admin@$ip
expect "assword:" { send "admin\r" }
expect eof
EOF
  ssh "${ssh_opts[@]}" -o BatchMode=yes -i "$KEY" "admin@$ip" true || die "couldn't install the SSH key in the VM"
}

vm_ip() { [[ -f "$STATE/$VM.ip" ]] || die "No VM yet: run tests/vm.sh new"; cat "$STATE/$VM.ip"; }
vssh() {
  local ip; ip="$(vm_ip)"
  ssh -F /dev/null -o IdentityAgent=none -o IdentitiesOnly=yes -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ServerAliveInterval=30 -i "$KEY" "admin@$ip" "$@"
}

cmd_destroy() {
  if vm_exists "$VM"; then
    tart stop "$VM" >/dev/null 2>&1 || true
    tart delete "$VM"
    say "Deleted VM $VM"
  fi
  /bin/rm -f "$STATE/$VM.ip"
}

cmd_new() {
  vm_exists "$BASE" || cmd_base
  cmd_destroy
  say "Cloning $BASE to $VM (100 GB disk, 8 GB memory, 4 CPUs)..."
  tart clone "$BASE" "$VM"
  tart set "$VM" --disk-size 100 --memory 8192 --cpu 4 --display 1920x1200
  local ip; ip="$(boot_and_wait "$VM" "${1:-}")"
  authorize_key "$ip"
  echo "$ip" > "$STATE/$VM.ip"
  say "VM $VM is up at $ip: tests/vm.sh ssh"
}

cmd_ssh() { if [[ $# -eq 0 ]]; then vssh; else vssh "$@"; fi; }

cmd_push() {
  say "Copying the working tree to the VM's ~/dotfiles..."
  (cd "$ROOT" && git ls-files -co --exclude-standard -z | tar --null -T - -czf -) \
    | vssh '/bin/rm -rf ~/dotfiles && mkdir ~/dotfiles && tar -xzf - -C ~/dotfiles'
}

# A fresh VM in a window, with setup running in a Terminal window inside it,
# so you can watch (and answer its first questions) live.
cmd_live() {
  cmd_new --gui
  cmd_push
  vssh 'printf "[user]\n    name = VM Test\n    email = vm-test@example.invalid\n[commit]\n    gpgsign = false\n" > ~/.gitconfig.local
cat > ~/Desktop/run-setup.command <<"CMD"
#!/bin/zsh -l
cd ~/dotfiles
echo "Running ./setup.sh. Answers: Return skips each personal setting; n for the App Store."
./setup.sh
echo; echo "Done. This window stays open."
CMD
chmod +x ~/Desktop/run-setup.command && open ~/Desktop/run-setup.command'
  say "Setup is running in the VM's Terminal window (log in as admin / admin if asked)."
}

cmd_gui() {
  tart stop "$VM" >/dev/null 2>&1 || true
  nohup "$(tart_bin)" run "$VM" > "$STATE/run-$VM.log" 2>&1 &
  say "Opening $VM in a window (login admin / admin)"
}

cmd_test() {
  cmd_new
  cmd_push
  # Placeholder identity so nothing asks; shorter limits so VM-only hangs
  # (Autodesk Fusion's installer, VS Code's CLI) don't take hours.
  vssh 'printf "[user]\n    name = VM Test\n    email = vm-test@example.invalid\n[commit]\n    gpgsign = false\n" > ~/.gitconfig.local'
  say "Running setup in the VM (unattended; this takes about an hour)..."
  vssh "cd ~/dotfiles && DOTFILES_INTERACTIVE=0 DOTFILES_CASK_TIMEOUT=${DOTFILES_CASK_TIMEOUT:-900} \
        DOTFILES_VSCODE_TIMEOUT=${DOTFILES_VSCODE_TIMEOUT:-60} \
        nohup zsh -l -c ./setup.sh > ~/setup.log 2>&1 < /dev/null & echo \$! > /tmp/setup.pid"
  local last=""
  while vssh 'kill -0 $(cat /tmp/setup.pid) 2>/dev/null'; do
    local step; step="$(vssh "grep -aoE '\[[0-9]+/[0-9]+\] [a-z0-9-]+' ~/setup.log | tail -1" 2>/dev/null || true)"
    [[ -n "$step" && "$step" != "$last" ]] && { say "$step"; last="$step"; }
    sleep 30
  done
  local log="$STATE/last-test.log"
  vssh 'cat ~/setup.log' | sed $'s/\x1b\\[[0-9;?]*[A-Za-z]//g' > "$log"
  say "Setup finished; full log: $log"
  report "$log"
}

# Pass/fail from a setup log: an abort, or any "failed or timed out" note not
# matched by tests/vm-expected-skips.txt, fails the test.
report() {
  local log="$1" rc=0 line patterns
  patterns="$(mktemp)"
  grep -vE '^[[:space:]]*(#|$)' "$EXPECTED_SKIPS" > "$patterns" || true
  if grep -q 'Setup aborted' "$log"; then
    grep 'Setup aborted' "$log" | sed 's/^/  /'; rc=1
  fi
  grep -q 'Setup complete' "$log" || { echo "  setup didn't reach 'Setup complete'"; rc=1; }
  while IFS= read -r line; do
    if [[ -s "$patterns" ]] && grep -qEf "$patterns" <<< "$line"; then
      echo "  expected: $line"
    else
      echo "  UNEXPECTED: $line"; rc=1
    fi
  done < <(grep -E 'failed or timed out' "$log" | grep '→' | sed 's/^[[:space:]]*→[[:space:]]*//')
  /bin/rm -f "$patterns"
  if [[ $rc -eq 0 ]]; then say "VM test passed"; else printf '\033[31m✗ VM test failed\033[0m\n'; fi
  return $rc
}

cmd_baseline() {
  vm_exists "$BASE" || cmd_base
  local bvm="$VM-baseline" ip
  VM="$bvm" cmd_destroy
  tart clone "$BASE" "$bvm"
  ip="$(boot_and_wait "$bvm")"
  authorize_key "$ip"
  echo "$ip" > "$STATE/$bvm.ip"
  /bin/rm -rf "$STATE/baseline"
  VM="$bvm" vssh 'sh -s /tmp/defs >/dev/null && cd /tmp && tar -czf - defs' < "$ROOT/tools/export-defaults.sh" \
    | tar -xzf - -C "$STATE"
  mv "$STATE/defs" "$STATE/baseline"
  VM="$bvm" cmd_destroy
  say "Clean-Mac settings saved to $STATE/baseline (macOS $(basename "$IMAGE" | cut -d: -f2)); now: tools/settings-diff.sh"
}

cmd_clean() {
  cmd_destroy
  VM="$VM-baseline" cmd_destroy
  if tart list 2>/dev/null | awk '$1 == "OCI" {print $2}' | grep -q .; then
    tart list 2>/dev/null | awk '$1 == "OCI" {print $2}' | while read -r oci; do tart delete "$oci" || true; done
    say "Deleted the downloaded image cache"
  fi
  if [[ "${1:-}" == "--all" ]] && vm_exists "$BASE"; then tart delete "$BASE"; say "Deleted the base VM $BASE"; fi
}

case "${1:-help}" in
  install)  cmd_install ;;
  base)     cmd_base ;;
  new)      cmd_new ;;
  ssh)      shift; ensure_key; cmd_ssh "$@" ;;
  push)     cmd_push ;;
  test)     cmd_test ;;
  live)     cmd_live ;;
  gui)      cmd_gui ;;
  baseline) cmd_baseline ;;
  destroy)  cmd_destroy ;;
  clean)    shift; cmd_clean "${1:-}" ;;
  report)   report "${2:-$STATE/last-test.log}" ;;
  *)        sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
