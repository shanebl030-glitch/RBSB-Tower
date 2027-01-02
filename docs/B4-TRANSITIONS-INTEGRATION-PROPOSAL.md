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
Source review done 1 January 2027, see `docs/B4-TI3-SOURCE-REVIEW.md`. Still not built; awaiting Shano's choice.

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

## TI1 build status (31 December 2026): built; accepted by Shano the same day
**What is in the code**
- `SpritePeople` reads atlas format 2: a grid holding the walk loop, then the start take, then the stop take.
  - Per-take tables: start by distance since setting off (0–2.228 m); stop by remaining distance (1.565–0 m).
  - Hand-off phases: start exit 0.733, stop entry 0.732.
  - Standing uses the start take's first frame.
- Invalid or missing tables drop the takes and keep the walk; format-1 sets load as before.
- `plan_walk` picks start + stop, stop only, start only or the loop alone. It trims the loop's stride by at most
  12 % over at most 4 strides, so each take begins in step. Nothing jumps or plays backwards.
- Drawn: room walks (setting off, arriving from the door, place to place), the walk to a lift queue, and queue
  shuffles. Simulation positions, times and saves are not touched.
- The Settings People note and the About credit now name the start (subject 69) and stop (subject 16) captures
  when the takes are installed.

**Tests** (written first, all passing in this container):
- `tests/unit/test_ti1_transitions.gd`: 15 tests;
- `tests/integration/test_ti1_drawing.gd`: 2 tests, including an identical save hash with and without takes.

**Measured in this container** (demo tower, private generic atlas, morning 07:30–10:00 and evening 16:30–19:00),
counting drawn walking-person samples:

| Span | Loop only | Start take | Stop take | Loop adjusted to meet a take |
|---|---|---|---|---|
| Morning | 2,160 | 142 | 332 | 625 |
| Evening | 2,604 | 149 | 300 | 1,094 |

- Walks that end in a standstill but are too short for the takes keep the plain loop and are counted:
  787 samples in the morning and 661 in the evening.
- Queue shuffles are only 5–11 px long, so they always keep the loop.

**Memory and frame time** (software renderer in this container; owner-hardware figures still needed):
- texture memory 26.8 MB → 93.3 MB (+66.5 MB), almost all from the native 288 px tier (123 cells instead of 34);
- frame time unchanged within run-to-run noise.

**Known limits**
- The weight shift at the start and the settle at the stop follow distance, so they run at walking speed.
  This is deliberate: travel times do not change.
- When the stop take ends, the person switches to the standing frame. That is a small pop: up to 63 mm at the
  wrists, about 1.5 px at tower zoom. Possible refinement: hold the stop's last pose instead.
- In a lift queue only the person stopping at the door edge plays the stop take. People further back shuffle
  with the loop.
- A re-plan at a landing just after a stop take can still pop. The lift-approach alignment restarts after a
  reload mid-approach.
- The founder keeps format 1 (no takes) for this gate. Re-rendering his set is a separate step (TI1-F), checked
  against his approved, frozen appearance.

Created By Shane BlackbuRn

## TI1 accepted, and the stop refined (31 December 2026)

Shano accepted TI1 as shown in the private clip ("Accept TI1 and refine") and asked for the refinement
offered in the gate report: remove the small pop when the stop take ends and the standing frame follows.

**Why the pop happened.** The captured stop ends with a settle: the last step lands, then the body
comes to rest over about 0.44 s of capture. The pelvis moves only about 7 cm in that time. Cells were
chosen by distance, and a walker covers about 0.12 m per simulation step, so the game never drew the
settle: it went from about the third-last stop cell straight to the standing frame.

**What changed (presentation only; travel times, the simulation and saves unchanged).**

- *Stop take re-blended.* The upper body eases into the captured standing pose over the last 0.5 m.
  The legs and root ease over the final double support only, so the last step is kept and the feet
  barely slide: 49/45 mm, against 21/26 mm before. The last frame now matches standing (0.0 mm).
