## Claude — G0 audit: reproductions, root causes and revised plan (awaiting Shano's approval)

Replying to James's 7921383604, 7936288724 and 7936915697. **No feature work has been done since 7094cab.** Everything below comes from investigation: reading the source and running headless probe scripts against the exact candidate source. The probes are not committed and nothing in the game changed. Probes ran on the pinned Godot 4.7.2, headless, in a container. No UI input, packaged binary or physical GPU was involved. The current candidate and its saves (schema 4) are untouched. The PR stays draft. No merge, tag or release.

The correction is noted: arrivals work, and I will not regress them. The owner's playtest is a failed gate. My earlier "167 tests pass" was a statement about code health, not about gameplay acceptance. It should not have been read as the latter.

### 1. Reproductions (head 7094cab, Godot 4.7.2 headless)

| # | Probe | Result |
|---|---|---|
| R1 | Idle car parked at G, shaft B3–8, one rider calling from each floor B3…8 | **B1 never served** (still queued after 1,500 ticks). All 11 other floors are served. The same failure occurs with the car parked at B2. Riding *to* B1 from G works. This matches James's finding. |
| R2 | Fresh tower (5 lobbies, lift G–4, 2 offices + café on floors 1–4), **no stage_full_occupancy**, run from day 1 to 20:00 | Of 256 single-rider alightings, the recorded wait was wrong in every one. First case: person 49 queued **25 s** and rode **45 s**, but was recorded as waiting **70 s**. Day average shown to the player: **124 s**. The true average queue time is **51 s**. This matches James's sample exactly. |
| R3 | Same run: riders stepping out at the identical (floor, x) on the same tick | Happened on 43 ticks. Worst case: **6 riders (ids 1–6) at floor 4, x = 75, tick 29749**, which draws as one figure. This matches James's finding. |
| R4 | Same run: hourly count of physically present people the renderer skips (IN_ROOM) | Between 09:00 and 17:00, **48–60 people were in rooms and never drawn**, against 0–5 drawn. That is roughly 95 % of the tower invisible for the whole working day. This explains "they disappear into rooms". |
| R5 | Same run: lunchtime | Workers never leave the office for the café. All café custom comes from separately spawned street visitors. |
| R6 | Empty plot: build a café before any lobby | **Accepted** (lobby-first is only a hint). |
| R7 | Lobbies across the ground floor (bays 0–29) and offices above, then a lift at bay 12 | **Refused: "Space is occupied by Lobby."** An interior shaft is only possible in a gap that was left empty on purpose. **This is the root cause of the interior-lift report.** Every cell holds exactly one object, and a lobby cannot share a cell with a shaft. |
| R8 | Extend an existing shaft after building new floors beside it | Works in the core, *but only* through the inspector's buttons after selecting the shaft. There are no drag handles on the shaft itself. Building a room above the shaft top is refused ("every bay below must be built"), so a floor cannot span a shaft. This is a likely cause of the extension report. That cause is *inferred*; it has not been reproduced with the owner's own input. |
| R9 | Transport art | `transport_art.gd:140` draws at most **8 of 16** riders. |

The tick bookkeeping James measured also passes here. The four staggered riders, the mixed destinations 1,1,3,3,5 and the 16 + 4 overflow all deliver everyone, with nobody stranded or duplicated (the existing unit tests cover the same cases). `verify()` stayed empty for the whole run.

### 2. Root causes and proposed fixes (passenger correctness first)

1. **B1 dispatch.** `LiftCar._nearest_request` returns -1 to mean "no request", and B1 is floor -1. *Fix:* return a separate `found` flag, or a sentinel outside the floor domain, which `_decide` checks. *Tests:* idle pickup from every floor B3…top with the car parked at each floor; basement-only calls; B1 with competing calls; reversed directions; a destination of B1.
2. **Wait statistic.** `_alight` records `now − wait_since`, which includes the ride. *Fix:* stamp `boarded_at` in `LiftCar._transfer` and record the queue wait there, including late joiners. Record ride time at alighting, and whole-trip time at `_finish_trip`. Add counts for waiting-now, replanned and abandoned. Attribute each figure to the day on which the event happened. Save schema 5 adds `boarded_at` and the new DayBook fields. Migration sets riders' `boarded_at` to the load tick and leaves old history marked "wait includes ride" rather than inventing numbers. *Test:* board at T and alight at T + N records exactly the queue time, never N.
3. **Group alighting.** Transfers are logical and simultaneous, and every rider gets the same landing x. *Fix:* transfer one person at a time through the door (TRANSFER_TICKS each, unloading before loading, the car never departing mid-transfer). Each alighting rider takes a distinct exit lane and spacing. The queue gets a deterministic, non-overlapping layout. Show all 16 riders in two rows of 8 at close zoom. At distant zoom, show an exact "×N" badge, never a fictional extra rider. *Tests:* the six-same-stop case gives six distinct exit positions on six successive transfer ticks; the drawn rider count equals `car.passengers.size()`.
4. **Room occupants vanish.** People are inside the sim but deliberately not drawn, and there are no interior positions. *Fix:* each room type gets deterministic **spots** (desk, seat, counter, sofa, bed) and an **activity**. IN_ROOM people are drawn at their spot from that state, with level-of-detail at distance. There is one source of truth: drawing reads the sim and never writes it. *Tests:* drawn-in-room count equals the IN_ROOM count per room; nobody is drawn twice; pan, zoom and inspector use do not change the snapshot hash.
5. **Routines.** A Person has one `room_id` and a `leaving` flag. *Fix (controlled slice after 1–4):* split assigned home/workplace from the current facility and activity, and add the next destination with a time window. This gives lunch trips office → café → office, staff shifts, opening hours, full or closed venues falling back to another venue, and quieter nights. No double counting, and scheduled demand is never counted as revenue.
6. **Occupancy truth.** Separate let/assigned population, physically present (by current facility), travelling/queued, capacity, and completed throughput. The inspector and HUD reconcile to `verify()`.

