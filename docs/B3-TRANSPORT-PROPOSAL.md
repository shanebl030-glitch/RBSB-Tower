# B3: load-aware transport (proposal, for review before any code)

Created By Shane BlackbuRn

Approval context: decision 8116446218 (G3/B3) on PR #3. It approves the stage-A target (96 bays, 60
floors, 6 basements), with load-aware transport and lift dispatch **before** height expansion. It
asks for a bounded implementation and QA slice that addresses long waits, rush-hour congestion and
meaningful wait metrics. It rules out simply increasing car speeds or hiding queues. Decision
8139284975 asks for this proposal, with review before implementation.

**Status:** approved as proposed in decision 8139694408: B3.1 → B3.2 → B3.3 in order, each
review-gated; B3.4 deferred, and the 15 s dwell kept; save format 11 approved for B3.2/B3.3.
**B3.1 is implemented (§6) and awaiting review. B3.2 has not started.**

## 1. How transport works today (read from the code)
- **One car per shaft** (`LiftCar`), under collective control. It stops for passengers' floors and for
  people waiting in its direction. A full car passes hall calls.
- **People choose a route once**, when they plan it (`TransportNetwork`). Every lift leg costs the
  same **fixed 60 s wait estimate**, plus 30 s door time, plus travel. The estimate ignores the
  queue, so everyone picks the nearest suitable shaft, however long its queue is. They then wait at
  that shaft until boarded.
- **Car timings** (`data/game_rules.json`, `lift_car.gd`):
  - 16 people per car, 8 s per floor;
  - doors 9 s to open and 9 s to close;
  - doors stay open 15 s after the last person crosses;
  - 4 s per person crossing.
- **Metrics:** the day report has the average and maximum lift wait, rides, trip times, re-plans and
  abandoned trips. There are no percentiles, no per-hour breakdown and no per-shaft queue figures.

## 2. Baseline measurement (synthetic, deterministic; not the owner's save)
- **Fixture:** a 64-bay, 20-floor tower with a lobby row and 660 people (588 office staff on floors
  1-14, 72 residents on floors 15-20, cafés filling the gaps).
- **Lifts:** two full-height shafts, at bays 16 and 40.
- **Run:** one simulated day on the current code. A repeat run gave identical figures.

| Configuration | Boardings | Mean wait | Median | p95 | Max | Waits over 2 min |
|---|---|---|---|---|---|---|
| 2 shafts (current timings) | 1,739 | 61.6 min | 31.2 min | 185.5 min | 259 min | 92.5% |
| 4 shafts (current timings) | 1,734 | 21.7 min | 8.7 min | 76.6 min | 184 min | 87.1% |
| 2 shafts, dwell 5 s (experiment) | 1,743 | 49.5 min | 22.2 min | 155.8 min | 231 min | 90.1% |
| 4 shafts, dwell 5 s (experiment) | 1,743 | 14.6 min | 7.0 min | 44.8 min | 155 min | 84.8% |

Findings:
1. **Unbalanced shafts.** In the 08:00-09:00 rush, shaft 1's queue peaked at **252** people and
   shaft 2's at **153**. People join the nearer shaft because the estimate cannot see queues.
2. **Capacity, not only dispatch.** Even with four shafts the morning p95 is about an hour. A car
   going up from the lobby stops at almost every floor. Each stop costs about 33 s of doors and
   dwell, plus 4 s per person, so a 20-floor round trip takes about 15 minutes for 16 people.
3. **Shorter dwell helps but does not solve it** (mean wait 20-33% lower).
4. **The rush is the problem.** Waits between 13:00 and 16:00 are 4-6 minutes, still above a
   comfortable figure.

These are measurements on a synthetic tower. They show the shape of Shano's experience with 609
people, not his exact numbers. His save is never used as a fixture.

## 3. Proposed slices (each review-gated; no car speed increase; queues stay visible)

