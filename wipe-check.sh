#!/usr/bin/env bash
# Pre-wipe check: report everything on this Mac that a wipe would lose.
# It never commits, pushes, moves or deletes anything. The one thing it writes:
# it first copies Claude Code's memory into ~/Development/dotfiles-private
# (bin/sync-memory) so new memories show up there as changes to commit.
#
#   ./wipe-check.sh            # full check
#   ./wipe-check.sh --quick    # skip the slow secret-file scan of ~/Development
#   ./wipe-check.sh --no-sync  # don't copy Claude memory into dotfiles-private first
#
# Every piece of state should live in GitHub, 1Password, iCloud Documents, an
# app's own sync, or be disposable. Lines:
#   RED   something a wipe would lose (exit status 1 if there are any)
#   LOST  known-disposable things that will be gone (fine, just so you know)
#   OK    a repo with nothing unpushed
#
# The known-safe list for your home folder is wipe-check.safe (edit it when
# something new is fine to lose or is covered elsewhere).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_ROOT="${WIPE_CHECK_HOME:-$HOME}"
DEV="${HOME_ROOT}/Development"
SAFE_FILE="${WIPE_CHECK_SAFE:-${REPO_ROOT}/wipe-check.safe}"
QUICK=0; SYNC=1
for arg in "$@"; do
  case "$arg" in
    --quick) QUICK=1 ;;
    --no-sync) SYNC=0 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

RED_COUNT=0
red()  { printf 'RED   %s: %s\n' "$1" "$2"; RED_COUNT=$((RED_COUNT + 1)); }
lost() { printf 'LOST  %s: %s\n' "$1" "$2"; }
ok()   { printf 'OK    %s: %s\n' "$1" "$2"; }

