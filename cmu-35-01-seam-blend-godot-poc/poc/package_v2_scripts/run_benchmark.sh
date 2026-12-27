#!/usr/bin/env bash
# Benchmark matrix (~8 min): sprite 100/250/500/1000 and 3D 25/50/100 people, each at 40/80/120 px character height,
# 1600x900 window, vsync off requested, no frame cap, fixed layout seed, 3 s warm-up + 10 s measured per run.
# Usage:  ./run_benchmark.sh               (default GPU)
#         GPU=nvidia ./run_benchmark.sh    (NVIDIA via PRIME render offload, this run only)
# Stop at any time with Ctrl+C. Results: results/<date-time>_<gpu>/summary.txt    Created By Shane BlackbuRn
source "$(dirname "$0")/_env.sh"; cd "$HERE"
OUT="results/$(date +%Y%m%d-%H%M%S)_$RBSB_GPU_LABEL"; mkdir -p "$OUT"
child=""
stop() { echo; echo "Stopped. Partial results are in $OUT"; [[ -n "$child" ]] && kill -INT "$child" 2>/dev/null; wait 2>/dev/null; exit 130; }
trap stop INT TERM
S="$OUT/summary.txt"
{ echo "RBSB character PoC benchmark v2 - Created By Shane BlackbuRn"; echo "date: $(date '+%Y-%m-%d %H:%M %Z')   GPU choice: $RBSB_GPU_LABEL"
  echo "conditions: 1600x900 window requested, vsync off requested, frame cap 0 (none), seed fixed, warm-up 3 s, measured 10 s per run"
  ac=$(cat /sys/class/power_supply/A*/online 2>/dev/null | head -1); case "$ac" in 1) ac=yes ;; 0) ac="NO - on battery (results will be lower)" ;; *) ac=unknown ;; esac
  echo "on mains power: $ac"; } > "$S"
one() { local m=$1 n=$2 px=$3 f="$OUT/${1}_${2}_${3}px.json"
  timeout -s INT 600 "$BIN" --audio-driver Dummy --resolution 1600x900 --log-file "$OUT/${m}_${n}_${px}px.log" -- --assets="$HERE/assets" \
    --mode="$m" --count="$n" --px="$px" --seconds=10 --warmup=3 --out="$f" >/dev/null 2>&1 & child=$!; wait $child; rc=$?; child=""
  # a run killed by a signal (Ctrl+C etc.) stops the whole benchmark; 124 = the 10-minute safety timeout
  if (( rc > 128 )) || { (( rc == 2 )) && [[ ! -f "$f" ]]; }; then stop; fi
  if [[ -f "$f" ]]; then python3 -c "import json;d=json.load(open('$f'));print(f\"{d['mode']:7s} n={d['count']:5d} px={d['char_px']:4.0f}  fps={d['fps_avg']:7.1f}  p50={d['frame_ms_p50']:6.1f} ms  p95={d['frame_ms_p95']:6.1f} ms  draws={d['draw_calls']:.0f}\")" | tee -a "$S"
  else echo "$m n=$n px=$px  NO RESULT (see $OUT/${m}_${n}_${px}px.log)" | tee -a "$S"; fi; }
for px in 40 80 120; do for n in 100 250 500 1000; do one sprite $n $px; done; done
for px in 40 80 120; do for n in 25 50 100; do one mesh3d $n $px; done; done
python3 - "$OUT" <<'PY' | tee -a "$S"
import json, glob, sys
fs = sorted(glob.glob(sys.argv[1] + "/*.json"))
if not fs: print("no results"); sys.exit()
d = json.load(open(fs[0])); r = d.get('screen_refresh_hz'); hz = f"{r:.0f}" if isinstance(r, (int, float)) and r > 0 else "unknown"; vs = {0: "off", 1: "ON", 2: "adaptive", 3: "mailbox"}
print(f"GPU: {d['gpu']} ({d['gpu_vendor']}) | driver: {d['driver']} | renderer: {d['rendering_method']} / {d['rendering_driver']} | display: {d['display_server']}")
print(f"CPU: {d['cpu']} x{d['cpu_threads']} threads | Godot {d['godot']}")
print(f"window: {d['window_size'][0]}x{d['window_size'][1]} (viewport {int(d['viewport'][0])}x{int(d['viewport'][1])}) | screen {d['screen_size'][0]}x{d['screen_size'][1]} @ {hz} Hz | vsync actually {vs.get(d['vsync_mode_actual'], d['vsync_mode_actual'])} | frame cap {d['max_fps_cap']}")
print(f"profile kept inside package folder: {d['profile_inside_package']}")
if d['gpu_label_requested'] == "nvidia" and "nvidia" not in (d['gpu'] + d['gpu_vendor']).lower():
    print("WARNING: NVIDIA was requested but Godot reports a different GPU - PRIME offload did not take effect.")
if d['vsync_mode_actual'] != 0: print("WARNING: the driver kept vsync on, so fps may be capped at the screen refresh rate.")
PY
echo "Done. Post this file: $S"