- *Settle played by time.* The atlas data (private) gains an optional `stop.settle` table: from which
  stop cell the settle starts, and its length as metres of walking time at the walk's own pace
  (7 cells, 0.58 m, about 5 simulation steps). On the way in, the walk holds the settle's first cell for
  the last centimetres. After arriving at a standing place in a room, the settle cells play by time,
  and then the standing frame follows.
- The settle only follows a walk that actually played the stop take. It is not used for seated or
  lying places, or for the founder, whose own set has no takes yet (TI1-F). A missing or invalid settle
  table is dropped on its own, with a recorded reason; the takes stay in use.
- **Not yet covered.** Arrivals at a lift queue or a lift door still change straight to standing.

**Tests (written first, watched fail).**

- Unit, `tests/unit/test_ti1_transitions.gd`:
  - the settle table loads;
  - a walk holds the first settle cell;
  - the settle plays forwards by time, then standing;
  - invalid tables are dropped while the takes are kept.
- Integration, `tests/integration/test_ti1_drawing.gd`:
  - settle cells appear on a real morning;
  - they only follow the stop and never step back;
  - the founder never gets one.
- **Known gap.** Removing the founder guard does not make the founder test fail. Generic-set settles
  never reach the founder, because the drawing code also requires the generic sheet. The guard is
  defence in depth.

**Measurements (real atlas, software rendering).**

- *Morning census.* Over the sampled frames the counts were stop 326 and settle 18; settle cells show
  for about 0.17 s at 1×.
- *Settle pixels.* At the 192 px tier, the number of pixels differing from standing falls along the
  seven settle cells: 2,875, 2,489, 2,017, 1,538, 793, 194, 34.
- *Before.* Previously the game jumped from about 2,100–2,700 differing pixels straight to standing.
- *Texture memory.* Unchanged: the atlas keeps its 16 × 8 grid.

## TI1-F: the founder's own takes (built 31 December 2026; accepted by Shano the same day)

The TI1 proposal said the founder's private set "would be rendered with the same takes, so his identity
and motion stay consistent". This is that step. It is presentation only: the simulation, saves and travel
times are unchanged (a test runs his day with and without his takes and compares the save hash).

**Assets (private, never committed or published).**
- The approved takes (69_01 start, 16_33 stop) were re-baked on his frozen character spec, with the same
  retarget settings as the generic takes. His approved appearance steps followed unchanged: the dark shoe,
  the gold polo image and the face refinement.
- Identity check at the rest pose (front and side): both take files are pixel-identical to his approved
  walk file (maximum difference 0). The raw bake before those steps differs (maximum 223), which shows
  the check can fail.
- His format-2 set: the loop cells 0–33 are pixel-identical to his approved set at all four tiers
  (48/96/192/288, maximum difference 0). It adds 52 start cells and 42 stop cells, with the settle
  from cell 35 (7 cells). The standing cell is the captured standing pose, as for everyone.
- Hand-off figures, founder (generic in brackets):
  - start exit phase 0.7335 (0.733), match RMS 14.4 mm (13.1);
  - stop entry phase 0.7330 (0.732), match RMS 20.7 mm (18.7);
  - standing vs stop end 75 mm (63);
  - pelvis-ahead −5.2 mm start, −5.4 mm stop (−4.8, −5.0).
- His approved format-1 set is backed up privately with SHA-256 sums.

**Drawing.**
- The founder stands at his point in a room (outside cafés he holds no spot), so his walks start and end
  there. A walk that began from standing (seen standing at the previous layout, first leg) plays his
  start take. The last walk into a room where he stands plays his stop, then his settle by time after
  arriving. Cafés and lift approaches work as for everyone else.
- His cells come only from his own set, and only when it carries valid takes. With an old set (format 1)
  he is drawn exactly as before.
- What the drawing remembers of his walk is never saved. Just after loading a save in the middle of a
  walk, or when it first sees him close to arriving, the drawing does not know where the walk began. He
  then walks on the loop and stands without a settle, which is today's behaviour.

