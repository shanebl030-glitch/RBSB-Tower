#!/usr/bin/env bash
# Repeatable dense-tower benchmark on the exported Linux build (158 rooms, fixed camera path,
# vsync off) under a virtual X display. Results: test-output/bench/benchmark-<tag>.json
# Usage: tools/benchmark.sh [WxH] [seconds] [hide-list e.g. backdrop,anim]
set -uo pipefail
cd "$(dirname "$0")/.."
RES="${1:-1920x1080}"
SECS="${2:-60}"
HIDE="${3:-}"
TAG="$RES${HIDE:+-no-${HIDE//,/-}}"
OUT="$(pwd)/test-output/bench"
mkdir -p "$OUT"
timeout $((SECS + 120)) xvfb-run -a -s "-screen 0 ${RES}x24" build/linux/RBSB-Tower.x86_64 --resolution "$RES" --position 0,0 \
  -- --qa=benchmark --qa-seconds="$SECS" --qa-out="$OUT" --qa-tag="$TAG" ${HIDE:+--qa-hide=$HIDE} > "$OUT/log-$TAG.txt" 2>&1
code=$?
python3 - "$OUT/benchmark-$TAG.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); f = d["frame_ms"]
print(f"{sys.argv[1].rsplit('/',1)[1]}: avg {f['avg']:.1f} ms ({f['avg_fps']:.1f} fps) p50 {f['p50']:.1f} p95 {f['p95']:.1f} p99 {f['p99']:.1f} max {f['max']:.1f} | draws {d['draw_calls_last_frame']:.0f} | RSS {d['process_rss_mb']:.0f} MB")
for k in ("render_cpu_ms", "render_gpu_ms", "script_process_ms"):
    if d.get(k): print(f"    {k}: avg {d[k]['avg']:.2f} p95 {d[k]['p95']:.2f}")
PY
exit $code
