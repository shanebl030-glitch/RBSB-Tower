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
#
# Every measurement is validated on its own: exit status, timeout, a fresh result file, the GPU
# the game actually used (NVIDIA for offload runs; not a software renderer), fullscreen at the
# screen's resolution, and the requested vsync / frame cap. Each gets PASS, FAIL or SKIPPED.
# Exit status: 0 = every measurement that ran passed (unavailable hardware is SKIPPED, not a
# failure); 1 = at least one measurement failed; 2 = the script could not run at all.
#
# Test hooks (used by the automated regression test; not needed for normal use):
#   RBSB_BENCH_BIN   game executable (default ./RBSB-Tower.x86_64)
#   RBSB_BENCH_OUT   output folder (default ~/rbsb-bench-<date>)
#   RBSB_NVIDIA_SMI  nvidia-smi command (default nvidia-smi)
#   RBSB_BENCH_SECS  seconds per measurement (overrides --quick)
#   RBSB_BENCH_GRACE extra seconds allowed per run before it is stopped (default 120)
#   RBSB_BENCH_CHECKER interpreter for the per-run result check (default python3)
set -uo pipefail
cd "$(dirname "$0")"
SECS=60
[[ "${1:-}" == "--quick" ]] && SECS=20
SECS="${RBSB_BENCH_SECS:-$SECS}"
GRACE="${RBSB_BENCH_GRACE:-120}"
CHECKER="${RBSB_BENCH_CHECKER:-python3}"
BIN="${RBSB_BENCH_BIN:-./RBSB-Tower.x86_64}"
SMI="${RBSB_NVIDIA_SMI:-nvidia-smi}"
OUT="${RBSB_BENCH_OUT:-$HOME/rbsb-bench-$(date +%Y%m%d-%H%M%S)}"

command -v python3 >/dev/null 2>&1 || { echo "error: python3 is required to check the results" >&2; exit 2; }
[[ -e "$BIN" ]] || { echo "error: $BIN not found - run this from the game folder" >&2; exit 2; }
[[ -x "$BIN" ]] || chmod +x "$BIN" 2>/dev/null || { echo "error: cannot make $BIN executable" >&2; exit 2; }
mkdir -p "$OUT" || { echo "error: cannot create $OUT" >&2; exit 2; }
REPORT="$OUT/REPORT.txt"
STATUS_FILE="$OUT/status.tsv"
: > "$STATUS_FILE"

{
  echo "RBSB-Tower hardware benchmark - Created By Shane BlackbuRn"
  echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)   Build: $(basename "$(pwd)")"
  echo "OS: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")   Kernel: $(uname -r)"
  echo "Session: ${XDG_SESSION_TYPE:-unknown}   Desktop: ${XDG_CURRENT_DESKTOP:-unknown}"
  power="unknown"
  for f in /sys/class/power_supply/A*/online; do
    [[ -r "$f" ]] || continue
    [[ "$(cat "$f")" == 1 ]] && power="on mains" || power="ON BATTERY (results will be lower)"
    break
  done
  echo "Power: $power"
  echo "Seconds per measurement: $SECS"
  echo
} > "$REPORT"