**Tests (written first; they failed before the change).** `tests/integration/test_ti1f_founder.gd`:
- he plays his start, stop and settle, all from his own set, with the settle only after his stop and
  only forwards;
- every set-off from standing on a walk long enough for it plays his start (23 of 25 in the test day; the
  other two were walks too short to fit both takes, which then fit the stop alone, as for everyone);
- an old set gives exactly his loop and standing cells;
- the save is identical with and without his takes.

**Real game, private set (3× zoom, one set-off and one arrival).**
- 1×: standing 4 frames, start 19, fitted step 97, stop 13, settle 6, then standing.
- Quarter speed: the same order.

**Gate.** A private clip and stills went to Shano only. **Shano accepted TI1-F ("Accept TI1-F",
31 December 2026)** after reviewing them. The acceptance covers his start, stop and settle as shown. It
does not cover TI2, TI3, room interiors or any public use of his likeness, and it authorises no merge or
release. His set stays private (G5). TI2 follows: back-facing arrival stills at real zoom, stills only.

## TI2: approved as "stop then pivot" (Shano, 31 December 2026); build plan

Shano reviewed the back-facing stills again and answered "Approve TI2 pivot". This approves the
stills' back-facing pose at tower zoom and the **stop then pivot** approach: the approved stop take, then
a short turn on the spot made from approved material. No new motion source.

**Scope.** Lift queues only. The person at the head of a queue (at the doors), once their stop and settle
are over, turns on the spot to face the lift doors (back to the camera) and waits facing them. When they
board, they turn back first. Everyone further back in the queue stays in profile, because they shuffle
forward along the corridor. Room doors are not part of TI2: people walk in through a room door to their
place and never stand at it.

**Asset (private, like every take).**
- The source is the approved 69_24 left turn (and 69_20 right, if the side needs it). It turns 90° over
  about 1.07 s (frames 349–477 at 120 fps) with two steps, while walking about 0.45 m on a curve.
- The turn is made in place:
  - the body's own motion is kept and its travel removed;
  - both steps are re-placed on the spot, so the planted foot stays planted (no sliding);
  - it begins from the captured standing pose (the end of the settle) and ends in that same pose turned
    90°.
- It is played by time, not by distance. The same steps follow as for the TI1 takes: foot-slide and
  pelvis figures, and a start/end match against the standing poses.
- The founder gets the same pivot on his frozen spec (as with TI1-F). Until his set carries it, he stays
  in profile.

**Game.**
- Atlas format 2 gains an optional `pivot` take: cells and times. Without it, everything is drawn as
  today.
- Presentation only: queue order, boarding times and saves are unchanged.
- The turn back is played in place at the start of boarding, so the step into the car is not delayed.
- Tests come first:
  - only the queue head pivots, and only after their settle;
  - the pivot holds until boarding and turns back before the step;
  - nobody else pivots;
  - the save is identical with and without the pivot;
  - an old atlas draws exactly as today.

**Gate.** A private clip and stills go to Shano. Non-identifying metrics go to PR #3. Nothing ships in a
beta until it is accepted.

Created By Shane BlackbuRn

## TI2 build status (31 December 2026): built; accepted by Shano (v2)

**Asset (private, git-ignored, never published).**
- Made in place from the approved 69_24 left turn (frames 330–520, 1.59 s): the body's own motion is
  kept, the travel removed, and both steps re-placed on the spot by leg IK. It begins in the captured
  standing pose (start_69_01 frame 0) and ends in that pose turned 90°, back to the camera.
- Retargeted with exactly the take settings (same ground calibration: pelvis shift 22.3 mm).
- Measured on the shoe mesh after retargeting (v2, below): planted-foot slide 0.5–3.4 mm over every stance;
  pelvis turns −4.4° → 85.6°.
- 16 cells at equal time steps, rendered with the atlas camera held on the standing spot; appended to the
  generic format-2 atlas after the stop (cells 128–143), with `takes.pivot = {first, walk_m, times_s}`.
