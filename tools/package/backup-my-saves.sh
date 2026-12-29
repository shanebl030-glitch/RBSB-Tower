#!/usr/bin/env bash
# RBSB-Tower save backup - Created By Shane BlackbuRn
#
# Makes a complete, verified, private copy of the RBSB-Tower folder that holds your current
# tower (saves and settings) before you try a new build. It only READS that folder; it never
# changes, moves or deletes anything in it, and it never sends anything anywhere (offline).
#
# Usage:  ./backup-my-saves.sh                  if your saves are in only one place
#         ./backup-my-saves.sh --from <folder>  say where your tower is: e.g. the OLD build's
#                                               folder if you start it with ./play-test-profile.sh
#         (./find-my-saves.sh lists every place that holds saves, with day and balance.)
# Your tower can be in the normal profile (~/.local/share/RBSB-Tower), the installed beta's folder
# (~/.local/share/RBSB-Tower-Beta) or a build folder's test profile
# (<build folder>/test-profile/RBSB-Tower). With saves in more than one place and
# no --from, nothing is done and the places are listed.
# Writes: ~/RBSB-Tower-backups/RBSB-Tower-saves-<date-time>-<where>.tar.gz   (mode 600)
#         ... .tar.gz.sha256 and ... .MANIFEST.txt (where it came from, every file's SHA-256)
# A new backup never replaces an older one. Verification: the archive is unpacked into a
# temporary folder and every file is compared byte for byte with the original.
# Restore: see TEST-NOTES.txt ("Roll back / recover"); the archive holds one folder, named as on
# disk (RBSB-Tower, or RBSB-Tower-Beta for the installed beta).
# Exit status: 0 = backup made and verified, 1 = no backup made (the reason is printed).
set -euo pipefail
umask 077
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=save-locations.sh
source "$HERE/save-locations.sh"
FROM=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --from) [[ $# -ge 2 ]] || { echo "usage: $0 [--from <folder>]" >&2; exit 1; }; FROM="$2"; shift 2 ;;
    *) echo "usage: $0 [--from <folder>]" >&2; exit 1 ;;
  esac
done
SAVES="$(rbsb_choose "$FROM" "$HERE/RBSB-Tower.x86_64")" || exit 1
SRC="$(dirname "$SAVES")"            # the game's data folder: saves and settings
PARENT="$(dirname "$SRC")"
TOP="$(basename "$SRC")"             # RBSB-Tower, or RBSB-Tower-Beta for the installed beta
WHERE="$(rbsb_label "$SAVES")"
TAG="$(printf '%s' "$WHERE" | sed 's#^test profile of .*/#test-profile-of-#; s#[^A-Za-z0-9._-]#-#g' | cut -c1-60)"
DEST="$HOME/RBSB-Tower-backups"
mkdir -p "$DEST"
chmod 700 "$DEST"
NAME="RBSB-Tower-saves-$(date +%Y%m%d-%H%M%S)-$TAG"
ARCH="$DEST/$NAME.tar.gz"
if [[ -e "$ARCH" ]]; then
  echo "error: $ARCH already exists; wait a second and run again" >&2
  exit 1
fi
echo "Backing up the $WHERE:"
echo "  $SRC"
rbsb_describe "$SAVES" "$HERE/RBSB-Tower.x86_64"
TMP="$(mktemp -d)"
# Files unpacked for the check keep the saves' permissions (read-only saves stay read-only), so
# make them deletable before cleaning up; a failed clean-up never changes the result.
trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP" 2>/dev/null || true' EXIT
# Archive into a temporary file first, so a half-written archive never sits in the backups folder.
tar -C "$PARENT" -czf "$TMP/$NAME.tar.gz" -- "$TOP"
mkdir "$TMP/check"
tar -xzf "$TMP/$NAME.tar.gz" -C "$TMP/check"
list() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum); }
if ! diff -q <(list "$SRC") <(list "$TMP/check/$TOP") >/dev/null; then
  echo "error: the backup did not match the save folder (was the game running and saving?)." >&2
  echo "       No backup was kept. Quit the game and run this again." >&2
  exit 1
fi
{
  echo "RBSB-Tower save backup - Created By Shane BlackbuRn"
  echo "Made: $(date -Iseconds)"
  echo "From: $SRC ($WHERE)"
  echo "Restore into: $PARENT   (tar -xzf <archive> -C \"$PARENT\", after moving the current $TOP folder aside)"
  echo "Files: $(list "$SRC" | wc -l)"
  echo
  list "$SRC"
} > "$TMP/$NAME.MANIFEST.txt"
mv "$TMP/$NAME.tar.gz" "$ARCH"
mv "$TMP/$NAME.MANIFEST.txt" "$DEST/$NAME.MANIFEST.txt"
(cd "$DEST" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
chmod 600 "$ARCH" "$ARCH.sha256" "$DEST/$NAME.MANIFEST.txt"
echo "Verified backup of $(list "$SRC" | wc -l) files:"
echo "  $ARCH"
echo "  checksum: $(cut -d' ' -f1 "$ARCH.sha256")"
echo "The save folder was only read, not changed. Keep this archive until you are happy with the new build."
