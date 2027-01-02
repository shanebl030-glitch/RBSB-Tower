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

## Stage 2: furniture contact anchors (done; for QA)
Started on Shano's go-ahead. `src/presentation/furniture_anchors.gd` (`FurnitureAnchors`) gives every seat, bed
and desk an anchor, built from the same geometry the furniture is drawn with:
- **Seat:** the usable span, seat top, floor line and which way a sitter faces (0 for either: sofa, bed edge,
  stool). Office task chairs, café and meeting chairs, stools, bench stools, sofas, bed edges and the founder's
  chair.
- **Bed:** the mattress or cushion top and span, plus the head end (the pillow; the whole length of a studio sofa
  bed).
- **Desk:** the top and the clear span under it (between the legs, or the modesty panel).

**One source of numbers.** The surface heights live once in `FurnitureAnchors`:
- `RoomArt` draws the chair seats, desk tops, café tables, beds and sofas with them.
- The seat heights used to place people are derived from them (office chair top; café chair top − 1; stool
  top − 1; sofa top − 1, a cushion; bed top − 2).
- A neutrality probe (recorded art of 228 room variants) confirmed the move to shared numbers was
  byte-identical before any fix.

**Checks** (the same ones stage 4's poses will be baked against):
- `check_sit`: the hips (the Classic contract: over the feet, `seat_h` up) must be on a seat's surface. Never
  more than 0.5 px above it, at most 1 px into a hard seat or 2 px into a cushion or mattress. The feet must be on
  its floor line, facing the way it faces.
- `check_lie`: the head must be at the head end, the body within the mattress, and the covers resting on it
  (floating at most 1 px, sinking at most 2.5 px) for every figure height.
- `check_desk`: the knees must be under the desk top with 2 px of clearance, for every figure height.

**Tests** (`tests/unit/test_furniture_anchors.gd`, written first, 7 tests, 1,244 checks). They run over the
classic rooms (5 seeds), every one- and two-shaft re-laid layout, and the compact layouts:
- every office desk place sits on its chair, knees under the desk;
- every café seat sits on its chair or stool;
- every flat place that sits or lies (TV, bedroom, sleep, plain spots) lands on its sofa or bed; the rest
  stand on the floor line;
- the founder's chair and desk fit him;
- every anchor is an edge the room art really draws there (recorded art, 358 checks);
- the checks catch floating, sinking, the wrong facing, missing the seat, and feet off the floor.

**Faults found and fixed** (presentation only):
1. **Sofas were drawn taller than people sit.** The cushion top was 22 px above the floor, against hips at
   15 px, so sitters sank 7 px into every sofa (6 px in re-laid flats, the same in the studio sofa bed), and
   sofa sleepers' covers sank 3 px. The seat is now 16 px high with the back still reaching 30 px, so the
   silhouette is unchanged. Sitters rest 1 px into the cushion; sofa sleepers lie on it.
2. **Sleepers sank in re-laid (shrunk) flats.** The bed shrinks with the layout but people do not. The head
   height is now measured from the mattress or cushion, unscaled, so the covers rest on it at any scale.
   Classic beds are unchanged.
3. **The compact office bench's end places faced outwards,** with knees past the bench end. Pairs now face each
   other, and in a very narrow stretch nobody sits so near an end that their knees pass it (they crowd up,
   honestly).
4. **A studio sofa-bed sleeper's head could start 1 px before the sofa** in a narrow stretch. It is now kept
   on the sofa.

**Art changed only where intended:** the 128 flat variants (the sofa) and the 8 cramped compact-office variants
(seat positions). Cafés, classic and normally re-laid offices, the Manager's Office and lobbies are
byte-identical. The founder's chair, pose and identity are unchanged.

**Evidence (private):** before/after previews with the anchors drawn over them (TV, asleep, morning, desks) and
a sofa close-up.

**Seen for stage 3:** the sofa is drawn facing the viewer while its sitters are drawn side-on. That mismatch is
part of the "flat furniture" finding and belongs to the room-depth look, for Shano to approve.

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

### Stage 3 look preview (2 January 2027; for review, not in the game)
Scope, from PR #3 comments 8299204750 and 8299320176: private two-floor day/night previews only, then **stop**
for Shano's and James's review before any production rollout. Stages 4 and 5 are not started.

- **Tool:** `tools/stage3_preview.gd` (not exported; the game is unchanged). It draws the proposed look for the
  Office Suite, Apartment, Café and Manager's Office. It takes the contemporary direction of James's concept brief
  (`concepts/interiors-2.5d-2027-01-02`) as **reference only**: all art is drawn in code, and none of the brief's
  images or people are copied.
- **Projection:** fixed parallel (oblique) projection. Depth z runs from the room's cut face (0) to its back
  wall (24). Each unit of depth moves a point 0.55 px up and 0.3 px right, so:
  - the floor shows as a shallow band about 13 px deep;
  - furniture shows its top and right-hand side faces;
  - the left wall's inner face shows.
  Slabs stay horizontal and walls stay vertical. Nothing is scaled by depth. Variant A (tops only, no side
  faces) is rendered next to it for comparison.
- **Rows:**
  - front row at z 5, back row at z 14, walk lane at z 1;
  - everything is drawn back to front, with people inserted at their row;
  - front furniture covers what stands behind it: desk modesty panels, the café counter, the executive desk,
    the bed;
  - window glass is always behind the people.
- **Places:** every person stands at the x position the game gives their place (office desks, café seats and
  stools, sofa, bed, manager seat). Only the depth row is new. Office back-row desks (spots 3–5, the game's
  staggered back row) go in the back row. Checked by `tests/unit/test_stage3_preview.gd`.
- **Room identities:**
  - Office: oak slat panels, a window band, a credenza, a glass meeting corner.
  - Café: fluted timber, a menu board, a back bar with an espresso machine, pendants.
  - Apartment: living, kitchen and bedroom, with cut-away partitions.
  - Manager's Office: walnut panelling, a bookcase, a meeting table, the executive desk with the approved
    plaque and name plate.
- **People:** Classic figures. Run with `--sprites` and the local private set, standing and walking figures use
  MakeHuman. Seated and lying figures stay Classic, as in the game today (stage 4 is not authorised). Renders
  made with `--sprites` are private.
- **Outputs (private):**
  - two-floor overview at 100% and 200%, day and night;
  - each room at 300% as today, proposed day and proposed night;
  - the A/B projection sheet;
  - 1280×720 (200%) and 2560×1600 (300%) frames, day and night;
  - a 10.5 s clip with a day-to-night fade and a 300% pan.
- **Not done in the preview (rollout work, if approved):**
  - wiring into `RoomArt` and the game's draw bands;
  - re-laid rooms (shafts through them);
  - narrow rooms;
  - seated/lying sprite poses;
  - frame-time measurement;
  - James's stage 3 QA checks on the real drawing (full furniture bounds and desk underside clearance, lying
    and desk-contact negative cases, front/back order, occlusion, narrow and re-laid room paths, and no
    regressions to glass, lighting, the founder, gameplay or saves).

