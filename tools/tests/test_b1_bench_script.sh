#!/usr/bin/env bash
# Regression test for tools/package/b1-bench.sh with a mocked game executable and mocked
# nvidia-smi (no GPU, no atlases needed). Each scenario scripts what every run does and checks the
# per-run verdicts, the overall line and the exit status.
# Usage: tools/tests/test_b1_bench_script.sh      Exit 0 = all scenarios passed.
# Created By Shane BlackbuRn
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/tools/package/b1-bench.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0

cat > "$WORK/mock-game" <<'MOCK'
#!/usr/bin/env bash
# Behaviour per tag from $MOCK_PLAN lines "<tag> <behaviour>"; default "ok".
fullscreen=0; out=""; tag=""; style=""; floors=9
for a in "$@"; do
  case $a in
    --fullscreen) fullscreen=1 ;;
    --qa-out=*) out="${a#--qa-out=}" ;;
    --qa-tag=*) tag="${a#--qa-tag=}" ;;
    --qa-people-style=*) style="${a#--qa-people-style=}" ;;
    --qa-office-floors=*) floors="${a#--qa-office-floors=}" ;;
  esac
done
[[ -n "${XDG_DATA_HOME:-}" && "$XDG_DATA_HOME" == */b1-bench-profile ]] || { echo "mock: not run in the throw-away profile"; exit 31; }
b=$(awk -v t="$tag" '$1 == t {print $2}' "$MOCK_PLAN" 2>/dev/null); b=${b:-ok}
gpu="Mesa Intel(R) Arc(tm) Graphics (MTL)"; vendor="Intel"
[[ "${__NV_PRIME_RENDER_OFFLOAD:-}" == 1 && "${__GLX_VENDOR_LIBRARY_NAME:-}" == nvidia ]] && { gpu="NVIDIA GeForce RTX 4060 Laptop GPU/PCIe/SSE2"; vendor="NVIDIA Corporation"; }
mode=fullscreen; [[ $fullscreen == 1 ]] || mode=windowed
pop=612; [[ $floors == 29 ]] && pop=1044
sprites=0; [[ $style == makehuman ]] && sprites=40
hash=aaaa
case $b in
  fail) echo "ERROR: mock crash"; exit 17 ;;
  silent) exit 0 ;;
  software) gpu="llvmpipe (LLVM 20.1.2, 256 bits)"; vendor="Mesa" ;;
  fallback) gpu="Mesa Intel(R) Arc(tm) Graphics (MTL)"; vendor="Intel" ;;
  nosprites) sprites=0 ;;
  lowpop) pop=120 ;;
  diffsim) hash=bbbb ;;
  wrongstyle) style=classic ;;
esac
views=""
for v in wide mid close; do
  views+="{\"view\": \"$v\", \"frame_ms\": {\"avg\": 5.0, \"p95\": 6.0}, \"population\": $pop, \"sprites_drawn_last_frame\": $sprites, \"end_state_sha256\": \"$hash\"},"
done
cat > "$out/zoom-compare-$tag.json" <<JSON
{"people_style": "$style", "office_floors": $floors, "identical_simulation": true,
 "environment": {"adapter": "$gpu", "adapter_vendor": "$vendor", "window_mode": "$mode",
   "window_size": [2560, 1600], "screen_size": [2560, 1600]},
 "views": [${views%,}]}
JSON
echo "QA zoom-compare: PASS"
MOCK
printf '#!/bin/sh\nexit 0\n' > "$WORK/smi-ok"
printf '#!/bin/sh\nexit 9\n' > "$WORK/smi-missing"
chmod +x "$WORK/mock-game" "$WORK/smi-ok" "$WORK/smi-missing"
mkdir -p "$WORK/atlas" && echo '{}' > "$WORK/atlas/people_atlas.json"

