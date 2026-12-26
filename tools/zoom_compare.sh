#!/usr/bin/env bash
# U4c / James 8055239643: short zoom comparison on the owner's own hardware.
# Runs the exported game's built-in "zoom-compare" scenario (a synthetic tower, never a save) on
# the integrated GPU and then on the NVIDIA GPU (PRIME offload), at the native resolution, with
# the same speed and frame cap. Each view (wide, mid, close) runs SECONDS seconds after a REST-
# second idle pause, so one run takes about 3 x (SECONDS + REST) seconds: short on purpose, so the
# laptop is never held at high temperature. Nothing is uploaded; results stay in OUT.
#
#   tools/zoom_compare.sh /path/to/RBSB-Tower.x86_64 [SPEED=1] [SECONDS=20] [REST=15]
#
# Watch your usual monitor (e.g. SysMonitor) as well; the game also records the temperature and
# fan sensors Linux exposes, at the start and end of each view.
# Created By Shane BlackbuRn
set -euo pipefail
GAME="${1:?usage: $0 /path/to/RBSB-Tower.x86_64 [speed] [seconds] [rest]}"
SPEED="${2:-1}"
SECONDS_PER_VIEW="${3:-20}"
REST="${4:-15}"
RES="${RES:-2560x1600}"
FPS="${FPS:-60}"
OUT="${OUT:-$HOME/RBSB-Tower-zoom-test/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT/intel" "$OUT/nvidia"
common=(--resolution "$RES" -- --qa=zoom-compare --qa-speed="$SPEED" --qa-seconds="$SECONDS_PER_VIEW"
	--qa-rest="$REST" --qa-max-fps="$FPS" --qa-vsync=off)
echo "== Integrated GPU (default) =="
"$GAME" "${common[@]}" --qa-out="$OUT/intel" --qa-tag=intel | grep -E "^ZOOM|^QA " || true
echo "Cooling pause (60 s)..."
sleep 60
echo "== NVIDIA GPU (PRIME offload) =="
__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia \
	"$GAME" "${common[@]}" --qa-out="$OUT/nvidia" --qa-tag=nvidia | grep -E "^ZOOM|^QA " || true
echo "Results: $OUT (zoom-compare-*.json and screenshots). Paste the ZOOM lines; no save is involved."
