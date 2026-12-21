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
- In the game: **Menu > About > System report**, then **Copy to clipboard** or **Save to file**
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
