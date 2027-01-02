# U4: Lift retrofits through an occupied tower — design proposal

Created By Shane BlackbuRn

**Status:** design only, **revision 2**. It is for James's review and Shano's decisions. No code
has been written.

**Sources:**
- Shano's playtest of `b39304010d76` (8053243112), where the lift preview was refused at B1, bay 14
  ("Space is occupied by Café").
- The owner limits and telemetry in 8052797204, 8052829488 and 8052927803.
- James's review of revision 1 (8054051052).
- Shano's placement intent (8054141987).
- **Shano's approved spacing: 3 clear bays (8054231587)**, which supersedes 4 bays (8054172264).

What revision 2 changes is listed in §14. Decisions are marked **[Rn]** and collected in §12.

## 1. The problem and the owner's intent
- **The problem:** today a lift shaft may share cells only with a lobby (U3). Shano's tower has
  reached the old limits (64 bays, G–29, B1–B3, all built), so it has no column where a new lift
  can run from the lobby to the roof or into the basements without demolishing occupied rooms.
- **Shano's intent (8054141987):** "allowing elevators to be constructed anywhere within the
  tower, provided there is sufficient spacing between existing elevator shafts … the game should
  automatically validate elevator placement and indicate whether the chosen location is
  suitable."
- **How this design applies it:** rooms are **never** a reason to refuse a lift. Only genuinely
  necessary rules remain:
  - bounds and span, and support;
  - no overlap with stairs or another shaft;
  - the approved 3-bay separation.
- **Constraints carried over from the owner requirement:**
  - no demolition or eviction;
  - no loss of room identity, occupants, jobs or income accounting;
  - journeys and saves handled correctly;
  - the same rules on every action and in save validation;
  - original, distinct art.

