# Lift shaft floor numbering (owner-approved design; next beta)

**Status:** recorded 26 Dec 2026; implemented 26 Dec 2026 (`c961f4a`); **accepted as presented**
by Shano (8084387051) on James's review (8084286428). James's carry-forward:
- keep the car's door animation, queues and passengers readable;
- test on owner hardware with the next approved candidate.

Originally (James 8080338494 and
Shano 8080466753 asked for it as a separate visible deliverable). See "As implemented" below.
- Shano approved the concept (PR #3, 8075448700: "Perfect… exactly what I want in the next beta
  version").
- The original request is 8075203996.
- It is planned as the next UI slice after SU1. It does not interrupt SU1, and it gets no
  separate build of its own.

**Visual target:**
[approved concept image](https://github.com/shanebl030-glitch/RBSB-Tower/blob/4c2378148e6e669ab16fb4670d74487c53315227/approved-elevator-shaft-concept.png),
on a design-only branch. It is a reference only: it is never used as an in-game background or
shipped asset, and the game's art stays procedural and original.

## Requirements (from 8075203996 and 8075448700)
1. **Shaft interior:** dark and understated, industrial, with subtle steel detail.
2. **Floor numbers:**
   - large, grey, centred on the shaft's rear panel at every landing;
   - aligned with that floor;
   - named with the existing convention: `G`, `1`, `2`… and `B1`, `B2`….
3. **The moving car:**
   - covers the number as it passes and reveals it again;
   - keeps its compact, lit current-floor indicator;
   - passengers, doors and queues stay readable.
4. **Readability:**
   - at close, normal and distant zoom, with level of detail that avoids clutter;
   - day and night contrast;
   - native 2560×1600 and 4K.
5. **Where it applies:**
   - all shaft heights, extensions and basements, and the expanded plot to come;
   - floors where rooms are crossed;
   - express non-stop floors, with stop status distinguished;
   - future lift types.
6. **Inspector:** may show a shaft's own floor span and count, kept distinct from the tower's
   height.
7. **What does not change:** routing, capacity, construction rules and save compatibility. This
   is drawing only.
8. **If the design cannot be met:** any technical compromise is presented before it is
   implemented.

## Evidence for review
- Real in-game screenshots:
  - close-up, normal zoom, a zoomed-out large tower;
  - ground and basements;
  - day and night.
- A short clip of a moving car, showing the numbers stay aligned.
- Layout and zoom tests.
- Loading existing saves.
- A performance check before packaging.

## As implemented (for review)
**Drawing:**
- **Shaft interior:** dark steel panels (charcoal gradient), panel seams, corner rivets, darker
  steel guide rails and brackets, and the machine at the head of the shaft.
- **Floor numbers:**
  - `ShaftGlyphs` is an original stroke font for 0–9, `G` and `B`, drawn as mitred vector strokes
    (a stencil-like, industrial look) in the shaft's cached mesh, so the numbers stay sharp at
    every zoom and resolution;
  - each number is 40 px tall on a 96 px storey, in a flat mid grey (`#858b93`);
  - geometry is kept minimal (one quad per stroke segment, about 96 vertices per character)
    because every storey of every shaft carries a number (see Performance below);
  - it is centred on the rear panel inside the car's outline for that storey, so the car covers
    it exactly when it stops there;
  - labels come from `Floors.label`, so the convention is the same as everywhere else.
- **The car:**
  - its compact lit indicator (direction and floor) now sits on the car's crosshead and travels
    with it, as in the concept;
  - the per-landing indicator boxes and the closed landing-door leaves are removed (the concept
    has neither), so the number is the landing's mark;
  - the call lamps stay beside each landing, lit only when someone is waiting;
  - the hoist ropes are lighter, because they pass in front of the numbers above the car.

**What does not change:** routing, capacity, construction rules, the simulation and the save
format. No new data, no new asset files, no simulation tick cost: the numbers are part of the
static mesh built once per shaft.

**Not applicable yet:**
- Express or non-stop floors and other lift types do not exist in the game. Every landing is a
  stop and is drawn the same way.
- When stop status exists, a non-stop landing will need a distinct treatment, to be proposed
  before it is built.

**Inspector:** it already shows a shaft's own span and count ("Floors B2–14 (17 floors)"),
separate from the tower's height. Unchanged.

**Tests:** `tests/unit/test_shaft_numbers.gd` checks:
- the labels, top first, across the whole plot (B3–29);
- every number centred in its own storey, large, and clear of the rails;
- the widest labels fit, and letters never touch;
- the car hiding exactly its own storey's number, revealing the others, and partly covering two
  numbers while moving;
- the indicator riding on the car;
- one number per landing.

**Performance (same workload, before against after):**
- Workload: `--qa=zoom-compare`, the many-shaft U4 test tower with its simulation running, 20 s
  per view, uncapped, 1920×1080. Software renderer (llvmpipe under Xvfb), not a real GPU.
- Frame time, average ms:

  | View | Old shaft art (4 runs) | Final numbered shafts (2 runs) |
  |---|---|---|
  | Wide, zoom 0.25 | 88.1–92.4 | 90.3, 93.4 |
  | Mid, zoom 1.0 | 113.1–118.7 | 109.6, 111.9 |
  | Close, zoom 2.5 | 88.1–95.0 | 93.2, 92.1 |

- The final version is within run-to-run noise of the old art.
- The first version, with round-jointed glyphs and a shadow copy, was **28% slower at wide
  zoom**. A build with the numbers switched off matched the old art, which pinned the cost on the
  glyph geometry. Strokes are now one mitred quad per segment, with no shadow: about 96 vertices
  per character, down from 4,404 per two-character label.
- A 10-storey shaft is now 4,881 vertices, against 5,907 for the old shaft with landing doors.
- The dense `--qa=benchmark` tower has no lifts, so it does not measure this change.

**Evidence:** QA scenarios `--qa=shaft-numbers` and `--qa=shaft-numbers-movie`, captured on the
exported build (stills at 1920×1080, 2560×1600 and 3840×2160; the clip at 1920×1080).

Created By Shane BlackbuRn
