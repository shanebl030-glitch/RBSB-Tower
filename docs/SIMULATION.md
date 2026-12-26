# People and transport simulation (0.2.0 slices S3–S5)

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
- One car per shaft. Doors: opening (9 s), open while people cross one at a time (4 s each),
  then a 15 s dwell, then closing (9 s). Latecomers are admitted only while the doors have been
  open less than 90 s.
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
- **Doors open (P2): one person through the doors at a time.** When the doors finish opening the
  car fixes a **batch**:
  1. everyone for that floor, in the order they boarded; then
  2. the **stop direction**, decided once (the car's direction, or the first waiting person's
     when nothing lies ahead); then
  3. the people waiting there for that direction, in arrival order, up to the room left.
  One person crosses every 4 s, the whole batch off before on. Each crossing is a real event at
  its own tick: getting off records the ride and starts the walk from the lift's centre;
  getting on records the wait. The doors cannot start closing while the batch has anyone left.
  After the batch, latecomers going the stop direction board one at a time while there is room
  and the doors have been open less than 90 s. So a stop is open at most
  90 + 33 × 4 + 15 s whatever arrives, and people going the other way wait for the car's return.
  People leaving one after another walk off 4 x-units (12.8 px) apart.
- **Slots:** each rider takes the lowest free place in the car (16 places) and keeps it until
  getting off; nobody moves when someone leaves. Slots only steady the picture.
- Anyone left behind because the car is full keeps their call, so the car returns for them.

## People (`Person`)
- **States:** away, walking, waiting for a lift, riding, on stairs, in a room.
- **Workers** (offices, `occupants` each): arrive between 07:30 and 09:00 and leave between
  17:00 and 18:30.
- **Residents** (apartments): most leave between 07:00 and 09:00 and return between 17:30 and
  20:00. Some stay home that day.
- **Visitors:** each café gets `guests_per_day` visitors arriving between 10:00 and 20:00.
  Each stays 20 to 40 minutes, then leaves.
- **When the tower changes:** (`TowerSim.verify()` checks every route the way loading a save does,
  so a running tower and its save always agree.)
  - people who are walking or waiting re-plan from where they are;
  - riders whose floor is no longer served get off at the next stop and re-plan;
  - riders whose ride still works, but whose route after it no longer fits the tower (a floor they
    would walk was cut, or a stair flight moved or went), finish the ride and re-plan when they get
    off (U4d);
  - a stair flight moves only while nobody is on it or crossing its bays (U4d);
  - people whose room was demolished leave the simulation;
  - passengers in a demolished shaft are placed on the floor the car was nearest and re-plan.

## Occupancy and the daily accounts (slice S5)
- **Units** are room types with `occupants` (offices, apartments). Each has an occupancy record:
  *vacant* or *let*.
- **Moving in:** a vacant unit that can be reached from a ground-floor lobby is let 30 to 120 game
  minutes later (a deterministic hash of the unit and the time it became reachable). Its residents
  then walk in from the street, a few seconds apart. Its staff do the same if it is let between
  06:00 and 16:00; otherwise they start the next morning. An unreachable vacant unit plans no
  move-in until a change to the tower connects it.
- **Moving out:** a let unit that nobody can reach is marked *cut off* from that moment. If it is
  still cut off at a midnight a whole day later, its tenants leave and it becomes vacant. Satisfaction,
  rent levels and other reasons to leave are planned for 0.3.0.
- **Closing the day at midnight** (`TowerSim._close_day`, in room id order):
  - **rent** `rent_per_day` from every unit let at midnight (a unit let late in the day pays a
    full day);
  - **café takings** `revenue_per_guest` for every visitor who actually reached the café that day;
  - **upkeep** `upkeep_for(height)` for every structure standing at midnight (lifts pay per floor);
  - all booked through `TowerState.settle`: income first, then costs, never below a zero balance.
    Any shortfall is reported as *unpaid* (there is no debt or bankruptcy yet).
- **`DayBook`** keeps today's figures (visitors served per café, trips, lift waits, rides and trip
  times, re-planned and abandoned trips, move-ins) and a closing report for each of the last 28 days.
  A report holds income and expenses by room type, units let and built by type, staff, residents,
  visitors and trips. It also holds average and longest lift wait and ride, average trip, re-plans,
  abandoned trips, move-ins and move-outs, the amounts actually booked, anything unpaid and the
  closing balance.
- **Travel times** (each recorded when it ends, never estimated):
  - **wait** = joining a lift queue to boarding, counted at boarding;
  - **ride** = boarding to getting off, counted at getting off;
  - **trip** = setting off to arriving, door to door including walks, stairs and every wait and
    ride, counted on arrival;
  - a ride cut short by a shaft change is not a completed ride;
  - a **re-plan** is a trip that found a new route on the way; an **abandoned** trip found none.
  Each report's `wait_basis` says how its figures were obtained: *measured* (1), *legacy* (0: closed
  before save schema 5, when waits included the ride and the other travel figures were not kept;
  those are -1) or *partial* (2: the day an older save was upgraded, counting only what happened
  after loading).
- **Reconciliation** (acceptance check 3): booked income and costs equal the ledger's change; paid
  plus unpaid equals the day's costs; every let unit has exactly its household or staff and every
  vacant unit none (`TowerSim.verify`).
- `stage_full_occupancy()` lets every reachable unit at once (residents at home, staff due the next
  morning). Only tests and QA staging use it, to get a lived-in tower on day 1.

## Saving
- `TowerSim.snapshot()` is the saved form (save schema 3, `state.sim`; schema 4 adds `tenancy` and
  `book` below): the person counter, every
  person `[id, kind, room, state, floor, x, leaving, leg_index, timer, next_tick, wait_since, legs,
  boarded_at, trip_since]` (the last two from schema 5; -1 = not applicable or unknown)
  and every car `[lift_id, pos, dir, door, timer, held, passengers, [[floor, queue]], step,
  crossing, stop_dir, batch, slots]` (the last five from schema 6), in id order.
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
- Schema 4 adds `tenancy` (`[room_id, let, move_in_at, cut_off_since]` per unit, in id order) and
  `book` (`visits` per café, `today` = `[trips, wait_total, waits, max_wait, move_ins]` (schema 5
  appends `ride_total, rides, max_ride, trip_time_total, timed_trips, replans, abandoned,
  wait_basis`), and the
  `history` of closing reports). `SimRestore` checks that occupancy matches the units and their
  people, that planned and cut-off times are on the right side of the clock, that each report adds
  up, that days are in order and before today, and that every room type named exists.
- Saved statistics: today's figures and 28 days of reports. Session totals (`trips_completed`,
  `max_wait`) and the people-based `unreachable_rooms` warning are not saved; the warning returns
  at the next failed attempt.
