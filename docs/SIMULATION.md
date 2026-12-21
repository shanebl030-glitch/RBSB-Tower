# People and transport simulation (0.2.0 slice S3)

Created By Shane BlackbuRn. Headless and deterministic: the same tower, start time and number of
ticks always give the same people, queues and lift positions, whatever the frame rate or speed.
Everything S4 draws (cars, doors, queues, walkers) comes from this state; nothing is faked.

## Units
- 1 tick = 1 game second (`SimClock`).
- Horizontal position: whole **tenths of a bay** (`X_UNITS_PER_BAY = 10`). People walk
  `WALK_UNITS_PER_TICK = 1` (0.1 bay per game second).
- **Pace (S4 tuning).** Game time is compressed (at 1× speed, 30 game seconds pass per real
  second), so movement speeds are chosen for what reads well on screen at 1×, not for real-world
  seconds: walking about 3 bays per real second, a lift about 4 floors per real second
  (`seconds_per_floor = 8`), stairs 2 real seconds a flight, doors visibly opening and closing.
  S3 used real-world-like values (walk 6, lift 2 s/floor, stairs 20 s, doors 2 s), which made a
  car cross 15 floors in one real second.
- Lift car position: whole **steps**, `seconds_per_floor` steps per floor (from the rules data),
  one step per tick.
- All state is integers. Random-looking variety comes from a fixed integer hash of
  (person, day), not from a random generator, so nothing needs a saved RNG state.

## Walkable floors and links (`TransportNetwork`)
- On each floor, a **segment** is a maximal run of built cells (rooms, stairs, shafts). People
  walk freely along a segment.
- **Stairs** link their two floors: lower landing at the left bay, upper landing at the right
  bay. One floor takes `STAIR_TICKS_PER_FLOOR` (60 game seconds).
- **Lift shafts** link every floor they span, at the shaft's middle bay.
- People enter and leave the tower through **lobbies** on the ground floor.
- Routes are found by Dijkstra's algorithm over the landings, with deterministic tie-breaking.
  - Walking costs its time.
  - A lift ride costs an estimated wait, plus door time, plus travel time.
  - Stairs cost their climb.
- Routes are cached until the tower changes.
- A room no lobby can reach is **unreachable**: its people stay away and the room is reported.

## Lift cars (`LiftCar`): collective control
- One car per shaft. Doors: opening (9 s), open for at least 15 s plus 3 s per person getting
  on or off, closing (9 s); held open for latecomers at most 90 s.
- Calls are not stored separately:
  - hall calls come from the people waiting on each floor (and the direction they want);
  - car calls come from the destinations of the passengers on board.
  - So saving and loading can't make calls and people disagree.
- **Moving:** the car keeps its direction while any call lies ahead. It stops at a floor when:
  - a passenger is getting off there; or
  - someone waiting there wants its direction and there is room aboard; or
  - nothing lies further ahead and someone is waiting there.
- **Reversing and idling:** with nothing ahead, the car reverses if calls lie behind, and
  otherwise goes idle.
- **Doors open:** everyone for that floor leaves, then waiting people going the car's way
  board in arrival order, up to the capacity. Each transfer adds 3 s of door time.
- Anyone left behind because the car is full keeps their call, so the car returns for them.

## People (`Person`)
- **States:** away, walking, waiting for a lift, riding, on stairs, in a room.
- **Workers** (offices, `occupants` each): arrive between 07:30 and 09:00 and leave between
  17:00 and 18:30.
- **Residents** (apartments): most leave between 07:00 and 09:00 and return between 17:30 and
  20:00. Some stay home that day.
- **Visitors:** each café gets `guests_per_day` visitors arriving between 10:00 and 20:00.
  Each stays 20 to 40 minutes, then leaves.
- **When the tower changes:**
  - people who are walking or waiting re-plan from where they are;
  - riders whose floor is no longer served get off at the next stop and re-plan;
  - people whose room was demolished leave the simulation;
  - passengers in a demolished shaft are placed on the floor the car was nearest and re-plan.

## Saving
- `TowerSim.snapshot()` is the saved form (save schema 3, `state.sim`): the person counter, every
  person `[id, kind, room, state, floor, x, leaving, leg_index, timer, next_tick, wait_since, legs]`
  and every car `[lift_id, pos, dir, door, timer, held, passengers, [[floor, queue]]]`, in id order.
  Taking a snapshot first applies any pending tower change (the sync the next tick would run), so a
  game saved straight after building includes the new room's people.
- `SimRestore` rebuilds it with strict validation (types, ranges, rooms, occupant counts, connected
  routes over existing landings, queues and passengers consistent with each person's state, one car
  per shaft) followed by `TowerSim.verify()`. Anything inconsistent is rejected, never repaired.
- Derived data is rebuilt, not saved: wake-up lists, the set of people on the move, lift caches,
  routes, and today's visitor arrivals (regenerated from the day, skipping those already past).
  A reloaded game therefore continues exactly as if it had never stopped; the tests save and load
  every 13 game seconds through a morning rush and run an original and a loaded game side by side
  for 14 hours.
- Session statistics (trips, waits, unreachable rooms) are not saved.
