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

## Stage 1: a written layer-order contract, with a test for every room type
Each room draws in fixed depth bands:

| Band | Contents |
|---|---|
| 1 | back wall, windows and the view through them (day and night) |
| 2 | back furniture: wardrobes, counters, screens |
| 3 | people, ordered by depth row (stage 3) |
| 4 | front furniture parts that physically stand in front of a person (desk modesty panels, sofa arms, bed duvet) |
| 5 | room dimming |
| 6 | building structure |
| 7 | UI marks |

- **Acceptance:**
  - an automated check per room type (office, café, flat, manager's office, lobby, stairs, shafts) and per
    band;
  - day, dusk and night stills at 100 %, 200 % and 300 % zoom, Classic and MakeHuman;
  - no drawing change except fixes found by the audit.
- **Cost:** small; drawing only.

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
Stage 0 (done) → 1 → 2 → 3 → 4 → 5. TI3 stays paused as Shano decided:
- the generic turn is integrated, awaiting final in-game acceptance;
- the founder's own turn is prepared privately, awaiting his preview.

Each stage brings tests, a full suite, live CI, private previews and a PR #3 report, then stops for review.

Created By Shane BlackbuRn
