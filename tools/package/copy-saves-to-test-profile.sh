#!/usr/bin/env bash
# RBSB-Tower: copy your tower into this build's test profile - Created By Shane BlackbuRn
#
# Copies (never moves) the save files of your current tower into ./test-profile in this folder,
# so ./play-test-profile.sh opens it while the original stays untouched. Only saves are copied;
# the test profile keeps its own settings and logs.
#
# Usage:  ./copy-saves-to-test-profile.sh --from <folder>   say where your tower is, e.g. the
#                                                          OLD build's folder (its test-profile)
#         ./copy-saves-to-test-profile.sh                  if your saves are in only one place
#         add --replace   to set this test profile's saves aside (saves-replaced-<time>) and copy
#                         afresh; add --yes to skip the question (for scripts)
# Before copying it lists each slot (game day and time, balance, rooms, people, when saved), read
# by this build itself, and asks you to confirm it is your current tower.
# Every copied file is checked against the original (SHA-256). The copies are writable.
# Exit status: 0 = copied and checked, 1 = nothing copied (the reason is printed).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=save-locations.sh
source "$HERE/save-locations.sh"
REPLACE=0
YES=0
FROM=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --replace) REPLACE=1; shift ;;
    --yes) YES=1; shift ;;
    --from) [[ $# -ge 2 ]] || { echo "usage: $0 [--from <folder>] [--replace] [--yes]" >&2; exit 1; }; FROM="$2"; shift 2 ;;
    *) echo "usage: $0 [--from <folder>] [--replace] [--yes]" >&2; exit 1 ;;
  esac
done
DST="$HERE/test-profile/RBSB-Tower/saves"
export RBSB_EXCLUDE="$DST"
SRC="$(rbsb_choose "$FROM" "$HERE/RBSB-Tower.x86_64")" || exit 1
if [[ -d "$DST" && "$(cd "$SRC" && pwd -P)" == "$(cd "$DST" && pwd -P)" ]]; then
  echo "error: that is this build's own test profile; nothing to copy" >&2
  exit 1
fi
echo "Your tower, from the $(rbsb_label "$SRC"):"
echo "  $SRC"
rbsb_describe "$SRC" "$HERE/RBSB-Tower.x86_64"
if [[ -d "$DST" ]] && [[ -n "$(find "$DST" -type f -print -quit 2>/dev/null)" && $REPLACE == 0 ]]; then
  echo "The test profile already has saves ($DST); nothing was copied." >&2
  echo "Run with --replace to set them aside and copy afresh." >&2
  exit 1
fi
if [[ $YES == 0 ]]; then
  if [[ -t 0 ]]; then
    read -r -p "Is this your current tower (day, balance, time saved)? Copy it? [y/N] " answer
    [[ "$answer" == [yY] || "$answer" == [yY][eE][sS] ]] || { echo "Nothing was copied."; exit 1; }
  else
    echo "Check the list above, then run again with --yes to copy. Nothing was copied." >&2
    exit 1
  fi
fi
# Where the copy goes must be a folder we can fill or nothing at all (James 8062585603).
if [[ -e "$DST" || -L "$DST" ]] && [[ ! -d "$DST" || -L "$DST" ]]; then
  echo "error: $DST exists but is not a folder; nothing was copied. Move it away and run again." >&2
  exit 1
fi
if [[ -d "$DST" ]] && [[ -z "$(find "$DST" -type f -print -quit 2>/dev/null)" ]]; then
  if ! rmdir "$DST" 2>/dev/null; then
    echo "error: $DST holds folders but no saves; nothing was copied. Look inside it, move it away and run again." >&2
    exit 1
  fi
fi
if [[ -d "$DST" ]] && [[ -n "$(find "$DST" -type f -print -quit 2>/dev/null)" ]]; then
  ASIDE="$HERE/test-profile/RBSB-Tower/saves-replaced-$(date +%Y%m%d-%H%M%S)"
  mv "$DST" "$ASIDE"
  echo "Test-profile saves set aside in $ASIDE"
fi
mkdir -p "$(dirname "$DST")"
TMP="$(mktemp -d "$HERE/test-profile/.copy-XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP" 2>/dev/null || true' EXIT
cp -R --preserve=timestamps "$SRC/." "$TMP/"
# The game must be able to save over these copies, even if the originals are read-only.
chmod -R u+w "$TMP"
list() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum); }
if ! diff -q <(list "$SRC") <(list "$TMP") >/dev/null; then
  echo "error: the copy did not match (was the game running and saving?). Nothing was copied." >&2
  exit 1
fi
# DST does not exist at this point, so mv renames the checked copy into place (never nests it).
[[ ! -e "$DST" ]] || { echo "error: $DST appeared while copying; nothing was copied" >&2; exit 1; }
mv -T "$TMP" "$DST"
trap - EXIT
echo "Copied and checked $(list "$DST" | wc -l) save files into $DST"
echo "The original in $SRC was only read. Start this build with ./play-test-profile.sh,"
echo "then Load: the slot should show the same day and balance as listed above."