### B3.1: Measure and explain (no behaviour change)
- **Day report "Transport" section:**
  - wait p50, p95 and max;
  - share of waits over 2 minutes;
  - waits by hour of the day;
  - the longest queue per shaft and when it happened;
  - re-plans and trips given up.
- **Shaft inspector, live:**
  - people waiting on each floor;
  - the car's load;
  - an estimated wait for a new arrival, labelled as an estimate;
  - a plain reason when a shaft is overloaded, for example "142 waiting at the lobby: about
    40 min. Another shaft or zoning would help."
- **Benchmark:** the fixture above becomes a committed QA scenario and headless test
  (`b3-rush`), with its baseline figures recorded, so every later slice is measured against it.
- **Save:** no change. Its saves and simulation hashes stay identical (neutrality test).

### B3.2: Load-aware lift choice
- **Estimate:** a lift leg's route cost uses a deterministic wait estimate taken from the car's
  current state, replacing the fixed 60 s. Inputs:
  - the people already queued at that landing;
  - the car's free space;
  - its position and committed stops;
  - a measured round-trip time.
- **When it applies:** when a route is planned, and **once more on reaching the landing** before
  joining a queue. There, a person switches to another reachable shaft, or takes the stairs for a
  short hop, only if it is clearly better (a fixed margin, to prevent dithering). After joining, they
  stay put: no endless queue-hopping.
- **Determinism:** same tower, same seed, same result. The estimate is computed from simulation
  state, never from timing or randomness.
- **Save:** at most one per-person flag ("has re-chosen this leg"), which would bring format 11
  with a migration tested on copies. If it can be derived, there is no format change.
- **Target on the fixture:** peak queues balanced (252:153 → within about 15%) and lower morning
  p95. No increase in trips given up.

### B3.3: Shaft zoning (served floors), the player-facing capacity lever
- **What the player sets:** in the shaft inspector, which floors a shaft stops at. The lobby and
  its ends are always served. Example: shaft A serves the lobby and floors 1-10; shaft B serves the
  lobby and floors 11-20 and runs express past 1-10 (normal speed, no stops).
- **How it fits:** routing and the load-aware estimate respect served floors. A floor a shaft skips
  is drawn as such, with a clear marker. Nothing is hidden, and cars are not faster.
- **Save:** format 11, with a per-shaft served-floor set. Old saves load as "every floor", which is
  exactly today's behaviour, so loading changes nothing until the player sets zones. The migration
  is tested on copies, with verified pre-upgrade backups as now.
- **Expected effect** (an estimate, to be measured in the slice): halving the stops per round trip
  should roughly halve the round-trip time for zoned banks, the largest single gain available
  without faster cars.

### B3.4 (needs a separate decision): timing review
Doors stay open 15 s after the last person crosses; real lifts use roughly 2-5 s. The experiment
above shows 5 s cutting mean waits by 20-33%. This is a tuning decision, not a dispatch fix, so it is
listed separately for Shano. It does not change car speed or capacity, and the queue is still drawn
in full. **Not done unless approved.**

### Out of scope here
- Multi-car shafts and lift banks, and sky lobbies: possible later proposals.
- Changing when people arrive.
- Any speed or capacity increase.
- Height expansion (stage A follows B3).

## 4. QA for each slice
- **Tests first:**
  - unit tests for the estimate, the switch rule, served floors and determinism;
  - an integration test on the `b3-rush` fixture;
  - `verify()` consistency every 300 ticks.
- **Neutrality:**
  - B3.1 changes no simulation hash;
  - B3.2 and B3.3 record new baselines only with before/after figures;
  - an unzoned tower behaves exactly as today.
- **Saves:** format 11 round trip, old-save migration on copies, tamper rejection (invalid served
  sets) and owner-save protection unchanged.
- **Measurements:**
  - per-hour wait p50/p95/max and peak queues, before and after, on the fixture at about 600 and
    about 1,000 people;
  - planning cost per tick (must stay within the frame budget at 1,000 people).
