#!/usr/bin/env bash
# Cross-process save/load check: process 1 builds a tower and saves it; the process exits;
# process 2 (a completely fresh engine instance) loads the save and its backup from disk and
# compares them with what was written. Uses a temporary folder, never the player's saves.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
mkdir -p test-output
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
log=test-output/persist-check.txt
: > "$log"
for phase in write verify; do
  timeout 120 "$GODOT" --headless --path . --script res://tools/persist_check.gd -- --phase=$phase --dir="$dir" >> "$log" 2>&1
  code=$?
  if [[ $code -ne 0 ]] || grep -qE "SCRIPT ERROR|^ERROR:|Parse Error" "$log"; then
    echo "PERSIST CHECK FAIL in phase '$phase' (exit $code)"; cat "$log"; exit 1
  fi
done
grep "persist_check" "$log"
echo "PERSIST CHECK PASS: save written by one process restored exactly by a fresh process"
