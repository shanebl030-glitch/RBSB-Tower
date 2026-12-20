#!/usr/bin/env bash
# RBSB-Tower hardware benchmark - Created By Shane BlackbuRn
#
# Runs the built-in dense-tower benchmark (158 rooms, fixed camera path) on THIS computer and
# writes a report. Non-destructive: needs no sudo, changes no drivers, display settings or
# saves. GPU selection only uses per-command environment variables for the runs below.
#
# Usage (from the extracted game folder):
#   ./bench-this-pc.sh            full run: 60 s per measurement (about 8 minutes in total)
#   ./bench-this-pc.sh --quick    20 s per measurement (about 3 minutes)
#
# Each run opens the game fullscreen at the desktop's native resolution. Leave the computer
# alone while it runs (moving the mouse is fine). Close other heavy programs first.
# For laptops: plug in the charger, because battery power-saving lowers GPU speed.
set -uo pipefail
cd "$(dirname "$0")"
SECS=60
[[ "${1:-}" == "--quick" ]] && SECS=20
OUT="$HOME/rbsb-bench-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
BIN=./RBSB-Tower.x86_64
[[ -x "$BIN" ]] || chmod +x "$BIN"
REPORT="$OUT/REPORT.txt"

{
  echo "RBSB-Tower hardware benchmark - Created By Shane BlackbuRn"
  echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)   Build: $(basename "$(pwd)")"
  echo "OS: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")   Kernel: $(uname -r)"
  echo "Session: ${XDG_SESSION_TYPE:-unknown}   Desktop: ${XDG_CURRENT_DESKTOP:-unknown}"
  echo "Power: $(cat /sys/class/power_supply/AC*/online 2>/dev/null | head -1 | sed 's/1/on mains/;s/0/ON BATTERY/' || echo unknown)"
  echo "Seconds per measurement: $SECS"
  echo
} > "$REPORT"

# run <label> [env assignments...]
run() {
  local label="$1"; shift
  for mode in uncapped vsync cap60; do
    local args=()
    case $mode in
      uncapped) args=(--qa-vsync=off --qa-max-fps=0) ;;
      vsync)    args=(--qa-vsync=on  --qa-max-fps=0) ;;
      cap60)    args=(--qa-vsync=off --qa-max-fps=60) ;;
    esac
    local tag="$label-$mode"
    echo "== $tag (about $((SECS + 15)) s)"
    env "$@" "$BIN" --fullscreen -- --qa=benchmark --qa-seconds="$SECS" "${args[@]}" \
      --qa-out="$OUT" --qa-tag="$tag" > "$OUT/log-$tag.txt" 2>&1
    local code=$?
    {
      echo "[$tag] exit=$code"
      grep -E "^BENCH|^QA " "$OUT/log-$tag.txt" || echo "  (no benchmark output - see log-$tag.txt)"
      echo
    } >> "$REPORT"
  done
}

run default-gpu
# NVIDIA PRIME render offload (proprietary driver), only for these commands.
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
  run nvidia-offload __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia
  if ! grep -q 'gpu="[^"]*NVIDIA' "$REPORT"; then
    echo "NOTE: NVIDIA offload was requested but the game did not report an NVIDIA GPU." >> "$REPORT"
  fi
else
  echo "NVIDIA offload: skipped (no working nvidia-smi)." >> "$REPORT"
fi

echo
cat "$REPORT"
echo "Full results (JSON and logs): $OUT"
echo "Please post REPORT.txt (and the JSON files if asked) on the GitHub pull request."