- **Evidence:** stills and a 1×/3×/10× clip of the morning rush, before and after, plus the full
  suite and CI.
- **Owner hardware:** a private build for Shano's Intel / RTX 4060 laptop at the end of B3.

## 5. Decisions requested
1. Approve B3.1 → B3.2 → B3.3 as the bounded B3 slice, implemented in that order, with review at
   each step.
2. B3.4 dwell tuning: approve, reject, or decide after B3.3's measurements (recommended).
3. Confirm that a save format 11 is acceptable for B3.2/B3.3, with migration on copies.

## 6. B3.1 as delivered (for review)

No behaviour change and no save change. The simulation gained one instrumentation signal,
`ticked`, which nothing in the game listens to apart from the statistics below, and which is
never saved.

**Statistics (`src/core/sim/transport_stats.gd`).** These record today's waits as the game
defines them: time in the queue, counted when the person boards, with the founder left out as in
the day book. They keep:
- every wait;
- waits grouped by the hour of boarding;
- each shaft's longest queue and the first moment it was reached;
- yesterday's summary, once the day changes.

A game loaded mid-day is counted from the moment it was opened, and Finances says so.

**Estimate (`src/core/sim/lift_estimate.gd`).** This is a deterministic, read-only estimate of
how long someone joining a queue now would wait. It adds up:
- the car's trip to that floor, including its stops on the way, or finishing its sweep first if
  it is heading the other way;
- one round trip for each carful ahead of them;
- the doors opening.

B3.2 will use the same function for route choice.

**Finances (B), "Lift waits today":**
- how many people boarded;
- the times under which half, and 19 in 20, waited (p50 and p95);
- the longest wait;
- the share who waited over 2 minutes;
- the worst hour to board;
- trips given up, and re-routes;
- each shaft's longest queue and when it happened;
- yesterday's p95.

Beside it, a "By hour of boarding" table gives, for each hour, how many boarded and the time 19
in 20 of them waited under.

**Shaft inspector.** It stays the same height as before, so its buttons and links stay in view at
1024×720 (the existing U3 tests enforce this):
- The car line is shortened to fit one line, for example "Car at 12, up, doors open." or "Car
  between 3 and 4, down."
- One new line covers the longest queue. When the wait is short it reads "Est. wait at G: 4 min".
  When the estimate is over 2 minutes, the line starts with the reason instead:
  - "Full cars at G: est. 40 min": more than a carful is waiting;
  - "Car busy: est. 12 min at 9": the car finishes a sweep the other way first;
  - "Stops: est. 6 min at 9": its stops on the way.

**Differences from §3, stated plainly:**
- The inspector gives one line for the longest queue, not a list of every floor's queue. A full
  list would push the shaft's buttons out of view at the smallest window. The queues on each
  floor stay visible in the drawing itself.
- The reason is a short cause ("Full cars", "Car busy", "Stops"), not a full sentence with a
  suggested remedy.
- Today's longest queue per shaft is in Finances, not the inspector.

**Benchmark `b3-rush` (`tools/b3_rush.gd`).** This is the §2 tower, now committed:
- 64 bays and 20 floors, with 660 people;
- everyone is staged in at 07:00 on day 1, and the run measures to midnight.

It is deterministic: two runs gave byte-identical figures and the same save hash. Run it with:

    godot --headless --path . --script res://tools/b3_rush.gd -- --shafts=16,40 --out=DIR

The baseline that B3.2 and B3.3 will be compared against:

| Shafts (bays) | Boardings | Mean | Median | p95 | Max | Over 2 min | Peak queues |
|---|---|---|---|---|---|---|---|
| 2 (16, 40) | 1,752 | 61.1 min | 29.9 min | 185.3 min | 259.2 min | 91.8% | 255 (09:00), 197 (18:39) |
| 4 (8, 24, 40, 56) | 1,752 | 21.4 min | 8.6 min | 76.2 min | 183.7 min | 86.2% | 78, 83, 104, 13 |

