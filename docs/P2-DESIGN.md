# P2 design: truthful lift boarding, alighting and rider counts

Status: **draft for review** (James's QA and Shano's approval). Nothing here is implemented yet.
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
- The car gains **`step`**: ticks until the next person moves (0 when no sequence is running).
  The phase is derived, not stored: anyone still aboard for this floor means "getting off",
  otherwise "getting on".
- **Save schema 6.** Each car entry grows from 8 to 9 fields.
  - Migration 5 → 6 sets `step = 0`. Under the new rules that is a valid state for every saved
    car: a schema-5 car with its doors open has no riders left for that floor, because they all
    got off at once.
  - The validator checks that `step` is in range, and that `step > 0` only while the doors are
    open.
  - No other fields change. P1's travel figures are unaffected.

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
