# Interior stairs (assessment and proposal, for review)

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

Created By Shane BlackbuRn