In both runs nobody gave up a trip and there were no re-plans. Full cars passed waiting people
249 times with 2 shafts and 139 times with 4. The run takes about 16–20 µs per tick on this
container, which is not the owner's hardware.

**Tests:**

| Test file | Tests | What it covers |
|---|---|---|
| `test_b3_transport_stats` | 6 | Exact agreement with the U4c harness; neutrality (identical save); hourly figures; peak queues; day rollover; founder excluded |
| `test_b3_lift_estimate` | 5 | Idle car; monotone in the queue; the round-trip step; read-only; sweep first |
| `test_b3_shaft_status` | 4 | Inspector lines at 03:00 and in the 08:15 rush; slot widths; duration wording |
| `test_b3_rush` | 2 | Valid tower; deterministic; agrees with the harness |
| `test_game_flow` | 1 new | Finances section, the figures it shows, and a fresh start on a new game |

Each of the following deliberate code faults was caught by at least one test:
- no round trip;
- no sweep;
- founder counted;
- peak time taken as the last moment instead of the first;
- no day reset;
- no detach on a new game;
- p95 shown as the maximum.


## 7. B3.2 as delivered (for review)

**What changed in behaviour.** A lift leg's route cost now uses the live wait estimate from
`LiftEstimate` (§6) instead of the fixed 60 s. Riding time and door time are unchanged. This
applies in two places:
- **When a trip is planned** (`TowerSim.plan_route`, used when someone sets off and when they
  re-plan). Each estimate is computed once per plan and then reused.
- **Once on reaching a lift landing, before joining the queue** (`TowerSim._reconsider`). The
  person compares the live cost of the rest of their plan with the best live route from where
  they stand. That route may use another shaft, or the stairs. They switch only if it is faster by
  more than `SWITCH_MARGIN` (90 s). After switching, they join the next queue they reach,
  whatever it looks like by then. There is no second re-check, so nobody hops between queues.

Nothing is random and nothing depends on timing. The same tower gives the same result every run
(tested, including identical transfers before and after a save and load).

**One search rule added.** A route never rides the same shaft twice in a row. The benchmark found
this: with live waits, "ride up to an empty floor, then back down" could look cheaper than waiting
to go down, and it produced broken plans (101 re-plans in one run). With the fixed estimate this
can never be cheaper, so classic routes are unaffected. A regression test covers it.

**An older bug, found and fixed along the way.** Shortening a shaft corrected a rider's
destination when its floor was removed, but not the floor they had boarded on. Two cases were
left with an impossible ride, which `verify` and loading reject:
- a rider who got on at a removed floor;
- a car caught outside the new span with a rider whose shortened ride would start and end on one
  floor.

This happens without B3.2: the new test reproduces it in a tower with a single shaft. B3.2 exposed
it because more people now use a newly built shaft in the U4 dense-rush edit test. Now, the ride
counts from the shaft's nearest end, or, if nothing is left of it, the rider gets off there and
re-plans. Either way it is never recorded as a completed ride. Tests cover both cases, with
`verify` on every tick and a save that loads.

**Saves: format 11** (approved). "lift_rechosen" lists the people who have switched and are on
their way to the new lift:
- a tower is saved as format 11 from its first switch at a landing on, for good, like formats 9
  and 10. Until then, saves are written in the older formats exactly as before. (A first version
  wrote 11 only while someone was mid-switch. Review of the save store showed that a slot would
  then flip between 10 and 11 with the moment of saving, adding a new pre-upgrade copy at each
  flip. The sticky rule gives one step up and one copy, which a test checks over an hour of
  rush-time saves.)
- the first format 11 save over an older file keeps a verified copy, slot_N.pre-11-K.rbsbsave,
  which the previous build can open (the same rule as the v7, pre-9 and pre-10 copies);
- older files load with nobody mid-switch, through a 10 → 11 migration;
- files are validated: each entry must be in order and refer to a real person who is walking or
  on the stairs, with a lift leg ahead;
