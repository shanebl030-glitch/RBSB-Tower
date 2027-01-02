#!/usr/bin/env bash
# RBSB-Tower B1 people benchmark: Classic vs MakeHuman sprites - Created By Shane BlackbuRn
#
# Measures what the MakeHuman preview people cost on THIS computer. It runs the game's built-in
# "zoom-compare" scenario: a synthetic busy tower, never one of your saves. It is measured at
# wide, mid and close zoom, at about 600 and about 1,000 people, once with Classic people and once
# with MakeHuman people. This happens on the default (Intel) GPU and, if the NVIDIA driver works,
# on the NVIDIA GPU via PRIME offload.
#
# Non-destructive:
#   - no sudo, no driver or display changes;
#   - the game runs with its own throw-away profile in ./b1-bench-profile, so your normal saves and
#     settings in ~/.local/share/RBSB-Tower are never read or written;
#   - nothing is uploaded.
#
# Needs the PRIVATE package, which holds the people_atlas folder beside the game. A public build
# has no MakeHuman people, so the script stops with a clear message.
#
# Usage (from the extracted private package folder):
#   ./b1-bench.sh           20 s per zoom view, 10 s rest between views (about 25 minutes, both GPUs)
#   ./b1-bench.sh --quick   8 s per view, 5 s rest (about 10 minutes)
#
# Leave the computer alone while it runs (moving the mouse is fine), plug in the charger, and
# close other heavy programs. There is a 20 s cooling pause between runs.
#
# Every run is checked on its own:
#   - exit status and timeout, and a fresh result file;
#   - the GPU actually used (NVIDIA for offload runs; never a software renderer);
#   - fullscreen at the screen's resolution;
#   - the requested people style and population;
#   - MakeHuman sprites actually drawn;
#   - an identical simulation at every zoom.
# Classic and MakeHuman must also end in the same simulation state: the people style changes only
# the picture.
#
# Exit status: 0 = every run that ran passed (missing NVIDIA is SKIPPED, not a failure);
# 1 = at least one run failed; 2 = the script could not run at all.
#
# Test hooks (used by tools/tests/test_b1_bench_script.sh):
#   RBSB_BENCH_BIN, RBSB_BENCH_OUT, RBSB_NVIDIA_SMI, RBSB_BENCH_SECS, RBSB_BENCH_REST,
#   RBSB_BENCH_GRACE, RBSB_BENCH_COOL (cooling pause, s), RBSB_ATLAS_DIR
set -uo pipefail
cd "$(dirname "$0")"
SECS=20; REST=10
[[ "${1:-}" == "--quick" ]] && { SECS=8; REST=5; }
SECS="${RBSB_BENCH_SECS:-$SECS}"
REST="${RBSB_BENCH_REST:-$REST}"
GRACE="${RBSB_BENCH_GRACE:-180}"
COOL="${RBSB_BENCH_COOL:-20}"
BIN="${RBSB_BENCH_BIN:-./RBSB-Tower.x86_64}"
SMI="${RBSB_NVIDIA_SMI:-nvidia-smi}"
ATLAS="${RBSB_ATLAS_DIR:-./people_atlas}"
OUT="${RBSB_BENCH_OUT:-$HOME/rbsb-b1-bench-$(date +%Y%m%d-%H%M%S)}"

command -v python3 >/dev/null 2>&1 || { echo "error: python3 is required to check the results" >&2; exit 2; }
[[ -e "$BIN" ]] || { echo "error: $BIN not found - run this from the game folder" >&2; exit 2; }
[[ -x "$BIN" ]] || chmod +x "$BIN" 2>/dev/null || { echo "error: cannot make $BIN executable" >&2; exit 2; }
[[ -s "$ATLAS/people_atlas.json" ]] || {
  echo "error: MakeHuman people are not installed ($ATLAS/people_atlas.json missing)." >&2
  echo "       This benchmark needs the PRIVATE B1 package; a public build has Classic people only." >&2
  exit 2; }
mkdir -p "$OUT" || { echo "error: cannot create $OUT" >&2; exit 2; }
PROFILE="$(pwd)/b1-bench-profile"
mkdir -p "$PROFILE" || { echo "error: cannot create $PROFILE" >&2; exit 2; }
REPORT="$OUT/REPORT.txt"
STATUS_FILE="$OUT/status.tsv"
: > "$STATUS_FILE"

{
  echo "RBSB-Tower B1 people benchmark (Classic vs MakeHuman) - Created By Shane BlackbuRn"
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
  echo "Seconds per view: $SECS   Rest between views: $REST s"
  echo
} > "$REPORT"

