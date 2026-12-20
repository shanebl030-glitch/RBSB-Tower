#!/usr/bin/env bash
# Runs the in-game screenshot + layout scenario on the exported Linux build at each
# acceptance resolution, using a virtual X display (Xvfb). Output: test-output/screens/.
# Usage: tools/qa_screens.sh [WxH ...]
set -uo pipefail
cd "$(dirname "$0")/.."
BIN=build/linux/RBSB-Tower.x86_64
OUT="$(pwd)/test-output/screens"
mkdir -p "$OUT"
RES=("$@")
[[ ${#RES[@]} -eq 0 ]] && RES=(1024x768 1280x1024 1600x1200 1920x1080 2560x1440 2560x1600 3840x2160)
status=0
for r in "${RES[@]}"; do
  echo "== $r"
  timeout 600 xvfb-run -a -s "-screen 0 ${r}x24" "$BIN" --resolution "$r" --position 0,0 \
    -- --qa=screenshots --qa-out="$OUT" --qa-tag="$r" > "$OUT/log-$r.txt" 2>&1
  code=$?
  grep -E "^QA |^  - " "$OUT/log-$r.txt"
  [[ $code -ne 0 ]] && status=1
done
exit $status