- Start match (v2): the first pivot cell matches the standing cell (6 of 4,761 px differ at 192 px and 11 of
  10,326 px at 288 px, all edge anti-aliasing). In the real game at 3× zoom the frame where the turn starts
  changes 0 px.
- Leg shift fixed (v2, after Shano's review: "Fix leg shift first"). The first build differed from the standing
  cell on about 10 % of the figure's pixels (legs only), a visible leg shift where the turn started and ended.
  Cause: the retarget takes each foot's flat rest angle from calibration frames. The start take uses its own
  frames 499/418 (walking mid-stance), whose feet differ from the standing feet by 5.5° (left) and 10.5°
  (right); the pivot had used a standing frame. Fix: an opt-in retarget setting takes the feet's reference
  (and flat-foot ankle height) from the start take's frames, filtered identically. The default retarget is
  unchanged: the approved 35_01 bake comes out byte-identical.
- Texture memory: 9 atlas rows instead of 8 (+12.5 % for the generic set).

**Game.**
- `SpritePeople` reads the optional pivot; an invalid one is dropped with a reason and the takes kept.
- Only the head of a lift queue, once standing at the doors for the settle's time, turns to face them at
  the take's own pace and holds it. When their car's doors begin to open at their floor, they turn back.
  The turn back lasts at most the door opening plus one transfer less two ticks, so they are round before
  the step in ends. If the car leaves without them, they turn to the doors again from where they were.
- Presentation only: queue order, boarding, travel times and saves are unchanged (identical save hash).
- The founder's set has no pivot yet, so he stays in profile.

**Tests (written first; seen failing, now passing).**
- `tests/unit/test_ti2_pivot.gd`: 5 tests (loading, forwards by time and hold, backwards, invalid
  tables, sets without one).
- `tests/integration/test_ti2_pivot_drawing.gd`: 2 tests. Only queue heads (or that person boarding)
  pivot; everyone else is drawn exactly as without it; the save is identical; nobody turns before the
  settle's time; boarders are at least two-thirds round as they step in, only turn further back, and are
  fully round for the last quarter of the step in.

**Real game (private generic set, demo tower, 3× zoom; same timings with v2).** A queue head stood at the doors, turned in 17
ticks, held facing the doors for 123 ticks, turned back over 11 ticks as the doors opened, and stepped
in from the standing pose.

**Known limits.**
- Someone who gives up on a queue while facing the doors (L1 lunch-goers) turns to profile at once as
  they walk off.
- The turn memory starts when the game is loaded, so a head standing at the doors in a loaded save turns
  again after the settle's time.
- At high speeds the turn may be skipped between paints (drawing only).

Created By Shane BlackbuRn

## TI2 accepted (Shano, 31 December 2026)

Shano reviewed the v2 clip (leg shift fixed) and answered "Accept TI2". This accepts the lift-queue pivot for the
generic set as built in c32203a with the v2 private asset. It does not cover the founder's pivot (TI2-F, next, on
his frozen spec, under its own review), TI3, room interiors or any public use of a likeness, and it authorises no
merge or release. The asset stays private. Owner-hardware frame time and memory are still to be measured.

Created By Shane BlackbuRn

## TI2-F proposal: the founder's own pivot (candidate, awaiting Shano's visual approval)

**Owner clarification (James, 31 December 2026).** Shano requires the founder's pivot to be his own motion, not the
generic pivot rendered on his model. The accepted generic animation and the frozen founder appearance are preserved.
A rendering of the generic pivot on his figure was stopped and is kept only as a comparison.

**Candidate.**
- Source: the already-approved CMU 69_20 right turn (B4-T), mirrored left to right so that it turns towards the
  doors.
  - It is a different capture from the generic pivot's 69_24, so the weight transfer, stepping rhythm and arm
    carriage differ.
  - No download, purchase or new licence obligation (same CMU terms and limits as every take).
- Made in place by the accepted method: body motion kept, travel removed, both steps re-placed on the spot by leg IK.
  - It begins in his standing pose (start take) and ends in that pose turned 90°.
  - Feet are referenced to his own start take, as in the generic v2 fix.
