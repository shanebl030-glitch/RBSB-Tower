# Street routes between separate buildings (proposal, for review)

Owner playtest report (James, PR #3 comment 8211059033): Shano built two separate buildings on one
site. The Manager's Office is on floor 1 of the right-hand building; the left one has its own
lobby, lift and cafés in B1, with open ground between them. The founder cannot find a route to the
left building.

## 1. Reproduced: a design gap, not a regression

A fresh two-building fixture (left: lobby G, cafés B1, office 1, stairs; right: lobby G, Manager's
Office 1, stairs; a 14-bay gap at ground level) shows:
- every room is reachable from its own building's lobby (`unreachable_rooms` is empty), so nothing
  is flagged to the player;
- `plan_route` from the Manager's Office to either café in the other building returns no route.

The routing network (`src/core/sim/transport_network.gd`) links landings inside a building
(walking along a floor, stairs, lifts). Lobby entrances are only where people arrive from and
leave to; nothing joins one building's entrance to another's. Separate buildings were simply
never connected at street level. A building joined to another at any floor (rooms running
continuously between them) already works, because that floor is one walkable run.

Who it affects today: anyone already inside who needs a room in another building during the day:
the founder's inspections, a lunch café in the other building, and anyone whose next stop is
across the gap. Arrivals are unaffected: they already enter through the nearest lobby.

## 2. Proposed behaviour

- **Street links.** Every ground-floor lobby with an entrance (the U3 entrance point) is joined to
  every other one in a different building by a street walk along the ground: walking time for the
  distance, plus a short exit and entry at each door. Indoor routes are never longer than the
  street between the same two points, so a single building, or buildings joined indoors, route
  exactly as now.
- **What the person does.** Down by the stairs or lifts they can actually use (B3.3 zoning
  respected), out through a reachable ground-floor lobby, along the pavement, in through the other
  building's lobby, then on as usual. No teleporting, no walking through air, no invented rooms.
- **Genuinely unreachable stays unreachable.** A building with no ground-floor lobby (or one whose
  entrance is covered by shafts) gets no street link; its rooms are still reported unreachable.
- **Changes while walking.** If the entrance they are heading for is demolished or covered, they
  re-plan from where they stand on the pavement (to another entrance, or off site as stranded
  people do now). Demolishing the lobby they came out of does not strand them.
- **Founder.** Same rules; Shano stays the same single person throughout (stable id), inspects
  rooms in every building, and returns to his office the same way.

## 3. Stages (each tests first, reviewed separately)

**ST1, core (simulation, no drawing).**
- A new leg kind STREET between entrance points; route search, reachability, re-planning from the
  pavement, demolition while walking.
- Saves: a person on (or routed over) the street is saved. Save format 17 only when a saved route
  contains a street leg, otherwise the file stays in today's format, so a tower without separate
  buildings opens in older builds exactly as now; older builds refuse a format 17 file and the
  pre-17 copy is kept, as for format 16.
- Tests: the two-building fixture (founder inspects the other building and returns; lunch at a café
  across the street within the 15-minute limit; a building without a ground lobby still
  unreachable; entrance demolished mid-walk; save and load on the pavement replays identically;
  zoned lifts respected); one-building towers byte-identical (b3-rush, l1-lunch result files).

**ST2, drawing.** People walk along the ground line outside between the buildings, through the
lobby doors, lit by the sky; the continuity test extended to a two-building day (nobody drawn jumps
or floats). Find and Follow Person show them on the pavement.

**ST3, QA.** A two-building QA scenario (stills and a clip, Classic people only on GitHub), suite,
CI, and a private beta for Shano to try on his own layout. His save is never used as a fixture; the
layout is rebuilt fresh.

## 4. Open questions for review
1. Street walks count as ordinary walking (no extra charge, no weather, open all hours). OK?
2. Order: proposed after the beta 5 QA gate and before Follow Person and B4 (it blocks an approved
   founder requirement).
3. Basement lobbies: only ground-floor lobbies open onto the street. OK?

Created By Shane BlackbuRn