# check_result <json> <expect any|nvidia> <style> <min_population>
# Prints exactly one line "PASS|detail" or "FAIL|reason; reason" and exits 0 (never fails open).
check_result() {
  python3 - "$@" <<'PY'
import json, math, sys

def num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)

def main():
    path, expect, style, min_pop = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
    try:
        d = json.load(open(path))
    except Exception as e:
        return f"FAIL|result file unreadable ({type(e).__name__})"
    if not isinstance(d, dict) or not isinstance(d.get("environment"), dict) or not isinstance(d.get("views"), list):
        return "FAIL|result file is missing environment or views"
    env, views, p = d["environment"], d["views"], []
    gpu = f'{env.get("adapter")} / {env.get("adapter_vendor")}'
    low = gpu.lower()
    if expect == "nvidia" and "nvidia" not in low:
        p.append(f"expected the NVIDIA GPU but the game used {gpu}")
    if any(s in low for s in ("llvmpipe", "softpipe", "swiftshader", "software")):
        p.append(f"software renderer in use ({gpu})")
    if env.get("window_mode") not in ("fullscreen", "exclusive-fullscreen"):
        p.append(f"not fullscreen (mode {env.get('window_mode')})")
    if env.get("window_size") != env.get("screen_size"):
        p.append(f"window {env.get('window_size')} does not fill screen {env.get('screen_size')}")
    if d.get("people_style") != style:
        p.append(f"people style {d.get('people_style')!r}, expected {style!r}")
    if d.get("identical_simulation") is not True:
        p.append("the simulation differed between zoom levels")
    if len(views) != 3:
        p.append(f"{len(views)} views instead of 3")
    parts = []
    for v in views:
        f = v.get("frame_ms") if isinstance(v, dict) else None
        if not isinstance(f, dict) or not all(num(f.get(k)) and f[k] > 0 for k in ("avg", "p95")):
            p.append("a view has no valid frame times")
            continue
        pop = v.get("population")
        if not (isinstance(pop, int) and pop >= min_pop):
            p.append(f"population {pop} below {min_pop}")
        if style == "makehuman" and not (isinstance(v.get("sprites_drawn_last_frame"), int) and v["sprites_drawn_last_frame"] > 0):
            p.append(f"no MakeHuman sprites drawn in the {v.get('view')} view")
        parts.append(f'{v.get("view")} {f["avg"]:.2f}/{f["p95"]:.2f} ms')
    if p:
        return "FAIL|" + "; ".join(dict.fromkeys(p))
    pop = views[0].get("population")
    return f"PASS|{gpu}, {env['window_size'][0]}x{env['window_size'][1]}, {pop} people, avg/p95: " + ", ".join(parts)

try:
    verdict = main()
except Exception as e:
    verdict = f"FAIL|result check error ({type(e).__name__})"
print(" ".join(verdict.split()))
PY
}

record() { # record <tag> <PASS|FAIL|SKIPPED> <detail>
  local detail="${3//$'\t'/ }"
  printf '%s\t%s\t%s\n' "$1" "$2" "${detail//$'\n'/ }" >> "$STATUS_FILE"
}

first=1
# run_one <gpu-label> <expect> <floors> <min_pop> <style> [env assignments...]
run_one() {
  local gpu="$1" expect="$2" floors="$3" minpop="$4" style="$5"; shift 5
  local tag="$gpu-$floors-$style"
  local json="$OUT/zoom-compare-$tag.json" log="$OUT/log-$tag.txt"
  rm -f "$json"
  [[ $first == 1 ]] || { echo "   cooling pause ($COOL s)"; sleep "$COOL"; }
  first=0
  echo "== $tag (about $((3 * (SECS + REST) + 20)) s)"
  timeout --kill-after=10 "$((3 * (SECS + REST) + GRACE))" env XDG_DATA_HOME="$PROFILE" "$@" "$BIN" --fullscreen -- \
    --qa=zoom-compare --qa-seconds="$SECS" --qa-rest="$REST" --qa-max-fps=0 --qa-vsync=off \
    --qa-office-floors="$floors" --qa-people-style="$style" --qa-out="$OUT" --qa-tag="$tag" > "$log" 2>&1
  local code=$? status detail
  if [[ $code -eq 124 || $code -eq 137 ]]; then
    status=FAIL; detail="did not finish in time and was stopped"
  elif [[ $code -ne 0 ]]; then
    status=FAIL; detail="game exited with status $code (see log-$tag.txt)"
  elif [[ ! -s "$json" ]]; then
    status=FAIL; detail="no result file was written (see log-$tag.txt)"
  else
    local verdict
    verdict="$(check_result "$json" "$expect" "$style" "$minpop" 2> "$OUT/check-$tag.err")"
    if [[ $? -eq 0 && "$verdict" =~ ^(PASS|FAIL)\|.+$ ]]; then
      status="${verdict%%|*}"; detail="${verdict#*|}"
    else
      status=FAIL; detail="result check gave no valid verdict (see check-$tag.err)"
    fi
    [[ -s "$OUT/check-$tag.err" ]] || rm -f "$OUT/check-$tag.err"
  fi
  record "$tag" "$status" "$detail"
  echo "[$tag] $status - $detail" | tee -a "$REPORT"
}