# ── Known-safe list ────────────────────────────────────────────────────
# Lines: <name or glob, relative to ~ or ~/Development><TAB or spaces><where it lives>
# The public list, plus dotfiles-private/wipe-check.safe for personal entries
# (project names and the like) that don't belong in a public repo.
SAFE_NAMES=(); SAFE_KINDS=()
for list in "$SAFE_FILE" "${DEV}/dotfiles-private/wipe-check.safe"; do
  [[ -f "$list" ]] || continue
  while read -r name kind _rest; do
    [[ -z "${name}" || "${name}" == \#* ]] && continue
    SAFE_NAMES+=("$name"); SAFE_KINDS+=("${kind:-safe}")
  done < "$list"
done
# Prints the kind for a name (glob match), or nothing.
safe_kind() {
  local i
  for ((i = 0; i < ${#SAFE_NAMES[@]}; i++)); do
    # shellcheck disable=SC2053  # glob match on purpose
    if [[ "$1" == ${SAFE_NAMES[$i]} ]]; then printf '%s' "${SAFE_KINDS[$i]}"; return 0; fi
  done
  return 1
}

# macOS's own home folders and files, always fine.
BUILTIN_HOME=" Applications Desktop Documents Downloads Library Movies Music Pictures Public .Trash .DS_Store .CFUserTextEncoding .localized Development "
is_builtin() { [[ "$BUILTIN_HOME" == *" $1 "* ]]; }

# ── Claude memory → dotfiles-private ───────────────────────────────────
PRIVATE="${DEV}/dotfiles-private"
if [[ "$SYNC" == "1" && -x "${PRIVATE}/bin/sync-memory" ]]; then
  "${PRIVATE}/bin/sync-memory" >/dev/null 2>&1 || red "Development/dotfiles-private" "bin/sync-memory failed"
fi

# ── ~/Development ──────────────────────────────────────────────────────
check_repo() { # check_repo DIR LABEL
  local d="$1" label="$2" reasons=() n
  if ! git -C "$d" rev-parse --verify -q HEAD >/dev/null 2>&1; then
    red "$label" "git repo with no commits"
    return
  fi
  [[ -n "$(git -C "$d" remote 2>/dev/null)" ]] || reasons+=("no remote (only on this Mac)")
  n="$(git -C "$d" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$n" -gt 0 ]] && reasons+=("$n uncommitted change(s)")
  n="$(git -C "$d" log --branches --not --remotes --oneline 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$n" -gt 0 ]] && reasons+=("$n commit(s) not pushed")
  n="$(git -C "$d" stash list 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$n" -gt 0 ]] && reasons+=("$n stash(es)")
  if [[ ${#reasons[@]} -eq 0 ]]; then
    ok "$label" "everything pushed"
  else
    local joined; joined="$(printf '%s; ' "${reasons[@]}")"
    red "$label" "${joined%; }"
  fi
}

if [[ -d "$DEV" ]]; then
  for entry in "$DEV"/* "$DEV"/.[!.]*; do
    [[ -e "$entry" ]] || continue
    name="$(basename "$entry")"
    case "$name" in .DS_Store|.localized) continue ;; esac
    label="Development/${name}"
    kind="$(safe_kind "$name" || true)"
    if [[ "$kind" == "disposable" ]]; then
      lost "$label" "marked disposable in wipe-check.safe"
    elif [[ -f "$entry" ]]; then
      [[ -n "$kind" ]] || red "$label" "loose file (not in any repo)"
    elif [[ -e "$entry/.git" ]]; then
      check_repo "$entry" "$label"
    elif [[ -z "$kind" ]]; then
      red "$label" "not in git"
    fi
  done
fi

# ── Secret files on disk ───────────────────────────────────────────────
# .env files, key/certificate files, private SSH keys, and .envrc files that
# hold values instead of 1Password references (use_op_env / op://).
secret_reason() { # secret_reason FILE -> prints a reason, or nothing
  local f="$1" base; base="$(basename "$f")"
  case "$base" in
    .env.example|.env.sample|.env.template|.env.*.example) return 0 ;;
    .env*.migrated) echo "leftover after moving to 1Password (already in 1Password) — delete once the project works"; return 0 ;;
    .env|.env.*) echo "secret file (.env) — move its values to 1Password (use_op_env)"; return 0 ;;
    *.p8|*.p12|*.pem|*.key) echo "secret key/certificate file — make sure it's in 1Password"; return 0 ;;
    id_rsa|id_ecdsa|id_ed25519|id_dsa) echo "private SSH key on disk — use the 1Password SSH agent"; return 0 ;;
    .envrc)
      # A literal value assigned to a variable (with or without `export`);
      # values from $(op read ...) or use_op_env are fine.
      if grep -qE '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=[^$[:space:]]' "$f" 2>/dev/null; then
        echo "secret values in .envrc — use use_op_env instead"
      fi
      return 0 ;;
  esac
}
display_path() { # absolute -> "~/x" or "Development/x"
  local p="$1"
  case "$p" in
    "$DEV"/*) printf 'Development/%s' "${p#"$DEV"/}" ;;
    "$HOME_ROOT"/*) printf '~/%s' "${p#"$HOME_ROOT"/}" ;;
    *) printf '%s' "$p" ;;
  esac
}
scan_secrets() { # scan_secrets DIR MAXDEPTH
  local f reason rel
  while IFS= read -r f; do
    reason="$(secret_reason "$f")"
    [[ -n "$reason" ]] || continue
    rel="${f#"$HOME_ROOT"/}"
    safe_kind "$rel" >/dev/null && continue   # acknowledged in wipe-check.safe
    red "$(display_path "$f")" "$reason"
  done < <(find "$1" -maxdepth "$2" \
      \( -name node_modules -o -name .git -o -name Library -o -name Pods -o -name .venv -o -name venv \
         -o -name vendor -o -name Temp -o -name DerivedData -o -name .build \) -prune -o \
      -type f \( -name '.env' -o -name '.env.*' -o -name '.envrc' -o -name '*.p8' -o -name '*.p12' \
         -o -name '*.pem' -o -name '*.key' -o -name 'id_rsa' -o -name 'id_ecdsa' -o -name 'id_ed25519' -o -name 'id_dsa' \) \
      -print 2>/dev/null | sort)
}

if [[ "$QUICK" == "0" && -d "$DEV" ]]; then
  scan_secrets "$DEV" 4
fi

# ── Home folder ────────────────────────────────────────────────────────
# Desktop and Documents are safe only when iCloud Drive syncs them.
if [[ -n "${WIPE_CHECK_ICLOUD_DESKTOP_DOCS:-}" ]]; then
  ICLOUD_DD="$WIPE_CHECK_ICLOUD_DESKTOP_DOCS"
elif [[ "$(defaults read com.apple.finder FXICloudDriveDesktop 2>/dev/null || true)" == "1" \
     && "$(defaults read com.apple.finder FXICloudDriveDocuments 2>/dev/null || true)" == "1" ]]; then
  ICLOUD_DD=1
else
  ICLOUD_DD=0
fi
for entry in "$HOME_ROOT"/* "$HOME_ROOT"/.[!.]*; do
  [[ -e "$entry" || -L "$entry" ]] || continue
  name="$(basename "$entry")"
  if is_builtin "$name"; then
    has_files=0
    for f in "$entry"/* "$entry"/.[!.]*; do
      case "$(basename "$f")" in .DS_Store|.localized|'*'|'.[!.]*') ;; *) [[ -e "$f" ]] && has_files=1 ;; esac
    done
    if [[ "$name" == "Downloads" && "$has_files" == "1" ]]; then
      red "~/Downloads" "not empty (it's an inbox: file things into Documents or Development)"
    elif [[ ( "$name" == "Desktop" || "$name" == "Documents" ) && "$has_files" == "1" && "$ICLOUD_DD" != "1" ]]; then
      red "~/${name}" "not empty, and iCloud Desktop & Documents sync is off (System Settings → Apple Account → iCloud → Drive)"
    fi
    continue
  fi
  kind="$(safe_kind "$name" || true)"
  if [[ -z "$kind" ]]; then
    red "~/${name}" "not on the known-safe list (wipe-check.safe) — where does it live?"
    continue
  fi
  [[ "$kind" == "disposable" ]] && continue
  # Covered elsewhere, but still look inside for secret files left on disk.
  [[ -d "$entry" ]] && scan_secrets "$entry" 3
done

# Claude transcripts: disposable by design, but say so.
if compgen -G "${HOME_ROOT}/.claude/projects/*/*.jsonl" >/dev/null 2>&1; then
  lost "~/.claude/projects/*/*.jsonl" "Claude session transcripts (disposable; memory is in dotfiles-private)"
fi

echo
if [[ "$RED_COUNT" -eq 0 ]]; then
  echo "Nothing to lose: safe to wipe."
  exit 0
fi
echo "${RED_COUNT} item(s) would be lost. Fix them or accept the loss before wiping."
exit 1
