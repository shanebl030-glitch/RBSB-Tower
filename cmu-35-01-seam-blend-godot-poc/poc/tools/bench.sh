#!/usr/bin/env bash
# Repeatable benchmark matrix. Usage: tools/bench.sh OUTDIR [ASSETS_DIR]   (needs an X display; uses xvfb-run if DISPLAY is unset)
# Every run: fixed random seed (same layout), 3 s warm-up, 10 s measured, 1600x900 window, vsync off.
# Created By Shane BlackbuRn
set -uo pipefail; P="$(cd "$(dirname "$0")/.." && pwd)"; OUT="${1:?OUTDIR}"; A="${2:-$P/assets}"; mkdir -p "$OUT"
BIN="$P/build/rbsb_char_poc.x86_64"; RUN=(); [[ -z "${DISPLAY:-}" ]] && RUN=(xvfb-run -a -s "-screen 0 1600x900x24")
SPRITE_N="${SPRITE_N:-100 250 500 1000}"; MESH_N="${MESH_N:-25 50 100}"; PXS="${PXS:-40 80 120}"
one() { local m=$1 n=$2 px=$3 f="$OUT/${1}_${2}_${3}px.json"
  timeout -s INT 600 "${RUN[@]}" "$BIN" --resolution 1600x900 --log-file "$OUT/${m}_${n}_${px}px.log" -- --assets="$A" \
    --mode="$m" --count="$n" --px="$px" --seconds=10 --warmup=3 --out="$f" >/dev/null 2>&1
  if [[ -f "$f" ]]; then python3 -c "import json;d=json.load(open('$f'));print(f\"{d['mode']:7s} n={d['count']:5d} px={d['char_px']:4.0f}  fps={d['fps_avg']:7.1f}  p95={d['frame_ms_p95']:6.1f} ms  draws={d['draw_calls']:.0f}\")"
  else echo "$m n=$n px=$px  NO RESULT (see log)"; fi; }
for px in $PXS; do for n in $SPRITE_N; do one sprite "$n" "$px"; done; done
for px in $PXS; do for n in $MESH_N; do one mesh3d "$n" "$px"; done; done
