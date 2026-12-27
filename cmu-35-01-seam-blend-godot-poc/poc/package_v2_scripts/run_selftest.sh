#!/usr/bin/env bash
# Checks every drawn character is at its simulated position and faces its walking direction (~30 s).
# Usage: ./run_selftest.sh            (or  GPU=nvidia ./run_selftest.sh)      Created By Shane BlackbuRn
source "$(dirname "$0")/_env.sh"; cd "$HERE"; rc=0; mkdir -p logs
for m in sprite mesh3d; do
  timeout -s INT 300 "$BIN" --audio-driver Dummy --resolution 1600x900 --quit-after 400 --log-file "logs/selftest_$m.log" -- --assets="$HERE/assets" \
    --mode=$m --demo=1 --px=120 --selftest=1 --seconds=1 --warmup=0.5 >/dev/null 2>&1
  grep -E "^SELFTEST" "logs/selftest_$m.log" || { echo "SELFTEST $m: no result (see logs/selftest_$m.log)"; rc=1; }
  grep -q "^SELFTEST PASS" "logs/selftest_$m.log" || rc=1
done
grep -h "^OpenGL API" logs/selftest_sprite.log | head -1
exit $rc
