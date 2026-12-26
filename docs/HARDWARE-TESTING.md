# Hardware testing on Linux Mint

Created By Shane BlackbuRn

How to benchmark a test build of RBSB-Tower on a real Linux Mint computer, choosing the GPU per
run without changing drivers, display settings or saves. Every result records the GPU the game
**actually rendered with**, not just the GPUs that are installed.

## Reference machine (owner's laptop, reported 2026-12-20)

| Item | Value |
|---|---|
| OS | Linux Mint 22.3 "Zena", Cinnamon 6.6.9, kernel 6.8.0-155, X11 (X.Org 21.1.11) |
| Integrated GPU (drives the desktop) | Intel Arc Graphics (Meteor Lake-P), i915, Mesa Iris 25.2.8, OpenGL 4.6 |
| Discrete GPU | NVIDIA GeForce RTX 4060 Max-Q / Mobile (AD107M), proprietary driver 580.196.07 |
| Display | Internal 16", native 2560×1600 (16:10), 240 Hz (60 Hz mode available), ~188 physical DPI |
| Not available | A physical 4K monitor; an AMD GPU |

## Owner thermal observations (25 December 2026 NZ; input for roadmap stage 7)

Recorded from PR #3 comment 8050053753 (shared with Shano's approval). They are for the scheduled
profiling and optimisation work in final integrated QA (BETA2-ROADMAP stage 7), not a change of
scope. Machine: Alienware m16 R2, Intel Core Ultra 7 155H (16 cores / 22 threads), Intel Arc +
NVIDIA RTX 4060 mobile, 30.9 GiB RAM, Linux Mint 22.3, kernel 6.8.0-163-generic, AC power,
powersave governor, 2560×1600 at 60 Hz, rear raised for airflow. Build: the current owner beta
(exact build not confirmed). Large populated owner tower. SysMonitor 0.15.0, four snapshots:

| Reading | 1× busy | 1× quiet 22:00 | 10× busy morning | 10× quiet 22:00 |
|---|---:|---:|---:|---:|
| CPU package °C | 86 | 60 | 99 | 57 |
| Hottest reported core °C | 91 | 77 | 96 | 71 |
| Dell CPU sensor °C | 91 | 67 | 91 | 74 |
| Dell video sensor °C (not a GPU-die reading) | 50 | 48 | 49 | 49 |
| CPU fan RPM (Dell) | 3141 | 2832 | 3131 | 2912 |
| Video fan RPM (Dell) | 2849 | 2719 | 2866 | 2749 |
| NVMe °C | 41 | 41 | 41 | 41 |
| 1-min system load average | 2.49 | 2.19 | 1.78 | 1.99 |

These are snapshots, not sustained averages or a controlled A/B. The package was 42 °C hotter at
10× busy than at 10× quiet, and 13 °C hotter at 10× busy than at 1× busy. Earlier reports of
97–102 °C peaks predate this comparison and are not a matching baseline. Neither a single-thread
bottleneck nor a cooling fix is proven. GPU-die temperature and the game's own CPU use were not
captured.

Plan for stage 7 (as James set out):
- On a deterministic dense-tower scenario, busy and quiet, at 1×/3×/10×, measure per-thread game
  CPU, frame and tick time, allocation/GC where relevant, routing and dispatch, wakeups, room
  status and visual updates (including P3.2 lighting refresh), and render overhead.
- Record repeatable median/p95/p99 frame and tick timings, plus CPU/GPU, power and thermal data on
  real hardware where feasible.
- Record findings before changing architecture, then measure before and after on the same
  scenario.
- Keep exact simulation and replay correctness and visual quality: no dropped simulation work,
  reduced accuracy or silent new cap.
- Shano should not deliberately run the laptop at excessive temperatures to collect data.

### Zoom comparison (James 8055239643; U4c)
Shano reported a busy tower running noticeably cooler when zoomed all the way out (CPU package
76 °C against earlier busy samples of 86 °C and 99 °C). That is a lead, not a causal result:
speed, frame cap, GPU load and steady state were not controlled. The controlled comparison is the
built-in `zoom-compare` scenario:
- a synthetic dense tower (64 bays, G–29/B3, 564 people, 6 lifts, 4 through occupied rooms),
  never a save;
- the same saved moment (day 2, 08:00, the morning rush) reloaded for each view: wide (whole
  tower), mid (100 %) and close (250 %);
- the same number of frames and the same simulation ticks per frame in each view (the chosen speed
  at the frame cap), so only the drawing differs; the three runs must end byte-identical, which
  the scenario checks;
- per view: frame time, simulation time per frame, render CPU and GPU time, draw calls, canvas
  items, per-core CPU load (/proc/stat) and the temperature and fan sensors Linux exposes (start
  and end of each view, read only);
- short views (20 s by default) with idle rests between them, and a 60 s cooling pause between
  the GPUs, so the laptop is never held hot.

On the owner's laptop (after unpacking a test build), from the build folder:

```bash
tools/zoom_compare.sh ./RBSB-Tower.x86_64 1
```

The second argument is the speed (1, 3 or 10). It runs the integrated GPU, then the NVIDIA GPU
through PRIME offload, at 2560×1600 with a 60 fps cap and vsync off, and writes
`~/RBSB-Tower-zoom-test/<time>/`. Paste the `ZOOM` lines it prints; no save or personal data is
involved. The integration test `test_zoom_neutral` separately proves that drawing at the minimum,
a middle and the maximum zoom never changes the simulation or occupancy.

Measured so far only under Xvfb with Mesa llvmpipe (a software renderer: not a hardware result).
That run does show the wide view issuing the most draw calls (611 a frame against 387 mid and 306
close); whether that matters on real GPUs is what the owner run will show.

