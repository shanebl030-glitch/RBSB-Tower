# U4: Lift retrofits through an occupied tower — design proposal

Created By Shane BlackbuRn

**Status:** design only, for James's review and Shano's decisions and approval. No code has been
written. Sources:
- Shano's playtest of `b39304010d76`, reported by James in 8053243112. A lift preview was refused
  at B1, bay 14 ("Space is occupied by Café").
- The owner limits and telemetry in 8052797204, 8052829488 and 8052927803.
- The measurements in §2.

Decisions for Shano are marked **[R1]–[R8]** and collected in §12, each with a recommendation.

## 1. The problem

Today a lift shaft may share cells only with a lobby (U3). Every other storey it spans must be
empty, or the build is refused with "Space is occupied by …". Shano's tower has reached the old
limits: 64 bays, G–29 and B1–B3, all built. It therefore has **no column** where a new lift can
reach from the lobby to the roof or into the basements. His only options are demolishing occupied
offices, flats or cafés, which loses tenants and income, or living with waits of about an hour.

**Owner requirement (8053243112):**
- Place a lift in a lobby and drag it to the top, or down through basement facilities, without
  demolishing occupied rooms.
- Lifts must be sensibly separated.
- No automatic demolition, eviction, or loss of room identity, occupants, jobs or income
  accounting.
- Save data and passenger journeys must be handled correctly.
- The rules apply consistently on build, extend, shorten, remove, undo/redo and save validation.
- The transport layer must be visually distinct from the room art, with original art.

## 2. Measurements first: capacity versus routing (headless, synthetic tower)

James asked to "distinguish genuine capacity/congestion from routing/dispatch defects with
instrumentation before changing policy". The synthetic tower used:
- **Plot:** the eaaffed limits, 64 bays, G–29 and B1–B3.
- **Lobbies:** 9 across the ground floor.
- **Rooms:** offices on floors 1–9 (54 units), flats on floors 10–29 (80 units), 27 basement
  cafés.
- **Lifts:** two full-height B3–29 shafts at the edges.
- **Load:** full occupancy, 564 people, 4 simulated days.

Evidence: [transport-baseline](https://github.com/shanebl030-glitch/RBSB-Tower/tree/wip-screenshots/transport-baseline),
with the scripts, raw logs and checksums.

**It reproduces Shano's own figures** (day 108: 657 people, average wait 52 min, longest 6 h 06 m,
ride 2 m 59 s, 1,080 café visitors). The synthetic tower gave an average wait of 47–57 min, a
longest of 5.8–6.9 h, rides of 164–174 s, and 1,080 café visitors per day. So this fixture is a
fair stand-in that never touches his save.

| Config | Lifts | Routing | Avg wait (min) | Longest wait (h) | Avg trip (min) | Riders per lift (avg in car) |
|---|---|---|---|---|---|---|
| A | 2 edge | today | 47.2–56.5 | 5.8–6.9 | 53.3–62.8 | L1 5.3, L2 1.1 |
| B | 2 edge + 1 side (the only spot allowed today) | today | 45.3–57.5 | 5.7–7.0 | 52.7–63.4 | L1 5.3, L2 1.1, **new 0.0** |
| C | 2 edge | queue-aware (experiment) | 33.1–40.8 | 5.0–6.2 | 44.6–53.8 | L1 4.4, L2 2.7 |
| D | 2 edge + 1 side | queue-aware (experiment) | 31.2–37.8 | 4.9–6.0 | 42.6–51.4 | 4.3 / 1.2 / 0.9 |
| E | 2 edge + **2 interior** (retrofit, experiment) | today | **12.4–15.2** | 3.0–3.6 | 16.2–19.3 | 0.8 / 2.4 / 2.3 / 0.2 |
| F | 2 edge + 2 interior | queue-aware | 9.0–10.2 | 2.5–3.3 | 14.0–15.7 | 1.1 / 1.8 / 2.1 / 0.8 |
| G | 2 edge + **4 interior** | today | 6.4–7.8 | 2.1–2.2 | 9.7–11.2 | edge L2 **0.0** |
| H | 2 edge + 4 interior | queue-aware | **4.8–5.7** | **1.1–1.4** | 8.3–9.6 | 0.6 / 1.0 ×4 / 0.2 |

"Experiment" rows ran on a scratch copy with experiment-only changes, which are **not proposed
code**:
- **Queue-aware:** boarding a lift costs its current queue length × 60 s when a route is planned.
- **Interior:** shafts are allowed through any room.

