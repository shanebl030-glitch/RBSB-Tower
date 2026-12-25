#!/usr/bin/env bash
# RBSB-Tower save backup - Created By Shane BlackbuRn
#
# Makes a complete, verified, private copy of your RBSB-Tower saves and settings before you try
# a new build. It only READS your save folder; it never changes, moves or deletes anything in it,
# and it never sends anything anywhere (it works offline, on this computer only).
#
# Usage:  ./backup-my-saves.sh
# Reads:  $XDG_DATA_HOME/RBSB-Tower (default ~/.local/share/RBSB-Tower), the folder the game uses
# Writes: ~/RBSB-Tower-backups/RBSB-Tower-saves-<date-time>.tar.gz   (mode 600: only you)
#         ... .tar.gz.sha256        checksum of the archive
#         ... .MANIFEST.txt         every file in it, with its SHA-256
# A new backup never replaces an older one.
# Verification: the archive is unpacked into a temporary folder and every file is compared,
# byte for byte, with your save folder. If anything differs the archive is removed and the
# script says so.
# Restore (only if you need to; see TEST-NOTES.txt): quit the game, rename your current folder
# aside, then:  tar -xzf ~/RBSB-Tower-backups/<archive>.tar.gz -C ~/.local/share
# Exit status: 0 = backup made and verified, 1 = no backup made (the reason is printed).
set -euo pipefail
umask 077
DATA="${XDG_DATA_HOME:-}"
[[ -n "$DATA" ]] || DATA="$HOME/.local/share"
SRC="$DATA/RBSB-Tower"
DEST="$HOME/RBSB-Tower-backups"
if [[ ! -d "$SRC" ]] || [[ -z "$(find "$SRC" -type f -print -quit 2>/dev/null)" ]]; then
  echo "No RBSB-Tower saves found in $SRC - nothing to back up." >&2
  exit 1
fi
mkdir -p "$DEST"
chmod 700 "$DEST"
NAME="RBSB-Tower-saves-$(date +%Y%m%d-%H%M%S)"
ARCH="$DEST/$NAME.tar.gz"
if [[ -e "$ARCH" ]]; then
  echo "error: $ARCH already exists; wait a second and run again" >&2
  exit 1
fi
TMP="$(mktemp -d)"
# Files unpacked for the check keep the saves' permissions (read-only saves stay read-only), so
# make them deletable before cleaning up; a failed clean-up never changes the result.
trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP" 2>/dev/null || true' EXIT
# Archive into a temporary file first, so a half-written archive never sits in the backups folder.
tar -C "$DATA" -czf "$TMP/$NAME.tar.gz" RBSB-Tower
mkdir "$TMP/check"
tar -xzf "$TMP/$NAME.tar.gz" -C "$TMP/check"
list() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum); }
if ! diff -q <(list "$SRC") <(list "$TMP/check/RBSB-Tower") >/dev/null; then
  echo "error: the backup did not match your save folder (was the game running and saving?)." >&2
  echo "       No backup was kept. Quit the game and run this again." >&2
  exit 1
fi
{
  echo "RBSB-Tower save backup - Created By Shane BlackbuRn"
  echo "Made: $(date -Iseconds)"
  echo "From: $SRC"
  echo "Files: $(list "$SRC" | wc -l)"
  echo
  list "$SRC"
} > "$TMP/$NAME.MANIFEST.txt"
mv "$TMP/$NAME.tar.gz" "$ARCH"
mv "$TMP/$NAME.MANIFEST.txt" "$DEST/$NAME.MANIFEST.txt"
(cd "$DEST" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
chmod 600 "$ARCH" "$ARCH.sha256" "$DEST/$NAME.MANIFEST.txt"
echo "Verified backup of $(list "$SRC" | wc -l) files from $SRC:"
echo "  $ARCH"
echo "  checksum: $(cut -d' ' -f1 "$ARCH.sha256")"
echo "Your save folder was only read, not changed. Keep this archive until you are happy with the new build."
