# CMU 35_01 raw skeleton preview (gate before retargeting)

Approved first deliverable (Shano 8107058047): the raw motion at native cadence, excluding the added
reference T-pose, with no gait alteration. **Shano judges the source gait before any retargeting.** This is
not final animation acceptance. The motion has not been put on the character yet.

- `videos/cmu35_01_raw_realtime_120fps.mp4`: real time, 120 fps, all 358 motion frames (2.98 s).
- `videos/cmu35_01_raw_quarter_speed.mp4`: the same frames at 1/4 speed, for close viewing.
- `images/cmu35_01_stride_strip.png`: one full stride, every 17th frame.
- The camera follows the pelvis sideways; floor ticks every 0.5 m are fixed to the ground, so travel shows.
  Profile (from the left) and three-quarter (35°) views. Blue = left, red = right.

## File validation (plain-text parse, nothing executed)
- **Structure:** 31 joints, 96 channels, 359 frames, frame time 0.0083333 s = **120 fps**. No NaN or
  infinite values.
- **Calibration frame:** frame 0 is Hahne's added T-pose and is excluded. Frame 1 is the first captured frame.
- **Units:** at CMU's 0.056444 m per unit: thigh 0.418 m, shin 0.447 m, upper arm 0.286 m, forearm 0.203 m,
  pelvis height 0.98–1.02 m. Plausible for an adult man.
- **Axes:** Y up; travel 3.83 m along +Z with 0.03 m sideways drift. Root rotation order Z-Y-X.
- **Converter layout (not motion):** the thorax segment has **zero length** (Neck and both shoulders sit on
  Spine1), so the stick figure's chest looks ~11 cm short and its shoulders low. The rotation channels are
  intact. Retargeting transfers rotations onto the MakeHuman proportions, so this should not carry over
  (to be verified at retargeting).

## Raw gait measurements
| | Value |
|---|---|
| Duration / travel / mean speed | 2.98 s / 3.83 m / **1.29 m/s** (normal walking pace) |
| Cadence | **109 steps/min** (a step every ~0.55 s) |
| Steps in the clip | about 5.5: it **starts and ends mid-walk**, with no start, stop or turn |
| Pelvis bob | 40 mm (0.98–1.02 m) |
| Toe clearance in swing | up to 147 mm (L) / 122 mm (R) |
| Hands vs hips (arms-through-hips check) | hands stay 10–12 cm **outside** the hip joints: pass |
| Arm swing (hand ahead of/behind pelvis) | 16–17 cm forward, 2–6 cm back: modest, mostly forward |

Finger and thumb channels are not real captured data (per the source); our approved relaxed hands will
replace them. Toe joints are flagged as noisy at the source; foot contacts will be measured on the shoe mesh
after retargeting.

## What this trial cannot show
A start from standing, a stop or a turn. These are not invented (per James). If Shano accepts this gait, the
character pilot shows the straight walk only, and a separate approved trial would be needed for
start/stop/turn.

Created By Shane BlackbuRn