# scenario <name> <smi> <atlas dir> <expected exit> <plan lines...> -- <expected "tag=STATUS" ...>
scenario() {
  local name="$1" smi="$2" atlas="$3" want_exit="$4"; shift 4
  local plan="$WORK/$name.plan"; : > "$plan"
  while [[ $# -gt 0 && "$1" != "--" ]]; do echo "$1" >> "$plan"; shift; done
  shift
  local out="$WORK/out-$name"; mkdir -p "$out"
  echo '{"stale": true}' > "$out/zoom-compare-intel-11-classic.json"
  MOCK_PLAN="$plan" RBSB_BENCH_BIN="$WORK/mock-game" RBSB_NVIDIA_SMI="$WORK/$smi" RBSB_ATLAS_DIR="$atlas" \
    RBSB_BENCH_OUT="$out" RBSB_BENCH_SECS=1 RBSB_BENCH_REST=0 RBSB_BENCH_GRACE=5 RBSB_BENCH_COOL=0 HOME="$WORK" \
    bash "$SCRIPT" > "$WORK/$name.log" 2>&1
  local code=$? ok=1
  [[ $code -eq $want_exit ]] || { echo "  [$name] exit $code, expected $want_exit"; ok=0; }
  for want in "$@"; do
    case $want in
      OVERALL:*) grep -q "^$want" "$out/REPORT.txt" 2>/dev/null || { echo "  [$name] missing '$want'"; ok=0; } ;;
      *) local t="${want%%=*}" s="${want#*=}"
         awk -F'\t' -v t="$t" -v s="$s" '$1 == t && $2 == s {f=1} END {exit !f}' "$out/status.tsv" 2>/dev/null \
           || { echo "  [$name] expected $t=$s, got: $(awk -F'\t' -v t="$t" '$1==t' "$out/status.tsv" 2>/dev/null)"; ok=0; } ;;
    esac
  done
  if [[ $ok == 1 ]]; then echo "PASS $name"; else echo "FAIL $name"; sed 's/^/    /' "$WORK/$name.log" | tail -15; failures=$((failures + 1)); fi
}

scenario all-pass smi-ok "$WORK/atlas" 0 -- intel-11-classic=PASS intel-29-makehuman=PASS nvidia-11-makehuman=PASS nvidia-29-classic=PASS "OVERALL: COMPLETE"
scenario no-nvidia smi-missing "$WORK/atlas" 0 -- intel-29-makehuman=PASS nvidia-11-classic=SKIPPED nvidia-29-makehuman=SKIPPED "OVERALL: COMPLETE"
scenario no-atlas smi-ok "$WORK/missing-atlas" 2 --
scenario crash smi-missing "$WORK/atlas" 1 "intel-11-makehuman fail" -- intel-11-makehuman=FAIL intel-11-classic=PASS "OVERALL: INCOMPLETE"
scenario no-result smi-missing "$WORK/atlas" 1 "intel-11-classic silent" -- intel-11-classic=FAIL "OVERALL: INCOMPLETE"
scenario software smi-missing "$WORK/atlas" 1 "intel-29-classic software" -- intel-29-classic=FAIL "OVERALL: INCOMPLETE"
scenario offload-fallback smi-ok "$WORK/atlas" 1 "nvidia-29-makehuman fallback" -- nvidia-29-makehuman=FAIL nvidia-29-classic=PASS "OVERALL: INCOMPLETE"
scenario no-sprites smi-missing "$WORK/atlas" 1 "intel-11-makehuman nosprites" -- intel-11-makehuman=FAIL "OVERALL: INCOMPLETE"
scenario wrong-style smi-missing "$WORK/atlas" 1 "intel-29-makehuman wrongstyle" -- intel-29-makehuman=FAIL "OVERALL: INCOMPLETE"
scenario low-population smi-missing "$WORK/atlas" 1 "intel-29-classic lowpop" -- intel-29-classic=FAIL "OVERALL: INCOMPLETE"
scenario styles-differ smi-missing "$WORK/atlas" 1 "intel-11-makehuman diffsim" -- intel-11-makehuman=PASS "OVERALL: INCOMPLETE - Classic and MakeHuman simulations differed"

[[ $failures -eq 0 ]] && { echo "ALL B1 BENCH SCENARIOS PASSED"; exit 0; } || { echo "$failures scenario(s) failed"; exit 1; }
