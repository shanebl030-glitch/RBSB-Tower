# P3 proposal: room life, routines and occupancy truth

Status: **proposal only, awaiting Shano's approval.** Nothing in this document is implemented.
Written after James cleared the P2 technical gate at 598e6b8 (PR #3 comment 7983929044) and Shano
formally accepted P2 (2026-12-23). P3 implementation, art rollout, audio integration, merge, tag and
release all need separate approval.

Created By Shane BlackbuRn

## 1. Why: what the game does today (measured or read from the code at 598e6b8)

| # | Today | Evidence |
|---|---|---|
| G1 | People in rooms are **not drawn**: between 09:00 and 17:00 about 95 % of the tower is invisible. | G0 audit R4 (48–60 people in rooms, 0–5 drawn); `SimLayer` paints nobody `IN_ROOM`. |
| G2 | Workers **never leave the office** during the day; café trade comes only from separately spawned street visitors. | G0 audit R5; `TowerSim` has no lunch or facility-to-facility trip. |
| G3 | Cafés have **no staff** (`occupants: 0`). Café visitors have no seats or capacity, and opening hours are implicit in the visitor window (10:00–20:00). | `data/game_rules.json`; `_plan_visitors`. |
| G4 | Each person has a single `room_id` and a `leaving` flag. Home, workplace and current location are not separate. | `person.gd`. |
| G5 | An office draws **3 desks for 6 workers** (8 bays wide, glass meeting room at one end). A café draws about 2 tables. | `room_art.gd` `_office`, `_cafe`. |
| G6 | **Decorative activity in empty rooms**: office monitors scroll and apartment TVs flicker whether anyone is there or not. Under the "no fake occupants" rule, those must follow real occupancy. | `room_art.gd` `_office_anim`, `_apartment_anim`. |
| G7 | Day and night look the same inside rooms. Lights do not follow occupancy. | `room_art.gd`. |

## 2. Goal and boundaries

**Goal:** every person the simulation says is present in a room is visible there, doing something
plausible for that room and time. People keep a stable identity, home and workplace. They follow a
daily routine that includes trips between facilities (lunch, evening outings). Every count shown to
the player reconciles with the simulation. Transitions are smooth. Saves restore exactly.

**In P3:**
- persistent identities and assignments;
- in-room positions ("spots") and activities;
- in-room painter;
- room state driven by occupancy (lights, screens, TV);
- café staff, opening hours and seats;
- daily schedules with lunch and evening trips, and fallbacks when a venue is full or closed;
- occupancy and throughput reporting;
- economy consistency;
- save schema 7 with migration;
- performance budget.

The interiors stay **provisional, code-drawn art**, re-laid out only where the truth needs it (for
example 6 desks for 6 workers). Unfinished art is labelled in every capture.

**Not in P3:**
- new room types;
- satisfaction, rent changes or move-outs for reasons other than being cut off (G3–G5);
- construction layers and lifts through rooms (G1);
- shaft stops and handles (G2);
- final CGI-quality art (visual gate G6);
- any audio;
- physical-GPU, Linux Mint, Intel Arc, RTX 4060 or 4K claims.

No dispatch changes unless a reproducible P3 fault needs one.

## 3. Design

### 3.1 Identity and assignment
- `Person` keeps `id` and `kind`. `room_id` is split into:
  - `home_id` (residents: their apartment);
  - `work_id` (workers: their office; café staff: their café);
  - `at_id`: the facility they are in now, or heading to.

  Visitors are transient: one identity per visit, created on arrival and removed when they leave,
  as now.
- Ids are never reused within a save (`next_person_id` already guarantees this).
- A household or staff group belongs to its unit. Moving in and out (existing S5 rules) creates and
  removes exactly those people. `verify()` checks that every let unit has exactly its people, and
  that every `at_id` is a standing room the person may be in.

### 3.2 Spots and activities inside rooms
- Each room type gets deterministic, data-driven **spots** at fixed offsets in the room. Each spot
  has an activity. Examples:

  | Room | Spots and activities |
  |---|---|
  | Office | 6 desks (work), 2 meeting-room seats (meeting), 1 printer or coffee point (stand) |
  | Café | counter staff (serve), till (order), about 8 seats (eat or drink), standing room by the counter (wait to order) |
  | Apartment | sofa (relax), kitchen (cook), dining table (eat), bed (sleep), desk (home work) |

  The interior art draws the furniture at exactly those spots, from the same table, so the picture
  and the simulation cannot drift apart.
- **Assignment is deterministic and stable:**
  - a worker always gets their own desk (desk index = their position in the staff group);
  - shared spots (meeting seats, café seats, sofa) go to the lowest free spot when the person
    arrives;
  - nobody shares a spot.
- **Activity changes** happen on deterministic per-person timers, drawn from the person id, the
  room and the day, with no global random state. Examples: desk, then meeting for 30–60 min, then
  desk; café customer: wait to order, order, sit for their stay, leave. Between spots the person
  walks inside the room at the normal walking speed, so movement is continuous.
- **Saved per person:** `spot`, `activity`, `activity_until`, and the in-room walk if they are
  between spots.

### 3.3 Daily schedules and trips
- Each person gets a **day plan** made deterministically at midnight (or on moving in, or after
  loading an upgraded save) from their kind, id, day and the tower at that moment. It is a short
  list of time windows and destination kinds:
  - **worker:** arrive 07:30–09:00 (unchanged); lunch out 12:00–13:30 for a share of workers
    (decision D3), choosing the nearest reachable café that is open and has a free seat, with a
    fallback; back to their desk; leave 17:00–18:30 (unchanged);
  - **resident:** leave and return as now; some take an evening café trip; at night they sleep
    (drawn in bed, lights off);
  - **café staff:** a shift covering the opening hours, with handover;
  - **street visitor:** as now (10:00–20:00), but they occupy a seat.
- **When a venue is full or closed:** the person tries the next-best venue. If no venue is
  available, a worker eats at their desk and a resident stays home. Every fallback is counted in
  the DayBook (decision D4). Nobody is stranded and nobody is double counted.
- **Topology edits** (a venue demolished or cut off mid-trip) reuse the existing re-plan rules.
  Plans that point at a removed venue are re-chosen. Re-plans and abandoned trips are counted as now.
- A trip to a venue is an ordinary trip through the existing transport (P1/P2), so lift waits,
  rides and trip times stay measured.

### 3.4 Occupancy truth and economy
- The game keeps these separately:
  - assigned population (let units × occupants);
  - present, by facility;
  - travelling (walking, waiting, riding, on stairs);
  - away;
  - capacity (seats and desks);
  - throughput (customers served per café per day).
- The HUD, inspector and day report all read these counts, and `verify()` reconciles them:
  assigned = present + travelling + away for every unit. Visitors are counted separately.
- **Café takings:** `revenue_per_guest` for each customer actually served, whether street visitor,
  worker or resident (decision D2). A scheduled visit that did not happen earns nothing. A served
  customer is counted once.
- Rent and upkeep are unchanged. Staff are covered by the café's existing upkeep (decision D5), so
  P3 changes no prices.

### 3.5 Drawing
- **A fifth painter: in room.** The rule "exactly one painter per person" becomes:
  - queue;
  - crossing in;
  - crossing out;
  - car;
  - walking or on stairs;
  - in room;
  - away: not drawn.

  The single `people_layout()` used by both the painters and the tests gains the in-room entries.
- **Entering and leaving:** a person reaches the room's door point (the existing room point) as a
  walker. The in-room painter then walks them from the door to their spot, and back again when they
  leave. Continuity is tested in the same way as P2 (at most 6 px between quarter-tick samples).
- **Sitting, standing and lying poses**, drawn with the existing provisional people art plus
  minimal pose variants. Labelled provisional.
- **Room state follows occupancy:**
  - lights are on only when someone is present (and at night only where someone is awake);
  - an office screen is on only at a desk with its owner working;
  - the TV is on only when someone is on the sofa;
  - café lights and the counter follow opening hours;
  - an empty or closed room is dimmed.

  This removes the decorative activity in G6.
- **Zoomed out:** when figures are too small to read, a room shows an exact "N inside" count,
  matching P2's car badge rule. There are never fictional figures.

### 3.6 Saves: schema 7
- **New per-person fields:** `home_id`, `work_id`, `at_id`, `spot`, `activity`, `activity_until`,
  the in-room walk, and the day plan with its cursor. New per-café staff and seat state.
- **Validation** checks every field and cross-reference:
  - spots exist in that room and are unique;
  - activities are legal for that spot;
  - people in a room are in exactly one spot;
  - plans point at standing rooms;
  - assignment counts match the let units.

  Every rule gets a tamper test, as in P2.
- **Migration 6 → 7 (and 5 → 6 → 7):**
  - existing people keep their id and room (as `home_id`/`work_id`/`at_id`);
  - people in rooms are given spots deterministically;
  - day plans are generated from the load time onwards, with nothing retroactive;
  - café staff are hired on the next opening;
  - each upgraded day is marked *partial* in the DayBook, as P1 did.

  Migration tests run on the schema 1–6 fixtures.

### 3.7 Performance budget
- **Target:** a full plot of about 30 floors and over 1,000 people, everyone in rooms drawn at close
  zoom in view, at 60 fps at 1600×900, with only on-screen rooms painted.
- The simulation tick stays bounded: plans are made once a day and activity timers live on the
  existing wake queue.
- Measured with the existing benchmark on llvmpipe as a proxy, and reported as that. Physical-GPU
  and 4K figures remain a later gate.

## 4. Slices, acceptance and evidence

Each slice follows the same process:
- failing tests first;
- the full suite and CI on the pinned Godot 4.7.2;
- a **natural, unstaged tower built by mouse** for evidence;
- real-game stills and clips, close-up and whole tower, by day and by night, at paused, 1×, 3× and
  10×, with provisional art labelled;
- posted for James's review before the next slice starts.

| Slice | Scope | Acceptance (measurable) |
|---|---|---|
| **P3.1** Spots and in-room painter | §3.2 spot tables (office 6 desks, café seats, apartment); in-room painter; door-to-spot walks; zoomed-out "N inside"; existing schedules unchanged | Drawn in each room = `IN_ROOM` in that room, every frame, through a whole natural day. One painter per person. No spot shared. Continuity ≤ 6 px per quarter tick on entering and leaving. Pause freezes. Save/reload mid-walk redraws identically. Transfer log unchanged from 598e6b8 (behaviour-neutral slice). |
| **P3.2** Room state follows occupancy | Lights, screens, TV, night and closed dimming | No lit or animated room without a present person who explains it (automated check over a day). Day/night stills of the whole tower. |
| **P3.3** Activities inside rooms | Desk ↔ meeting ↔ printer; apartment cook/eat/relax/sleep | Each activity is legal for its spot and time. In-room walks are continuous. Every saved phase replays exactly against the uninterrupted original (P2 method). |
| **P3.4** Café staff, hours, seats | Staff shifts, opening hours, seat capacity, order → seat → leave | Staff present for all opening hours. Customers never exceed seats. Served count = takings / revenue_per_guest. Closed café: nobody served, lights follow. |
| **P3.5** Schedules and trips | Day plans, worker lunch trips, resident evening trips, fallbacks when full or closed, topology edits | Over 3 natural days: lunch trips visible office → café → office; a full café sends people to the next venue; a closed café falls back; fallbacks counted; nobody stranded or double counted; lift and trip figures stay measured. |
| **P3.6** Occupancy truth and integration | §3.4 counts in HUD, inspector and day report; schema 7 finished; performance | Per-facility 24-hour occupancy and throughput tables reconcile to `verify()` every tick sampled. Economy reconciles to the ledger. Migration fixtures pass. Performance budget measured and reported. 3-day captured integration run. |

## 5. Tests (new, in addition to the existing 202)
- Unit tests:
  - spot tables in bounds and distinct;
  - deterministic assignment;
  - activity legality;
  - plan generation for every kind and day;
  - fallback order;
  - seat capacity.
- Integration tests in the real game scene:
  - drawn-equals-present;
  - one painter per person including in room;
  - continuity through door walks;
  - pause and mid-walk save/reload;
  - no lit or animated empty room.
- Saves:
  - exact round trip at every phase of a lunch trip;
  - replay against the uninterrupted original;
  - a tamper test for every schema 7 rule;
  - migration from schemas 1–6.
- Economy:
  - takings = served × price;
  - no double count;
  - the day report reconciles with the ledger.
- Behaviour-neutral check for P3.1: the natural transfer log hash is identical to 598e6b8.

## 6. Quality and approval gates kept separate
- **Art:** P3 uses provisional code-drawn interiors, labelled as such. Original CGI-quality art is
  the separate visual gate (G6): an A/B art spike, then Shano's approval before any rollout. No
  third-party art is added.
- **Audio:** none in P3. Natural, legally cleared audio remains its own gate: rights clearance,
  Shano's listening approval of exact files, and the inventory and package checks.
- **Hardware:** Linux Mint, Intel Arc, RTX 4060 and 4K testing are future gates. Captures are
  llvmpipe in a container and are reported as such.

## 7. Risks
- **Visual density:** six workers plus visitors in an 8-bay office at far zoom. Mitigated by poses
  and the exact "N inside" count when figures are too small.
- **Lunch peaks** add lift load. This is intended (it is what makes towers feel alive), and it is
  measured in P3.5. Dispatch changes only if a reproducible fault appears.
- **Schema 7 is a large change.** Mitigated by the P2 method: tamper test per rule, phase replay
  and migration fixtures.
- **Performance with everyone visible.** Mitigated by view culling and the measured budget in P3.6.

## 8. Decisions for Shano (my recommendation first)
- **D1. Scope:** P3 includes routines and occupancy truth (the former P4), as James framed it.
  *Recommended: yes*, delivered as slices P3.1–P3.6 with a review after each.
- **D2. Café takings from workers and residents:** counted like street visitors. *Recommended: yes.*
- **D3. Lunch trips:** about 60 % of workers go out on a given day; the rest eat at their desk.
  *Recommended: 60 %*, as a data value.
- **D4. Full or closed venue:** wait up to 5 minutes for a seat, then try the next venue, then eat
  at the desk or stay home. *Recommended as stated.*
- **D5. Café staff:** 2 per café, covered by its existing upkeep, opening 08:00–20:00.
  *Recommended: yes*, so no price changes in P3.
- **D6. Office interior:** re-lay out the provisional office to 6 desks for 6 workers (meeting
  room kept, slightly smaller). *Recommended: yes.*
- **D7. Night:** residents are drawn asleep in bed with lights off. Offices are empty and dark at
  night. *Recommended: yes.*
- **D8. Order:** P3.1 first, behaviour-neutral (people become visible without changing what they
  do), so it can be checked against the 598e6b8 transfer log. *Recommended: yes.*

Next step, only after approval: P3.1 on this branch, failing tests first, with evidence posted for
James's review.