### Stage 3 look preview, interaction corrections (2 January 2027; for review, not in the game)
From James's QA requests 8300173381 and 8301257492, with Shano's approval: final visual approval is withheld
until characters interact with their furniture convincingly. These are private previews only. Stage 4 is not
started, and the A/B depth choice is still open.

- **Placement rule:** everything is placed from the sitter's anchor (seat x and facing, from
  `RoomArt.spot_place`, `cafe_seats` and `manager_seat`), never by a blanket flip.
- **Office workers and the manager:**
  - the keyboard sits under the typing hands, 9 px ahead of the chair;
  - the monitor stands beyond it, 17 px ahead, its screen turned back towards the sitter and partly towards the
    viewer so it still reads;
  - the chair back is behind the sitter and the desk's pedestal is at its far end;
  - checked for both facings (`desk_props`), including a sheet of mirrored places in the style of the compact
    office benches (pairs face each other).
- **Hands on the surface:** `PeopleArt.draw_person` gains an optional `hand_lift`. With 0 (the default) it draws
  exactly today's figure, which a test checks vertex by vertex, so the game is unchanged. The preview uses it to
  rest typing hands on the desk top (21 px, 23 px for the executive desk) and café hands on the table top
  (20 px).
- **Café:**
  - table customers sit side-on facing their table (game facings), hands resting beside their cups. The table
    top is drawn behind their hands and its front edge in front of their knees.
  - **Counter customers: minimum pose addition for review.** They are drawn from behind, seated on their stools
    and facing the counter, forearms on its top, each with a mug. This is a small Classic back-view figure in the
    preview tool only.
  - Facing the counter is not possible with side-on figures. The alternative (side-on at the counter) keeps
    today's art.
  - MakeHuman seated poses remain Stage 4.