- Same time budget as the generic pivot: 1.59 s, 16 cells at equal time steps.

**Measured (private asset).**
- Identity: his rest-pose renders are pixel-identical to the approved appearance (max difference 0).
- Planted-foot slide: 0.5–1.7 mm over every stance.
- Start match: first cell vs his standing cell, 1 of 4,991 px (192 px) and 8 of 10,893 px (288 px), edge
  anti-aliasing only.
- How distinct it is from the generic turn:
  - Joint paths (relative to the hips): hands differ by 54–60 mm on average (up to 125 mm), feet up to 120 mm,
    head 36 mm on average.
  - Rhythm: the generic pivot overlaps its two steps; his takes two separate steps with a clear weight shift
    between them. He reaches half the turn earlier (frame 67 vs 72) and settles later (three-quarters at 106 vs
    95).
  - Same figure, generic turn vs his own: 24–64 % of the figure's pixels differ in every middle cell. The first
    and last cells are identical, as the hand-offs require.

**Game.** No code change is needed: his set gains the same optional `pivot` table, and the accepted TI2 drawing
already chooses each person's pivot from their own set. Queue behaviour, travel times and saves are unchanged.
Integration (installing it in his private set, tests that he pivots only as a queue head from his own set, and a
real-game clip) waits for Shano's approval of the motion.

Created By Shane BlackbuRn

### TI2-F candidate v3: right-leg fix (after Shano's review)

**Shano's feedback:** "It's just not a natural human turn … It's the right leg that is not natural."

**Cause found.** The right foot stayed planted, pointing the old way, while the hips turned. The thigh turned with the
hips, so the right knee twisted up to 154° away from the pelvis direction, buckling inwards across the other leg. In
the real capture that twist never exceeds 13°.

**Fix.** Two opt-in settings in the private pivot builder; the accepted generic pivot is rebuilt byte-identical
without them.
- The planted foot swivels on its ball with the captured foot's own rotation (about 30° before the right step).
- The knee bends where it points in the standing pose, turned with the foot, so it stays over the toes.

**Measured.**

| Check | First candidate | v3 |
| --- | --- | --- |
| Right-knee twist against the pelvis, max | 154° | 27° |
| Left-knee twist against the pelvis, max | 113° | 40° |
| Rest-pose identity (max difference) | 0 | 0 |
| First cell vs his standing cell | 1 / 8 px | 4 / 8 px (192 / 288 px, edge anti-aliasing only) |
| Last cell vs first candidate's last cell | n/a | 0 / 1 px |

- Distinct from the generic turn: arms, head and rhythm are unchanged from the first candidate. On the same figure,
  28–65 % of pixels differ in every middle cell.
- Time budget unchanged (1.59 s, 16 cells). No new motion source.

Status: awaiting Shano's visual approval; not installed.

Created By Shane BlackbuRn

## TI2-F accepted by Shano (v3), 1 January 2027

**Shano:** "Approve founder pivot". The v3 candidate (right-leg fix) is approved as the founder's own pivot.

**Integration.**
- His private set (`private_assets/founder`, git-ignored) gains the pivot table and 16 cells after his existing 128
  (9 atlas rows, as the generic set). The previous set was backed up privately with checksums first.
- Its source note names his own turn, not the generic one.
- No game code change: the accepted TI2 drawing takes each person's pivot from their own set.

**Tests.** `tests/integration/test_ti2f_founder_pivot.gd`, on synthetic atlases; his real set stays private.
- He turns at a lift queue head (or while boarding) only, and only with his own set's pivot cells.
- An older founder set without a pivot keeps him in profile even when the generic set has one.
- His day's save is identical with and without his pivot.
- These passed on the first run, because the code already supported them. To prove they can fail, I temporarily
  broke the drawing so his turn came from the generic set: 2 of the 3 tests failed with the expected reasons
  (606 frames outside his pivot range; 799 turning frames from an old set). The real code is restored.

This acceptance is not approval of a beta, merge or public release.

Created By Shane BlackbuRn

