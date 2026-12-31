# B4: proposal for using the approved transitions in the game

**Status: approved by Shano on 31 December 2026:**
- **TI1:** start and stop by distance, with the captured standing pose.
- **TI2:** a stills-first trial.
- **TI3:** stays unbuilt.


Created By Shane BlackbuRn

**Basis:** Shano approved the transitions on 31 December 2026: 69_01 start, 16_33 stop, 69_24 left turn and
69_20 right turn (`docs/B4-TRANSITIONS.md`). Approving those motions did not decide how the game uses them,
because the game currently has no start, stop or turn states. This proposal is docs only.

## Current behaviour (as built)
- **Sprite people walk with one loop** (35_01). The frame is chosen from distance walked
  (`SpritePeople.frame_for`): one stride of travel equals one cycle, so feet stay planted at 1×, 3× and 10×,
  and people freeze while paused.
- **Speed:** the simulation moves people at a constant walking speed. Travel times come from the simulation
  and must not change.
- **Standing, queuing and waiting** show a held walk frame, which is a labelled placeholder.
- **Facing:** people face left or right in a side view.

## Proposal, in three small gates

### TI1: start and stop, chosen by distance (presentation only)
- **The key idea:** play the transitions by distance, not by time, exactly as the walk is played now.
  - **Start:** for the first few metres after a person sets off, frames come from the start take, indexed
    by how far the person has walked since setting off. Each frame of the take carries the distance its
    pelvis had covered at that moment.
  - **Stop:** for the last few metres before a destination the simulation has already chosen (desk, queue
    position, lift doors, bed, room door), frames come from the stop take, indexed by remaining distance.
- **What this gives:**
  - The body moves at the simulation's constant speed and planted feet stay still.
  - The legs show a real start and a real stop.
  - Pause, 1×, 3× and 10× behave exactly as the walk does today.
  - Travel times, simulation speed and saves are unchanged. No save format step.
- **The hand-off to the loop is phase-matched:** each take ends or begins on the 35_01 loop frame and phase
  it was built on.
- **Standing pose:** the start take's captured first frame replaces the placeholder held frame as the
  standing pose. This is a still from real capture, so the person no longer stands mid-stride, and starting
  to walk no longer pops. It is still a held pose: idle motion (shifting weight, waiting) remains its own
  later gate.
- **When the takes do not apply:** a person who stops, or turns round, before the take's distance is covered
  (for example a re-plan) falls back to the loop. That fallback is counted in diagnostics so it can be
  measured.

### TI2: arrival turns at lift doors and room doors (presentation only, after TI1)
- **What the turns would show:** in the side view, a 90° turn is a person turning from walking along the
  corridor to face the lift doors or a room door, with their back toward the camera.
- **What is needed:** the approved turns would be re-rendered from the side camera and played by distance
  over the last metres before the doors, then held until the person boards or enters.
- **Decision for Shano:** whether that back-facing pose reads well at tower zoom (figures 44–50 px tall).
  TI2 would start with stills at real zoom before anything is wired in.

### TI3: reversing direction (180°)
This is not built. It needs its own source review (69_16, turn in place) before anything is designed.

## Assets, privacy and licence
- **Atlases:** start and stop frames would be rendered into the existing private atlas format, with one
  versioned metadata addition: per-take frame lists with cumulative distance.
- **Estimated size:** roughly 60–80 extra frames per height tier; measured memory is reported before
  approval to ship.
- **Fallback:** if the new tables are missing or invalid, the loader keeps today's behaviour. The walk and
  the Classic figures are unaffected.
- **Founder:** the founder's private set would be rendered with the same takes, so his identity and motion
  stay consistent. There are no visible identity swaps.
- **Privacy:** atlases remain private derived-motion files, never committed or published, and are shipped
  only in private packages. They carry the CMU/NSF credit, which extends to subjects 16 and 69.

## Tests (written first)
- Frame-from-distance for each take:
  - start, mid and end distances map to the right frames;
  - the frames are monotonic in distance;
  - the hand-off to the loop has no phase jump.
- Pause, 1×, 3× and 10× invariance, as the walk tests do now.
- Fallback paths: re-plan mid-take; a destination closer than the stop take; missing or invalid tables; an
  old atlas set (no tables) loading as today.
- Simulation neutrality: identical simulation state and save bytes with transitions on and off.
- A QA scenario with stills and a clip at tower zoom for the review gate.

## Requested decision
1. **Approve TI1** (start and stop by distance, with the captured standing pose) as the next build step.
2. **Approve TI2 as a stills-first trial:** pictures at real zoom of the back-facing arrival pose, before
   any wiring.
3. **TI3** stays unbuilt until its source review.

Unchanged: simulation speed, travel times, the frozen founder appearance, B4 licence and privacy limits, and
the live CMU licence check before any public release. No merge, release or publication.