- **Bed:**
  - each sleeper's head rests on its own pillow (the front sleeper at depth 7.25, the partner at 14.5, the pillow
    centres);
  - one shared duvet is drawn over each sleeper's half, up to the shoulders;
  - checked by a test.
- **Seen and left for review:**
  - front-row monitors partly cover back-row faces in the office. That is genuine occlusion from the game's
    staggered desks, and a wider stagger could be considered at rollout;
  - seated figures are still Classic art, drawn side-on.

### Stage 3 private development-build integration (2 January 2027; in development, not signed off)
Approved by Shano through James 8302881646 for the private development build only. This is not final Stage 3
sign-off, not Stage 4, and not a public release.

**Setting.** Settings → Interiors (in development) offers Classic, 2.5D A and 2.5D B.
- Classic draws exactly as before: the same meshes and the same people entries, checked by a test.
- The dev build starts on 2.5D B. It is recognised by its own data folder: `override.cfg` sets
  `custom_user_dir_name` to a name starting with `RBSB-Tower-Dev`.
- Every other build starts Classic.

**Rooms.** `DepthRoomArt.build` draws a room's back, middle and front layers.
- `RoomVisual` caches them. It rebuilds them only when the style, the layout, the cut spans or the light state
  they show change.
- The back layer replaces the room's classic mesh.
- The middle and front layers are drawn by `RoomVisual.DepthSlice` nodes in the new `RoomsMid` and `RoomsFront`
  bands. The room's visual frees them with it.
- The middle and front layers keep off any stair flight crossing a classic-furnished room
  (`TowerView._stair_spans`), and off a re-laid room's shaft spans.

**People.**
- `SimLayer._place_world` adds each place's depth, hand surface, pose and bed cover.
- `room_view` projects the place. It eases the depth in over the last 10 px of the walk and out over the first
  10 px of the walk away.
- Seated and lying people are drawn into the `PeopleBack` and `PeopleFront` slices, which sit between the rooms'
  layers. Anyone moving stays in the `People` band on the walk line.
- Seated people use the Classic figure, as before; MakeHuman sprites are still walk-only (that is Stage 4).

**Bands (DepthOrder).**
1. Ground
2. Rooms
3. Shafts
4. NightGlass
5. PeopleBack
6. RoomsMid
7. PeopleFront
8. RoomsFront
9. People
10. Lighting
11. Structure
12. Effects
13. PeopleMarks
14. PlacementPreview
15. ShaftHandles

The audit also checks that each depth room has one middle and one front layer, in the right band and at the
room, and that none outlives its room. Night glass may be in any depth room.

**Known limits, for review.**
- At a busy lunch, guests standing at the café counter stand on the walk line in front of the stools. They can
  hide the stool customers behind them, as they do in Classic.
- Frame time was measured in this container's software renderer only. Shano's hardware is untested.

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
Stage 0 (done) → 1 (done) → 2 (done) → 3 → 4 → 5. TI3 stays paused as Shano decided:
- the generic turn is integrated, awaiting final in-game acceptance;
- the founder's own turn is prepared privately, awaiting his preview.

Each stage brings tests, a full suite, live CI, private previews and a PR #3 report, then stops for review.

Created By Shane BlackbuRn
