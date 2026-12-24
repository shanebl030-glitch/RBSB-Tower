# P3 proposal: room life, routines and occupancy truth

Status: **direction and decisions D1–D8 approved by Shano (PR #3 comment 7985334693), with the
qualifications in James's design review (7985139354). Only slice P3.1 is authorised.** Each later
slice needs its own review. Art rollout, audio, purchases, merge, tag and release are not
authorised. Section 9 holds the acceptance contracts that answer the review. Wherever section 9 is
more specific than sections 1–8, section 9 decides.

**P3.1 implemented on this branch, awaiting James's review before P3.2.** Implementation notes
(choices made within section 9):
- Spot rules live in `src/core/sim/room_spots.gd`; spot positions in `RoomArt.spot_place`, from the
  same numbering and the room's art seed. TowerSim keeps a spot index for drawing
  (`inside_count`, `spot_holders`); `verify()` and the loader check it.
- Café: 8 seats = 2 per table (2 tables in a 6-bay café) + 4 counter stools; then standing places
  along the counter in two staggered rows of 9, which repeat on screen past 18 standing guests
  (positions overlap; the "N inside" count stays exact). Apartment: 2 sofa places + 1 kitchen
  place. Office: desks 0–2 front row, 3–5 back row.
- Sitting down and standing up take 1 tick at the spot (drawing only).
- The "N inside" badge follows the P2 car-badge rule: it shows below DETAIL_ZOOM, where figures are
  simple shapes, as well as further out where they are not drawn. It is a bare number with a teal
  border (a person sign before it read as an extra "1").

Created By Shane BlackbuRn

**P3.2 implementation choices** (James cleared P3.2 in 8049003567; these choices fall within
§4, §6 and §9.4, and anything that goes beyond them is flagged for review):
- **Presentation only.** Lighting is derived each frame from the simulation's state and clock by
  `RoomLighting`, which is read-only. No simulation decision reads it. The save format, schedules,
  random draws and transfer log are unchanged, and a test checks that the state and snapshot
  hashes after a lit day match an unlit one.
- **Offices:** lights on while anyone is in the office, off when the last person leaves. Departures
  are already spread per person by the simulation, from 17:00 over 90 minutes. A desk monitor is
  on only while its own worker holds that desk.
- **Homes:** lights on while a resident is home and awake, and dark once everyone home is asleep.
  The TV is on only while an awake resident sits on the sofa (spots 0 and 1).
- **Sleep:** each resident has a bedtime of 22:00–00:30 and a wake time of 05:45–06:45, spread per
  person and per day by a fixed hash of their id and the day. The wake window ends before the
  earliest departure at 07:00. Sleeping changes no simulation decision.
  - P3.2 limit: a sleeping resident stays drawn at their place, in the dark. The bed pose is the
    "sleep" activity of P3.3.
  - The inspector says how many residents are asleep.
- **Daylight:** a smooth curve gives the night from 20:45 to 05:30, dawn from 05:30 to 07:30, day,
  and dusk from 18:30 to 20:45. A room with its lights off is only slightly dimmer by day (daylight
  through the glass) and dark at night. A lit room looks the same at any hour. This is how
  "less needed in daylight" is met.
- **Sky:** the colours change through the day; the sun rises and sets, and a moon and stars come
  out at night. The distant skyline's windows light up at dusk, and the street and building frame
  darken at night.
- **Cafés (interim until P3.4):** lit and steaming while open in the current visitor window
  (10:00–20:00), and while anyone is still inside after closing. A table steams only while a
  customer sits at it. The inspector shows the hours as provisional.
- **Public and safety lighting:** lobbies, stairs and lift shafts stay lit at all hours. Exit signs
  glow as a separate, labelled safety layer.
- **Curtains** sway only while someone is home and awake. No room animates without a person to
  explain it.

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
- **Lighting and audio: Shano's acceptance criteria (PR #3 comment 8006462176), with the stage
  for each confirmed:**
  - **P3.2 (room state follows occupancy):**
    - office and home lights follow who is present and what they are doing: on with occupancy,
      off when empty, dark while residents sleep, and less needed in daylight;
    - a gradual dusk, dawn and night sky replaces the constant daylight look, with a natural mix
      of lit and dark rooms;
    - public and safety lighting (lobbies, stairs, lift shafts, emergency/security lighting) is
      kept;
    - evidence: in-game day/night comparisons and clips (stills of the whole tower at the
      matching times, for example day 5 19:58 as in Shano's screenshot).
  - **P3.4 (café staff, hours, seats):** open cafés, shops and restaurants stay lit with no
    customers and close down according to their real operating state (opening hours and staff
    defined there). Until P3.4, café lighting follows the current visitor window, labelled as
    interim.
  - **Audio: its own gate after P3** (or earlier only if Shano asks). It covers natural lift
    motor, acceleration, stops and doors, plus crowd ambience, responding to the simulation,
    occupancy and the camera, with seamless loops and balanced mixing. It needs approved,
    properly licensed recordings (rights dossier, Shano's listening approval of the exact files,
    inventory and package checks) and clips with the actual audio. No audio work or asset is
    added before that gate is opened.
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

## 9. Acceptance contracts (answering James's review 7985139354)

Recorded qualifications to the approved defaults:
- **D3:** the 60 % lunch share is a data value for balancing.
- **D4:** the 5-minute wait applies only to an *open* venue that is full; a closed or unreachable
  venue is skipped at once.
- **D5:** two staff and 08:00–20:00 opening are a provisional staffing and cost model, not a
  realistic shift guarantee (see 9.3).
- **D7:** lighting follows actual activity, not a hard-coded night (see 9.4).

### 9.1 P3.1 is behaviour-neutral
- **Unchanged:**
  - no seat limit; no admission rule;
  - no change to visit timing, schedules, hashes or random draws;
  - no delay at doorways; no change to the accounts.
- **What P3.1 adds:**
  - one saved field, `spot`, and one presentation timestamp, `room_since`;
  - the drawing that uses them.

  Neither is read by any simulation decision.
- **The proof:** for a natural, unstaged mixed fixture over two days, the transfer-log SHA-256,
  the final snapshot hash with the new fields left out, and the economy figures (ledger and every
  day report) are identical to the P2 baseline (598e6b8). This is an automated test.
- **Visual walks inside the room take no simulation time.**
  - The simulation makes a person `IN_ROOM` at the room's door point, as now.
  - The painter walks them from the door to their spot at walking speed from `room_since`.
  - It starts the walk back early enough to reach the door exactly at their already-scheduled
    departure (`next_tick`).
  - For a stay shorter than the walk there and back, they turn back halfway (the distance is
    `min(time since arrival, time until departure) × speed`, capped at the spot's distance).
  - If a departure fails (no route), `room_since` is reset to that tick, so they walk back in
    smoothly rather than jumping. This is presentation state only.
  - People already in place when loading or staging (`room_since = -1`) are drawn at their spot.
- **Spots:** each spot holds one person, and nobody shares one, including someone walking to or
  from theirs (they hold it from arrival to departure).
  - **Workers and residents** have their own spot: their rank within their unit's group, by id.
    Office: 6 desks, in two staggered depth rows of 3. Apartment: 3 places at the sofa and dining
    table.
  - **Café guests** take the lowest free spot: 8 seats first, then an unbounded sequence of
    distinct provisional standing places.
  - Old crowded saves therefore draw every present guest with a real identity, without imposing
    capacity. The real admission and seat policy waits for P3.4.
- **Counts in P3.1:** the inspector shows "inside now" per room, and the zoomed-out "N inside"
  badge matches it exactly. Culled or offscreen people are counted but not drawn. Tests check the
  counts, not invisible figures.

### 9.2 Location, destination and assignment (P3.5 design, fixed now)
- Separate fields, no tagged overloading:
  - `home_id` and `work_id`: stable assignments;
  - `location_id`: the facility they are physically in, or −1 while travelling or away;
  - `destination_id`: where the current trip is going, or −1;
  - `trip_purpose`: commute, lunch, evening, leave or visit;
  - `origin_id`: where the trip started.
- A worker at lunch keeps `work_id` = their office but has `location_id` = the café. Presence is
  counted by `location_id` only.
- **One person, one identity.** A resident or worker who goes to the café is that same person as a
  customer. No second identity is ever created. Street visitors are separate, transient people.
- **Reconciliation, by cohort:** for each unit, assigned = present anywhere + travelling + away.
  By facility: present = staff + own occupants + internal customers + street visitors, each shown
  separately. Reserved spots, in-room walks, queues and served counts are distinct figures. The HUD
  population is computed one way only.
- **Access:** people walk only along floors to a room's door point and then inside that room. They
  never walk through furniture or through another private unit. Café seating is public; offices
  and apartments are private.

### 9.3 Café capacity, service and opening (P3.4 contracts)
- **Seat reservations:**
  - made atomically when a person chooses the café, in a fixed order (ids ascending within a tick),
    so two arrivals can never take the last seat;
  - released on departure, cancellation, demolition, closing or a re-route;
  - reserved seats and occupied seats are counted separately.
- **Separate limits** for the order queue and standing room; neither overflows into seats.
- **Service:**
  - one completed service per actual visit, credited when the order is handed over by a present
    staff member, never on arrival or reservation;
  - no staff present means no service: people wait up to their deadline, then leave uncounted,
    as a failed visit.
- **Opening and closing:**
  - no new admissions in the last 30 minutes;
  - at closing, diners finish and leave, and staff leave after the last guest or at closing + 15
    minutes;
  - staff who are late or cannot reach the café leave it unstaffed, counted in the DayBook;
  - there are no fictional or instant substitutes;
  - shifts and relief within the headcount are defined in P3.4, or the scope is stated explicitly
    there.
- **Waiting:** a full-venue wait is a deadline (arrival + 5 min), not a retry loop. A lunch plan
  never starts a trip that cannot return before the person's next commitment. No schedule event
  lies in the past.
- **Edge cases, each with a test:**
  - no reachable café;
  - contention for the last seat;
  - closure or demolition while someone is on the way or seated;
  - midnight while seated;
  - save and load while ordering, reserved or waiting.
- **Data-driven:** opening hours, lunch share, seats, standing room, service time and staff count
  are data values. Staffing cost is to be tuned later and is not presented as free.

### 9.4 Economy and activity truth
- Café sales from local workers and residents are a consumer-spending abstraction. They are not
  taken from the player's rent income or cash. This is documented until household budgets exist.
- Exactly one credited sale per completed service, booked to the day it completes. Nothing for
  failed or cancelled visits. No retroactive sales on migration.
- Lights, screens and TV follow real presence and activity at the actual time. Bedtimes and office
  departures are spread per person (no single instant). Any emergency or security lighting is a
  separate, labelled layer.
- **Footage required across the slices:**
  - close-up and whole tower;
  - arrival, work, lunch out and return, evening and bedtime;
  - a full café;
  - mixed simultaneous activity;
  - paused, 1×, 3× and 10×;
  - across a day boundary;
  - a topology edit during movement;
  - save and load mid-walk.

### 9.5 Saves, performance and review
- **Schema 7 arrives with P3.1**, the first slice that saves new state.
  - Per person: `spot` and `room_since`.
  - Validation: spots legal for the room and unique per room; own-spot people on their own spot;
    nobody holds a spot outside `IN_ROOM`; `room_since` not after the save tick.
  - Migration 6 → 7 (and 5 → 6 → 7): people in rooms get their spot deterministically (in id
    order), and `room_since = -1`.
  - The existing schema-6 restriction (development saves made mid-exit before 2236838) stands.
    No active guests or sales are dropped.
- **Each later slice** that saves more state bumps the schema, with its own migration, tamper tests
  and replay against the uninterrupted original.
- **Performance:**
  - report median, p95 and p99 frame time, tick cost, memory, and visible versus total occupants;
  - use actual close-up and overview camera paths at 1× and 10×;
  - no per-frame scans of the whole population when culling;
  - 60 fps at 1600×900 on llvmpipe is a measured target, not a hardware claim. The physical-GPU
    and 4K gate stays separate.
- **Reviews:** one slice at a time. Provisional art is labelled. No audio implementation until
  rights clearance and listening approval.
