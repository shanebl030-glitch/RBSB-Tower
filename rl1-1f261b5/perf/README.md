# RL1 before/after frame times (same workload)

Software renderer (llvmpipe) under Xvfb, 1920x1080, uncapped, 20 s per view after a 3 s rest; `--qa=zoom-compare` on the fully let benchmark tower (29 floors + 3 basements), with `--qa-at` and `--qa-speed`. Before = 554c9f7 (no RL1) with the same QA driver; after = 1f261b5. Two interleaved rounds. **Not a GPU measurement.** Run-to-run spread on this machine is about ±10%. Created By Shane BlackbuRn

| time | speed | view | before avg ms (r1 / r2) | after avg ms (r1 / r2) | change | simulation end state |
|---|---|---|---|---|---|---|
| 08:00 | 10x | close | 64.6 / 61.2 | 62.5 / 61.0 | -1.9% | identical |
| 08:00 | 10x | mid | 80.1 / 70.2 | 79.9 / 69.3 | -0.7% | identical |
| 08:00 | 10x | wide | 78.3 / 78.6 | 85.4 / 84.4 | +8.2% | identical |
| 08:00 | 1x | close | 63.4 / 57.4 | 61.1 / 56.7 | -2.5% | identical |
| 08:00 | 1x | mid | 78.0 / 74.9 | 80.2 / 70.0 | -1.8% | identical |
| 08:00 | 1x | wide | 86.3 / 77.9 | 89.2 / 72.7 | -1.4% | identical |
| 23:00 | 10x | close | 56.2 / 63.8 | 55.6 / 68.9 | +3.7% | identical |
| 23:00 | 10x | mid | 83.6 / 87.3 | 71.4 / 85.5 | -8.2% | identical |
| 23:00 | 10x | wide | 80.0 / 82.2 | 72.6 / 86.2 | -2.1% | identical |
| 23:00 | 1x | close | 59.9 / 52.3 | 63.1 / 59.9 | +9.7% | identical |
| 23:00 | 1x | mid | 83.0 / 75.7 | 81.7 / 77.9 | +0.5% | identical |
| 23:00 | 1x | wide | 76.3 / 79.2 | 74.0 / 75.7 | -3.8% | identical |

Simulation end state (save SHA-256 after each measured view) identical before and after in every case: yes.

Script timers (profile-*.txt; temporary instrumentation, not committed), 10x, wide view:
- 23:00: lighting pass 2.93 ms (before) / 4.42 ms (first RL1 build) / 2.89 ms (after the cache fix); people painter 5.35 / 7.63 / 6.40 ms.
- 08:00 (morning rush, ~280 people in rooms): lighting 2.49 / 2.72 ms; people painter 8.11 / 9.34 ms (+1.2 ms).
