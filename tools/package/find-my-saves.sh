#!/usr/bin/env bash
# RBSB-Tower: where are my towers? - Created By Shane BlackbuRn
#
# Lists every place on this computer that holds RBSB-Tower saves, newest first, with each slot's
# game day and time, balance, rooms, people and when it was saved (read by this build), and what
# each RBSB-Tower shortcut or menu entry starts and which saves it opens. Nothing is changed,
# nothing is sent anywhere. Use it to see which place holds your current tower before
# ./backup-my-saves.sh --from ... and ./copy-saves-to-test-profile.sh --from ...
#
# Usage:  ./find-my-saves.sh [extra folder to search ...]
# Searches the normal profile (~/.local/share/RBSB-Tower) and every build folder's test-profile
# under your home folder (up to 6 levels deep; hidden folders skipped) and any folder given.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=save-locations.sh
source "$HERE/save-locations.sh"
list="$(rbsb_find_save_dirs "$@")"
if [[ -z "$list" ]]; then
  echo "No RBSB-Tower saves found (normal profile: $(rbsb_normal_saves); no test-profile under $HOME)."
  rbsb_list_launchers
  exit 0
fi
echo "RBSB-Tower saves on this computer, newest first:"
while IFS= read -r d; do
  label="$(rbsb_label "$d")"
  [[ "$d" == "$(cd "$HERE" && pwd -P)/test-profile/RBSB-Tower/saves" ]] && label="$label (THIS build)"
  echo
  echo "* $label"
  echo "  $d"
  rbsb_describe "$d" "$HERE/RBSB-Tower.x86_64"
done <<< "$list"
echo
launchers="$(rbsb_list_launchers)"
if [[ -n "$launchers" ]]; then
  echo "RBSB-Tower shortcuts and menu entries (what each one starts and which saves it opens):"
  echo "$launchers"
else
  echo "No RBSB-Tower shortcuts or menu entries found on the desktop or in the menu folder."
fi
echo
echo "Next: ./backup-my-saves.sh --from <build folder>   then   ./copy-saves-to-test-profile.sh --from <build folder>"