- an older file may not carry the key, and every edit is caught by the checksum.

**A regression of the format bump, found and fixed before release.** The save store decided on
the pre-10 copy by comparing with the newest format. When that became 11, a 9 → 10 step (the
founder's first visit, or a first name) no longer kept its pre-10 copy. No test covered the pre-10
copy; one does now (`test_b3_save_copies`), and it fails on the old comparison.

The tests make all their own files and never read the owner's save.

**Classic dispatch stays available** (`TowerSim.load_aware_lifts = false`; not saved; always on
in play). The P2 baseline tests (room life, lighting, RL1) compare presentation features against
the recorded P2 transfers. They now pin classic dispatch, just as they already pin
`founder_visits = false`. The benchmark uses it for the "before" column.

**Measured on `b3-rush`** (660 people, 07:00 to midnight on day 1, deterministic; the same trips
in both columns, 1,752 completed each, 0 given up, 0 re-plans):

| | 2 shafts, classic | 2 shafts, B3.2 | 4 shafts, classic | 4 shafts, B3.2 |
|---|---|---|---|---|
| Median wait | 29.9 min | 28.2 min | 8.6 min | 6.5 min |
| 19 in 20 waited under | 185.3 min | 189.1 min | 76.2 min | 43.1 min |
| Longest wait | 259.2 min | 238.1 min | 183.7 min | 116.8 min |
| Waited over 2 min | 91.8% | 86.2% | 86.2% | 77.6% |
| Peak queues | 255 : 197 | 230 : 204 | 78 / 83 / 104 / 13 | 48 / 54 / 47 / 53 |
| Boardings (lift legs) | 1,752 | 1,829 | 1,752 | 1,788 |
| Switches at a landing | 0 | 319 | 0 | 252 |
| Simulation cost per tick | 16 µs | 58 µs | 25 µs | 81 µs |

Against the §3 targets:
- **Peak queues within about 15%: met.** With 2 shafts the peaks went from 255 : 197 to
  230 : 204 (11% apart). With 4 shafts, from 13–104 to 47–54.
- **Lower morning p95:** met with 4 shafts (08:00 37 → 25 min; 09:00 60 → 35 min; 10:00 65 →
  8 min). Mixed with 2 shafts (08:00 56 → 58 min; 09:00 100 → 94 min; 10:00 140 → 128 min). Two
  cars cannot carry this crowd, and choosing between two full queues moves people around but adds
  no capacity. That is what B3.3 zoning, or more shafts, is for.
- **No increase in trips given up: met** (0 and 0).

The extra boardings are trips that now use two shafts, changing on a floor where the second queue
is short. Each is a real ride and is counted as one.

**Cost.** Live planning makes the simulation about 3 to 4 times as costly per tick on this
fixture. At 10× speed (300 ticks a second) that is about 24 ms of each real second for 660
people. This was measured in the cloud container, not on owner hardware. The private beta's
benchmark procedure records it on the owner's laptop.

**Not changed:** car speed, the 15 s dwell (B3.4 is deferred), capacity and queue drawing. The
founder follows the same choice rule as everyone else, and his waits stay out of the figures, as
in B3.1.


## 8. B3.3 as delivered (for review)

Decision 8145681557: "implement player-controlled floor assignments with the agreed lobby service,
reachability, active rider/queue handling and anti-stranding tests. Report before/after at both
benchmark population sizes; keep B3.4 dwell deferred and all speed/capacity constraints."

### What the player gets
- The shaft inspector's **Stops at** row has one button per floor. Clicking a floor makes the
  lift pass it (normal speed, no stop); clicking again restores the stop. It is free and undoable,
  and it survives resizing (floors a resize removes drop out of the list).
- **Lobby service:** the ground floor (where people enter and leave) and both ends of the shaft
  always stop. Their buttons are locked, and the tooltip says why.
- **Reachability:** passing a floor is refused if any room people can reach now would become
  unreachable. The check runs on the real transport network, with the change applied, and the
  inspector lists the rooms it would cut off. Undo and redo run the same check.
- **Drawing:** passed floors keep their floor number, dimmed, and lose their call buttons. A
  striped band marks them across the shaft. The inspector lists them ("Passes floor(s) ...").

### Active riders and queues (anti-stranding)
When zones change while people are moving:
- **Riders** bound for a floor that is now passed get off at the next floor the car serves in
  their direction of travel. Their trip is then re-planned from there (walk, stairs or another
  lift).
- **Queues** at a now-passed floor are cleared, and those people re-plan at once.
- **People on the stairs** whose remaining route used the change re-plan when they step off.
- The simulation's own checks now reject a car queue at a passed floor, and a ride to one, so a
  save cannot hold either. Restore rejects a route that boards or alights at a passed floor (the
  one exception is a rider who boarded before the change).

The tests that prove it (tests/unit/test_b3_zoning.gd, 17 tests; test_b3_zoning_ui.gd, 7):
- a car never opens at a passed floor;
- queued people go another way;
- riders are redirected and still reach their office;
- stair-walkers re-plan;
- zoning a full tower mid-rush (08:30) strands nobody: integrity is checked every 300 ticks, the
  number of trips given up is unchanged, and nobody is still moving at 23:59;
- determinism, and undo and redo (including demolish followed by undo).

A mutation check confirmed the tests can fail: with the rider and queue handling disabled, the
rider-redirect test and the mid-rush test both fail.

### Save format 12 (a deviation from §3's "format 11")
§3 proposed format 11 for zones. Format 11 had already shipped, in the private B3.2 beta, for
lift switching. A zoned save written as format 11 would load in that beta with its zones silently
dropped. B3.3 therefore uses **format 12**:
- it is written from the first floor a player passes, and kept for good (like formats 9–11);
- the first format 12 save keeps a verified copy of the older file, `slot_N.pre-12-K`;
- a format 11 file that carries zones is refused as tampered;
- older saves load unchanged, with every floor served;
- the tests (tests/unit/test_b3_save12.gd) cover the round trip (identical after an hour of
  play), the migration, tamper cases and the pre-12 copy. They only use copies.

### Before/after (b3-rush, load-aware dispatch in every column; synthetic; not the owner's save)
The "no zones" column is B3.2 as it stands on this branch: its saved tower is byte-identical to
the shipped B3.2 build's (SHA-256 254a6121... and b8853351...), so B3.3 changes nothing until a
floor is passed. Two zonings are measured, because the result depends on the player's split:
- **Middle split:** the first half of the shafts serve G to the middle floor; the rest serve G,
  then the middle floor + 1 to the top.
- **Office-balanced split:** the split is at the floor that halves the office floors (7 of 1–14;
  10 of 1–20). Flats sit above the offices.



### What the measurements show
- **With 4 shafts, a balanced split is a clear gain.** At 660 people, 19 in 20 waited under
  24.6 min instead of 43.1; at 948 people, under 129.5 min instead of 169.1. The peak queues are
  also lower.
- **With 2 shafts, zoning does not help the waits that matter (reported plainly, as asked).**
  The median halves, but the 95th percentile is flat at 660 people (189 → 185–188 min). At 948
  people it is worse: 310 → 325 min balanced, and 350 min with the middle split. Two cars cannot
  carry this crowd, so zoning only decides who waits. As with B3.2, the lever there is more shafts.
- **A badly balanced split hurts.** The middle split puts most offices in the low zone. With 4
  shafts at 660 people, it raised the 95th percentile (43 → 46 min) and every morning hour.
- **The longest single wait rose** in both balanced 4-shaft runs (117 → 139 min and 244 → 279
  min), and in the 2-shaft runs. Inferred, not yet verified: these are people bound for the upper
  zone, which has fewer cars per floor once the split moves down. A player would see it in the
  Finances' worst hour.
- **More boardings** are trips that now change lifts at the zone boundary or at G. Each one is a
  real ride.
- **No trip was given up** in any run, and no integrity problem was found.

### Cost
Zoning makes each tick **cheaper**: 54–74% of the unzoned cost, because there are fewer stops to
plan around. The unzoned cost is B3.2's live planning (§7), and B3.3 adds none to it: 64 and
83 µs/tick, against 67 and 80 for the shipped B3.2 build on the same run (within noise). The
~1,000-person tower costs 230 µs/tick with 4 shafts and no zones. At 10× speed that is about
69 ms of each real second. All of this was measured in the cloud container. Owner-hardware
figures are still outstanding, from the beta benchmark reports.

### Not changed
Car speed, capacity (16), door and transfer timings and the 15 s dwell are unchanged (B3.4 stays
deferred). Queue drawing is unchanged, the founder follows the same rules, and tools/b3_rush.gd
gained --top, --zoned and --split. Next: B3.4 (dwell) waits for its own decision. The next
roadmap step after this review is early plot expansion (8138991701).

## 9. B3.4 as delivered: the wait estimate sees full cars (approved 8209922145, for review)

**The problem (found in L1).** On a saturated shaft the live estimate read 7-14 minutes while the
trips it was describing took 15-140. It assumed the car reaches your floor with room, but on the
way it takes people from the floors it reaches first, so it arrives full and passes you.

**What changed** (`src/core/sim/lift_estimate.gd`):
- **Upstream carfuls.** People queued on the floors the car reaches before yours, going your way
  and riding past your floor, take its room first. If they more than fill it, it arrives with no
  room and the people it left behind board ahead of you on the next trip too. Each carful costs a
  round trip (`upstream`, `extra_trips` in the breakdown).
- **The front-of-queue floor.** A snapshot cannot see people who join upstream later and fill the
  next cars too (on the evening rush a median of 5 full cars passed each badly under-read waiter,
  though only 4 were queued upstream when they joined). So when the front of your landing's queue
  has already waited longer than a whole round trip, the estimate is at least that long
  (`front_waited`).
- **Where it is used.** The shaft inspector's "Est. wait" line and the lunch café choice (a café
  further than `Lunch.MAX_TRIP` by the estimate is passed over). **Everyday route choice keeps the
  B3.2 model exactly** (`full_cars = false`, checked identical to the B3.2 code at 29,400 landing
  readings across the three towers below). A first version used the full-car estimate for route
  choice as well; it made waits worse on the four-shaft tower (p95 2,586 to 3,367 s, waits over
  an hour 64 to 103, landing switches 426 to 624), so it was withdrawn there.