With both experiments switched off, the scratch copy reproduces the unmodified code day for day.

**Findings**
1. **A routing defect, separate from capacity.** Route choice uses a fixed 60 s wait estimate,
   and routes are cached per origin and destination (`TransportNetwork.find_route`). Everyone
   going to the same place takes the same lift for ever, whatever its queue.
   - In A, lift 1 has peak queues of 371–459 people while lift 2 peaks at about 10.
   - A third lift added where today's rules allow it (B) carries **nobody**.
   - So adding lifts in today's game can do nothing. This is very likely part of what Shano sees.
2. **Interior lifts are the biggest lever.** Two interior shafts cut the average wait about 4×
   with today's routing; four interior shafts give about 7×. Retrofitting is therefore the
   change that matters most to Shano's tower.
3. **Queue-aware lift choice adds 25–40 %** and spreads the load. Without it, some lifts sit idle
   (the edge lift in G).
4. **The longest waits stay at hours even with six lifts.** That is not explained by average
   capacity. It needs its own diagnosis before any policy change: wait percentiles, waits by
   floor and direction, full cars passing by, and the collective-dispatch order. This belongs in
   T1 (§11).

## 3. Alternatives assessed

| Option | What it means | Assessment |
|---|---|---|
| **A. Shaft layer through rooms** (recommended) | Generalise U3: a shaft may share cells with a lobby, café, office or flat, and later room types opt in. Rooms keep their id, footprint, type, occupants, spots, tenancy and accounts. They lose the floor space under the shaft for drawing only. | Meets every owner requirement. It builds on the existing two-layer model (`_cells`/`_shaft_cells`, U3), entrance rule and lobby free-span drawing. Moderate code change; no change to room records. |
| B. Reserved "transport core" zones | The player marks a vertical core; rooms are re-shaped around it. | Changes room widths and positions, so identity, spots and rent change. Retrofits would need demolition-like edits. Rejected. |
| C. Split rooms | A shaft splits a room into two rooms. | New ids, a split tenancy and ledger history, and evictions in effect. Rejected. |
| D. Automatic relocation or eviction | The game moves or removes rooms in the way. | Explicitly forbidden. Rejected. |
| E. Pass-through shafts without landings in rooms | The shaft crosses rooms but stops only at lobbies, or at sky lobbies later. | Useless for retrofits, because office and flat floors couldn't board. Kept for **express lifts in 0.4.0** as a per-floor "no stop" option. |
| F. More lifts outside the footprint (side margins) | Already possible where there is space. | Doesn't scale. In a full plot there is no space, and finding 1 shows such lifts stay idle with today's routing. |

## 4. Rules (option A)

### 4.1 What a shaft may share cells with

| Base-layer occupant | Shaft may share? | Notes |
|---|---|---|
| Empty | yes (as today) | |
| Lobby | yes (U3, unchanged) | The entrance rule U3-E still holds: 2 free adjacent bays per connected lobby. |
| Café, office, flat (apartment) | **yes (new)** | The usable-space rule (§4.3) must hold for the room. |
| Stairs | **no** | Stairs are transport; overlap would hide a flight and confuse routes. |
| Another lift shaft | **no** (as today) | |
| Future types | Opt in per type in `game_rules.json` (`shaft_may_pass: true`) | Default false, so a new type must decide. |

**Both build orders are allowed [R5]**, as in U3. A café, office or flat may be built over or
beside an existing shaft, under the same usable-space rule. The rules are the same whichever came
first, so a room demolished next to a shaft can be rebuilt.

### 4.2 Lift-to-lift separation [R1]
- **Proposal: at least 2 clear bays between any two lift shafts that share a floor**, measured
  edge to edge. Stairs and rooms don't count.
- Configurable in `game_rules.json` as `lift_min_gap_bays`, validated to 0–8, default 2.

Why 2:
- it leaves a full entrance-width strip (U3-E) between cores, so rooms and lobbies keep usable
  space;
- each landing has room for the first queue places of both directions (queues start 34 px from
  the doors, and 2 bays = 64 px);
- the cores stay visually readable;
- a 6-bay café can never be swallowed by two shafts.

Alternatives:
- **1 bay:** denser lifts, but queues of neighbouring shafts overlap at once and rooms can be
  cut to slivers.
- **3 bays:** more room for queues, but fewer lifts fit in a 64-bay plot (about 10 instead of 12).

**Applied consistently:**
- **Build, and extending a shaft's floor range:** the gap must hold on every floor the new or
  added cells occupy.