## 2. Measurements: capacity versus routing (headless, synthetic tower)
**Evidence:** [transport-baseline](https://github.com/shanebl030-glitch/RBSB-Tower/tree/wip-screenshots/transport-baseline).
It holds the scripts, the experiment diff, raw logs and `SUMMARY.md`. `REPRO.md` gives the base SHA
`ea726c4` (game code identical to `b393040`), the engine, the commands, the fixture, the
determinism note (there is no external seed; the simulation is hash-deterministic and runs A and B
reproduced day for day), and `SHA256SUMS.txt`.

**Fixture:**
- 64 bays, G–29 and B1–B3;
- 9 lobbies, 54 offices, 80 flats and 27 basement cafés;
- 564 people, staged full occupancy;
- 4 days from day 1, 07:00, with no warm-up.

| Run | Total shafts | Routing | Avg wait (min) | Longest (h) | Avg trip (min) | Peak queue per lift (days 1–4) |
|---|---|---|---|---|---|---|
| A | 2 (edges) | today | 47.2–56.5 | 5.8–6.9 | 53.3–62.8 | L1 382, 445, 434, 478; L2 8–11 |
| B | 3 (+ side bay 60) | today | 45.3–57.5 | 5.7–7.0 | 52.7–63.4 | L3 **0** every day |
| C | 2 | queue penalty (probe) | 33.1–40.8 | 5.0–6.2 | 44.6–53.8 | |
| D | 3 | queue penalty (probe) | 31.2–37.8 | 4.9–6.0 | 42.6–51.4 | |
| E | 4 (+ interior 21, 39) | today | 12.4–15.2 | 3.0–3.6 | 16.2–19.3 | |
| F | 4 | queue penalty | 9.0–10.2 | 2.5–3.3 | 14.0–15.7 | |
| G | 6 (+ interior 12, 24, 36, 48) | today | 6.4–7.8 | 2.1–2.2 | 9.7–11.2 | edge L2 **0** |
| H | 6 | queue penalty | 4.8–5.7 | 1.1–1.4 | 8.3–9.6 | |

Corrections from revision 1:
- The A peaks are now quoted from `run-A.log`; revision 1 quoted run B's lift 1 by mistake.
- Total shafts include the interior ones. The script's `lifts=` line counts only edge and side
  shafts.
- B and D's side shaft at bay 60 is closer than the approved 3-bay gap, so it is a probe only.

**What the experiments are, and are not:**
- Runs C–H ran on a scratch copy with two **probes**:
  - boarding a lift costs its queue length × 60 s when a route is planned, with the route cache
    off;
  - shafts may share cells with any room. The tower's integrity check duly reports "A lift shaft
    shares a cell with something other than a lobby."
- All shafts are placed before the simulation starts, with counters restored. There is no live
  construction, cost, re-routing during edits or migration.
- **The probes prove none of U4's validity, costs, live re-routing or migration, and they are not
  the T1 policy.**
- 564 people is not Shano's 657. The figures are comparable in kind; **no particular improvement in
  his tower is promised**.
- Averages count completed trips only: people still waiting at the end of a day are missing, which
  biases the figures low. T1 fixes the measurement (§10).

**Findings:**
1. **Route choice is load-blind.** It uses a fixed 60 s lift estimate, and routes are cached per
   origin and destination. A lift added where today's rules allow carried nobody (B), and in G an
   edge lift sat idle.
2. **Interior lifts are the largest lever**: about 4× with two more, about 7× with four more,
   on this fixture.
3. **Queue-aware choice** adds roughly 25–40 % on this fixture.
4. **Waits longer than 1 h remain even with six shafts (H).** Starvation is diagnosed separately
   in T1 before any policy change.

## 3. Alternatives assessed

| Option | Assessment |
|---|---|
| **A. Independent shaft and landing layer over rooms** (recommended) | Rooms are never a veto. A shaft may cross a lobby, café, office or flat (and opted-in future types). Room records, occupants, tenancy and accounts are untouched; only the room's **drawing** is re-laid around the shaft. Builds on the existing two-layer model (`_cells`/`_shaft_cells`), the U3 entrance logic and the lobby `_free_spans` drawing. |
| B. Reserved core zones that reshape rooms | Changes room widths and positions, and therefore identity and spots. Rejected. |
| C. Room splitting | New ids and effective eviction. Rejected. |
| D. Automatic relocation or eviction | Forbidden. Rejected. |
| E. Pass-through shafts without landings in rooms | Rooms couldn't board. Kept for express lifts in 0.4.0 as "no stop" floors. |
| F. Side-margin lifts only | No space in a full plot, and finding 1 shows they sit idle with today's routing. |
| *Revision 1's R7 (half width plus a 3-bay run)* | **Withdrawn.** It vetoed placements because of rooms, which the owner's intent rules out. Revision 1 called it unrestricted placement; it was not. |

## 4. Rules

### 4.1 What a shaft may share cells with

| Base occupant | Shaft may share? | Why |
|---|---|---|
| Empty, lobby (U3) | yes | unchanged |
| Café, office, flat | **yes, with no room-size condition** | Rooms are re-drawn around it (§7); nothing about the room changes. |
| Future room types | opt-in flag `shaft_may_pass` in `game_rules.json` (default false) | Each new type decides, so a type that truly cannot host one (e.g. a future machine room) is explicit. |
| **Stairs** | **no** (R8, kept) | A flight occupies its 2 bays on 2 storeys. A shaft through it would hide the flight and cut its route. |
| **Another shaft** | **no** | Two cars can't share a well. |

**Both build orders work [R5].** A room may be built over or next to an existing shaft. The rules
are the same either way, so a room demolished next to a shaft can always be rebuilt.

### 4.2 Lift separation (R1, **approved by Shano: 3 clear bays**)
- **The rule:** at least **3 clear bays edge to edge** between two lift shafts on any floor they
  both span.
- **Configuration:** `lift_min_gap_bays` in `game_rules.json`, validated to 0–8, default **3**.
- **Capacity:** with 3-bay shafts, a 64-bay floor holds at most **11** parallel shafts
  (11 × 3 + 10 × 3 = 63). Wider plots in 0.4.0 scale the same way.
- **Shafts whose floor ranges don't overlap** (one in the basements, one above) have no gap
  requirement.
- **When it is checked:**
  - **build**: on every floor of the new shaft;
  - **extension**: on every added floor;
  - **shortening or removal**: never creates a violation, so always allowed;
  - **undo/redo**: replays use the same check. A redo that would conflict with something built
    since is refused with the reason, and the history entry is kept;
  - **save validation**: see §6.
- **Lifts already closer than this [R2]:** grandfathered; see §6.2 for the exact rules. Nothing is
  moved.

### 4.3 Placement feasibility and the one unavoidable exception
With rooms no longer vetoing, a full-height shaft is refused only by the bounds, the span, the
gap, stairs or another shaft. Here is a column sweep using exactly these rules, over the 62
possible left bays of a 3-bay shaft; it is design arithmetic, and the script and output are in the
evidence folder:

| Fixture (2 edge shafts at bays 0 and 57, rooms everywhere) | Legal B3–29 columns | Extra full-height shafts that fit |
|---|---|---|
| Dense, no stairs | 46 / 62 | up to 8 |
| Dense + one stacked stair column | 42 / 62 | up to 8 |
| Stair flights staggered every 2 storeys | 26 / 62 | up to 6 |
| A flight starting on **every** storey, staggered | **0 / 62** | **0** |

**Stairs are the only room-like blocker kept, and in a heavily staggered stair layout they can
leave no full-height column.** Usable alternatives (decision **R9**):
1. **Tallest legal span.** While dragging, the preview shows how far the shaft can go from the
   chosen start, stopping below the first blocked storey. Shano can build it and continue with
   another shaft from a free column, transferring at that floor.
2. **Nearest legal columns.** For the span being dragged, the preview marks the nearest legal left
   bays on either side, for example "Nearest columns that fit B3–29: bays 22 and 28". Clicking a
   marker moves the preview there.
3. **Move a stair flight (recommended as part of U4).** A new action moves one flight to another
   legal place on the same storeys, in a single undoable step.
   - People on that flight finish the flight first.
   - Routes re-plan.
   - The cost is a fixed fee, not a demolish-and-rebuild loss (the fee amount is a decision for
     Shano).
   - It is refused, with the reason, where the new place breaks the stairs' own rules.

   This turns "no column" into "move one or two flights".
4. **Allowing shafts through stairs (reversing R8)** is assessed but not recommended: a hidden
   flight and a route crossing a car well would confuse play.

Shano's own tower may or may not have staggered stairs. His preview will show it at once, and the
design never claims his requirement is met where the stairs leave no column. The B1 bay-14
two-café case is legal under these rules: no stairs or shaft there, and the gap is kept from the
lifts at bays 0 and 57.

### 4.4 Unchanged rules
- **Bounds and span:** at most 33 storeys, B3–29 at today's limits.
- **Support:**
  - a shaft above ground needs built bays beneath its bottom storey, from room or shaft cells;
  - a basement shaft hangs from built space;
  - a shaft spanning the ground floor is anchored.
- **Lobbies:** a connected lobby keeps an entrance of 2 adjacent free bays (U3-E). With 6-bay
  lobby sections and a 3-bay gap between shafts, this can no longer refuse a placement: a section
  keeps at least 3 free bays, so it always has a run of 2. It is kept as a safety check (and for a
  smaller gap setting).
- **L3:** a lobby is never demolished while a shaft stands in it.
- **Money:**
  - costs and refunds as today, with no retrofit surcharge [R4];
  - the ledger identity is unchanged.
- **Demolishing a room a shaft crosses is allowed.** The shaft stays. Demolishing or shortening
  the shaft leaves rooms exactly as they were.

## 5. Rooms, people and money
- **Room records never change:** id, type, bay, width, floor, tenancy, move-in date, rent,
  takings and upkeep [R3]. Nobody is evicted.
- **Spots (P3.1)** are logical and stay with their holders. Only their **drawn** positions are
  re-laid into the uncovered parts of the room (§7).
- **The arrival point inside a crossed room.**
  - Today people walk to the room's centre (`_room_point`). If a shaft covers the centre, the
    point moves to the centre of the nearest uncovered stretch, ties to the left. This is the
    same rule U3 uses for a lobby entrance.
  - Rooms not crossed keep exactly today's point, so towers without retrofits behave
    identically.
  - People already walking to a moved point re-plan, and the re-plan is counted.
- **Walking:** room cells under a shaft stay walkable, so a floor's corridor still connects. People
  cross in the foreground passage (§7).
- **Landings:** every storey a shaft spans has a landing, as today, so people board and alight
  inside cafés, offices and flats.
- **Live edits:**
  - **build or extend**: the network is rebuilt, people on the way re-plan (counted), and queues
    and cars of other lifts are untouched;
  - **shorten or remove with riders or queues**: the existing U2 live-transfer and removal paths
    apply; nobody is lost, and a trip with no way on is abandoned and counted, never silently
    dropped;
  - **no queue is silently cleared, and arrival demand never changes** because of an edit.

## 6. Saves (format 9), history and compatibility

### 6.1 Format 9
- **Written only while needed:** only while at least one shaft shares cells with a non-lobby room.
  Otherwise the format is 8 (a shaft in a lobby) or 7, exactly as today.
- **Contents:** no room fields change. The state gains `legacy_close_pairs`, which the checksum
  covers (§6.2).
- **Validation of a format 9 file:**
  - every shared cell is allowed by §4.1;
  - stairs and shafts never overlap;
  - every lobby keeps an entrance;
  - every shaft pair on a shared floor is either at least `lift_min_gap_bays` apart, or a valid
    listed pair within its recorded range;
  - arrival points are derived, not stored.
- **A file declaring 8 or older** keeps its format through validation (as in U3). Any shaft in a
  non-lobby room is refused, even with a recomputed checksum.
- **The pre-9 copy:** before the first format 9 save of a slot, the current file is copied to
  `slot_N.pre-9-K.rbsbsave`, read back and compared byte for byte. If that fails, the save is
  refused. This is the generalised U3 rule, shared with the safe-updates design §6.4.
- **Going back down:** removing the last crossing makes the next save 8 or 7 again. The same copy
  rule applies whenever a slot's format would go up again; a later 8 → 9 adds a new numbered copy.
  **Old timelines are never overwritten.**

### 6.2 Grandfathered close pairs: exact rules
- **Shape:** each entry is `[a, b, first, last]`, where `a < b` are shaft ids (canonical order) and
  `first ≤ last` is the shared floor range at which the pair was found closer than the gap.
  There are no duplicates, and entries are sorted by `(a, b)`.
- **Validation:** both ids must be existing shafts; the pair must genuinely be closer than the
  gap; the floors must lie within the plot; and the pair's **current** shared range must lie
  inside `[first, last]`. A malformed, duplicated, contradictory or unnecessary entry rejects the
  file.
- **Created only when an older save is loaded.** Normal construction **never** creates a new
  entry: a build or extension that would make a new close pair is refused.
- **Shrinks when shortened.** After any change, each entry's range is reduced to the pair's
  current shared range. An entry is **pruned** when the pair no longer shares a floor or is no
  longer close, for example after a removal.
- **Never grows by construction.** The single exception is **undo and redo within a session**:
  the history entry carries the pair's previous range, so undoing a shortening restores exactly
  the earlier layout and range, and redo re-applies it. History is not saved, so after a reload
  the shrunk range is final.
- **Format 7 and 8 files** don't store the list. It is recomputed on load, and it can only shrink
  in play. If such a file is tampered to bring shafts closer, those pairs are simply
  grandfathered again on load. That is a layout older builds could make anyway, so nothing is
  gained.

### 6.3 Old builds
- `b39304010d76` (Shano's current test build) reads formats up to 8, and `eaaffed7d29f` up to 7.
  Both refuse format 9 cleanly with "made by a newer version", leaving the file untouched. This is
  **tested with the real executables**, as in U3c.
- To go back to an older build:
  - restore the `pre-9` copy;
  - or remove the crossings and save, which writes 8 or 7;
  - or use the updater's rollback plan (safe-updates §6.5, with `saves.reads` `"9":
    ["shaft_in_room"]`).

## 7. Drawing: an independent transport layer, coherent with walking
- **The core:**
  - drawn as a structural core: concrete side frames, cut wall returns where the room wall meets
    it, and a faint vertical hatch;
  - a landing vestibule on every storey: door surround, call panel and floor plate;
  - its own lighting, always lit, independent of P3.2 room lighting;
  - distinct from room art at every zoom; tested with screenshot checks at the near, mid and far
    zoom levels.
- **Layer order, back to front:**
  1. room back wall and furniture (only in uncovered stretches);
  2. the core frame and the car well (the car visible behind the doors);
  3. the **foreground passage**: a slim floor plate across the core's full width at floor level,
     drawn in front of the frame;
  4. people.

  A person walking across a floor passes **in front of** the core on that plate. They never clip
  into the moving car, never disappear, and never jump. Boarding and alighting people use the
  existing door-crossing painter.
- **Re-laid room interiors:**
  - **Every room's furniture is laid out over its uncovered stretches**, generalising U3's lobby
    `_free_spans`.
  - Desks, home places and café seats keep **their number**. They are distributed over the
    stretches in proportion to width, at their normal size where they fit.
  - **Where a stretch is narrow** (the narrowest possible is 1 bay, 32 px, for example a 6-bay café
    with a centred shaft leaves 1 + 2 bays), items there are drawn **compact**: a narrower desk or
    stool variant, at no less than 70 % scale.
  - If a stretch is too narrow even for compact items, it holds a plant or service niche and no
    spots; its spots move to the other stretches.
  - Rooms crossed by a shaft may therefore look **more crowded**. That is honest: the room
    keeps all its places in less drawn floor space.
- **The door and sign** sit in the largest uncovered stretch, at the arrival point (§5).
- **Queues** keep today's rules: up on the left, down on the right, 34 px from the doors, 11 px per
  place.
  - Between two cores 3 bays apart (192 px between centres), the up queue of one and the down
    queue of the other meet after about 11 places each.
  - Each queue is therefore **capped to its half of the space between cores** (or to the room or
    lobby edge). Anyone beyond the cap joins a "+N" count at the end of that line, like today's
    far badge.
  - Queues of neighbouring cores, including grandfathered close pairs, **never draw over each
    other** at any zoom.
- **Preview** (green = legal, red = refused):
  - the span, its cost and its legal range: "B3–29 · $… · can reach B3–29";
  - the rooms passed through, outlined: "Passes through: Café (B1) ×2, Office (1–9) … they stay
    open";
  - refusals name the blocker and outline it, with what is needed:
    - "Too close to Lift (bays 57–59) on floors 3–29: needs 3 clear bays, has 1";
    - "Stairs on floor 12, bays 30–31";
    - "Space is occupied by Lift";
  - the nearest legal columns and the tallest legal span (§4.3).

  This applies to both a new drag and a handle extension.
- **Inspector:**
  - a room shows "A lift passes through (bays 14–16)", with a link;
  - a shaft lists the rooms it crosses and any grandfathered close neighbour ("closer than the
    3-bay spacing; built before the rule");
  - links work both ways.
- **Help:** one new row, inside the existing scrolling Help (its fit test covers it).

## 8. Effects on other plans
- **Safe updates:**
  - `saves.reads` gains `"9": ["shaft_in_room"]`;
  - the rollback plan treats format 9 like format 8 for older targets;
  - the test-profile save adoption is already in that design (§10).
- **Big Tower (0.4.0):**
  - the same layer carries express shafts and sky lobbies;
  - option E adds "no stop" storeys;
  - the gap and stair rules carry over;
  - the 11-shaft maximum per 64 bays grows with plot width.

## 9. Tests (red first; U4 rules only, no probe code)

| Area | Cases |
|---|---|
| Overlap | A shaft through a café, office or flat at **every** offset, including centred splits such as 1 + 2 in a café; through a lobby (U3 unchanged); stairs refused; a shaft refused; a future type without the flag refused; both build orders. |
| Spacing (R1 = 3) | **2 clear bays refused; 3 and 4 accepted**; floor ranges that don't overlap (allowed); extension into a too-close shared range refused; shortening and removal always allowed; undo/redo, including a redo refused after a conflicting build; `lift_min_gap_bays` bounds; an 11-shaft floor (63 bays) accepted and a 12th refused. |
| Close pairs | Migration from 7 → in-memory → saved as 9, and 8 → 9; canonical order and deduplication; shrink, prune on removal, no regrowth except undo/redo, final after reload; a new crossing next to a close pair; malformed, duplicate, contradictory or unnecessary entries refused; the inspector note. |
| Feasibility | The column sweep repeated **with the real rules in the game**: dense, stacked-stairs, staggered and every-storey-staggered fixtures give exactly §4.3's counts. **The B1 bay-14 two-café case**, a continuous **G→29** and a **B3→29** interior shaft, built by drag **and** by extension, in both build orders; the tallest-span and nearest-column preview; moving a stair flight. |
| Live edits on the dense fixture **at rush hour** | Live build, extend, shorten and demolish through the real construction path, with costs paid. After each: **no room lost or changed**, no occupant or tenancy change, no orphaned support, every room still reachable, entered rooms accessible, exact ledger identity and cost/refund amounts, no person lost, queues intact, re-plans and abandonments counted, `verify()` clean every tick. |
| Determinism and continuation | The same actions at the same ticks give identical snapshots. Save and load before and after a retrofit, then continue a day: identical to continuing directly. |
| Saves | Format 9 only while a crossing exists, back to 8 or 7 after removal; the `pre-9` copy on every up-transition, verified, never overwritten, save refused if it fails; tampered files refused (declared 8 with a crossing, or a bad list); **real `b393040` and `eaaffed` executables refuse format 9** and leave the file untouched. |
| Walking and drawing | People walk both ways across one core, two cores 3 bays apart and a grandfathered close pair, at near, mid and far zoom: always in front of the core, no frame-to-frame jump beyond walking speed, never inside a car span unless boarding. Opposite queues between neighbouring cores never overlap. Furniture lies only in uncovered stretches, with the same counts, compact variants at no less than 70 %. Entrances and arrival points correct after extension and removal. |
| UI | Green/red preview with cost, legal span, rooms passed through, blocker with floor and needed clearance, nearest columns; inspector links; the Help row fits. |

**Acceptance (James):**
- dense G–29/B3 fixtures, including the staggered stair variant;
- several lifts with routes at full rush-hour capacity;
- **the same workload before and after the retrofit**, measured with the T1-grade protocol where
  available (§10), otherwise clearly labelled completed-trip figures;
- WIP stills at U4b; day and night rush footage at U4c.

**The owner's day-110 copy is not a test fixture.** It is never uploaded and never used without
his explicit permission.

## 10. Measurement protocol and T1 gates
Every before/after comparison, both U4's and T1's, uses:
- the same fixture and starting state, the same demand (no change to arrivals or departures),
  the same horizon and the same warm-up (1 day discarded);
- several fixture variants, because there is no RNG seed to vary.

It reports:
- departures, arrivals, and completed **and still-pending** trips at the horizon;
- **ages of people still waiting**, sampled every minute, so the figures don't only count
  completed trips;
- wait percentiles (p50, p90, p99, max) by floor and direction;
- abandoned and re-planned trips;
- **full-car pass-bys**;
- throughput per lift per hour.

No old queue is silently dropped.

The harness becomes committed test tooling in U4c, after review.

T1 (separate design, after U4) must provide:
- **Deterministic, bounded, cost-aware lift choice:**
  - queue and load terms bounded;
  - ties broken by stable id;
  - the route cache invalidated on change, not removed;
  - no oscillation (hysteresis, re-plan only at defined points);
  - no starvation (waiting age raises priority);
  - save continuation exact.
- **Diagnosis of the waits longer than 1 h** before any dispatch change.
- **Real CPU and frame-time comparisons at 1×, 3× and 10×**, on the dense fixture and larger,
  measured here and on Shano's hardware (he has thermal concerns).
- U4 and T1 are measured separately, so each gain can be attributed.

## 11. Slices and order
- **U4a, core:** overlap layer, gap rule and close pairs, arrival points, stair-flight move
  (if R9 is approved), history, live-edit journeys, format 9 with old-executable tests.
- **U4b, drawing:** core layer, foreground passage, re-laid interiors, queue caps, preview and
  inspector, Help, **WIP stills**.
- **U4c, acceptance:** the measurement harness, before/after on fixed workloads, **day and night
  rush footage**, suite, CI and the review comment.

**Order (R6; James supports it):**
1. U4.
2. T1.
3. Safe-update stages SU1–SU6.
4. Final QA and the candidate.

Meanwhile Shano can try interim builds only as isolated test-profile candidates, each with his
approval and with verified migration. James's review of the safe-updates design stays open.

## 12. Decisions

| # | Decision | Status / recommendation |
|---|---|---|
| R1 | Lift separation | **Approved by Shano: 3 clear bays edge to edge on shared floors** (configurable, default 3). |
| R2 | Lifts already closer | Grandfather them (§6.2): kept, can shrink or be removed, never grow closer; nothing moved. |
| R3 | Rent and takings of crossed rooms | Unchanged in Beta 2; revisit with satisfaction in 0.3.0. |
| R4 | Retrofit price | No surcharge. |
| R5 | Rooms built over existing shafts | Allowed (both orders). |
| R6 | Order | U4, then T1, then the safe-update stages. |
| R7 | Room-size condition | **Withdrawn.** Rooms never veto; interiors are re-laid instead (§7). |
| R8 | Shafts through stairs | Not allowed (kept). |
| R9 | When stairs leave no column | Add **"Move stair flight"** to U4, plus the tallest-span and nearest-column preview. The flight-move fee is for Shano to set. |

## 13. Owner-save protection
- Shano's original save and his day-110 copy are never test targets, never uploaded and never
  modified.
- Every test uses synthetic fixtures. A private copy is used only if he explicitly supplies one,
  and it stays out of the repository and the evidence branch.

## 14. Revision 2 changes (8054051052, 8054141987, 8054231587)
- **R1 set to Shano's approved 3 clear bays** throughout: rules, configuration default, preview
  text and tests (2 refused; 3 and 4 accepted; 11 shafts per 64 bays). This supersedes the 4-bay
  instruction.
- **R7 withdrawn.** Rooms never veto, interiors are re-laid (§7), and the column sweep, the stairs
  exception and its alternatives are covered (§4.3, R9).
- **Evidence corrections:**
  - A peaks quoted from `run-A.log`;
  - total shafts per run;
  - a reproducibility record (`REPRO.md`) with base SHA, engine, commands, fixture, determinism
    and checksums;
  - probe limits stated;
  - no promised improvement for Shano's 657-person tower.
- **Walking and rendering coherence:** a foreground passage in front of the core, a re-pointed
  arrival point in crossed rooms, capped queues between cores, and walking and drawing tests.
- **Save and history invariants** (§6.2): canonical, deduplicated, validated, shrink and prune,
  no new exceptions, undo/redo only, `pre-9` copy on every up-transition, live-edit assertions.
- **Measurement protocol and T1 gates** (§10): fixed demand, warm-up, pending trips and waiting
  ages, percentiles, pass-bys, throughput; a bounded deterministic policy without
  oscillation or starvation; CPU and frame time at 1×, 3× and 10×; U4 and T1 kept separate.

## 15. Approval and implementation contract (James 8054551219; Shano "I approve", 8054674565)

**Approved for development, not release:**
- R1 = 3 clear bays;
- R2 grandfather;
- R3 rent and takings unchanged;
- R4 no surcharge;
- R5 both build orders;
- R6 U4, then T1, then the updater;
- R7 withdrawn;
- R8 no shafts through stairs;
- R9 stair-flight move and the preview alternatives, with a **$4,000** in-game fee.

Core lift work comes first. The stair move is a separately tested sub-slice (**U4d**).

How James's acceptance clarifications are resolved:

1. **A room wholly covered by grandfathered close shafts.**
   - This can arise only from a **new room placement** over two grandfathered shafts with no gap
     between them. With the 3-bay rule, any room of 6 or more bays keeps at least 3 uncovered
     bays. No older save can contain a covered room either: U3 allowed shafts only in lobbies,
     and the entrance rule kept them open.
   - So the only refusal is for that new placement: "No floor space left: Lift (bays 0–2) and
     Lift (bays 3–5) cover all of it." No existing room is ever removed, hidden or changed.
   - **One rule for the arrival point, door and sign:** the room's centre when uncovered;
     otherwise the middle of the uncovered stretch **nearest the centre** (ties to the left). The
     simulation and the drawing use the same function.
   - Furniture that cannot fit at 70 % in a stretch is not squeezed or overlapped. Its places
     move to the other stretches, and that stretch shows a plant or service niche. If the whole
     room's stretches cannot seat every place at 70 %, the room uses a documented compact layout
     (standing places for café guests; a bench row for office desks). It is shown in U4b
     screenshots, and spots are never omitted.
2. **Stair-flight move (U4d).**
   - **Atomic and only when the flight is clear.** If anyone is on the flight, or about to use
     it (mid-leg), the move is refused with the count and "try again when it is clear". While
     paused, nobody moves, so it stays refused. There is no deferred operation.
   - The preview shows the exact conflicts: stairs or shaft overlap, support, bounds, and the
     rooms that would become unreachable.
   - **Reachability compared with before the move:** no room reachable before may become
     unreachable. Rooms already unreachable are not required to become reachable.
   - The $4,000 is charged once, on success; nothing is charged on refusal or cancel. Undo
     reverses the layout and the fee exactly; redo re-applies both.
   - A fully staggered tower may need several moves; no particular number is promised. Tests
     cover multi-flight conflicts.
3. **A future change of the gap setting.**
   - A format 9 save stores the `lift_gap_bays` in force when it was written. On load, the
     layout is validated against **that** gap and the stored close pairs.
   - If the current rules use a different gap, an explicit migration step grandfathers the pairs
     that were legal under the stored gap but are closer than the new one. That step is recorded
     and tested. A valid format 9 save is never rejected merely because the policy changed.
   - This build keeps 3, and the value is not player-editable.
   - Verification: the real old executables refuse format 9, and progress continues on an
     isolated copied test profile.

**Save copies:**
- Before the first format 9 save of a slot holding format 8 or older, the game keeps a verified
  `slot_N.pre-9-K.rbsbsave` copy.
- The U3 `slot_N.v7-K` copy stays exactly as specified: it is made for a 7-or-older to 8
  transition.
- A 7 → 9 transition makes the `pre-9` copy, which holds the format 7 file.

## 16. U4c results (work in progress; for James's review)

### 16.1 Before and after on the same workload
**Protocol (§10):**
- Fixtures from `tools/transport_fixtures.gd`: "dense" is the transport-baseline tower (§2).
  "dense-stairs" adds a staggered stair chain from B3 to floor 29 (a flight from every storey,
  alternating bays 51–52 and 53–54). Its right lift moves to bays 55–57, leaving 8 lobbies and
  24 cafés.
- 564 people staged at day 1, 07:00. Day 1 is a discarded warm-up; days 2–4 are measured by
  `tools/transport_measure.gd`. Demand is identical in every run (hash-deterministic; no seed).
- Retrofit shafts B3–29 at bays 21 and 39 (2 interior) or 12, 24, 36 and 48 (4 interior) are
  built through `ConstructionHistory`, costs paid. They are built either before the first tick
  or live at 08:15 on day 1, in the morning rush.
- After every shaft and at the end of each day the runner checks that:
  - every original room exists unchanged;
  - no tenancy changed;
  - the ledger balances;
  - `verify_integrity()` is clean.

  All ten runs are clean.

Command, one run:

```bash
godot --headless --path . --script res://tools/measure_retrofit.gd -- --variant=dense --plan=2 --when=live --days=4 --out=DIR
```

| Fixture | Shafts | Retrofit | Boardings | Wait p50 / p90 / p99 / max (s) | Still waiting p50 / p90 / max (s) | Completed | Pending at end | Abandoned | Full-car pass-bys | Income/day | Checks |
|---|---|---|---|---|---|---|---|---|---|---|---|
| dense | 2 | none | 9553 | 429 / 9771 / 21445 / 24680 | 4292 / 13876 / 24650 | 9537 | 126 | 0 | 555 | $514,400 | clean |
| dense | 4 | 2 interior, before day 1 | 9673 | 202 / 2475 / 9130 / 12905 | 1104 / 5504 / 12896 | 9673 | 0 | 0 | 250 | $514,400 | clean |
| dense | 4 | 2 interior, live 08:15 day 1 | 9673 | 202 / 2475 / 9130 / 12905 | 1104 / 5505 / 12896 | 9673 | 0 | 0 | 250 | $514,400 | clean |
| dense | 6 | 4 interior, before day 1 | 9673 | 140 / 1172 / 4876 / 8270 | 504 / 2705 / 8253 | 9673 | 0 | 0 | 137 | $514,400 | clean |
| dense | 6 | 4 interior, live 08:15 day 1 | 9673 | 140 / 1172 / 4876 / 8270 | 504 / 2705 / 8253 | 9673 | 0 | 0 | 137 | $514,400 | clean |
| dense-stairs | 2 | none | 6096 | 500 / 4808 / 11799 / 15118 | 1758 / 6215 / 15075 | 8952 | 0 | 0 | 237 | $510,800 | clean |
| dense-stairs | 4 | 2 interior, before day 1 | 8677 | 242 / 2462 / 9130 / 12420 | 1069 / 5387 / 12361 | 8953 | 0 | 0 | 261 | $510,800 | clean |
| dense-stairs | 4 | 2 interior, live 08:15 day 1 | 8677 | 242 / 2462 / 9130 / 12420 | 1069 / 5388 / 12361 | 8953 | 0 | 0 | 261 | $510,800 | clean |
| dense-stairs | 6 | 4 interior, before day 1 | 8957 | 141 / 1198 / 5357 / 9032 | 518 / 2854 / 9026 | 8957 | 0 | 0 | 134 | $510,800 | clean |
| dense-stairs | 6 | 4 interior, live 08:15 day 1 | 8957 | 141 / 1198 / 5357 / 9032 | 518 / 2854 / 9026 | 8957 | 0 | 0 | 134 | $510,800 | clean |


**Reading the table:**
- **Waits fall sharply with interior shafts.** On "dense", the 90th-percentile lift wait drops
  from 2 h 43 min to 41 min with 2 interior shafts, and to 20 min with 4. The median age of people
  still waiting drops from 72 min to 18 min and 8 min.
- **With the two edge lifts alone, 126 trips are still pending at the end of day 4.** With
  retrofits there are none.
- **Income is unchanged by every retrofit (R3).** The stairs variant earns $3,600 a day less only
  because it has 3 fewer cafés.
- **Built live at the rush or before the run, the measured days are almost identical.** One
  still-waiting percentile differs by 1 s. The simulation does not converge byte for byte, since
  live construction changes day 1, but the measured transport outcome is the same.
- **Waits over an hour remain even with 6 shafts** (maximum 2 h 18 min). This matches §2
  finding 4 and stays for T1's diagnosis. Route choice is still load-blind; the stairs variant
  shows it. With 2 lifts, many trips use the stairs (6,096 boardings for 8,952 trips). With more
  lifts, people switch to them.
- These are synthetic fixtures, not Shano's 657-person tower. No particular gain in his tower is
  promised.

### 16.2 Live edits, determinism, continuation and zoom
- `test_u4_live_edits` (dense and dense-stairs, at 08:15). Through the real construction path, a
  shaft is built (G–9, through the lobby and 9 offices), extended to B3–29, shortened to G–20
  and demolished. After each step:
  - the exact price, the per-floor price, the 50 % refund or the demolition refund;
  - no room lost or changed;
  - no tenancy changed;
  - no resident or member of staff lost or added;
  - the ledger balanced and the integrity check clean;
  - `TowerSim.verify()` clean on every one of the next 1,200 ticks.
- The same actions at the same ticks give identical snapshots for 8 hours and identical save files.
- Saving before the retrofit, loading, retrofitting and carrying on 6 h matches carrying on
  directly. So does saving after it (format 9), loading and carrying on to the end of day 2.
- `test_zoom_neutral` continues the same save drawn at zoom 0.25, 1.0 and 3.0. Each run ends
  byte-identical to the same ticks run headless. A planted fault (a tick inside the far-zoom
  painter) makes it fail.

### 16.3 Saves: old executables, rollback and an isolated test profile
**Old builds:** the `.pck` files were rebuilt from clean worktrees and run on the same Godot 4.7.2
engine with `--main-pack`:
- `b393040` (Shano's current test build; reads ≤ 8);
- `eaaffed` (reads ≤ 7).

| Save (written by the U4 build) | U4 build | b393040 | eaaffed |
|---|---|---|---|
| D: shaft through an office, format 9 | loads | refused, "made by a newer version… (save format 9; this version supports up to 8)", file untouched | refused (…up to 7), file untouched |
| E: that shaft removed again, format 7 | loads | loads; state, snapshot and +600-tick hashes identical to the U4 build | loads, identical |
| F: plain tower, format 7 | loads | loads, identical | loads, identical |
| G: shaft only in a lobby, format 8 | loads | loads, identical | refused (…up to 7), file untouched |

**Isolated test profile journey** (a scratch save folder, never a player's):
1. b393040 writes slot 1 (format 8).
2. The U4 build loads it, carries on, builds a shaft through the offices and saves. The slot
   becomes format 9, and the store keeps `slot_1.pre-9-1.rbsbsave`.
3. b393040 refuses the format 9 slot and leaves it untouched.
4. **Rollback:** the `pre-9` copy is byte-identical to what b393040 wrote in step 1, and b393040
   loads it with the same state hash.
5. **Or:** the U4 build removes the crossing and saves (format 8 again), and b393040 loads that.

### 16.4 Footage and stills
- QA scenario `u4-movie` (exported build, `--write-movie`, 30 fps) records seven segments: the
  morning rush with a capped queue and "+1", offices around a core, flats and narrow cafés, the
  evening rush, dusk, night, and 02:00. It is a software renderer on a synthetic tower.
- In this tower the evening rush never fills a queue to its cap. The clip says so rather than
  staging one.

**Not yet done:**
- the owner-hardware zoom run (`tools/zoom_compare.sh`);
- T1.

## 17. U4d results: moving a stair flight (work in progress; for James's review)

### 17.1 What the player does
Select a flight, press **Move this flight ($4,000)** in the inspector, then move the pointer
along the same two floors. The preview is green with the fee and the balance after, or red with
every conflict at once (overlap with names, unsupported bays, rooms resting on the old place,
rooms that would be cut off, and the number of people on or crossing the flight). A click on a
green place moves it; a click on a red place keeps the move open and charges nothing. Esc, a
right click or choosing another tool cancels ("Nothing was charged."). The Help table has a row.

### 17.2 Rules as built
- **One charge, on success only.** `stair_move_fee` is in `data/game_rules.json` (4,000).
  One history entry; undo refunds exactly that amount and puts the flight back; redo charges it
  again. The flight keeps its id and storeys.
- **Reachability compared with now.** `TowerState.cut_off_by()` works on a copy of the layout
  and compares the transport network's reachable segments before and after, using each room's
  arrival point. Rooms already unreachable never block a move.
- **The flight must be clear.** Counted by the simulation (`people_on_flight`): people on the
  stairs leg, plus people walking or waiting on a floor the flight spans inside its bays. While
  paused nobody moves, so it stays refused. Undo and redo are guarded the same way. There is no
  deferred move.
- **Support.** The new place must stand on built bays, and nothing may rest on the old place
  (a room or another flight above).

### 17.3 Bug found and fixed on the way
Moving a flight showed that **riders kept their old post-ride route after any layout change**:
a person already in a lift car still planned to walk over the old stairs after getting out, and
a save made at that moment failed to load ("route walks where there is no floor"). The same
stale route can come from any change that removes floor a rider planned to walk on, such as
demolishing stairs. That is inferred from the code, not separately tested. The simulation now cuts such a
rider's route at the ride so they re-plan when they get out, and `verify()` checks routes the
same way loading does. Test: `test_u4d_flight_live::test_a_rider_heading_for_the_moved_flight_replans_and_the_save_loads`
(red before the fix).

### 17.4 Tests
- `tests/unit/test_u4d_stair_move.gd`: 15 tests. They cover the fee, refusals that change
  nothing, cut-off naming, all conflicts together, support, insufficient funds, exact
  undo/redo, a refused undo, a staggered multi-flight column, and a save round trip.
- `tests/unit/test_u4d_flight_live.gd`: 6 tests. They cover the people count, busy refusal
  while running and paused, a move mid-rush with `verify()` every tick for 2,400 ticks
  (nobody lost, nobody abandoned), guarded undo/redo, determinism, save and load continuation,
  and the rider fix.
- `tests/integration/test_u4d_ui.gd`: 6 tests with the real controller and HUD. They cover the
  inspector button, green and red previews, click, refused click, cancel paths, a flight in use,
  and Help.
- Speed: on the 200-room `dense-stairs` fixture one reachability check takes about 15 ms
  (software, container CPU). The preview caches it per bay and per layout revision.

### 17.5 Evidence
QA scenario `u4d-move` (exported build, real pointer): a shaft blocked by two staggered flights;
the inspector; red previews (offices in the way, would cut off four offices, one person on the
flight); green with the fee; the move; the second flight moved; the shaft built in the freed
column; people using the moved flight at 1×, with `verify()` clean.

### 17.6 Known limitations
- **A fully stacked stair column cannot be moved by this tool, in either order.** The lower
  flight holds up the one above, and moving the upper one first leaves it unsupported. Staggered
  flights (as in the evidence) can be moved one at a time. Freeing a stacked column still means
  demolishing and rebuilding.
- A move is only along the same floors; changing a flight's floors is still demolish and rebuild.
- Route choice is still load-blind (T1). After a move people re-plan by distance, so a moved
  flight may get busier or quieter than expected.
- Evidence uses the software renderer on a synthetic tower; it is not a GPU measurement.

