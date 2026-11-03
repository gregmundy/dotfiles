#!/usr/bin/env bash
# Tests for wipe-check.sh against a throwaway home folder.
#   bash tests/test-wipe-check.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/wipe-check-test.XXXXXX")"
trap '/bin/rm -rf "$T"' EXIT

H="$T/home"; D="$H/Development"; mkdir -p "$D"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
g() { git -C "$1" "${@:2}" >/dev/null 2>&1; }

repo_with_remote() { # repo_with_remote NAME
  git init -q --bare "$T/remotes/$1.git"
  git init -q -b main "$D/$1"; echo hi > "$D/$1/README"; g "$D/$1" add -A; g "$D/$1" commit -m init
  g "$D/$1" remote add origin "$T/remotes/$1.git"; g "$D/$1" push -u origin main
}

repo_with_remote clean
repo_with_remote dirty;    echo change >> "$D/dirty/README"
repo_with_remote unpushed; echo more > "$D/unpushed/x"; g "$D/unpushed" add -A; g "$D/unpushed" commit -m more
repo_with_remote stashed;  echo s >> "$D/stashed/README"; g "$D/stashed" stash
git init -q -b main "$D/noremote"; echo a > "$D/noremote/a"; g "$D/noremote" add -A; g "$D/noremote" commit -m a
git init -q -b main "$D/empty-repo"
mkdir -p "$D/My Folder"; echo x > "$D/My Folder/file.txt"
mkdir -p "$D/_backups"; echo old > "$D/_backups/old.tar"
echo notes > "$D/notes.md"
repo_with_remote app; echo 'SECRET=1' > "$D/app/.env.local"; echo '.env.local' > "$D/app/.gitignore"; g "$D/app" add .gitignore; g "$D/app" commit -m ignore; g "$D/app" push
echo 'use_op_env "env/app" Private' > "$D/app/.envrc"; echo '.envrc' >> "$D/app/.gitignore"; g "$D/app" add .gitignore; g "$D/app" commit -m envrc; g "$D/app" push
repo_with_remote leaky; printf 'export TOKEN=abc123\n' > "$D/leaky/.envrc"; echo '.envrc' > "$D/leaky/.gitignore"; g "$D/leaky" add .gitignore; g "$D/leaky" commit -m i; g "$D/leaky" push
repo_with_remote noexport; printf 'API_KEY=sk-abc\n# comment\nMODEL=x\n' > "$D/noexport/.envrc"; echo '.envrc' > "$D/noexport/.gitignore"; g "$D/noexport" add .gitignore; g "$D/noexport" commit -m i; g "$D/noexport" push
echo 'OLD=1' > "$D/app/.env.local.migrated"
mkdir -p "$H/.weird" "$H/.nvm/versions" "$H/Documents" "$H/Downloads"
echo report > "$H/Downloads/report.pdf"
mkdir -p "$H/.appstoreconnect/private_keys"; echo k > "$H/.appstoreconnect/private_keys/AuthKey_X.p8"

cat > "$T/safe" <<'EOF'
# test safe list
Development	github
Documents	icloud
Downloads	inbox
.nvm	disposable
.appstoreconnect	1password
_backups	disposable
EOF

mkdir -p "$H/Desktop"; echo draft > "$H/Desktop/draft.txt"
# A private safe list (dotfiles-private/wipe-check.safe) is read too.
mkdir -p "$D/dotfiles-private"; printf 'secret-project\tgithub\n' > "$D/dotfiles-private/wipe-check.safe"
git init -q -b main "$D/dotfiles-private"
mkdir -p "$D/secret-project"
out="$(WIPE_CHECK_ICLOUD_DESKTOP_DOCS=0 WIPE_CHECK_HOME="$H" WIPE_CHECK_SAFE="$T/safe" "$ROOT/wipe-check.sh" --no-sync 2>&1)"
rc=$?

fails=0
expect() { # expect PATTERN DESCRIPTION
  if grep -qE -- "$1" <<< "$out"; then echo "ok   $2"; else echo "FAIL $2 (no line matching: $1)"; fails=$((fails + 1)); fi
}
expect_not() {
  if grep -qE -- "$1" <<< "$out"; then echo "FAIL $2 (unexpected line: $(grep -E -- "$1" <<< "$out" | head -1))"; fails=$((fails + 1)); else echo "ok   $2"; fi
}

[[ $rc -eq 1 ]] && echo "ok   exits 1 when something is red" || { echo "FAIL exit code $rc, expected 1"; fails=$((fails + 1)); }
expect '^OK +Development/clean'                         "clean repo is OK"
expect '^RED +Development/dirty: .*uncommitted'         "dirty repo is red"
expect '^RED +Development/unpushed: .*not pushed'       "unpushed commit is red"
expect '^RED +Development/stashed: .*stash'             "stash is red"
expect '^RED +Development/noremote: .*no remote'        "repo without remote is red"
expect '^RED +Development/empty-repo: .*no commits'     "repo without commits is red"
expect '^RED +Development/My Folder: .*not in git'      "folder with spaces handled"
expect '^RED +Development/notes.md: .*loose file'       "loose file is red"
expect '^LOST +Development/_backups'                    "disposable folder reported as LOST"
expect '^RED +Development/app/.env.local: .*secret'     ".env file is red"
expect_not 'app/.envrc'                                 ".envrc with only 1Password references is fine"
expect '^RED +Development/leaky/.envrc: .*secret'       ".envrc with a literal value is red"
expect '^RED +Development/noexport/.envrc: .*secret'    ".envrc assignment without export is red"
expect '^RED +Development/app/.env.local.migrated: .*already in 1Password.*delete' "migrated leftovers say delete"
expect '^RED +~/.weird: .*known-safe'                   "unknown dot-folder is red"
expect_not '~/.nvm'                                     "disposable home folder is quiet"
expect '^RED +~/Downloads: .*not empty'                 "non-empty Downloads is red"
expect '^RED +~/Desktop: .*iCloud'                      "Desktop without iCloud sync is red"
expect_not 'Development/secret-project'                 "private safe list is honored"
expect '^RED +~/.appstoreconnect/private_keys/AuthKey_X.p8: .*secret' "key file on disk is red"

# A clean home exits 0.
H2="$T/home2"; mkdir -p "$H2/Development" "$H2/Documents"
mkdir -p "$H2/Desktop"; echo x > "$H2/Desktop/x.txt"
WIPE_CHECK_ICLOUD_DESKTOP_DOCS=1 WIPE_CHECK_HOME="$H2" WIPE_CHECK_SAFE="$T/safe" "$ROOT/wipe-check.sh" --no-sync > "$T/out2" 2>&1
rc2=$?
[[ $rc2 -eq 0 ]] && echo "ok   clean home exits 0" || { echo "FAIL clean home exit $rc2: $(cat "$T/out2")"; fails=$((fails + 1)); }

if [[ $fails -gt 0 ]]; then
  echo "--- wipe-check output:"; echo "$out"
  echo "$fails failed"; exit 1
fi
echo "all passed"
