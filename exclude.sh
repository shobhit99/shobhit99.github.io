#!/usr/bin/env bash
#
# Keep AI-tool and cache folders out of Spotlight and Time Machine.
#
# These folders are rewritten constantly by Claude, Codex, Cursor, Gemini,
# Grok, pnpm and friends. Indexing and backing them up burns CPU, battery and
# SSD writes for files nobody ever searches for or restores.
#
# Usage:
#   curl -fsSL https://shobhit.me/exclude.sh | bash                 # apply
#   curl -fsSL https://shobhit.me/exclude.sh | bash -s -- --dry-run # preview
#   curl -fsSL https://shobhit.me/exclude.sh | bash -s -- --undo    # reverse it
#
# Asks for your password once (sudo): the Spotlight privacy list and fixed-path
# Time Machine exclusions are system settings. Safe to re-run.
#
# Folder list from a post by @kenn on X.
# Made by Shobhit. I build small, fast Mac apps.
# See what I'm making: https://shobhit.me
# Follow my work on X: https://x.com/nullbytes00

# Everything lives in main(), called on the last line, so a half-downloaded
# script never runs.
main() {
  set -u

  local FOLDERS=(
    "Library/Caches"
    "Library/pnpm"
    "Library/Application Support/Claude"
    "Library/Application Support/Codex"
    "Library/Application Support/Cursor"
    "Library/Application Support/Antigravity"
    ".claude"
    ".codex"
    ".cursor"
    ".gemini"
    ".grok"
  )

  SPOTLIGHT_PLIST="/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist"
  PB="/usr/libexec/PlistBuddy"

  local mode="apply"
  for arg in "$@"; do
    case "$arg" in
      --undo|--remove|--uninstall) mode="undo" ;;
      --dry-run|-n)                mode="dry-run" ;;
      -h|--help)
        echo "Excludes AI-tool and cache folders from Spotlight and Time Machine."
        echo ""
        echo "Options:"
        echo "  --dry-run   show what would change, change nothing"
        echo "  --undo      remove the exclusions this script adds"
        echo ""
        echo "Folders (relative to your home folder):"
        printf '  ~/%s\n' "${FOLDERS[@]}"
        echo ""
        echo "Made by Shobhit. I build small, fast Mac apps."
        echo "See what I'm making at https://shobhit.me, follow my work at https://x.com/nullbytes00"
        return 0 ;;
      *) die "Unknown option: $arg (try --help)" ;;
    esac
  done

  setup_colors
  [ "$(uname -s)" = "Darwin" ] || die "This script is for macOS only."
  if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    die "Run this as your normal user, not with sudo. It asks for your password when it needs it."
  fi

  local paths=()
  local f
  for f in "${FOLDERS[@]}"; do paths+=("$HOME/$f"); done

  if [ "$mode" = "dry-run" ]; then
    say "${BOLD}Dry run.${RESET} Would exclude from Spotlight and Time Machine:"
    local p
    for p in "${paths[@]}"; do
      if [ -e "$p" ]; then say "  $p"; else say "  $p ${DIM}(not present yet)${RESET}"; fi
    done
    credits
    return 0
  fi

  say "${BOLD}This needs admin rights to change Spotlight and Time Machine settings.${RESET}"
  sudo -v -p "Password for %u: " || die "Could not get admin rights."

  if [ "$mode" = "undo" ]; then
    spotlight_undo "${paths[@]}"
    timemachine_undo "${paths[@]}"
  else
    spotlight_apply "${paths[@]}"
    timemachine_apply "${paths[@]}"
  fi

  say ""
  say "${BOLD}Done.${RESET} Check it in System Settings > Spotlight > Search Privacy,"
  say "and System Settings > General > Time Machine > Options."
  credits
}

credits() {
  say ""
  say "Made by Shobhit. I build small, fast Mac apps."
  say "  See what I'm making:  ${BOLD}https://shobhit.me${RESET}"
  say "  Follow my work on X:  ${BOLD}https://x.com/nullbytes00${RESET}"
}

# ---------- output ----------

