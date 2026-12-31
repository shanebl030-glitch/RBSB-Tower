# B4: speed-matched starts, stops and turns for the 35_01 walk

Created By Shane BlackbuRn

**Basis:**
- Shano chose option (a) on 31 December 2026 (PR #3, 8238866901): 35_01 stays the walk loop, and the
  subject-69 clips (with 82_08 and 16_33) are references for transitions.
- The method follows proposal T1 (8113206162): phase-matched cross-blends, the planted foot held, root motion
  from the capture.

**Status: approved by Shano on 31 December 2026:** 69_01 start, 16_33 stop, 69_24 left turn, 69_20 right turn.
The 82_08 start stays an unused alternative. How the game uses these takes is a separate proposal:
`docs/B4-TRANSITIONS-INTEGRATION-PROPOSAL.md`. Nothing is in the game yet. The private preview video went to Shano only, because the B4
licence limits keep motion renders private. This file holds measurements only: no motion files, no renders.
Every render uses the neutral MakeHuman test character, never the founder.

## What was built
| Take | Clips | Blend windows | Length |
|---|---|---|---|
| **Start** (recommended) | 69_01 standing start → 35_01 | 1 full cycle, 1.14 s | 4.5 s |
| Start (alternative) | 82_08 standing start → 35_01 | 1 full cycle, 1.22 s | 5.8 s |
| **Stop** | 35_01 → 16_33 slow walk and stop | 1 full cycle, 1.08 s | 2.9 s |
| **Left turn** | 35_01 → 69_24 captured turn → 35_01 | one step each side, 0.43 s and 0.60 s | 6.5 s |
| **Right turn** | 35_01 → 69_20 captured turn → 35_01 | one step each side, 0.60 s and 0.57 s | 5.5 s |

The turns use one-step windows because the captured turn takes are short. A full cycle on each side would run
into the turn itself.

## Method
### 1. Blending at the source
- **Shared skeleton layout:** all the Hahne CMU files share one skeleton layout and identical T-pose
  channels, so joint rotations move between subjects unchanged. Only bone lengths differ, and every
  transition is written on the 35_01 skeleton.
- **Pipeline unchanged:** the result goes through the approved retarget pipeline.
- **Self-test:** writing 35_01 back out through this path reproduces it to **0.0 mm**.

### 2. Phase match and speed match
- **Phase match:** each window maps heel-strike events of the two clips piece by piece (for example right
  heel strike → left heel strike → right heel strike). Both clips are sampled at the same phase of the step.
- **Speed match:** each piece lasts the mean of the two source durations. That is a time-warp of **≤ 6%**
  (≤ 11% for 82_08), so cadence stays natural and nothing is visibly slowed or hurried.
- **Rotations:** joint rotations are slerped with a smoothstep weight across the whole window.

### 3. Root travel
- **Outside the windows:** the captured root velocity of the playing clip, yaw-aligned and scaled by leg
  length to 35_01.
- **Inside the windows** (eased in and out over 12 frames each side): travel is solved from the planted
  foot, so the planted ankle stays put while stride length changes from one clip to the other.
- **Height:** root height comes from the capture, with one measured offset per clip (3.6–11.4 mm) so that
  planted ankles sit at 35_01's stance height.

### 4. Heading
- **Alignment:** each new clip is turned to face the same way as the previous one over the window.
- **Turn angles:** exactly as captured. Left **+96°** (hip-line measure +101°, which includes pelvis sway);
  right **−93°** (hip-line −94°).

### 5. Retarget
The approved settings (rigid bones, arms 5°, 6 mm drop, 2.5-frame filter, leg IK and contact pass) plus four
B4 options. All four are **off by default**: with them off, the approved 35_01 output was re-checked
**byte-identical** (shoe mesh and joints) after each change.

| Option | Why |
|---|---|
| Knee continuity (already reported) | Stops single-frame knee flips when the leg is straight |
| Fixed calibration frames | The pipeline calibrates each shoe at the planted frame nearest the middle of the take. In a transition that frame fell inside a blend. Calibration now uses **35_01's own calibration frames** (left 179, right 231). Where a take does not contain them, it uses the same phase one gait cycle away (start: left; stop: both). |
| Approved ankle floor reference | Pelvis height now uses 35_01's own floor reference, so every take sits at the approved 22.3 mm shift (it was 17.9–24.8 mm before this fix) |
| No-penetration pass | Lifts any sole that dips below the floor, widened and eased so it never pops. Two passes. Largest lift 15 mm, in 82_08's standing frames. |
| Knee pole | Near full extension the knee's bending plane is ill-defined and wobbled for about 12 frames (69_20 left knee mid-turn; 82_08 first step). This option eases the bend direction toward the previous frame's as the leg straightens. |

**Knee-pole side effect:** it is not limited to near-straight frames. Applied to the approved 35_01 alone it
moves the shoe by up to **4.5 mm** (0.12 px at game scale).

## Results (v3, measured on the character at 120 fps)
- **Peak joint acceleration** is pelvis-relative.
- **Inside a window** means within 6 frames of a blend.
- **Approved 35_01 baseline:** peak 42.1 m/s², knee step 13.4 mm per frame, worst foot drift 7.2 mm.

| Take | Pace m/s | Start / stop | Foot drift in windows (worst) | Worst drift elsewhere | Lowest sole | Peak accel in windows / elsewhere | Knee step in / out mm |
|---|---|---|---|---|---|---|---|
| **Start 69_01** | 1.17 | start 0.85 s | 10.3 mm | 12.0 mm | 0.0 mm | **43.3** / 42.2 | 12.3 / 12.9 |
| Start 82_08 | 1.07 | start 1.82 s | 10.9 mm | 19.2 mm | −0.1 mm | 85.0 / 96.3 | 14.8 / 16.2 |
| **Stop 16_33** | 1.12 | stop 1.17 s | 8.8 mm | 10.8 mm | −0.2 mm | **38.5** / 41.8 | 14.1 / 10.8 |
| **Left turn** | 1.19 | – | 7.4 mm | 16.0 mm (captured turn) | −0.2 mm | **36.9** / 42.1 | 13.0 / 13.3 |
| **Right turn** | 1.19 | – | 18.5 mm* | 13.4 mm | −0.7 mm | 57.8 / 68.7 | 14.0 / 13.3 |

\* That stance starts just after the first window, inside the captured clip, as the subject begins to pivot. It
is capture drift, not blend sliding.

### Effect of the corrections
| | v1 (pipeline as approved) | v3 (with the options) |
|---|---|---|
| Lowest sole | −2.9 to −10.1 mm | −0.7 to 0.0 mm |
| Right turn, peak accel / knee step (outside windows) | 706 m/s² / 40.7 mm | 68.7 m/s² / 13.3 mm |
| 82_08, peak accel | 301 m/s² | 96 m/s² |
| Pelvis height shift | 17.9–24.8 mm | 22.3 mm (approved) |

### Reading the numbers
- **The blends are clean.** Inside every window of the recommended takes, peak acceleration is at or below the
  approved walk's own peak, and knee steps are within the normal gait range. No seam pops.
- **82_08 is rougher than 69_01.** The raw 82_08 capture itself peaks at 381 m/s² on the knee around its first
  step; the filter brings this to 96. The 69_01 start stays at the approved level, so **69_01 is the
  recommended start**.
- **Turn feet drift more than the straight walk:** 13–19 mm against 7.2 mm. A pivoting foot really does
  rotate on its ball; the raw turn takes read 15–32 mm.

## Correction to the comparison report
`docs/B4-WALK-COMPARISON.md` listed 69_20 as turning −72°. That figure compared the first and last moments of
the take, and the subject drifts back near its end. The turn itself plateaus at **about −95°**, and in the
transition it measures −93°.

## Limits and what is not done
- **Engine:** nothing has been tried in the engine. These are offline Blender renders of the neutral test
  character.
- **Game integration needs its own proposal.** The game currently draws a walk chosen by distance travelled. It
  has no start, stop or turn states, and its people walk left and right in a side view. How these takes would
  be triggered (setting off from a room, stopping at a lift, reversing direction) and drawn as sprites is a
  design step for Shano and James to approve. Simulation speed and travel times stay unchanged.
- **Loop hand-off:**
  - Each take ends on a 35_01 frame of the approved loop, at a heel strike.
  - The 35_01 sections are not byte-identical to the approved bake: the knee-pole option moves them up to
    4.5 mm, and two calibration frames are phase-equivalent rather than exact.
  - A sprite hand-off would be built from these same bakes.
- **A 180° turn** (reversing in a corridor) is not built. 69_16 (turn in place) is the reference for it, and
  it needs its own review.
- **Licence:** a live CMU licence check is still required before any public release (unchanged).