## TI2 timing: the lift pivot at normal speed (beta 9 playtest; approved by Shano, 1 January 2027)

**Report (James 8273331650).** After installing beta 9, Shano found the pivot turn very fast even at
normal (1×) game speed, which made the movement hard to appreciate.

**Cause (measured in the real game with the private sets).** At 1× the game runs 30 game seconds per real
second, and the turn was timed in game ticks.
- **Turn to the doors:** it took as long as walking the take's distance (about 17 ticks), which is
  **0.57 s** of real time.
- **Turn back:** it began only when the doors started opening, and had to fit inside the opening
  (at most 11 ticks). In practice that was **0.33 s**.
- **The motion itself** lasts 1.58 s in real time.
- **The approved private previews** were rendered at quarter speed (about 6.9 s) for review, which is
  why they looked so much slower than the game.

| 1×, real game, 08:00–09:00 (generic) | beta 9 | candidate |
|---|---|---|
| Turn to the doors (median) | 17 ticks = 0.57 s | 48 ticks = 1.60 s |
| Turn back (median, all cases) | 10 ticks = 0.33 s | 24 ticks = 0.80 s |
| Turn back from fully round (median; range) | 10 ticks = 0.33 s | 42 ticks = 1.40 s (26–46) |
| Distinct cells to the doors, 60 fps / 30 fps | 16 / 16 | 16 / 16 |
| Distinct cells to the doors at 3× / 10× (60 fps) | 12 / 5 | 16 / 11 |
| Founder clip (11:52), to the doors / back | 0.60 s / 0.35 s | 1.58 s / 1.55 s |

**Candidate (commit 1212833, drawing only).**
- **Turn to the doors:** plays at the motion's real duration (`times_s` in the set, 1.58 s) at 1×, in
  game time. 3× and 10× stay proportionally faster, as the rest of the game does. A set without
  `times_s` keeps the walking pace.
- **Turn back:** starts as the person's car arrives, so it is no longer squeezed into the door opening.
  - The arrival is predicted by the car's own rules through a new read-only
    `LiftCar.ticks_until_open_for`. This covers a car passing on its way, a car that reverses at the
    floor, and a car that closes and reopens for a late arrival. It answers "not certain" when the car
    stops elsewhere first, has its doors open elsewhere, or is idle.
  - The turn back is paced to finish by the time the doors are open: at the real pace where there is
    time, faster where there is less.
  - The old door-opening start remains as the fallback.
  - If the car leaves without them, they turn to the doors again from wherever they are, with no jump.
  - Someone whose car arrives too soon for a natural turn doesn't start one. They stand, then step in,
    instead of the 0.6 s flick seen in beta 9.
- **Simulation untouched.** `LiftCar.plan_step` now calls `plan_step_from(pos, dir)`, and the
  heading-at-opening rule is extracted from `_commit_batch`. Both are pure refactors, so the prediction
  and the simulation share one rule. Nothing changes in queue order, boarding, travel times, doors or
  saves.
- **Tests:**
  - `test_lift_open_prediction` (7): the prediction equals what the real car then does, and is -1
    when that is not certain.
  - `test_ti2_timing` (3): real pace at 1×; the turn back typically starts at least 1 s before the doors open;
    identical save hash with and without the timing.
  - `times_s` validation in `test_ti2_pivot`.
- **QA:**
  - Pause freezes the turn (0 of 60 frames changed).
  - Resume continues cell by cell, with no jump larger than one cell.
  - Save/load: the turn restarts from profile after loading (drawing state is not saved, as in the
    accepted TI2), with no jumps afterwards.
  - At 12 fps-equivalent sampling, 11 of the 16 cells show.

**Not changed:** the approved generic and founder motions and the frozen founder appearance, foot
contact, queue behaviour, travel times and save determinism.

**Approved by Shano, 1 January 2027 ("Approve turn timing"),** after reviewing the private before/after
footage at true 1× speed. It is approved for inclusion in the next private beta. Clearing the beta 9 gate,
any merge or any release remains separate.

