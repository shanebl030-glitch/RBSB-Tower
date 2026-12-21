#!/usr/bin/env bash
# Regression test for tools/package/bench-this-pc.sh using a mocked game executable and mocked
# nvidia-smi (no GPU needed). Each scenario scripts what every measurement does and checks the
# per-measurement verdicts, the overall summary and the exit status.
# Usage: tools/tests/test_bench_script.sh      Exit 0 = all scenarios passed.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/tools/package/bench-this-pc.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0

# --- mocks ------------------------------------------------------------------------------------
cat > "$WORK/mock-game" <<'MOCK'
#!/usr/bin/env bash
# Behaviour per tag comes from $MOCK_PLAN lines "<tag> <behaviour>"; default "ok".
fullscreen=0; out=""; tag=""; vsync=off; fps=0
for a in "$@"; do
  case $a in
    --fullscreen) fullscreen=1 ;;
    --qa-out=*) out="${a#--qa-out=}" ;;
    --qa-tag=*) tag="${a#--qa-tag=}" ;;
    --qa-vsync=*) vsync="${a#--qa-vsync=}" ;;
    --qa-max-fps=*) fps="${a#--qa-max-fps=}" ;;
  esac
done
behaviour=$(awk -v t="$tag" '$1 == t {print $2}' "$MOCK_PLAN" 2>/dev/null)
behaviour=${behaviour:-ok}
gpu="Mesa Intel(R) Arc(tm) Graphics (MTL)"; vendor="Intel"
[[ "${__NV_PRIME_RENDER_OFFLOAD:-}" == 1 && "${__GLX_VENDOR_LIBRARY_NAME:-}" == nvidia ]] && { gpu="NVIDIA GeForce RTX 4060 Laptop GPU/PCIe/SSE2"; vendor="NVIDIA Corporation"; }
mode=fullscreen; win="[2560, 1600]"
[[ $fullscreen == 1 ]] || { mode=windowed; win="[1600, 900]"; }
case $behaviour in
  fail) echo "ERROR: mock crash"; exit 17 ;;
  hang) sleep 30; exit 0 ;;
  silent) exit 0 ;;
  fallback) gpu="Mesa Intel(R) Arc(tm) Graphics (MTL)"; vendor="Intel" ;;
  software) gpu="llvmpipe (LLVM 20.1.2, 256 bits)"; vendor="Mesa" ;;
  windowed) mode=windowed; win="[1600, 900]" ;;
  wrongcap) fps=30 ;;
  nop95|nullcap|strfps|nanavg|baddims|noenv) ;; # handled after writing the JSON
  dupstatus|foreignstatus|dropstatus) ;;         # tamper with the status list (reconciliation)
esac
vs=disabled; [[ $vsync == on ]] && vs=enabled
cat > "$out/benchmark-$tag.json" <<JSON
{"rooms": 158, "vsync": "$vs", "max_fps": $fps,
 "environment": {"adapter": "$gpu", "adapter_vendor": "$vendor", "window_mode": "$mode",
   "window_size": $win, "screen_size": [2560, 1600]},
 "frame_ms": {"frames": 3000, "avg": 4.1, "avg_fps": 243.9, "p50": 4.0, "p95": 4.4, "p99": 5.0, "max": 7.0}}
JSON
j="$out/benchmark-$tag.json"
case $behaviour in
  nop95)   python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));del d['frame_ms']['p95'];json.dump(d,open(p,'w'))" "$j" ;;
  nullcap) python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['max_fps']=None;json.dump(d,open(p,'w'))" "$j" ;;
  strfps)  python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['max_fps']='0';json.dump(d,open(p,'w'))" "$j" ;;
  nanavg)  sed -i 's/"avg": 4.1/"avg": NaN/' "$j" ;;
  baddims) python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['environment']['window_size']=[2560];json.dump(d,open(p,'w'))" "$j" ;;
  noenv)   python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));del d['environment'];json.dump(d,open(p,'w'))" "$j" ;;
  dupstatus)     printf 'default-gpu-uncapped\tPASS\tduplicate\n' >> "$out/status.tsv" ;;
  foreignstatus) printf 'mystery-run\tPASS\tnot expected\n' >> "$out/status.tsv" ;;
  dropstatus)    sed -i '/^default-gpu-uncapped\t/d' "$out/status.tsv" ;;
esac
echo "BENCH gpu=\"$gpu\" vendor=\"$vendor\""
echo "QA benchmark: PASS"
MOCK
printf '#!/bin/sh\nexit 0\n' > "$WORK/smi-ok"
printf '#!/bin/sh\nexit 9\n' > "$WORK/smi-missing"
chmod +x "$WORK/mock-game" "$WORK/smi-ok" "$WORK/smi-missing"

