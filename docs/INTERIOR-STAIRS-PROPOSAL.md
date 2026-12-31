# Interior stairs (approved 8211901247; IS1–IS3 built, for review)

Owner feedback (James, PR #3 comment 8211102451): the stairs serving the Manager's Office can only
go at the left or right end of a floor. Shano wants stairs placeable anywhere sensible inside the
building, as interior lift shafts already are (U4), with edge placement still allowed.

## 1. Why stairs end up at the edges today

Nothing forbids an interior position as such: a flight (2 bays wide, 2 storeys high) may be built
on any free bays. But a flight lives in the same layer as rooms and may not overlap one
(`TowerState` placement rules; `_cells` is the base layer). On a floor that is already built
across, the only free bays are past its ends, so in practice the stairs go at the edges.

Lift shafts had the same problem and U4 solved it with a second layer: a shaft may pass through a
café, office or flat (`shaft_may_pass`), whose interior is re-laid around it, but never through
stairs, another shaft or a lobby's last entrance run. Stairs were deliberately kept out of that
(R8: no shaft through stairs) and kept in the base layer.

## 2. Proposed design: a stair flight may pass through rooms, like a shaft

- **Where:** any 2-bay position inside the footprint on both storeys, through offices, cafés,
  flats and the Manager's Office, or on free bays as now (edges stay valid).
- **Never through:** another flight, a lift shaft (R8 both ways), a lobby's entrance run (so no
  blocked door), or anything with nothing beneath it (support rules unchanged: no floating stairs).
- **Rooms it passes through** keep working with fewer places: their spots (desks, seats, beds) are
  re-laid around the flight as for shafts (U4 §7); the preview states exactly what each room loses
  ("Office 3, floor 2: 8 desks -> 6"). A room left with no usable place, or whose occupants would
  have no way in, refuses the placement with that reason. No silent room loss, no one trapped.
- **Routing:** unchanged in kind. The flight's landings are on its lower and upper storeys as now,
  and both floors stay one walkable run (the flight sits on the floor, it does not cut it).
- **Cost, undo, demolition:** the normal stair price plus a retrofit fee for each room passed
  through (a figure for Shano to set, as the $4,000 stair move was); undo and redo restore the
  rooms' spots exactly; demolishing the flight gives the places back. History and the existing
  "Move stair flight" (U4d) use the same rules.
- **Saves:** a flight sharing cells with a room needs a format step (the shared-cell flag for
  stairs), written only when such a flight exists, with the usual migration, older-build refusal,
  pre-step copy, and tamper tests.

## 3. Stages (each tests first, reviewed separately)

- **IS1, core:** stair layer, placement and refusal reasons, spot re-layout, routing, cost,
  undo/redo, demolition, move, saves. Tests: every offset through each room type; refused through
  stairs, shafts, lobby entrance runs and unsupported bays; occupants never stranded (a day's
  simulation with the U4 continuity and reachability checks); undo/redo exact; save round trip,
  migration and tamper; one-building towers without interior stairs byte-identical.
- **IS2, drawing and preview:** the flight drawn over the room's interior, the room drawn around
  it, the placement preview listing the places each room loses, Help text.
- **IS3, QA:** stills and a clip (Classic people only on GitHub), suite, CI, private beta.

## 4. Order and questions
1. Proposed after the street-route fix (an approved founder requirement is blocked there) and
   alongside or after Follow Person; B4 animation gates continue as approved.
2. The retrofit fee per room passed through: Shano to set (suggest $2,000, half the stair move).
3. Manager's Office: allowed to have a flight through it (it would lose its seat if the flight
   covers the desk; then refused)?

## 5. Approval and IS1 contract

Approved by Shano (8211901247): **$2,000 retrofit fee per affected room** on top of the base stair
price; valid interior and edge positions, structural and access checks, a preview of lost spots,
refusal when a room loses usable capacity or access, no blocked lobby entrance and no overlapping
flight or shaft, money, history, undo, redo, demolition and move consistency, save migration with
older-build refusal. **No silent room loss.**

How IS1 meets it (reversible choices are marked *choice*):

