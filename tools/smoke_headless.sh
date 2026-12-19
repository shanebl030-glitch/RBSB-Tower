#!/usr/bin/env bash
# Headless smoke test: boots the real main scene with no display for ~5 seconds and fails
# on any script/engine error or non-zero exit.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
mkdir -p test-output
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
timeout 120 "$GODOT" --headless --path . --quit-after 300 > test-output/smoke-headless.txt 2>&1
code=$?
if [[ $code -ne 0 ]] || grep -qE "SCRIPT ERROR|^ERROR:|Parse Error" test-output/smoke-headless.txt; then
  echo "SMOKE FAIL (exit $code)"; cat test-output/smoke-headless.txt; exit 1
fi
echo "SMOKE PASS: main scene booted headless for 300 frames without errors"