# scenario <name> <smi> <expected exit> <plan lines...> -- <expected "tag=STATUS" ...>
scenario() {
  local name="$1" smi="$2" want_exit="$3"; shift 3
  local plan="$WORK/$name.plan"; : > "$plan"
  while [[ $# -gt 0 && "$1" != "--" ]]; do echo "$1" >> "$plan"; shift; done
  shift
  local out="$WORK/out-$name"; mkdir -p "$out"
  # A stale result from an earlier run must never be mistaken for a fresh one.
  echo '{"stale": true}' > "$out/benchmark-default-gpu-cap60.json"
  env ${SCENARIO_ENV:-} MOCK_PLAN="$plan" RBSB_BENCH_BIN="$WORK/mock-game" RBSB_NVIDIA_SMI="$WORK/$smi" \
    RBSB_BENCH_OUT="$out" RBSB_BENCH_SECS=1 RBSB_BENCH_GRACE=3 HOME="$WORK" \
    bash "$SCRIPT" > "$WORK/$name.stdout" 2>&1
  local code=$?
  local ok=1
  [[ $code -eq $want_exit ]] || { echo "  [$name] exit $code, expected $want_exit"; ok=0; }
  for expect in "$@"; do
    local tag="${expect%%=*}" status="${expect#*=}"
    local got; got=$(awk -F'\t' -v t="$tag" '$1 == t {print $2}' "$out/status.tsv")
    [[ "$got" == "$status" ]] || { echo "  [$name] $tag: got '$got', expected '$status'"; ok=0; }
  done
  if [[ $want_exit -eq 0 ]]; then
    grep -q "^OVERALL: COMPLETE" "$out/REPORT.txt" || { echo "  [$name] report should say COMPLETE"; ok=0; }
  elif [[ $want_exit -eq 1 ]]; then
    grep -q "^OVERALL: INCOMPLETE" "$out/REPORT.txt" || { echo "  [$name] report should say INCOMPLETE"; ok=0; }
  fi
  if [[ $ok -eq 1 ]]; then echo "PASS  $name"; else echo "FAIL  $name"; sed 's/^/      | /' "$WORK/$name.stdout" | tail -25; failures=$((failures + 1)); fi
}

A=(default-gpu-uncapped default-gpu-vsync default-gpu-cap60)
N=(nvidia-offload-uncapped nvidia-offload-vsync nvidia-offload-cap60)

scenario all-good smi-ok 0 -- \
  "${A[0]}=PASS" "${A[1]}=PASS" "${A[2]}=PASS" "${N[0]}=PASS" "${N[1]}=PASS" "${N[2]}=PASS"

# James's reproduction: one offload success, one crash without output, one silent fallback.
scenario mixed-offload smi-ok 1 "${N[1]} fail" "${N[2]} fallback" -- \
  "${A[0]}=PASS" "${A[1]}=PASS" "${A[2]}=PASS" "${N[0]}=PASS" "${N[1]}=FAIL" "${N[2]}=FAIL"

scenario no-nvidia smi-missing 0 -- \
  "${A[0]}=PASS" "${A[1]}=PASS" "${A[2]}=PASS" "${N[0]}=SKIPPED" "${N[1]}=SKIPPED" "${N[2]}=SKIPPED"

scenario hang-and-stale smi-missing 1 "${A[0]} hang" "${A[2]} silent" -- \
  "${A[0]}=FAIL" "${A[1]}=PASS" "${A[2]}=FAIL"

scenario wrong-display smi-missing 1 "${A[0]} windowed" "${A[1]} software" "${A[2]} wrongcap" -- \
  "${A[0]}=FAIL" "${A[1]}=FAIL" "${A[2]}=FAIL"

scenario all-offload-fallback smi-ok 1 "${N[0]} fallback" "${N[1]} fallback" "${N[2]} fallback" -- \
  "${N[0]}=FAIL" "${N[1]}=FAIL" "${N[2]}=FAIL"

# James's fail-open reproductions: one malformed field in one offload run. The other five runs
# still execute and pass; the malformed one is an explicit FAIL; overall INCOMPLETE, exit 1.
scenario missing-p95 smi-ok 1 "${N[1]} nop95" -- \
  "${A[0]}=PASS" "${A[1]}=PASS" "${A[2]}=PASS" "${N[0]}=PASS" "${N[1]}=FAIL" "${N[2]}=PASS"
scenario null-cap smi-ok 1 "${N[1]} nullcap" -- \
  "${A[0]}=PASS" "${A[1]}=PASS" "${A[2]}=PASS" "${N[0]}=PASS" "${N[1]}=FAIL" "${N[2]}=PASS"
scenario other-malformed smi-ok 1 "${A[0]} strfps" "${A[1]} nanavg" "${A[2]} baddims" "${N[0]} noenv" -- \
  "${A[0]}=FAIL" "${A[1]}=FAIL" "${A[2]}=FAIL" "${N[0]}=FAIL" "${N[1]}=PASS" "${N[2]}=PASS"

# The result checker itself misbehaving must never drop a measurement.
printf '#!/bin/sh\ncat >/dev/null\necho "Traceback: boom" >&2\nexit 3\n' > "$WORK/checker-crash"
printf '#!/bin/sh\ncat >/dev/null\nexit 0\n' > "$WORK/checker-empty"
printf '#!/bin/sh\ncat >/dev/null\necho "MAYBE|looks fine"\n' > "$WORK/checker-garbage"
printf '#!/bin/sh\ncat >/dev/null\nprintf "PASS|a\\nPASS|b\\n"\n' > "$WORK/checker-twolines"
chmod +x "$WORK"/checker-*
for c in crash empty garbage twolines; do
  SCENARIO_ENV="RBSB_BENCH_CHECKER=$WORK/checker-$c" scenario "checker-$c" smi-missing 1 -- \
    "${A[0]}=FAIL" "${A[1]}=FAIL" "${A[2]}=FAIL" "${N[0]}=SKIPPED"
done
grep -q "default-gpu-uncapped\] FAIL - result check failed to run (exit 3" "$WORK/out-checker-crash/REPORT.txt" \
  && grep -q "Traceback: boom" "$WORK/out-checker-crash/check-default-gpu-uncapped.err" \
  && grep -q "default-gpu-uncapped\] FAIL - result check gave no valid verdict" "$WORK/out-checker-empty/REPORT.txt" \
  && echo "PASS  checker-failure-reasons" || { echo "FAIL  checker-failure-reasons"; failures=$((failures + 1)); }

# Count reconciliation: a duplicated, unexpected or missing entry can never yield COMPLETE.
for t in dupstatus foreignstatus dropstatus; do
  scenario "reconcile-$t" smi-missing 1 "${A[2]} $t" --
done
grep -q "^OVERALL: INCOMPLETE - the result list does not account" "$WORK/out-reconcile-dropstatus/REPORT.txt" \
  && echo "PASS  reconcile-reason" || { echo "FAIL  reconcile-reason"; failures=$((failures + 1)); }
grep -q "^SUMMARY: 5 passed, 1 failed, 0 skipped" "$WORK/out-missing-p95/REPORT.txt" \
  && grep -q "nvidia-offload-vsync\] FAIL - malformed result: frame_ms.p95 missing" "$WORK/out-missing-p95/REPORT.txt" \
  && grep -q "nvidia-offload-vsync\] FAIL - malformed result: max_fps missing or not a whole number" "$WORK/out-null-cap/REPORT.txt" \
  && echo "PASS  malformed-reasons-and-counts" || { echo "FAIL  malformed-reasons-and-counts"; failures=$((failures + 1)); }

# Not runnable at all: missing executable.
RBSB_BENCH_BIN="$WORK/nope" RBSB_BENCH_OUT="$WORK/out-missing" HOME="$WORK" bash "$SCRIPT" > /dev/null 2>&1
code=$?
if [[ $code -eq 2 ]]; then echo "PASS  missing-executable"; else echo "FAIL  missing-executable (exit $code)"; failures=$((failures + 1)); fi

# The failure reason must name what happened, per measurement.
grep -q "nvidia-offload-cap60\] FAIL - expected the NVIDIA GPU but the game used Mesa Intel" "$WORK/out-mixed-offload/REPORT.txt" \
  && grep -q "nvidia-offload-vsync\] FAIL - game exited with status 17" "$WORK/out-mixed-offload/REPORT.txt" \
  && grep -q "default-gpu-uncapped\] FAIL - did not finish" "$WORK/out-hang-and-stale/REPORT.txt" \
  && grep -q "default-gpu-cap60\] FAIL - no result file" "$WORK/out-hang-and-stale/REPORT.txt" \
  && echo "PASS  failure-reasons" || { echo "FAIL  failure-reasons"; failures=$((failures + 1)); }

echo "bench-this-pc.sh regression: $failures failure(s)"
[[ $failures -eq 0 ]]