- **Shortening or removal:** never creates a violation, so always allowed (subject to the other
  rules).
- **Undo/redo:** replays go through the same checks. A redo that would now break the gap (because
  another lift was built since) is refused, with the reason, and the history entry is kept.
- **Save validation:** see §6.

**Existing close pairs [R2]:**
- Older towers may already have lifts closer than 2 bays, since no gap rule existed.
- **Recommendation: grandfather them.** When an older save is loaded, every close pair is
  recorded with its shared floor range in `legacy_close_pairs`.
- Such a pair may stay, be shortened or be removed. It may not be extended so that its shared
  range grows.
- The inspector shows "Closer than the 2-bay lift spacing (built before the rule)".
- Nothing is moved or removed.

### 4.3 Usable space in a room crossed by shafts [R7]
- **Proposal:** a café, office or flat must keep **at least half its width free** (rounded up),
  and a **free run of at least 3 bays**.
- What that allows:
  - café (6 bays): at most one shaft;
  - office (8): at most one shaft;
  - flat (12): up to two shafts, with the gap rule.
- The 3-bay run keeps space for the room's spots (6 desks, 3 home places, café seats), its door
  and its furniture. The half-width minimum keeps the room recognisable.
- **Lobbies keep their own rule** (U3-E entrance), unchanged.
- **Shano's exact case passes.** At B1, bay 14, through two adjacent cafés at bays 9–14 and
  15–20, the cafés keep 5 and 4 free contiguous bays. The two-café blocker list in his screenshot
  becomes "passes through Café (B1) ×2".

### 4.4 Everything else is unchanged
- **Plot bounds** and the lift span limit: at most 33 storeys, B3 to 29 at today's limits.
- **Support:**
  - a shaft above ground needs built bays beneath its bottom storey (shaft and room cells both
    count);
  - a basement shaft hangs from built space.
- **No overlap with stairs or other shafts.**
- **The lobby entrance rule** U3-E, and the L3 rule that a lobby can't be demolished while a shaft
  stands in it.
- **Money:**
  - build and extension costs as today, with no retrofit surcharge [R4];
  - refunds as today;
  - the ledger identity is unchanged.
- **Demolishing a room crossed by a shaft is allowed.** The shaft stays, and the usual support
  rules decide what else may go. A shaft is never removed by demolishing a room.
- **Demolishing or shortening the shaft** leaves the rooms exactly as they were.

## 5. What happens to rooms, people and money
- **Rooms:**
  - nothing in a room's record changes (id, type, bay, width, floor, tenancy, move-in date);
  - nobody is evicted, and rent and café takings are unchanged [R3];
  - upkeep is unchanged.
- **Spots (P3.1):**
  - spot numbers are logical and stay with their holders;
  - only their **drawn positions** move into the free bays (§7);
  - nobody's spot changes, so the snapshot and save are unchanged.
- **Walking:**
  - room cells under a shaft stay walkable, as do lobby cells today, so corridors through a floor
    still connect;
  - people pass the shaft at floor level.
- **New landings:**
  - a retrofit shaft has a landing on every floor it spans, as every shaft does today;
  - people board and alight inside the café, office or flat on that floor;
  - the landing x is the shaft centre (as today).
- **Journeys during a retrofit** (all existing mechanisms; tests in §9):
  - building or extending changes the layout; the network is rebuilt, and people on their way
    re-plan (`_replan`), counted in the day's `replans`;
  - people in cars or queues of other lifts are unaffected;
  - shortening or removal with riders uses the U2 live-transfer and removal handling: nobody is
    lost; riders alight at the nearest served floor or re-plan, as today;
  - a trip with no way on is abandoned and counted, never silently dropped.

## 6. Saves (format 9) and compatibility
- **Written only when needed.** Format **9** is written only while at least one shaft shares
  cells with a café, office or flat. Otherwise the format is 8 (a shaft in a lobby) or 7, exactly
  as today, so existing builds keep opening those files.
- **Contents.** Format 9 adds no room fields. It adds `legacy_close_pairs` to the state, which the
  checksum covers: an array of `[shaft id a, shaft id b, first floor, last floor]`.
- **Validation of a format 9 file:**
  - every shared cell follows §4.1;
  - every crossed room meets §4.3;
  - every lobby keeps an entrance;
  - every pair of shafts on a shared floor is either at least `lift_min_gap_bays` apart, or
    listed in `legacy_close_pairs` with its shared range inside the recorded one;
  - every listed pair exists and is genuinely close.