1. **Layer.** Flights move to their own cell layer, beside the base layer (rooms) and the shaft
   layer. Where no room shares a flight's cells, every query answers as before (a flight is still
   the "base" occupant of a cell no room holds), so towers without interior stairs behave and save
   exactly as today.
2. **What a flight may pass through.** Lobby (outside its entrance run), café, office, flat and
   the Manager's Office (data flag `stairs_may_pass`). **Never** another flight, a lift shaft (both
   ways), or bays with nothing beneath (support unchanged). *Choice:* a room cannot be **built** over
   a standing flight (unchanged, "Space is occupied by Stairs"); only a flight is retrofitted
   through rooms, so the fee always applies to an existing room. Undo and redo restore either order.
3. **No silent room loss: a room must keep every place.** Each room a flight passes through must
   still fit all its places (office desks, home places, café seats) in its uncovered stretches at
   the normal furniture scale (at least 70 %, the U4 rule; the compact layout does not count as
   keeping them). Otherwise the placement is **refused**, naming the room and what it would keep
   ("Office, floor 2 (bays 10–17): room for 4 of its 6 desks"). The Manager's Office must keep its
   desk. Nobody is evicted and no record changes, because nothing is ever lost. *Choice:* this is
   stricter than lifts (U4 lets rooms go compact) because a flight is a retrofit the owner pays for
   per room and asked to be refused rather than lose places.
4. **Access.** Every room passed through keeps an uncovered stretch with its arrival point (the U4
   rule, now counting flights as cover), and a lobby keeps its 2-bay entrance run. Reachability is
   compared with before, as the U4d move does: no room reachable before may become unreachable.
5. **Money.** Base stair price + $2,000 for each distinct room on either storey the flight passes
   through (`stair_retrofit_fee` in `data/game_rules.json`). Undo refunds exactly what was charged;
   redo charges it again. Demolition refunds half the base price as for any flight (the retrofit
   fee is a service, not refunded, like the $4,000 move fee). Moving a flight (U4d) uses the same
   rules: $4,000 + $2,000 for each room it passes through at its new place.
6. **Routing and people.** Unchanged in kind: landings on both storeys, floors stay one walkable run,
   rooms keep their records and spots; spots are only re-drawn around the flight (as for shafts).
7. **Saves: format 18**, written only while a flight shares a cell with a room. Older builds refuse
   it (newer format), a verified pre-18 copy is kept the first time, and loads re-check every rule
   (tamper tests). All other towers keep their current format, byte for byte.

## 6. As built (IS1–IS3, for review)

All seven points above are implemented as written. Decisions made while building, all reversible:

- **No room over a flight.** Building a new room over a standing flight stays refused ("Space is
  occupied by Stairs"). Undo, redo and loading restore both orders and re-check rule 3.
- **Undoing a demolition is re-checked.** Bringing a room back (undo) around flights built in its
  space since is refused, naming what it would keep, if a flight would cost it places ("Cannot
  undo: The stairs would cost a room its places: ..."). Nothing changes; demolish that flight first.
- **Money.** A flight through rooms costs base + $2,000 for each room it passes through (the tip
  and the toast list each). Demolition refunds half the base price only. A move costs
  $4,000 + $2,000 for each room passed at the new place; the button reads "from $4,000".
- **Refusals beside a lift.** A placement that would leave a room squeezed against a shaft is
  refused by rule 3 (example: two offices keeping only 2 of 6 desks next to a lift).
- **Drawing.** Flights and shafts are drawn in front of rooms. Rooms re-lay their furniture in the
  uncovered stretches; a lobby draws its fittings around a flight; at night rooms are dimmed except
  where a flight stands (the flight is lit like any stair).
- **Preview.** Green: "Passes through (+$2,000 retrofit each):" then one line per room with what it
  keeps ("Office Suite, floor 1: keeps all 6 desks"). Red: the reason with what each would keep,
  and "Would lose places:" with those rooms outlined.
- **Saves.** Format 18 only while a flight shares cells with a room; otherwise the earlier format,
  byte for byte. Format 17 files that claim a crossing are refused on load.

Tests: `test_is1_interior_stairs` (15), `test_is1b_stairs_moves_saves` (10),
`test_is2_interior_stairs_ui` (6), and ten older tests updated to the approved rule (stairs may now
stand inside a lobby or office; the format pins move to 18). QA: `--qa=interior-stairs` (stills)
and `--qa=interior-stairs-movie` (clip).

Created By Shane BlackbuRn

## Stair walking fix (31 December 2026)

Shano reported that "some people walk up and down the stairs correctly but others still slide up
and down". This applies to every flight, interior or in a stair core.

**Cause, measured over a day on the demo tower.** The walk cycle on stairs was chosen from
`x + 0.6 × |y|`, which assumes height above ground always grows with progress. Each figure below
compares how far the cycle advanced with how far the feet moved:

- **Going up:** the cycle kept pace with the feet (0.95).
- **Going down:** height shrinks, which cancels the sideways movement. The cycle hardly moved, and
  slightly backwards (−0.15), while the person glided down. That is the slide.
- **Below ground:** the same formula would invert, so going up would slide. This was worked out from
  the formula; the demo tower has no basement stairs.
- **Facing:** it was fixed for the whole climb. On the short stretch between a landing point and the
  foot of the flight, people faced against their motion.
- **Classic figures:** on stairs, their legs swung at only about 15 % of normal speed in both
  directions.

**Fix (presentation only: travel times, the simulation and saves unchanged).**
`SimLayer.stairs_walk` gives the feet (the existing stair path), the facing and the walk-cycle
distance:

- **The cycle** advances by the length walked along the path, in every direction and below ground.
- **Lining up:** at both ends it matches the ordinary floor walk, spreading at most half a stride
  along the climb, so stepping on and off keeps the step.
- **Facing:** each part of the path at least half a stride long is walked facing its way. The short
  steps back between a landing point and the end of the flight (8 px and 2 px in a one-bay core:
  1–4 frames at 1×) are taken facing the flight, with the feet planted. People don't turn round for
  a frame.
- **Who uses it:** sprite people, the founder (with his own set's stride) and Classic figures.

**Tests (written first, watched fail).**

- `tests/unit/test_stair_walk.gd`:
  - the cycle keeps pace with the feet up and down, above and below ground and across the ground
    floor;
  - only the short steps back run it backwards;
  - the flight is climbed facing along it;
  - long stretches face their way;
  - the cycle meets the floor walk at both ends.
- `tests/integration/test_stair_walk_drawing.gd`, over a working day:
  - every stair climber keeps pace (no point slower than half or faster than 1.5 × the feet);
  - steps back are under 15 % of the length;
  - the drawn facing and sprite cell are the stair walk's.

**Known limits.**

- The founder drawn as his Classic figure (when his set is missing) lines up with the generic set's
  stride, not the Classic swing. His pace is still right; only the hand-over at the ends can be off.
- Not yet checked on owner hardware.

**Rendered check and owner playtest (Private Beta 8, build 799afa5).**

- **Rendered check (official engine, software renderer).**
  - **Test tower:** a lift-free tower with basement (−2/−1), street-level (−1/0), ground (0/1) and
    upper flights.
  - **Run:** in real time at 1×, 3× and 10×, plus pause and save/reload mid-climb.
  - **Who:** sprite people (96 looks), the founder's own set, and Classic figures.
  - **Result:** no walk cycle ran backwards or stalled on the treads, on any flight, in either
    direction, at any speed.
  - **Before the fix, on the same tower:** the old cycle ran at −0.22× going down above ground,
    and at −0.14 to −0.22× going up the basement and street-level flights. That is why sliding
    was seen both ways.
- **Owner playtest (1 January 2027, NZ, James 8262115179).** Shano installed Beta 8 and confirmed
  the stair sliding is fixed. This clears the stair-sliding hold.
  - It does **not** accept the future tread-contact stair motion, which remains a separate B4 gate.
  - It does not cover every hardware, save-upgrade or speed case.

Created By Shane BlackbuRn