## Quick way: the benchmark script

Inside every test-build folder:

```bash
./bench-this-pc.sh
```

or the shorter version (20 s per measurement instead of 60 s):

```bash
./bench-this-pc.sh --quick
```

**What the script does:**
- **Before you start:** plug in the charger and close heavy programs.
- **Runs:** the built-in dense-tower benchmark (158 rooms, fixed camera path), fullscreen at the desktop's native resolution, three times:
  - uncapped (vsync off, no cap);
  - vsync on (on a 240 Hz panel this caps at 240 fps);
  - a 60 fps cap.
- **Order:** first on the **default GPU** (the Intel GPU on the reference laptop), then, if the NVIDIA driver is working, the same three runs with **NVIDIA PRIME render offload** for those commands only.
- **Results:** `~/rbsb-bench-<date>/REPORT.txt`, plus one JSON file and log per run.
- **Every measurement is checked on its own** and marked **PASS**, **FAIL** (with the reason) or **SKIPPED**:
  - the game exited normally within its time limit, and a fresh result file was written;
  - the GPU actually used is the NVIDIA GPU for offload runs, and is not a software renderer;
  - the game was fullscreen at the screen's resolution;
  - the driver applied the requested vsync and frame cap;
  - the result file contains every required value with the right type: a missing or malformed value, or any error in the check itself, is a FAIL, never a silent omission.
- **Summary:** the report ends with a `SUMMARY` line and an `OVERALL` line:
  - `COMPLETE`: every measurement that ran passed, and the list accounts for exactly the six expected measurements (none missing, duplicated or unexpected).
  - `INCOMPLETE`: at least one failed. Don't use those figures as a full result.
- **Exit status:** 0 complete, 1 incomplete, 2 could not run. Missing hardware (no NVIDIA driver) is SKIPPED, not a failure.
- **Safety:** it never uses `sudo`, `prime-select`, NVIDIA Settings or display configuration. Benchmark runs use a private temporary folder, so your saves and settings are not touched.

## System report (0.2.0 S6)
A plain-text summary of the renderer, GPU, driver, OS, CPU, memory and display the game is actually
using. It is offline (never sent), and contains no user name, host name or file paths.
- In the game: **Menu > About & Credits > System report**, then **Copy to clipboard** or **Save to file**
  (saved as `~/.local/share/RBSB-Tower/system-report.txt`).
- From a terminal in the game folder: `./RBSB-Tower.x86_64 -- --system-report` prints it and quits.
- `Hardware acceleration: NO - software rendering on the CPU` means Mesa llvmpipe or another
  software renderer is in use: performance figures from such a run do not describe the GPU.

## Manual commands

Run these from the test-build folder.

**Default GPU** (Intel on the reference laptop), fullscreen at native resolution, 60 s, uncapped:

```bash
./RBSB-Tower.x86_64 --fullscreen -- --qa=benchmark --qa-seconds=60 --qa-vsync=off --qa-max-fps=0 --qa-out="$HOME/rbsb-bench" --qa-tag=intel-uncapped
```

**RTX 4060 through PRIME render offload.** This applies to this one command only:

```bash
__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia ./RBSB-Tower.x86_64 --fullscreen -- --qa=benchmark --qa-seconds=60 --qa-vsync=off --qa-max-fps=0 --qa-out="$HOME/rbsb-bench" --qa-tag=nvidia-uncapped
```

**Optional pre-check** of which GPU an offloaded OpenGL program gets. `glxinfo` is in the `mesa-utils` package, and this check is read-only:

```bash
__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia glxinfo -B | grep "OpenGL renderer"
```

**Benchmark options:**

| Option | Meaning |
|---|---|
| `--qa-vsync=on` / `--qa-vsync=off` | vsync during the measurement (default off) |
| `--qa-max-fps=N` | frame-rate cap (0 = none) |
| `--resolution WxH` | before `--`: windowed at that size instead of `--fullscreen`, e.g. `--resolution 1920x1080` |

Each run prints `BENCH` lines like these:

```
BENCH gpu="…" vendor="…" api="…" method=gl_compatibility driver=opengl3
BENCH window=2560x1600 screen=2560x1600 refresh=240.0Hz mode=fullscreen vsync=off (requested off) max_fps=0
BENCH rooms=158 frame_ms avg=… p50=… p95=… p99=… max=… avg_fps=…
```

The JSON file holds the same values. It also includes the DPI, the display scale, render CPU/GPU times, draw calls, memory use and any offload variables that were set.

## Renderer status

- The game currently uses the **Compatibility renderer** (OpenGL 3.3). That is what these runs measure.
- **Forward+ / Vulkan** comparison is planned for slice S6, with the same tower, seed and settings.
- The developers' cloud container has no Vulkan device, so Forward+ has not been run at all yet. When Vulkan is unavailable, Godot falls back to OpenGL. The `method=` and `driver=` fields show which renderer really ran.

## What counts as validated

| Claim | Status |
|---|---|
| Developer runs (Xvfb + Mesa llvmpipe, software rendering) | Test only. **Not** GPU validation. |
| Intel Arc / RTX 4060 performance on the reference laptop | **NOT RUN** until the owner posts results. |
| Native 2560×1600 (16:10) layout and click accuracy | Developer screenshots and hover-hint matrix pass under Xvfb. Real-screen check pending. |
| Physical 4K monitor | **NOT RUN.** No 4K display is available. Any offscreen 3840×2160 run is labelled separately. |
| AMD GPU | **NOT RUN.** Pending. |
