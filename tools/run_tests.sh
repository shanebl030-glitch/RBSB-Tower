#!/usr/bin/env bash
# Runs the automated unit + integration suite headlessly. Exit code 0 = all passed.
# Results: console summary and test-output/test-results.json
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . --script res://tests/run_tests.gd "$@" 2>&1 | tee test-output.log.tmp
status=${PIPESTATUS[0]}
mkdir -p test-output && mv test-output.log.tmp test-output/test-log.txt
exit "$status"