# Checks one measurement's result file. Prints exactly one line, "PASS|detail" or
# "FAIL|reason; reason", and exits 0. Any malformed or missing required field is a FAIL; any
# unexpected error is caught and reported as a FAIL. The caller also treats a non-zero exit or
# any other output as a FAIL, so the check can never "fail open".
check_result() { # check_result <json> <expect: any|nvidia> <vsync on|off> <max_fps>
  "$CHECKER" - "$@" <<'PY'
import json, math, sys

def main():
    path, expect, vsync, max_fps = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
    try:
        with open(path) as fh:
            d = json.load(fh)
    except Exception as e:
        return f"FAIL|result file unreadable ({type(e).__name__})"
    problems = []

    def is_int(v):
        return isinstance(v, int) and not isinstance(v, bool)

    def is_num(v):
        return (is_int(v) or isinstance(v, float)) and math.isfinite(v)

    def dims(v):
        return isinstance(v, list) and len(v) == 2 and all(is_int(x) and x > 0 for x in v)

    if not isinstance(d, dict):
        return "FAIL|result file is not a JSON object"
    env = d.get("environment")
    f = d.get("frame_ms")
    if not isinstance(env, dict):
        return "FAIL|result file has no environment section"
    if not isinstance(f, dict):
        return "FAIL|result file has no frame_ms section"
    # Required fields, with types, before anything is compared or formatted.
    for key in ("adapter", "adapter_vendor", "window_mode"):
        if not isinstance(env.get(key), str):
            problems.append(f"environment.{key} missing or not text")
    for key in ("window_size", "screen_size"):
        if not dims(env.get(key)):
            problems.append(f"environment.{key} missing or not two positive whole numbers")
    if not isinstance(d.get("vsync"), str):
        problems.append("vsync missing or not text")
    if not is_int(d.get("max_fps")):
        problems.append("max_fps missing or not a whole number")
    if not (is_int(f.get("frames")) and f["frames"] > 0):
        problems.append("frame_ms.frames missing or not a positive whole number")
    for key in ("avg", "avg_fps", "p50", "p95", "p99", "max"):
        if not (is_num(f.get(key)) and f[key] > 0):
            problems.append(f"frame_ms.{key} missing or not a positive finite number")
    if problems:
        return "FAIL|malformed result: " + "; ".join(problems)

    gpu = f'{env["adapter"]} / {env["adapter_vendor"]}'
    low = gpu.lower()
    if expect == "nvidia" and "nvidia" not in low:
        problems.append(f"expected the NVIDIA GPU but the game used {gpu}")
    if any(s in low for s in ("llvmpipe", "softpipe", "swiftshader", "software")):
        problems.append(f"software renderer in use ({gpu})")
    if env["window_mode"] not in ("fullscreen", "exclusive-fullscreen"):
        problems.append(f"not fullscreen (mode {env['window_mode']})")
    if env["window_size"] != env["screen_size"]:
        problems.append(f"window {env['window_size']} does not fill screen {env['screen_size']}")
    if d["vsync"] != ("enabled" if vsync == "on" else "disabled"):
        problems.append(f"vsync is {d['vsync']} but {vsync} was requested (the graphics driver may not allow changing it)")
    if d["max_fps"] != max_fps:
        problems.append(f"frame cap {d['max_fps']} but {max_fps} was requested")
    if problems:
        return "FAIL|" + "; ".join(problems)
    return (f'PASS|{gpu}, {env["window_size"][0]}x{env["window_size"][1]}, avg {f["avg"]:.2f} ms '
            f'({f["avg_fps"]:.1f} fps), p95 {f["p95"]:.2f}, p99 {f["p99"]:.2f}')

try:
    verdict = main()
except Exception as e:  # never let an unexpected error drop a measurement
    verdict = f"FAIL|result check error ({type(e).__name__})"
print(" ".join(verdict.split()))  # one line, no tabs
PY
}

record() { # record <tag> <PASS|FAIL|SKIPPED> <detail>
  local detail="${3//$'\t'/ }"
  printf '%s\t%s\t%s\n' "$1" "$2" "${detail//$'\n'/ }" >> "$STATUS_FILE"
}

