# B4: walk comparison, (a) 35_01 vs (b) the subject-69 set

Created By Shane BlackbuRn

**Decisions this follows:** 8139638309 (compare both before choosing; keep the current walk until one is
approved; never change the simulation speed or the frozen founder appearance to suit the footage).
**Raw previews:** approved by Shano on 30 December 2026 (PR #3, 8235535769).
**Status: decided 31 December 2026: Shano chose option (a).**
- 35_01 stays as the walk loop.
- The subject-69 clips are references only, for speed-matched starts, stops and turns built to 35_01's
  stride and pace with the knee option on.
- Nothing changes in the game until those transitions pass their own private review.

The video is private review material and is never published: the B4 licence limits do not allow raw or
stand-alone motion. This file holds only measurements. Every render uses the neutral MakeHuman test
character, never the founder.

## Method
- **Retargeting:** each trial was retargeted with the same pipeline and settings as the approved 35_01 walk:
  - rotations transferred from the reference T-pose;
  - 2.5-frame zero-phase filter;
  - leg IK with the vertical contact pass;
  - arms 5° wider; 6 mm drop; rigid bones.
- **Pipeline changes:** two, both opt-in. With them off, the approved 35_01 output is byte-identical
  (shoe mesh and joints compared).
  - `CMU_BVH` chooses the trial file.
  - `CMU_KNEE_CONT=1` keeps each knee on the side it was on in the previous frame.
- **The knee option, and why it is needed:**
  - **Problem:** with a nearly straight leg, the IK's two knee solutions swap on single frames. Knees
    jumped up to 143–151 mm for one frame in both turns (69_20, 69_16), and up to 84 mm in 82_08.
  - **Effect:** the option removes those jumps.
  - **On the approved walk:** it changes 35_01 by **0.0 mm**, so it can be used for every clip.
  - **What remains:** single knee shifts of 37–39 mm (four frames in all) in the two turning clips,
    against 4–8 mm on neighbouring frames. They are visible as a slight knee settle and are listed under
    limits below.
- **Measurements:** taken on the character, not the stick figure:
  - **Pace:** mean pelvis speed while walking (over 0.6 m/s).
  - **Cadence:** ankle swing peaks.
  - **Foot drift:** worst slide of the shoe's contact patch during each stance.
  - **Settle time:** from first movement to 90% of walking pace, and back again.
  - **Turn angle:** change in the heading of the hips.
- **Renders:** Blender Cycles, 640×360, 30 fps, real time, profile camera following the walker. Each take is
  rotated about its starting point so it sets off in the same direction as 35_01. Turns use a fixed
  three-quarter camera.

## Results
| Clip | What it is | Pace m/s | Cadence /min | Stride m/cycle | Worst / median foot drift mm | Sole below floor mm | Turn | Start / stop s |
|---|---|---|---|---|---|---|---|---|
| **(a) 35_01** | walk (loop) | 1.31 | 107 | **1.47** | 7.2 / 5.3 | 0 | – | – |
| (b) 69_01 | walk from standing | 0.98 | 109 | **1.07** | 13.2 / 6.6 | 0 | – | start 0.77 |
| (b) 82_08 | stand, then walk | 0.91 | 97 | 1.13 | 17.3 / 6.4 | 12.8 | – | start 1.12 |
| (b) 16_33 | slow walk, stop | 1.05 | – | – | 14.1 / 4.7 | 0 | – | stop 0.78 |
| (b) 69_20 | 90° right turn | 0.79 | (slows in turn) | – | 22.6 / 8.8 | 16.7 | **−72°** (corrected: about −95°, see below) | – |
| (b) 69_24 | 90° left turn | 0.99 | 98 | – | 15.4 / 7.2 | 8.2 | **+93°** | – |
| (b) 69_16 | turn in place | 0 | – | – | 32.4 / 7.8 | 8.4 | 334° total | – |

Joint acceleration in the 30 fps video peaks at 29–45 m/s² for every clip after the knee option. 69_20 was
135 m/s² before it.

## What this means in the game
- **How walk frames are chosen:** the game picks walk frames by distance walked: one stride of travel is one
  walk cycle, which is why feet stay planted.
- **Travel time doesn't change:** the simulation walks 0.1 bay per game second whichever option is chosen.
- **What the stride changes:** how fast the legs move on screen. At 1× (30 game seconds per real second,
  with a figure about 47 px tall):

| Option | Stride | Legs on screen at 1× | at 3× |
|---|---|---|---|
| (a) 35_01 | 1.49 m (the game's sprite manifest; 1.47 m measured here) | 2.5 cycles/s | 7.4 cycles/s |
| (b) 69_01 | 1.07 m | 3.4 cycles/s (**+39%**) | 10.3 cycles/s |

The game's clock already makes walkers step faster than life, and the shorter subject-69 stride makes that
39% busier at every speed.

## Recommendation (for Shano to decide)
**Option (a):** keep 35_01 as the walk loop.
- Use the subject-69 clips only as **references** for starts, stops and turns. They would be time-warped to
  35_01's stride and pace (the "speed-matched transitions" of 8139638309) and blended in, with the knee
  option on.
- **Reasons:**
  - 35_01 has the calmest legs on screen;
  - it has the lowest foot drift (7.2 mm worst);
  - it never goes below the floor;
  - it is already approved and in the game.
- **Where (b) is better:** it looks slower and more relaxed in isolation, and it has real starts, stops and
  turns.
- **The catch with (b):** it would make every walker's legs move 39% faster at the same travel speed, and
  its turns need foot-contact work (17 mm below the floor, 23–32 mm drift) before they could ship.

## Limits (not yet done or not yet good enough)
- **Transitions:** none of the speed-matched transitions exist yet. This step only compares the source
  motions. Building them is the next step after Shano's choice, with blend continuity measured at each seam.
- **Turning clips:** the residual knee shifts (37–39 mm, four frames) and the sole dips need a contact pass
  before any turn is used.
- **Engine:** nothing has been tried in the engine yet. The renders are offline Blender renders of the
  neutral test character.
- **Licence:** a live CMU licence check is still required before any public release (unchanged).

## Correction (31 December 2026)
The 69_20 turn angle above (−72°) compared the first and last moments of the take, and the subject drifts back
near its end. The turn itself plateaus at **about −95°**, and in the right-turn transition it measures −93°. See
`docs/B4-TRANSITIONS.md`.