setup_colors() {
  if [ -t 1 ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; RESET=$'\033[0m'
  else
    BOLD=""; DIM=""; GREEN=""; YELLOW=""; RED=""; RESET=""
  fi
}
say()  { printf '%s\n' "$*"; }
ok()   { printf '  %s✓%s %s\n' "${GREEN-}" "${RESET-}" "$*"; }
skip() { printf '  %s-%s %s\n' "${DIM-}" "${RESET-}" "$*"; }
warn() { printf '  %s!%s %s\n' "${YELLOW-}" "${RESET-}" "$*"; }
die()  { printf '%sError:%s %s\n' "${RED-}" "${RESET-}" "$*" >&2; exit 1; }

# ---------- Spotlight ----------
# The Search Privacy list is the "Exclusions" array in the data volume's
# VolumeConfiguration.plist. mds reads it at startup, so we restart mds after
# editing.

spotlight_readable() {
  if sudo "$PB" -c "Print" "$SPOTLIGHT_PLIST" >/dev/null 2>&1; then
    return 0
  fi
  warn "Could not read the Spotlight settings file."
  warn "Give your terminal app Full Disk Access, then run this again:"
  warn "System Settings > Privacy & Security > Full Disk Access > turn on Terminal (or iTerm, Ghostty...)"
  return 1
}

# One exclusion per line.
spotlight_list() {
  sudo "$PB" -c "Print :Exclusions" "$SPOTLIGHT_PLIST" 2>/dev/null \
    | sed -e '1d' -e '$d' -e 's/^ *//'
}

# Entries added through System Settings may be stored with the data volume
# prefix. Match whatever form is already there.
spotlight_form() {
  local p="$1"
  if spotlight_list | grep -q '^/System/Volumes/Data/'; then
    printf '/System/Volumes/Data%s' "$p"
  else
    printf '%s' "$p"
  fi
}

spotlight_has() {
  local p="$1" list
  list="$(spotlight_list)"
  printf '%s\n' "$list" | grep -Fxq -- "$p" \
    || printf '%s\n' "$list" | grep -Fxq -- "/System/Volumes/Data$p"
}

spotlight_backup() {
  local backup
  backup="$SPOTLIGHT_PLIST.backup-$(date +%Y%m%d-%H%M%S)"
  sudo cp "$SPOTLIGHT_PLIST" "$backup" 2>/dev/null && skip "backed up old settings to $backup"
}

restart_spotlight() {
  sudo launchctl kickstart -k system/com.apple.metadata.mds >/dev/null 2>&1 \
    || sudo killall mds >/dev/null 2>&1 \
    || warn "Could not restart Spotlight. The change takes effect after a reboot."
}

spotlight_apply() {
  say ""
  say "${BOLD}Spotlight${RESET}"
  spotlight_readable || return 0

  if ! sudo "$PB" -c "Print :Exclusions" "$SPOTLIGHT_PLIST" >/dev/null 2>&1; then
    sudo "$PB" -c "Add :Exclusions array" "$SPOTLIGHT_PLIST" >/dev/null 2>&1 \
      || { warn "Could not create the exclusion list."; return 0; }
  fi

  local changed=0 p entry
  for p in "$@"; do
    if spotlight_has "$p"; then
      skip "already excluded: $p"
      continue
    fi
    [ "$changed" -eq 0 ] && spotlight_backup
    entry="$(spotlight_form "$p")"
    if sudo "$PB" -c "Add :Exclusions: string $entry" "$SPOTLIGHT_PLIST" >/dev/null 2>&1; then
      ok "excluded: $p"
      changed=1
    else
      warn "failed: $p"
    fi
  done

  [ "$changed" -eq 1 ] && restart_spotlight
  return 0
}

spotlight_undo() {
  say ""
  say "${BOLD}Spotlight${RESET}"
  spotlight_readable || return 0

  # Delete from the highest index down so earlier indexes stay valid.
  local idx=() i=0 entry p match
  while IFS= read -r entry; do
    match=0
    for p in "$@"; do
      if [ "$entry" = "$p" ] || [ "$entry" = "/System/Volumes/Data$p" ]; then match=1; break; fi
    done
    [ "$match" -eq 1 ] && idx=("$i" "${idx[@]+"${idx[@]}"}")
    i=$((i + 1))
  done < <(spotlight_list)

  if [ "${#idx[@]}" -eq 0 ]; then
    skip "nothing to remove"
    return 0
  fi
  spotlight_backup
  for i in "${idx[@]}"; do
    sudo "$PB" -c "Delete :Exclusions:$i" "$SPOTLIGHT_PLIST" >/dev/null 2>&1
  done
  ok "removed ${#idx[@]} exclusion(s)"
  restart_spotlight
}

# ---------- Time Machine ----------
# Fixed-path exclusions (-p) stick to the path, so they survive an app deleting
# and recreating its folder. If that fails, fall back to a sticky exclusion on
# the folder itself.

timemachine_apply() {
  say ""
  say "${BOLD}Time Machine${RESET}"
  local p
  for p in "$@"; do
    if [ ! -e "$p" ]; then
      if sudo tmutil addexclusion -p "$p" >/dev/null 2>&1; then
        ok "excluded (not present yet): $p"
      else
        skip "not present, skipped: $p ${DIM}(run again after installing the app)${RESET}"
      fi
      continue
    fi
    if sudo tmutil addexclusion -p "$p" >/dev/null 2>&1 || tmutil addexclusion "$p" >/dev/null 2>&1; then
      if tmutil isexcluded "$p" 2>/dev/null | grep -q '\[Excluded\]'; then
        ok "excluded: $p"
      else
        warn "added, but Time Machine does not report it as excluded: $p"
      fi
    else
      warn "failed: $p"
    fi
  done
}

timemachine_undo() {
  say ""
  say "${BOLD}Time Machine${RESET}"
  local p
  for p in "$@"; do
    sudo tmutil removeexclusion -p "$p" >/dev/null 2>&1
    [ -e "$p" ] && tmutil removeexclusion "$p" >/dev/null 2>&1
    if [ -e "$p" ] && tmutil isexcluded "$p" 2>/dev/null | grep -q '\[Excluded\]'; then
      warn "still excluded (maybe by macOS itself): $p"
    else
      ok "included again: $p"
    fi
  done
}

main "$@"
