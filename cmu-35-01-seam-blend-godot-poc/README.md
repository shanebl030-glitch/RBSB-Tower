# CMU 35_01 seam blend + isolated Godot proof of concept (review gate after D-E1)

Created By Shane BlackbuRn

This responds to James's D-E1 review (PR #3 comment 8111695163), items 1, 2 and 4. Item 3 (starts, stops and turns) is a separate proposal: nothing has been acquired.
**Not integrated into the game.** No gameplay, save or settings change. No merge, no release.
**No motion data here:** this folder holds only renders, videos, measurement summaries and scripts. The .blend files, joint tracks, sprite sheet and GLB stay private.

## 1. Arms (item 1)
The 5° arm-width compensation from D-E1 is kept unchanged. I made no refinement pass: nothing yet shows a natural improvement that would justify the rework. Finger clearance is unchanged, below.

## 2. Seam blend (item 2)

### Method
- **Loop:** source frames 121–256 (136 frames = 1.133 s at 120 fps). The stride is 1.4931 m per cycle, taken from the capture, not changed.
- **Blend:** over the last 24 frames (0.2 s) before the wrap, every bone's rotation is slerped, and the root position lerped, toward the capture's own frames just before the loop start, shifted forward by one stride. The weight is a smoothstep. Nothing is invented: both ends of the blend are captured poses from the same take.
- **Planted foot:**
  - The right foot is on the ground across the wrap. Its two captured footprints are (−2.0, −19.6) mm apart.
  - Moving the landing during swing is physically impossible: the leg is at 98–99.6 % of full extension through late swing and stance.
  - So the planted foot creeps forward evenly by that amount over its whole stance (0.35 mm per 120 fps frame), held by the same two-bone IK used in D-E1.
- **Cadence, stride, arm swing and foot planting:** taken from the capture. The wrist forward and back extremes are identical before and after (L 0.258/0.058 m, R 0.253/0.055 m).

### Results: 4 continuous cycles, measured on the mesh at 120 fps
| Measure | Before (unblended) | After (blend + foot fix) |
|---|---|---|
| Largest joint acceleration **at the seam** (m/s²) | 60–318 (wrist R 318, left shin 313, foot R 290, head 277) | **≤ 9.2 everywhere except right shin 26.7** |
| Same, everywhere **away** from the seam (m/s²) | 2–40 (unchanged) | 2–40 (identical, except head 4.2 → 5.8 inside the blend window) |
| Excess velocity jump at the seam (m/s) | up to 5.2 (left shin), 4.6 (head) | ≤ 0.14, except right shin 0.43 |
| Right foot across the wrap | stance broken at the seam; the foot **jumps ~20 mm** each wrap (swing clearance collapses to 1.2 mm) | **one continuous stance** [113–141]; drift 6.3–7.5 mm per stance; slide ≤ 0.79 mm per frame; gap median 1.4 mm; lowest 0.6 mm |
| Left foot | drift 4.3–6.2 mm per stance | unchanged |
| Finger clearance to clothes, min L / R (mm) | 15.0 / 46.2, 0 frames inside | 15.0 / 46.2, 0 frames inside |
| Cycle time / stride | 1.133 s / 1.4931 m | 1.133 s / 1.4931 m |

**Honest limits:**
- The right shin still shows a small bump at the seam: 26.7 m/s². That is below its normal gait peak of 38.1, but larger than the other joints. The cause is the knee bending slightly to absorb the 20 mm footprint creep with the leg almost straight.
- Right-foot drift during the seam stance is 6.3–7.5 mm, against about 4.6 mm for ordinary stances.
- The head peak inside the blend window rises from 4.2 to 5.8 m/s², still far below the limb peaks.

### Files
- `10_loop_blended_4_cycles.mp4`: four continuous cycles, real time, following camera. A timeline bar marks each seam in red, and "SEAM" flashes near each wrap.
- `11_loop_blended_fixed_world.mp4`: the same four cycles with a fixed world camera; floor lines every 0.5 m show where the feet plant.
- `12_loop_before_after_profile.mp4`: before and after side by side on the same frames. First real time, then the first wrap at quarter speed. The slow section repeats each rendered 30 fps frame, so it is stepped.
- `13_loop_before_after_feet.mp4`: the same comparison with the camera on the feet.
- `loop_seam_continuity.png`:
  - largest joint acceleration every 120 fps frame (log scale);
  - right-shoe height;
  - right-shoe horizontal speed;
  - before vs after over the four cycles, seams marked.
- `reports/loop_report_after.json`, `reports/loop_report_before.json`: per-joint seam and non-seam maxima.
- `reports/contact_after.json`, `reports/contact_before.json`: contact summary, stances and drift.
- `scripts/`: cmu_loop.py (builds the loop), loop_plot.py, loop_compose.py, loop_batch.sh (renders).

## 3. Isolated Godot proof of concept (item 4)