# run <label> <expect: any|nvidia> [env assignments...]
run() {
  local label="$1" expect="$2"; shift 2
  for mode in uncapped vsync cap60; do
    local vs fps
    case $mode in
      uncapped) vs=off; fps=0 ;;
      vsync)    vs=on;  fps=0 ;;
      cap60)    vs=off; fps=60 ;;
    esac
    local tag="$label-$mode"
    local json="$OUT/benchmark-$tag.json" log="$OUT/log-$tag.txt"
    rm -f "$json" "$OUT/qa-benchmark-$tag-result.json"
    echo "== $tag (about $((SECS + 15)) s)"
    timeout --kill-after=10 "$((SECS + GRACE))" env "$@" "$BIN" --fullscreen -- --qa=benchmark \
      --qa-seconds="$SECS" --qa-vsync="$vs" --qa-max-fps="$fps" --qa-out="$OUT" --qa-tag="$tag" > "$log" 2>&1
    local code=$?
    local status detail
    if [[ $code -eq 124 || $code -eq 137 ]]; then
      status=FAIL; detail="did not finish within $((SECS + GRACE)) s and was stopped"
    elif [[ $code -ne 0 ]]; then
      status=FAIL; detail="game exited with status $code (see log-$tag.txt)"
    elif [[ ! -s "$json" ]]; then
      status=FAIL; detail="no result file was written (see log-$tag.txt)"
    elif ! grep -q "^BENCH " "$log"; then
      status=FAIL; detail="no BENCH output (see log-$tag.txt)"
    else
      local verdict vcode
      verdict="$(check_result "$json" "$expect" "$vs" "$fps" 2> "$OUT/check-$tag.err")"
      vcode=$?
      if [[ $vcode -ne 0 ]]; then
        status=FAIL; detail="result check failed to run (exit $vcode; see check-$tag.err)"
      elif [[ "$verdict" =~ ^(PASS|FAIL)\|.+$ && "$verdict" != *$'\n'* ]]; then
        status="${verdict%%|*}"; detail="${verdict#*|}"
      else
        status=FAIL; detail="result check gave no valid verdict (see check-$tag.err)"
      fi
      [[ -s "$OUT/check-$tag.err" ]] || rm -f "$OUT/check-$tag.err"
    fi
    record "$tag" "$status" "$detail"
    {
      echo "[$tag] $status - $detail"
      grep -E "^BENCH" "$log" | sed 's/^/    /'
      echo
    } >> "$REPORT"
  done
}

run default-gpu any
# NVIDIA PRIME render offload (proprietary driver), only for these commands.
if command -v "$SMI" >/dev/null 2>&1 && "$SMI" -L >/dev/null 2>&1; then
  run nvidia-offload nvidia __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia
else
  for mode in uncapped vsync cap60; do
    record "nvidia-offload-$mode" SKIPPED "no working NVIDIA driver (nvidia-smi) on this computer"
  done
  echo "[nvidia-offload-*] SKIPPED - no working NVIDIA driver (nvidia-smi) on this computer" >> "$REPORT"
  echo >> "$REPORT"
fi

# Reconcile: exactly one terminal status for each of the six expected measurements, and nothing
# else. Anything missing, duplicated, unknown or malformed makes the result INCOMPLETE.
EXPECTED_TAGS="default-gpu-uncapped default-gpu-vsync default-gpu-cap60 nvidia-offload-uncapped nvidia-offload-vsync nvidia-offload-cap60"
read -r pass fail skip bad <<< "$(python3 - "$STATUS_FILE" $EXPECTED_TAGS <<'PY'
import sys
path, expected = sys.argv[1], sys.argv[2:]
counts = {"PASS": 0, "FAIL": 0, "SKIPPED": 0}
seen = {}
bad = 0
for line in open(path, encoding="utf-8", errors="replace"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) != 3 or parts[1] not in counts or not parts[2].strip():
        bad += 1
        continue
    seen[parts[0]] = seen.get(parts[0], 0) + 1
    counts[parts[1]] += 1
bad += sum(1 for t in expected if seen.get(t, 0) != 1)
bad += sum(1 for t in seen if t not in expected)
print(counts["PASS"], counts["FAIL"], counts["SKIPPED"], bad)
PY
)"
if [[ -z "${bad:-}" || "$bad" -ne 0 ]]; then
  overall="INCOMPLETE - the result list does not account for exactly the six expected measurements; do not use these figures"; code=1
elif [[ $fail -gt 0 ]]; then overall="INCOMPLETE - $fail measurement(s) failed; do not use these figures as a full result"; code=1
elif [[ $pass -eq 0 ]]; then overall="INCOMPLETE - nothing was measured"; code=1
else overall="COMPLETE - every measurement that ran passed"; code=0; fi
{
  echo "SUMMARY: $pass passed, $fail failed, $skip skipped"
  echo "OVERALL: $overall"
} >> "$REPORT"

echo
cat "$REPORT"
echo "Full results (JSON and logs): $OUT"
echo "Please post REPORT.txt (and the JSON files if asked) on the GitHub pull request."
exit $code
