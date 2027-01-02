#!/usr/bin/env bash
# RBSB-Tower desktop menu entry - Created By Shane BlackbuRn
#
# Adds RBSB-Tower to your desktop's application menu (Linux Mint: Menu > Games), for your user
# account only. Needs no sudo and changes nothing outside your own menu folder. Run it from the
# extracted game folder; if you move the folder later, run it again.
#
# Usage:
#   ./install-desktop-entry.sh                 add or update the menu entry for this folder; it
#                                              starts the game with your NORMAL profile
#                                              (~/.local/share/RBSB-Tower)
#   ./install-desktop-entry.sh --test-profile  the same, but the entry starts ./play-test-profile.sh,
#                                              so it opens THIS folder's test-profile saves (use
#                                              this if you play a beta from its test profile)
#   add --nvidia-offload                       start it on the NVIDIA GPU (PRIME render offload:
#                                              __NV_PRIME_RENDER_OFFLOAD=1
#                                              __GLX_VENDOR_LIBRARY_NAME=nvidia), as a shortcut
#                                              with those settings does
#   ./install-desktop-entry.sh --remove        remove the menu entry (the game and saves stay)
# There is one RBSB-Tower menu entry; running this again from any folder repoints it there.
# It never touches shortcuts you made yourself (e.g. on the desktop).
#
# Writes $XDG_DATA_HOME/applications/rbsb-tower.desktop (default ~/.local/share/applications)
# and copies the icon to $XDG_DATA_HOME/icons/hicolor/scalable/apps/rbsb-tower.svg.
# Exit status: 0 = done, 1 = could not do it (the reason is printed).
set -euo pipefail
cd "$(dirname "$0")"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
APPS="$DATA/applications"
ICONS="$DATA/icons/hicolor/scalable/apps"
ENTRY="$APPS/rbsb-tower.desktop"
ICON="$ICONS/rbsb-tower.svg"
MARK="X-RBSB-Tower-Entry=1"

refresh() {
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q "$APPS" 2>/dev/null || true
  command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t "$DATA/icons/hicolor" 2>/dev/null || true
}

if [[ "${1:-}" == "--remove" ]]; then
  [[ $# == 1 ]] || { echo "usage: $0 --remove   (no other option)" >&2; exit 1; }
  removed=0
  if [[ -f "$ENTRY" ]]; then
    if ! grep -qx "$MARK" "$ENTRY"; then
      echo "error: $ENTRY was not created by this script; leaving it alone" >&2
      exit 1
    fi
    rm -f "$ENTRY"
    removed=1
  fi
  if [[ -f "$ICON" ]] && grep -q "RBSB-Tower application icon" "$ICON"; then
    rm -f "$ICON"
  fi
  refresh
  [[ $removed == 1 ]] && echo "Removed the RBSB-Tower menu entry." || echo "No RBSB-Tower menu entry was installed."
  exit 0
fi
TEST_PROFILE=0
NVIDIA=0
for a in "$@"; do
  case "$a" in
    --test-profile) TEST_PROFILE=1 ;;
    --nvidia-offload) NVIDIA=1 ;;
    *) echo "usage: $0 [--test-profile] [--nvidia-offload] | --remove" >&2; exit 1 ;;
  esac
done

GAME_DIR="$(pwd -P)"
BIN="$GAME_DIR/RBSB-Tower.x86_64"
[[ -f "$BIN" ]] || { echo "error: RBSB-Tower.x86_64 not found in $GAME_DIR - run this from the game folder" >&2; exit 1; }
[[ -f "$GAME_DIR/RBSB-Tower.pck" ]] || { echo "error: RBSB-Tower.pck is missing from $GAME_DIR" >&2; exit 1; }
[[ -f "$GAME_DIR/rbsb-tower.svg" ]] || { echo "error: rbsb-tower.svg is missing from $GAME_DIR" >&2; exit 1; }
if [[ -f "$ENTRY" ]] && ! grep -qx "$MARK" "$ENTRY"; then
  echo "error: $ENTRY exists and was not created by this script; leaving it alone" >&2
  exit 1
fi
[[ -x "$BIN" ]] || chmod +x "$BIN"
RUN="$BIN"
NAME="RBSB-Tower"
if [[ $TEST_PROFILE == 1 ]]; then
  RUN="$GAME_DIR/play-test-profile.sh"
  NAME="RBSB-Tower (test profile)"
  [[ -f "$RUN" ]] || { echo "error: play-test-profile.sh is missing from $GAME_DIR" >&2; exit 1; }
  [[ -x "$RUN" ]] || chmod +x "$RUN"
fi

# Desktop Entry Specification: an Exec argument is quoted, with \ " ` $ escaped inside the quotes
# (and every \ doubled once more because the value is itself a string). Path is a plain string.
exec_quote() {
  local s="$1"
  s="${s//\\/\\\\\\\\}"
  s="${s//\"/\\\\\"}"
  s="${s//\`/\\\\\`}"
  s="${s//\$/\\\\\$}"
  s="${s//%/%%}"
  printf '"%s"' "$s"
}
string_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  printf '%s' "$s"
}
case "$GAME_DIR" in
  *$'\n'*|*$'\r'*|*$'\t'*) echo "error: the game folder's path contains a line break or tab; move it to a simpler path" >&2; exit 1 ;;
esac

EXEC="$(exec_quote "$RUN")"
if [[ $NVIDIA == 1 ]]; then
  # NVIDIA PRIME render offload, as in TEST-NOTES (the hybrid-graphics laptop's RTX GPU).
  EXEC="env __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia $EXEC"
fi
mkdir -p "$APPS" "$ICONS"
install -m 0644 "$GAME_DIR/rbsb-tower.svg" "$ICON"
tmp="$(mktemp "$APPS/.rbsb-tower.desktop.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<DESKTOP
[Desktop Entry]
Type=Application
Version=1.5
Name=$NAME
GenericName=Tower Building Game
Comment=Build and run a living tower (offline, no account). Created By Shane BlackbuRn
Exec=$EXEC
Path=$(string_escape "$GAME_DIR")
Icon=rbsb-tower
Terminal=false
Categories=Game;Simulation;
Keywords=tower;building;simulation;lift;elevator;
StartupNotify=true
$MARK
DESKTOP
chmod 0644 "$tmp"
mv -f "$tmp" "$ENTRY"
trap - EXIT
refresh
echo "Added RBSB-Tower to the application menu (Games)."
echo "  Entry: $ENTRY"
echo "  Runs:  $RUN$([[ $NVIDIA == 1 ]] && echo "   (NVIDIA PRIME render offload)")"
if [[ $TEST_PROFILE == 1 ]]; then
  echo "  Saves: this folder's test-profile ($GAME_DIR/test-profile/RBSB-Tower)"
else
  echo "  Saves: your normal profile (${XDG_DATA_HOME:-$HOME/.local/share}/RBSB-Tower)"
fi
echo "If you move or delete this folder, run ./install-desktop-entry.sh --remove (or run it again from the new folder)."