### What it is
A separate Godot 4.7.2 project, outside the game repository. It draws many copies of the approved seam-blended walk on tower-like floors at 40, 80 and 120 px character height (far, medium and close zoom) and runs a repeatable benchmark. Two methods are compared:
- **Sprite (recommended):**
  - The walk is rendered in Blender as 34 frames at 30 fps, with a camera moving at the captured mean speed (1.3175 m/s).
  - A sprite moved at that same speed therefore keeps its planted feet still on the floor.
  - All characters go in one MultiMesh draw call.
  - The drawn position is held to the shown animation frame's time, so feet don't creep between 30 fps frames.
- **Real-time 3D (comparison):**
  - The same character, cut to about 10,200 triangles (teeth, tongue, eyebrows and eyelashes removed; body reduced to 22 %, clothes to 50 %).
  - The travel is removed so the walk plays in place, and each character is an animated skinned mesh under an orthographic side camera.

**Self-test:** checks every drawn character is at its simulated position and faces its walking direction.
- In 3D it projects the skeleton's pelvis and both feet to the screen.
- Both modes PASS: worst position error 1.2–2.3 px at 120 px tall.
- **Before the fix the test failed (8/8):** the exported character stood 1.34 m off its own origin, so turning it to face left or right shifted it ±90 px. The fix centres the character in the export. A first version of the facing check used one foot only and misjudged one character at toe-off; it now uses both feet.

### Benchmark (indicative only: software renderer)
Machine: cloud container, 4 vCPU Intel Xeon 2.30 GHz, **no GPU**: Mesa llvmpipe software OpenGL under Xvfb, 1600×900, vsync off. Fixed random seed, 3 s warm-up, 10 s measured, two complete runs (below).

| Method | People | 40 px: fps run 1 / run 2 | 80 px | 120 px | p95 frame time, run 2, 40/80/120 px (ms) | Draw calls |
|---|---|---|---|---|---|---|
| Sprite | 100 | 93 / 88 | 72 / 90 | 67 / 65 | 15 / 13 / 19 | 6 |
| Sprite | 250 | 75 / 83 | 59 / 61 | 46 / 48 | 15 / 21 / 26 | 6 |
| Sprite | 500 | 71 / 75 | 44 / 47 | 33 / 36 | 17 / 27 / 32 | 6 |
| Sprite | 1000 | 52 / 53 | 27 / 30 | 17 / 22 | 23 / 42 / 60 | 6 |
| Real-time 3D | 25 | 12 / 14 | 13 / 16 | 12 / 15 | 90 / 71 / 75 | 165 |
| Real-time 3D | 50 | 7 / 8 | 7 / 9 | 7 / 9 | 129 / 121 / 124 | 349 |
| Real-time 3D | 100 | 4 / 4 | 4 / 5 | 4 / 5 | 258 / 228 / 229 | 705 |

Run 1: built project, Blender paused. Run 2: the extracted private package's own run_benchmark.sh, nothing else running. Runs differ by up to about 25 % on this shared cloud CPU, so read only big differences.

**How to read this:**
- Software rendering is very slow at filling pixels. That is why the sprite method slows as characters get bigger even though it stays at 6 draw calls.
- The 3D method costs about 7 draw calls plus a skinned animation per person, so it slows with the number of people, not their size.
- **These are not predictions for Shano's PC.** The same scripts are packaged privately for Shano to run on his Linux Mint hardware, and those numbers will be the real evidence.
- Even here, the sprite method keeps 250 people at 40–80 px at about 60–80 fps. The 3D method falls below 10 fps somewhere between 25 and 50 people.

Stills: `shots/` (250 sprite people at 40/80/120 px; 50 3D people at 40/120 px). Videos `20`–`24` were recorded frame by frame at a fixed 30 fps, so they play back in real time. The fps counter in them shows recording speed, not performance.

### Limitations (labelled)
- Walking only: no starts, stops or turns. People wrap round the screen edge instead of turning. One character, one outfit.
- The 3D shirt renders darker and more contrasty than the Blender sprites (a material and lighting difference, not fixed). At tower scale this is minor, but visible close up.
- The sprite method fixes the viewing angle (pure side view) and the walk speed (the captured 1.3175 m/s). Other speeds would need more captured clips or a measured time-scale.
- Planted-foot stillness for sprites follows from how they were made; I have not measured it in pixels. A pixel check of the shoe silhouette was inconclusive because the foot rolls heel-to-toe.

### Licensing and packaging (James's condition)
- Nothing here, or on any public branch, contains raw or stand-alone derived motion: no BVH, blend, GLB, sprite sheet or joint tracks.
- The runnable package (program + private assets) goes to Shano privately only. It carries the CMU/Hahne licence statement and credit, the MPFB CC0 note, and Godot's MIT and third-party licence texts.
- Public distribution of anything derived from the motion needs its own licensing confirmation first.

### PoC source (scripts only)
`poc/`: project.godot, main.gd, sprite.gdshader, export_presets.cfg, and the tools:
- export_assets.py: builds the private sprite sheet and GLB from the loop;
- check_glb.py;
- build.sh: compile check, then export;
- bench.sh;
- poc_videos.py.

Created By Shane BlackbuRn
