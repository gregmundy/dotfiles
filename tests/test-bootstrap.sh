#!/usr/bin/env bash
# Tests for bootstrap.sh using a local tarball and a local bare repo (no network).
#   bash tests/test-bootstrap.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-test.XXXXXX")"
trap '/bin/rm -rf "$T"' EXIT

git -C "$ROOT" archive --format=tar.gz --prefix=dotfiles-main/ -o "$T/main.tgz" HEAD
git clone -q --bare "$ROOT" "$T/remote.git"
git -C "$T/remote.git" branch -f main HEAD >/dev/null 2>&1 || true

export BOOTSTRAP_TARBALL_URL="file://$T/main.tgz"
export BOOTSTRAP_REPO_URL="$T/remote.git"
export BOOTSTRAP_DIR="$T/home/Development/dotfiles"
export BOOTSTRAP_SETUP="echo setup-ran"

fails=0
check() { if eval "$1"; then echo "ok   $2"; else echo "FAIL $2"; fails=$((fails + 1)); fi; }

out="$(bash "$ROOT/bootstrap.sh" node zsh 2>&1)"; rc=$?
check '[[ $rc -eq 0 ]]'                                  "bootstrap succeeds (rc=$rc)"
check '[[ -x "$BOOTSTRAP_DIR/setup.sh" ]]'               "repo files unpacked"
check '[[ "$out" == *"setup-ran node zsh"* ]]'           "runs setup with the given arguments"
check '[[ -d "$BOOTSTRAP_DIR/.git" ]]'                   "becomes a git checkout"
check '[[ -z "$(git -C "$BOOTSTRAP_DIR" status --porcelain)" ]]' "checkout is clean"
check '[[ "$(git -C "$BOOTSTRAP_DIR" remote get-url origin)" == "$T/remote.git" ]]' "origin points at the repo"
check '[[ "$(git -C "$BOOTSTRAP_DIR" rev-parse --abbrev-ref @{u} 2>/dev/null)" == "origin/main" ]]' "tracks origin/main"

out2="$(bash "$ROOT/bootstrap.sh" 2>&1)"; rc2=$?
check '[[ $rc2 -ne 0 && "$out2" == *"already exists"* ]]' "refuses to overwrite an existing checkout"

[[ $fails -eq 0 ]] && echo "all passed" || { echo "--- output:"; echo "$out"; echo "$fails failed"; exit 1; }