- **A file that declares 8 or older** keeps its own format through validation, as U3 did. Any
  shaft in a non-lobby room is refused, even with a recomputed checksum.
- **Old saves:**
  - On loading a format ≤ 8 save, close pairs are computed and grandfathered. They are written
    into the file only if it is later saved as format 9.
  - A format 8 save written again without retrofits needs no list: the in-game rule prevents
    growth, and the list is recomputed at the next load.
- **Before the first format 9 save** of a slot, the existing file is copied to
  `slot_N.pre-9-K.rbsbsave`, read back and compared byte for byte. If that fails, the save is
  refused. This is the generalised U3 rule, the same one the safe-updates design uses (§6.4
  there).
- **Old builds:**
  - `b39304010d76` (Shano's current test build) and `eaaffed7d29f` read up to format 8 and 7
    respectively.
  - They refuse format 9 cleanly with "made by a newer version" and leave the file untouched.
  - This is **tested with the real executables**, as in U3c.
- **Going back to an older build** needs one of:
  - the `pre-9` copy;
  - a save with the retrofit shafts removed (written as 8 or 7 again);
  - the updater's rollback plan (safe-updates design §6.5, which records `"9": ["shaft_in_room"]`
    in `saves.reads`).

## 7. Drawing and interface (original art)
- **Shaft as a structural core:**
  - drawn on the transport layer, in front of the room's back wall and furniture and behind
    people at the landing;
  - concrete side frames with cut wall returns where the room's wall meets the core;
  - a slim landing vestibule (door surround, call panel, floor plate) on every floor;
  - its own lighting: landing lamp and indicator always lit, independent of P3.2 room lighting.
  - A faint vertical hatch on the frame distinguishes the core from room art at every zoom.
- **Rooms crossed by a shaft:**
  - furniture is laid out only in the free spans, generalising U3's `_free_spans` from lobbies to
    cafés, offices and flats;
  - desks, home places and café seats are re-laid in the free spans, in the same number;
  - the door and sign sit in the largest free run;
  - no person is ever drawn inside a shaft span unless they are in the car or crossing its doors.
- **Queues** keep today's rules: up on the left, down on the right, with the far badge for long
  queues. The 2-bay gap keeps neighbouring cores' first queue places apart.
- **Preview while dragging:**
  - every crossed room is outlined, with the line "Passes through: Café (B1) ×2, Office (floors
    1–9)… they stay open";
  - the room that would come closest to the usable-space limit is named: "Café (B1) keeps 4 of 6
    bays".
- **Refusal messages** name and outline the blocker:
  - "Too close to Lift (bays 57–59): keep 2 clear bays between lifts";
  - "Café (B1) would keep only 2 free bays; a café needs 3 together";
  - "Cannot pass through Stairs";
  - "Space is occupied by Lift".
