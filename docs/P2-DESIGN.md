# P2 design: truthful lift boarding, alighting and rider counts

Status: **complete. Technical gate PASS by James at 598e6b8 (PR #3 comment 7983929044); accepted
by Shano on 2026-12-23.** Design cleared by James (7940961896). Simulation and
schema 6 (sections 2, 7.1–7.4) and drawing (section 3, 7.2 painters) are in. One deviation, found while
capturing evidence:
- **The count badge (3.2):** the camera's minimum zoom (25 %) and the minimum window (1024×720) mean
  people are never hidden in play, so a badge shown only "below FAR_ZOOM" would never appear.
- It is shown instead whenever riders are drawn as simple shapes (below DETAIL_ZOOM), alongside them.
Section 7 is now the deciding text wherever it is more specific than sections 2–3.
Written on top of P1 (commit 1cc7c74). Art stays provisional; P2 is about the simulation being shown
truthfully, not about the final look.

Created By Shane BlackbuRn

## 1. Problems to fix (reproduced in the G0 audit)

| # | What the player sees | Cause in the code |
|---|---|---|
| A | Several people for the same floor appear to leave as one figure | `LiftCar._transfer` moves **every** due rider out of the car in a single tick. `TowerSim._alight` puts them all at the same landing x, and they walk off at the same speed, so they overlap all the way to their room. Measured: 6 riders at floor 4, x = 75, tick 29749. |
| B | Boarding looks instantaneous | The same transfer also boards the whole eligible queue in one tick. Only the door timer grows with the head count. |
| C | The car shows at most 8 people | `TransportArt.draw_car_dynamic` caps riders at 8, but capacity is 16. |
| D | At a distance you can't tell how many are aboard | People are hidden below `FAR_ZOOM` and become simple shapes below `DETAIL_ZOOM`, with no count. |
| E | Queue figures and people walking out of the lift can overlap | Queue slots alternate left and right of the doors, along the same path the exiting people walk. |

## 2. Simulation changes (deterministic, saved)

### 2.1 One person through the doors at a time
- When the doors finish opening, the car begins a **transfer sequence**. Every
  `TRANSFER_TICKS` it moves exactly one person:
  1. **Off first.** Each rider whose destination is this floor leaves, in a fixed order: the order
     they boarded.
  2. **Then on.** Queue members going the car's way board in queue order while there is room. The
     existing rule about which direction the car takes when nobody is aboard is kept.
- **The doors cannot start closing while anyone is still due to get off,** or while an eligible
  person is waiting and there is room. After the sequence come `DWELL_TICKS` of dwell.
- `MAX_HOLD_TICKS` still limits how long *late arrivals* can hold the doors. It never cuts short
  people who are already getting off or on.
- Each move is a real simulation event at a real tick:
  - getting off calls `_alight`, which records the ride;
  - getting on calls `_board`, which records the wait (the P1 hooks).
  So each person's wait and ride are timed to the tick they actually crossed the threshold.
- **Exit spacing:**
  - `TRANSFER_TICKS` goes from 3 to **4**.
  - People walk 1 x-unit per tick, so two people leaving one after another are 4 x-units apart:
    12.8 world px, wider than one figure (about 9 px). They keep that gap while walking the same way.
  - This is a balance value; any change will be stated with the measured throughput.
  - The current model already holds the doors `DWELL + n × TRANSFER` ticks, so a stop takes
    about the same time as now; it is only spread out honestly.

### 2.2 Car state and saving
Replaced by section 7.3. A countdown alone is not enough: the committed batch, the person
crossing the doors and the rider slots are saved explicitly.

### 2.3 Instrumentation (never saved; no effect on play)
- `TowerSim` emits `transferred(person_id, car_id, floor, boarded: bool, tick)`. The QA driver
  writes these to `transfers.jsonl` with each person's destination, queue start, capacity and
  how many are aboard. Evidence reports are built from this log; frames alone are never counted
  as data.

## 3. Drawing (read-only; reads the simulation, never writes it)

### 3.1 People getting off and on
- Someone who has just got off is drawn stepping from the door threshold, then walking. Their
  position comes from their real walking state; the threshold step covers only the 4 ticks of
  their own transfer, interpolated with `alpha` like every other movement.
- Someone getting on is drawn walking from their queue spot to the threshold during their
  transfer ticks. They then appear in their car slot.
- **Two depth lanes on a landing:**
  - the **queue stands in the back lane** (drawn slightly smaller and shaded);
  - **walkers use the front lane**, so people leaving pass in front of the queue instead of
    through it.
  - Queue slots stay non-overlapping: 11 px apart, alternating sides, as now.

### 3.2 Riders in the car
- **Close zoom** (at least `DETAIL_ZOOM`): **every** rider is drawn, up to all 16, in three
  staggered depth rows (6 front, 5 middle, 5 back), so every head stays visible. Each rider keeps
  a **stable slot** from boarding to getting off, so nobody jumps when someone else leaves.
  Nobody is drawn who is not in `car.passengers`.
- **Medium zoom:** the same slots, drawn as simple shapes.
- **Far zoom** (below `FAR_ZOOM`, where people are not drawn): an exact **"×N"** badge on the car,
  shown only when N > 0.
- **Every zoom:** `drawn_riders` (a new diagnostic) equals `car.passengers.size()`, or the badge
  shows that number.

### 3.3 Diagnostic overlay (QA and review aid, not a gameplay feature)
- Toggled by a QA flag (`--qa-overlay`) and a debug key.
- It is labelled as diagnostics on screen and never shown by default.
- Per car it shows:
  - car id, floor, direction and door state;
  - aboard and capacity;
  - getting off here, waiting here, and waiting per floor.
- Per drawn person (close zoom only) it shows a small id and destination tag.
- The lift inspector keeps showing "Aboard x of 16 · Waiting y". It already reads the same data.

## 4. Acceptance tests (each fails on 1cc7c74 where the behaviour is new)

### Simulation (unit, headless)
1. **Six for one floor:** six riders get off at six different ticks exactly `TRANSFER_TICKS` apart,
   in boarding order, and walk off with gaps of at least 4 x-units. Nobody shares an (x, floor)
   with another person leaving the same stop.
2. **Off before on:** at a stop with 3 getting off and 4 waiting, every exit comes before the
   first boarding. The doors do not start closing before the last boarding.
3. **Capacity:**
   - 16 + 4: exactly 16 board, the doors close with 4 still waiting, and those 4 are collected
     next time;
   - a full car never takes anyone;
   - no duplicated or stranded person ids.
4. **Mixed destinations 1, 1, 3, 3, 5** and James's four staggered same-stop riders: exits happen
   on the intended floors, in sequence, and no one is left over.
5. **Late arrivals:** someone who joins the queue mid-sequence boards if there is room and the
   hold limit allows, and never cuts in front of people getting off.
6. **Waits and rides** (P1 rules): each person's wait ends on their own boarding tick and each ride
   on their own alighting tick. This is checked tick by tick against `transferred` events.
7. **All P1 B1 and dispatch tests still pass.**
8. **Saving:**
   - save and load on every tick of a stop with 6 getting off and 6 getting on; each reload
     matches the uninterrupted game 10 minutes later;
   - schema 5 → 6 migration;
   - tampered `step` values are rejected.

### Drawing (integration, real game)
9. **Close zoom, full car of 16:** `drawn_riders == 16`, no two figures share a slot position, and
   every figure lies inside the car interior.
10. **Far zoom:** the badge shows exactly `car.passengers.size()`; no badge on an empty car.
11. **No ghosts:**
    - in every frame of a 10-minute rush, the number of people drawn is at most the number of
      travellers in the simulation;
    - no person id is drawn twice;
    - nobody is drawn on an unbuilt cell.
12. **Pan, zoom and the overlay change nothing:** the snapshot hash is identical with and without
    them.

### Fresh-tower measurement (no `stage_full_occupancy`)
13. **The R2 tower from the audit** (a single lift):
    - same-direction walkers who left the same stop never come closer than 4 x-units;
    - report the minimum gap, the throughput (trips per hour in each rush), and the average wait,
      ride and trip before and after.
    - The rush throughput may not fall by more than 10 %. If it does, I report it and propose a
      tuning change instead of hiding it.

## 5. Evidence to post (incremental, labelled with commit, renderer and resolution)

1. After the simulation change: the six-for-one-floor test log, and a per-tick transfer table from
   `transfers.jsonl`.
2. After the drawing change: close-up clips at 1× and slowed 6× with the overlay on, made with
   ffmpeg from the 30 fps capture (no frames invented). They show:
   - six getting off at one floor;
   - a full car of 16;
   - an overflow queue;
   - mixed destinations.
   Matching stills at native 2560×1600, and the far-zoom badge.
3. The fresh-tower measurement table, before and after.

All rendering is the exported build under Xvfb with software OpenGL. That is **not** physical GPU
evidence.

## 6. Risks and decisions

- **Throughput:** `TRANSFER_TICKS` 3 → 4 adds about 1 s per person at each stop. The test-13 limit
  protects the rush hours. If the measured drop is too large, keep 3 and give people leaving
  alternate sides of the doors (they would be 9.6 px apart in front and behind). I'd make that
  choice only with measured results.
- **Three rider rows** are provisional art inside the existing car. The CGI art spike may redraw the
  car, but the slot model and the counts stay.
- **Schema 6** comes straight after schema 5. Both migrations are tested in sequence (3 → 4 → 5 → 6)
  with the fixture saves. Original files are never touched before the player saves.
- **Not in P2:** room interiors and people in rooms (P3); routines and lunch trips (P4);
  construction changes (G1).


## 7. Clarifications after QA review (7938678641)

### 7.1 Admission and the hold limit (no stop can be held open forever)
- **Committed batch.** It is fixed once, at the tick the doors finish opening:
  1. every rider whose destination is this floor, in boarding order; then
  2. the **stop direction** is decided once, with the existing rules: the car's direction if
     anyone remains aboard or there are requests ahead; otherwise the first waiting person's
     direction. It does not change again during the stop;
  3. the queue members on this floor going the stop direction, in queue order, up to the room
     left once (1) is off.
  The batch is served one person every `TRANSFER_TICKS`, off before on. **The doors cannot start
  closing while the batch has anyone left.** The batch can be at most `2 × capacity` long, so it
  ends within `2 × capacity × TRANSFER_TICKS` ticks.
- **Late arrivals.** These are people who joined the queue after the batch was fixed. They are
  considered only once the batch is empty, one at a time, and only while all of these hold:
  - they go the stop direction;
  - there is room;
  - the doors have been open (`held`) fewer than `MAX_HOLD_TICKS`.
  Each admission adds exactly one transfer. Once `held` reaches the limit, nobody more is
  admitted, the dwell ends and the doors close. The time any stop stays open is therefore at most
  `MAX_HOLD_TICKS + (2 × capacity + 1) × TRANSFER_TICKS + DWELL_TICKS`, whatever arrives.
  People going the other way never board during the stop and wait for the car to come back.
- **Tests:**
  - adversarial arrivals: a new person joins every tick, in both directions, for 10 minutes;
  - the bound above holds at every stop;
  - off always comes before on;
  - capacity is never exceeded;
  - every committed person boards;
  - every person left behind is served on a later stop;
  - nobody waits forever (each waiting person boards within a bounded number of car round trips).

### 7.2 Crossing the doors: each person is drawn exactly once
- The simulation event happens at the **start** of a person's transfer.
  - Their state changes then: they start walking when getting off, and become a rider when
    getting on.
  - Their wait or ride is recorded then.
  - The car stores them as **`crossing`** until the transfer ends; `step` counts down from
    `TRANSFER_TICKS`.
- **Getting off:**
  - the person is a walker who starts at the lift centre (inside the car) and walks out at
    the normal speed;
  - *(review 7980106966)* they keep their car slot until their transfer ends, and are drawn moving
    from that slot to their walking position over the 4 s (the exit painter), instead of
    appearing at the doors; the walker painter takes over when the transfer ends;
  - with 4 ticks between exits, people leave about 12.8 px apart.
- **Getting on:**
  - the person is a rider, in `passengers` and in a slot (7.3);
  - while they are `crossing`, the layer draws them between their queue spot and their car slot,
    at progress `(TRANSFER_TICKS − step + alpha) / TRANSFER_TICKS`;
  - *(review 7980106966)* the queue spot is their own: the front place on the side for their
    direction, or how far they had walked out from the doors if they boarded straight after joining.
- **Queues (review 7980106966, replaces "alternating sides"):** people going up queue left of the
  doors, people going down right of them, each in their own line in queue order, 11 px apart. A
  person never changes side. When someone boards, the people behind them on that side move up one
  place over the boarder's 4 s instead of jumping. The simulation ends a walk to a lift at its
  centre; the drawing instead brings the person to the door edge on their own side over the last
  three queue places (crossing in front of the doors if they come from the other side), and they
  step out to their place at walking speed. Nobody waiting stands in the doorway (tested). A test samples a natural six-hour day (rush and lunch, both
  directions queueing) four times a tick and requires nobody drawn to move more than 6 px between
  samples; the only exception is a car's own step (12 px), when someone calls a car on the very
  tick it was drawn moving on (it happened once in 86,400 samples). Cars passing a floor without
  stopping are now drawn moving through it (the car's own plan is asked), not pausing a tick.
  - the car painter skips them until the transfer ends.
- **Exactly one painter per person, by a fixed rule:**
  - in the queue and not crossing: the queue painter;
  - crossing in: the crossing painter; crossing out: the exit painter;
  - aboard and not crossing: the car painter;
  - walking or on stairs: the walker painter;
  - in a room or away: not drawn (P3 changes that).
  An integration test collects the ids drawn each frame for 10 minutes of rush. It requires no
  duplicates, and exactly the expected set: every traveller in view, nobody else.
- **Paused:** `alpha` and `step` are frozen, so the picture is still. **Saved and reloaded mid-
  transfer:** `crossing`, `step`, the batch and the slots are restored exactly. The test compares
  every drawn person's position, facing and slot before saving and after loading.
- **The car is resized or removed mid-transfer.**
  - **Car still at a served floor:**
    - batch entries that are no longer valid are removed: a rider whose destination changed, or
      a queued person who re-plans;
    - the rest continue;
    - every rider now due out here (a ride cut down to this floor by a shortened shaft) is put
      in the batch first, even if the batch was finished, so they get off before anyone else
      boards (review 7980106966);
    - if a crossing boarder was removed, `crossing` is cleared; if someone who had just got off
      stops existing (their room demolished), `crossing` becomes −1 until the transfer runs out.
  - **The car's position is no longer in the shaft:**
    - the doors are shut (as now);
    - the batch and `crossing` are cleared;
    - riders are handled as now;
    - a rider cut short gets no ride time (the P1 correction).
  - **The shaft is demolished:** riders are put down and re-plan (as now), and the car is gone.
  - Tests for each case, with `verify()` and save/load straight after the edit.

### 7.3 Stable slots and the saved state (schema 6)
- **Slots** are an array with one entry per place in the car (`capacity` entries), each holding a
  person id or 0.
  - A boarding person takes the **lowest free slot**.
  - A person getting off frees their slot when their transfer ends, and nobody else moves.
  - Slots never change behaviour; they exist so the picture stays stable and is the same after
    loading.
- **Car entry in schema 6:** `[lift_id, pos, dir, door, timer, held, passengers, queues, step,
  crossing, stop_dir, batch, slots]`.
- **Validation:**
  - `step` is in `0..TRANSFER_TICKS` and is above 0 only while the doors are open, with a
    `crossing` set;
  - `crossing` is 0; −1 (someone who got off and no longer exists); a passenger of this car who
    is riding (just got on); or a living person who just got off here: **still holding their
    slot in this car** (the saved evidence that they got off this car; review 7983061483), on this
    floor, not riding, not queued for this car. A re-plan mid-transfer keeps the slot. A never-issued id, someone in a car, on another floor or queued is
    rejected (review 7980106966). No person crosses two cars' doors at once;
  - *(review 7980106966)* while the doors are open, every rider whose destination is this floor
    is in the batch, so nobody can board ahead of a due exit;
  - `stop_dir` is -1, 0 or 1; it is non-zero only while the doors are open, and it is consistent
    with `dir`;
  - `batch` has no duplicates. Its exits come first, are riders whose destination is this floor,
    and are in boarding order. Its boarders are queue members on this floor going `stop_dir`;
  - after the exits, the boarders fit the room left;
  - `slots` has `capacity` entries, every passenger exactly once, and no other ids except the
    person crossing out, who must be there.
  - Every one of these gets a tamper test.
- **Migration 5 → 6, per car:**
  - `step = 0`, `crossing = 0`, `batch = []`;
  - `stop_dir` is the car's direction if the doors are open, otherwise 0;
  - slots are filled in passenger order.
  A schema-5 car with open doors never had riders due off (they all left at once), so it continues
  as a stop whose batch is finished: in dwell, admitting late arrivals until the hold limit, exactly
  as before. One car in each door state is migrated in the tests, run on, and checked against
  `verify()`. The 3 → 4 → 5 → 6 chain is run on the fixture saves.

### 7.4 Statistics
- Waits are recorded at each person's own boarding tick, and rides at their own getting-off tick.
  This includes the P1 correction: a cut-short ride is not timed.
- **Midnight:** the day closes at the start of the midnight tick, before the cars move. An event
  on that tick belongs to the new day. A ride that crosses midnight counts on the day it ends; a
  wait counts on the day the person boards. There is a test for each.
- All P1 tests stay as they are: B1 dispatch, waits, rides, trips, the shortened-shaft case,
  migrations, and tamper tests.

### 7.5 Evidence conditions
- Every acceptance capture uses a **tower built from an empty plot** by mouse input through the
  normal build tools (the same way as the existing build-by-clicking test), with **no
  `stage_full_occupancy`**. The HUD clock and speed stay visible in every frame, and each capture
  is labelled with commit, renderer and resolution.
- Unchanged:
  - the art baseline;
  - all existing regression, finance and save tests;
  - the incremental schedule in section 5.
  P2 does not expand into P3 or G1.