- No save change: everything it reads (queues, cars, each person's `wait_since`) is already saved.

**Measured** (`tools/b3_rush.gd`, ~660 people, 07:00 to midnight on day 1, deterministic; before =
commit 610200c with the same measuring tool; "estimate" compares the inspector's reading when each
person joined a queue with the wait they actually had):

| Tower | Measure | Before (610200c) | After (B3.4) |
|---|---|---:|---:|
| one shaft (jammed) | lunch set-offs | 184 | 149 |
| one shaft (jammed) | café lunches | 77 | 42 |
| one shaft (jammed) | desk lunches | 315 | 361 |
| one shaft (jammed) | set off, then gave up (desk) | 107 | 107 |
| one shaft (jammed) | people waiting for a lift at 16:00 | 192 | 163 |
| one shaft (jammed) | people still waiting at midnight | 220 | 156 |
| one shaft (jammed) | lift wait p50 / p95 (s) | 9401 / 24352 | 10953 / 23663 |
| one shaft (jammed) | longest boarded wait (s) | 27714 | 26596 |
| one shaft (jammed) | waits of an hour or more | 1139 | 1202 |
| one shaft (jammed) | landing switches | 0 | 0 |
| one shaft (jammed) | estimate: actual over 2x reading | 25.6% | 20.6% |
| one shaft (jammed) | estimate: reading over 2x actual | 0.6% | 8.1% |
| one shaft (jammed) | estimate: mean under-read (s) | 2741 | 909 |
| one shaft (jammed) | sim problems | 0 | 0 |
| two shafts | lunch set-offs | 402 | 360 |
| two shafts | café lunches | 122 | 120 |
| two shafts | desk lunches | 466 | 468 |
| two shafts | set off, then gave up (desk) | 280 | 240 |
| two shafts | people waiting for a lift at 16:00 | 1 | 1 |
| two shafts | people still waiting at midnight | 0 | 0 |
| two shafts | lift wait p50 / p95 (s) | 996 / 11548 | 965 / 11346 |
| two shafts | longest boarded wait (s) | 23327 | 21829 |
| two shafts | waits of an hour or more | 781 | 762 |
| two shafts | landing switches | 397 | 389 |
| two shafts | estimate: actual over 2x reading | 27.3% | 21.1% |
| two shafts | estimate: reading over 2x actual | 1.7% | 4.5% |
| two shafts | estimate: mean under-read (s) | 1476 | 750 |
| two shafts | sim problems | 0 | 0 |
| four shafts | lunch set-offs | 297 | 294 |
| four shafts | café lunches | 187 | 188 |
| four shafts | desk lunches | 401 | 400 |
| four shafts | set off, then gave up (desk) | 110 | 106 |
| four shafts | people waiting for a lift at 16:00 | 2 | 1 |
| four shafts | people still waiting at midnight | 0 | 0 |
| four shafts | lift wait p50 / p95 (s) | 372 / 2586 | 380 / 2778 |
| four shafts | longest boarded wait (s) | 21800 | 19424 |
| four shafts | waits of an hour or more | 64 | 73 |
| four shafts | landing switches | 426 | 456 |
| four shafts | estimate: actual over 2x reading | 22.5% | 16.4% |
| four shafts | estimate: reading over 2x actual | 0.2% | 3.0% |
| four shafts | estimate: mean under-read (s) | 319 | 167 |
| four shafts | sim problems | 0 | 0 |

On the ordinary 144-worker L1 QA tower (`l1-lunch`), whose cars never arrive full, the whole
result file is byte-identical before and after (peak 74 of 144 away at lunch, 144 café lunches).

**What the measurements show.**
- The estimate is much closer: the average under-read fell by about half on the two- and
  four-shaft towers and by two thirds on the jammed one. Readings over twice the actual wait rose
  (0.2-1.7% to 3.0-8.1%), the price of the front-of-queue floor once a queue starts to clear.
- Lunch decisions on jammed towers improve: fewer set off into a jam and give up (two shafts: 280
  to 240), and the one-shaft tower ends the day with 156 people still queued instead of 220.
- It cannot fix capacity: the jammed towers are still jammed (one shaft: median wait about three
  hours before and after). The four-shaft tower's tail is slightly worse (p95 2,586 to 2,778 s,
  hour-plus waits 64 to 73) from the changed lunch traffic alone, since its route choice is
  unchanged; its longest single wait fell (21,800 to 19,424 s).
- **Starvation:** nobody starves because of the change. Queues stay first come, first served; the
  longest waits are the morning lobby queues on the jammed towers (the one-shaft tower's people
  left queued at midnight are 660 people on one shaft: 220 before, 156 after). A probe every 10
  minutes through the day found long front-of-queue waits only where whole queues were long,
  never one person left behind.
- **Save/load:** a jammed tower saved at 12:30 and loaded plays on identically to 14:30 (every
  boarding, exit and lunch decision tick for tick, and the same end state):
  `tests/integration/test_b34_save_replay.gd`.

**Tests (written first, each seen failing):** `test_b3_lift_estimate` (a car coming down full;
people leaving before your floor; a car leaving the lobby full; a car finishing its sweep; the
front-of-queue floor; `full_cars = false` is the B3.2 model) and `test_b34_save_replay` (save/load
replay; only the lunch choice counts full cars).