- **Inspector:**
  - a room shows "A lift passes through here (bays 14–16) · 4 of 6 bays free", with a link to the
    shaft;
  - a shaft lists the rooms it passes through, as links (like U3's lobby links).
- **Help:** one new row, in the existing scrolling Help.

## 8. Effects on other plans
- **Safe updates design:**
  - `saves.reads` gains `"9": ["shaft_in_room"]`;
  - the rollback plan (§6.5 there) treats format 9 slots like format 8 slots going back to
    eaaffed;
  - the frozen eaaffed classifier and the real `b393040` reader both refuse format 9 (tested).
  - Adopting Shano's **test-profile** save is covered there (§10 addition).
- **Big Tower (0.4.0):**
  - the same shaft layer is how sky lobbies and express shafts cross existing floors;
  - option E (no-stop floors) is added there;
  - the gap rule and the usable-space rule carry over unchanged.

## 9. Tests (red first)

| Area | Cases |
|---|---|
| Overlap matrix | A shaft through a café, office or flat (each, centre and edges), a lobby (U3 unchanged), stairs (refused) and a shaft (refused); a room built over an existing shaft (both orders); a future type without the flag (refused). |
| Usable space | Each room type at exactly half, under half, and a free run of 2 versus 3; two shafts in a flat with and without the gap; **Shano's B1 bay 14 two-café case** passes with the right preview text. |
| Spacing | Gap 1 versus 2 versus 3 bays on a shared floor; no shared floor (allowed); extension into a too-close range refused; shortening and removal always allowed; redo refused after a conflicting build, with the history kept; `lift_min_gap_bays` limits validated; legacy close pairs loaded, kept, shortened, removed, extension refused, inspector note shown. |
| Rooms unchanged | Before and after a retrofit and its removal: every room's record, tenancy, occupants, spots and day-book figures identical; no evictions; the ledger identity holds; refund and cost exact. |
| Journeys | A retrofit built, extended, shortened and removed **at rush hour** on the dense fixture: no person lost; re-plans and abandoned trips counted; riders handled by the U2 paths; `verify()` clean every tick. |
| Determinism | The same actions at the same ticks give identical snapshots; save and load before and after a retrofit, then continuing a day, equal continuing directly. |
| Save | Format 9 only while a shaft crosses a non-lobby room, back to 8 or 7 after removal; `legacy_close_pairs` checksummed and validated (tampered list, fake pair, grown range refused); a file declaring 8 with a room crossing refused; `pre-9-K` copy made, verified, never overwritten, save refused if the copy fails; **real `b393040` and `eaaffed` executables refuse format 9 cleanly and leave the file untouched.** |
| Drawing | No person drawn inside a shaft span (except boarding); furniture only in free spans; the same number of desks, places and seats; day and night stills; core distinct at every zoom (screenshot check). |
| UI | Preview lists the crossed rooms; each refusal message and blocker outline; inspector links both ways; Help row fits (the Help test). |
| Acceptance (James) | Synthetic dense G–29/B3 fixture (§2): the B1 café case; an interior **G-to-29** shaft and a **B3-to-29** shaft; spacing rejection; extension of existing shafts; several lifts with routes at full rush-hour capacity; **before and after the same workload**: waits, longest wait and throughput, compared with §2's table; QA stills of the interior shaft by day and night, with queues; a short clip. |

The owner's day-110 copied save is **not a test fixture**. It is not uploaded or used. The
synthetic fixture stands in for it.

## 10. Implementation slices (after approval; each tests first, with James's QA)
- **U4a, core:**
  - overlap matrix, usable-space rule, gap rule with legacy pairs;
  - history and redo checks, simulation journeys;
  - format 9 save with validation, the `pre-9` copy, old-executable refusal tests.
- **U4b, presentation:**
  - core drawing, free-span room layouts, spot positions;
  - preview, messages, inspector links, Help.
- **U4c, acceptance:**
  - the dense-fixture before/after workload;
  - QA stills and clip, suite and CI, review comment.

## 11. Sequencing proposal [R6]
1. **Now:** James's re-review of the safe-updates design (revision 2) continues, unchanged.
2. **U4 (this proposal):** review, then U4a–U4c. This is the owner's priority, and the
   measurements show it is the biggest gain for his tower.
3. **T1, transport diagnostics and queue-aware lift choice** (a separate design, high priority,
   straight after U4):
   - diagnostics: per-lift load, queue by floor and direction, wait percentiles and distribution,
     full-car pass-bys, shown in the finance and inspector panels;
   - then a load-aware route-choice policy, proposed for review with determinism and save
     implications (routes are saved in the sim block);
   - and the diagnosis of the hours-long longest waits (finding 4).
   - T1 is separate from U4 so each change is measured on its own.
4. **Safe updates SU1–SU6**, then final integrated QA and the Beta 2 candidate, as already
   planned.

Shano keeps playing interim test builds through an isolated test profile. The safe-updates
design will adopt that profile's save explicitly (§8).

**Trade-off:** putting U4 and T1 before the updater means interim builds stay manual
(test-profile) for longer. The alternative is updater first, with U4 later, which leaves Shano's
tower congested for longer.

## 12. Decisions for Shano

| # | Decision | Recommendation |
|---|---|---|
| R1 | Lift-to-lift spacing | **2 clear bays** between shafts sharing a floor, configurable (0–8). |
| R2 | Lifts already closer than the new rule | **Grandfather them:** they stay, can be shortened or removed, but not extended closer. Nothing moved. |
| R3 | Rent and takings of a room crossed by a shaft | **Unchanged in Beta 2.** Revisit with satisfaction and noise in 0.3.0. |
| R4 | Retrofit price | **No surcharge:** a shaft costs the same through rooms as through empty space. |
| R5 | Rooms built over an existing shaft | **Allowed**, with the same rules, so both orders work as in U3. |
| R6 | Order | **U4, then T1** (diagnostics and queue-aware lifts), then the updater stages. |
| R7 | Usable space in a crossed room | At least **half the width free and a 3-bay free run**. |
| R8 | Stairs | Shafts **cannot** pass through stairs. |
