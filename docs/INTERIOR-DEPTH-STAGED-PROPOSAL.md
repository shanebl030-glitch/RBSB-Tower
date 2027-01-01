# Interior depth, furniture contact and varied people: staged proposal (for review)

Status: **proposal only**, requested by James 8288648399 and approved as the next priority by Shano (8288668822).
Nothing here is approved design. Each stage is a separate review gate, with private visual previews before any
rollout. The targeted night-glass fix (stage 0) is done, in the same commit as this proposal.

## What the owner's playtest showed
1. **Night window glass over indoor people** (heads and torsos dark, legs normal). A layering bug; **fixed in
   stage 0**.
2. A seated resident **reverting to the Classic figure** in the MakeHuman style. This is the declared preview
   fallback: no seated or lying MakeHuman poses exist yet. Known, unfinished preview functionality.
3. **Repeated identical walking appearances.** The generic MakeHuman set is one rendered person, drawn at each
   person's height.
4. **Flat furniture and unconvincing depth.** Rooms are painted side elevations, and everyone stands on one line.

## Stage 0: night-glass layering fix (done; for QA)
- **Cause:** the flats' night window glass was drawn in the lighting layer, above the people.
- **Fix:** the glass now has its own layer (`NightGlassLayer`), over the rooms and behind the people.
- **Unchanged:** the dimming of unlit rooms stays above the people (it dims the whole room, people included,
  as designed).
- **Inspected:** nothing else drawn above people covers them.
  - The structure layer draws only roof edges and the outer columns at the building's ends.
  - Office, café and manager's-office glass is part of the room art, behind people.
  - Only flats had night glass in the wrong layer.
- **Test:** `test_p32_view::test_night_window_glass_is_drawn_behind_the_people`. It failed before the fix.
- **Evidence:** a private true-1× before/after video at 21:20 and 300 % zoom, in Classic and MakeHuman.

## Stage 1: a written layer-order contract, with an audit for every room type (done; for QA)
Started on Shano's go-ahead. The contract is written in `src/presentation/depth_order.gd` (`DepthOrder`). It
describes the view's real bands, back to front:

| Band | Layer | May draw |
|---|---|---|
| 0 | Ground | sky, city, street, pavement |
| 1 | Rooms | every room's art: back wall, painted daytime window view, furniture (all behind people) |
| 2 | Shafts | lift shafts and stair flights, in front of the rooms they pass through |
| 3 | NightGlass | the night seen through the flats' windows |
| 4 | People | everyone, cars, queues; covers that lie over a person (a sleeper's duvet) are drawn here with them |
| 5 | Lighting | translucent dimming of unlit rooms (whole room, evenly), street lamps, exit-sign glow; never opaque |
| 6 | Structure | roof edges and the end facade columns; never inside a room where people stand |
| 7+ | Effects, PeopleMarks, PlacementPreview, ShaftHandles | construction effects and UI |

`DepthOrder.audit(view)` checks a live view against this and lists the faults in words:
- the layer order;
- every room drawn in its band (rooms in Rooms; shafts and flights in Shafts);
- night glass only inside flats;
- dimming never above 0.9 alpha (the night shade is 0.78), and street lamps outside rooms;
- no opaque structure geometry inside any room's people zone (the room less 2 px at each wall).

**Tests** (`tests/integration/test_depth_order.gd`, written first, 6 tests):
- every room type (lobby, café, office, flat, stairs, lift, Manager's Office, plus a flight through rooms)
  keeps the contract at day 12:00, dusk 18:40, night 23:00 and dawn 06:20, each at 100, 200 and 300 %;
- the contract names every layer of the view in order;
- the audit is shown to catch each kind of break: night glass moved over the people, a flat drawn in the
  wrong layer, opaque geometry over a room's people (with translucent and wall-line cases that must not be
  flagged), and dimming turned opaque.

**Finding:** the audit found no faults beyond the night glass fixed in stage 0, so stage 1 changes no
drawing. It only names the four layers that had no node name (Ground, Structure, Effects,
PlacementPreview).

**Evidence (private, sent to Shano):**
- day, dusk and night at 100, 200 and 300 % in Classic and MakeHuman, with 0 audit faults in all 18;
- a café at lunch and the Manager's Office with a flight at night, at 300 %.

The stills also show, as expected, the items for the later stages:
- customers and residents on the counter side stand **in front of** kitchen counters and the café counter
  (stage 3, depth rows);
- seated MakeHuman customers fall back to Classic figures (stage 4);
- the café crowd is one repeated MakeHuman figure (stage 5).

## Stage 2: furniture contact geometry (before any new pose is baked)
- Every seat, bed and desk gets explicit anchors, defined once in the room layout:
  - seat: height, depth, hip point, foot rest line;
  - bed: head end, lying line, mattress height;
  - desk: keyboard reach, knee clearance.
- The Classic figures and the future MakeHuman poses both read these anchors, so contact is consistent.
- **Acceptance:** overlay previews of every piece with its anchors; a test that every spot's pose lands on its
  anchor (no floating or sinking); no simulation change.

## Stage 3: room depth (2.5D presentation, orthographic)
- Two depth rows inside a room: a back row along the wall and a front row. People at back-row places are drawn
  behind front furniture, using the stage 1 bands.
- The floor shows a shallow depth band. Furniture gets side faces so it reads as solid.
- People keep their size: no perspective scaling, so the gameplay reading is unchanged.
- **Acceptance:**
  - private two-floor day/night sample stills and a clip at 1280×720 and 2560×1600, for Shano's look approval
    **before** rollout;
  - spot positions unchanged in the simulation (drawing only);
  - frame time within the current budget on the benchmark tower.

## Stage 4: MakeHuman seated and lying poses (generic set)
- Baked against the stage 2 anchors, replacing the Classic fallback for generic people.
- **Founder:** his own seated variant is a separate private preview and approval, on his frozen spec.
- **Acceptance:**
  - sit-down, seated-idle and stand-up takes, plus lie-down and lying, at the real pace;
  - contact within 1 cm of the anchors in the bake;
  - private previews first; licence and provenance recorded as for B4.

## Stage 5: varied appearances (not just scaling one render)
- 6–8 generic characters with different build, height, skin, hair and clothing, from the same approved
  MakeHuman/MPFB CC0 assets. Each runs on the same animation set, so motion quality is unchanged.
- **Memory:** a full set is about 68 MiB of uncompressed image data today, so variants need a budget.
  Proposed:
  - GPU-compressed textures;
  - the 288 px tier only for the founder and close zoom;
  - clothing colour variants by palette tint on top of the base shapes.
- **Acceptance:**
  - frame time and memory measured at 600 and 1,000 people, on owner hardware before release;
  - a private line-up preview for Shano;
  - the founder stays unique, and no generic character resembles him.

## Proposed order
Stage 0 (done) → 1 (done) → 2 → 3 → 4 → 5. TI3 stays paused as Shano decided:
- the generic turn is integrated, awaiting final in-game acceptance;
- the founder's own turn is prepared privately, awaiting his preview.

Each stage brings tests, a full suite, live CI, private previews and a PR #3 report, then stops for review.

Created By Shane BlackbuRn