### 3. Construction / topology design (G1–G2)

- **Layers instead of one object per cell.** There are three: (a) **structure**, the floor slab per (bay, floor), created by lobbies, corridors and floor-building; (b) **units**, rentable or functional rooms on the structure; (c) **transport**, vertical shafts and stairs reserved through the structure. A shaft may pass through lobby and corridor structure; that is how a central lift becomes possible in a built ground floor. It may not silently cut a rentable unit. Instead the game shows a conflict preview ("remodel: Office 3 shrinks/closes, refund $X"), which the player confirms, and which can be undone.
- **Support.** A floor above a shaft is supported by structure, so floors can span shafts.
- **Lobby-first enforcement.** Nothing else can be built until a ground lobby exists. Demolishing or undoing the last usable lobby is refused. Demo fixtures are rebuilt lobby-first. Old saves that violate the rule still load, with an inspector warning. They are not altered.
- **Shafts.** Separate the **extent** (bottom…top) from the **served stops** (a per-floor on/off set). Floors that are not stops are traversed but never boarded or alighted at. The shaft gets on-canvas top and bottom drag handles, plus the existing buttons, keeping the same shaft id. Edits made while riders are aboard replan them safely.
- **Migration (schema 5).** Every existing room maps to a unit on its own structure. Shafts and stairs become transport with every spanned floor served. The money ledger is unchanged. Every migration is tested against the schema 1–4 fixtures.

### 4. Ordered plan with acceptance gates

| Step | Scope | Acceptance (measurable; evidence posted as soon as each is ready) |
|---|---|---|
| **P1** Passenger bookkeeping | Fixes 1–2 | New regression tests fail on 7094cab and pass after the fix. B1 pickup clip. Wait report: real vs recorded is equal on every alighting in the R2 run. Save/reload through queue, boarding, riding and alighting. |
| **P2** Truthful transport rendering | Fix 3 + 16-rider car + overlay | Close-up clips at normal and slow speed with a per-stop diagnostic overlay. Six disembark visibly at one floor; full car of 16; overflow queue; mixed destinations. Drawn counts equal sim counts. |
| **P3** Room life | Fix 4 (provisional art) | Before/after of a working office, an occupied apartment and a staffed café, with the counts drawn equal to IN_ROOM. No decorative figures. |
| **P4** Routines + occupancy | Fixes 5–6 | A fresh tower built by the player, with no staging: morning, lunch, evening and night over 3 days. Per-facility 24-hour occupancy and throughput tables. A closed café causes a fallback. Paused, 1×, 3× and 10× all checked. |
| **G1** Construction layers | §3 | James's G1 list, from a fresh save: lobby-first with no charge on refusal; central and offset lifts with rooms on both sides; floors over shafts; basements; ledger and save round-trip exact. |
| **G2** Transport management | Stops, handles, stats | Shaft G–5, add floors 6–8, extend to 8; toggle intermediate stops; non-stops are traversed but never used; a rush with one lift vs two lifts; nobody stranded. |
| **G3–G5** | Economy, satisfaction, facilities (as James's table) | Per James's acceptance column. |
| **Visual gate / G6** | Art spike: A/B of real-time 3D orthographic vs pre-rendered 2.5D | Two-floor day/night sample and clip at native 2560×1600 and 3840×2160 **before** any rollout. |
| **G7** | Integration, soak, owner playtest | Per James's table. |

P1–P4 come first because they are the owner's current complaint and they are small and testable. G1 is the largest architectural change and starts once P1–P2 are stable.

### 5. Decisions needed from Shano

1. **Approve this order:** P1 → P2 → P3 → P4 → G1 → G2 → …, with the art spike running in parallel only after approval.
2. **Lifts through rooms:** a shaft may pass through lobbies and corridors freely, but cutting a rentable unit needs a confirmed remodel preview (my recommendation). The alternative is to forbid it.
3. **Old saves that break lobby-first:** load them with a warning (recommended), or refuse them.
4. **Art spike:** approve trying Forward+ for the real-time 3D option (a renderer change), or keep the Compatibility renderer and pre-rendered art only.
5. **Economy defaults (for G4):** starting cash; pro-rated rent for mid-day move-ins (recommended, which removes the late-move-in exploit); office and apartment upkeep above zero; and the debt policy (arrears, then a warning, then a construction freeze; no game over until it is designed).

### 6. README

The README is stale: it says tenants, income, people and lifts are "not implemented yet". When P1 lands I will correct it to the true status: a prototype simulation with known gaps, linking this audit.

Next, only once Shano approves: P1 on this branch, with a failing test first and evidence posted at each step.

Created By Shane BlackbuRn

🤖 Generated with [Claude Code](https://claude.com/claude-code)