# run_gpu <gpu-label> <expect> [env...]: both populations, both styles
run_gpu() {
  local gpu="$1" expect="$2"; shift 2
  for spec in "11 590" "29 1000"; do
    local floors="${spec% *}" minpop="${spec#* }"
    run_one "$gpu" "$expect" "$floors" "$minpop" classic "$@"
    run_one "$gpu" "$expect" "$floors" "$minpop" makehuman "$@"
  done
}

GPUS="intel"
run_gpu intel any
if command -v "$SMI" >/dev/null 2>&1 && "$SMI" -L >/dev/null 2>&1; then
  GPUS="intel nvidia"
  run_gpu nvidia nvidia __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia
else
  for t in 11-classic 11-makehuman 29-classic 29-makehuman; do
    record "nvidia-$t" SKIPPED "no working NVIDIA driver (nvidia-smi) on this computer"
  done
  echo "[nvidia-*] SKIPPED - no working NVIDIA driver (nvidia-smi) on this computer" >> "$REPORT"
fi

# Reconcile: one status per expected run; Classic and MakeHuman must end in the same state; a
# frame-time comparison table for the passed pairs.
python3 - "$OUT" "$STATUS_FILE" >> "$REPORT" <<'PY'
import json, os, sys
out, status_path = sys.argv[1], sys.argv[2]
expected = [f"{g}-{f}-{s}" for g in ("intel", "nvidia") for f in ("11", "29") for s in ("classic", "makehuman")]
rows, bad = {}, 0
for line in open(status_path, encoding="utf-8", errors="replace"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) != 3 or parts[1] not in ("PASS", "FAIL", "SKIPPED") or parts[0] in rows:
        bad += 1
        continue
    rows[parts[0]] = parts[1]
bad += sum(1 for t in expected if t not in rows) + sum(1 for t in rows if t not in expected)
pair_fail = 0
print("\nClassic vs MakeHuman (avg frame ms; MakeHuman minus Classic):")
for g in ("intel", "nvidia"):
    for f in ("11", "29"):
        a, b = f"{g}-{f}-classic", f"{g}-{f}-makehuman"
        if rows.get(a) != "PASS" or rows.get(b) != "PASS":
            continue
        da = json.load(open(os.path.join(out, f"zoom-compare-{a}.json")))
        db = json.load(open(os.path.join(out, f"zoom-compare-{b}.json")))
        same = [x["end_state_sha256"] for x in da["views"]] == [x["end_state_sha256"] for x in db["views"]]
        if not same:
            pair_fail += 1
        cells = []
        for va, vb in zip(da["views"], db["views"]):
            fa, fb = va["frame_ms"]["avg"], vb["frame_ms"]["avg"]
            cells.append(f'{va["view"]} {fa:.2f} -> {fb:.2f} ({fb - fa:+.2f})')
        print(f"  {g} {da['views'][0]['population']} people: " + "; ".join(cells)
              + ("" if same else "  ** SIMULATION DIFFERED BETWEEN STYLES **"))
p = sum(1 for v in rows.values() if v == "PASS")
fl = sum(1 for v in rows.values() if v == "FAIL")
sk = sum(1 for v in rows.values() if v == "SKIPPED")
print(f"\nSUMMARY: {p} passed, {fl} failed, {sk} skipped")
if bad:
    print("OVERALL: INCOMPLETE - the result list does not match the expected runs; do not use these figures")
elif fl or pair_fail:
    print("OVERALL: INCOMPLETE - " + (f"{fl} run(s) failed" if fl else "Classic and MakeHuman simulations differed") + "; do not use as a full result")
elif p == 0:
    print("OVERALL: INCOMPLETE - nothing was measured")
else:
    print("OVERALL: COMPLETE - every run that ran passed")
PY
echo
cat "$REPORT"
echo "Full results (JSON, screenshots and logs): $OUT"
echo "Please post REPORT.txt on the GitHub pull request (it holds no personal data)."
grep -q "^OVERALL: COMPLETE" "$REPORT" && exit 0 || exit 1
