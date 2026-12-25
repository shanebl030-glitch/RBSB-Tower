#!/usr/bin/env bash
# RBSB-Tower: copy your saves into this build's test profile - Created By Shane BlackbuRn
#
# Copies (never moves) the save files from your normal save folder into ./test-profile in this
# folder, so ./play-test-profile.sh can open your tower while your real saves stay untouched.
# Only saves are copied; the test profile keeps its own settings and logs.
#
# Usage:  ./copy-saves-to-test-profile.sh             copy, if the test profile has no saves yet
#         ./copy-saves-to-test-profile.sh --replace   set the test profile's saves aside in
#                                                     test-profile/RBSB-Tower/saves-replaced-<time>
#                                                     and copy afresh
# Reads:  $XDG_DATA_HOME/RBSB-Tower/saves (default ~/.local/share/RBSB-Tower/saves)
# Writes: ./test-profile/RBSB-Tower/saves
# Every copied file is checked against the original (SHA-256).
# Exit status: 0 = copied and checked, 1 = nothing copied (the reason is printed).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPLACE=0
case "${1:-}" in
  "") ;;
  --replace) REPLACE=1 ;;
  *) echo "usage: $0 [--replace]" >&2; exit 1 ;;
esac
DATA="${XDG_DATA_HOME:-}"
[[ -n "$DATA" ]] || DATA="$HOME/.local/share"
SRC="$DATA/RBSB-Tower/saves"
DST="$HERE/test-profile/RBSB-Tower/saves"
case "$(cd "$SRC" 2>/dev/null && pwd -P)/" in
  "$HERE/test-profile/"*) echo "error: the save folder is this test profile; nothing to copy" >&2; exit 1 ;;
esac
if [[ ! -d "$SRC" ]] || [[ -z "$(find "$SRC" -type f -print -quit 2>/dev/null)" ]]; then
  echo "No saves found in $SRC - nothing to copy." >&2
  exit 1
fi
if [[ -d "$DST" ]] && [[ -n "$(find "$DST" -type f -print -quit 2>/dev/null)" ]]; then
  if [[ $REPLACE == 0 ]]; then
    echo "The test profile already has saves ($DST); nothing was copied." >&2
    echo "Run with --replace to set them aside and copy yours afresh." >&2
    exit 1
  fi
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
mv "$TMP" "$DST"
trap - EXIT
echo "Copied and checked $(list "$DST" | wc -l) save files into $DST"
echo "Your real saves in $SRC were only read. Start the game with ./play-test-profile.sh"
