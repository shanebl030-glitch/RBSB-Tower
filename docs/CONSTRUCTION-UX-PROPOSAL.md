# Construction and navigation usability: owner feedback and proposal

Created By Shane BlackbuRn

Status: **direction approved by Shano ("Agree and approved", PR #3 comment 8004588709) with the
decisions in section 8, which override sections 3-6 wherever they differ.** Staged implementation
only: **U1 starts after James's independent P3.1 review is cleared**, failing tests first, with
exact neutrality against the verified P3.1 baseline. U2 is gated on U1's review; U3 on U2's review
plus a detailed layer design check. No blanket approval of later stages, purchases, art or audio
rollout, service-floor selection, merge, tag or release. Source of the feedback: Shano's
hands-on test of the eaaffed P3.1 test candidate on his Linux Mint laptop (2560×1600), relayed by
James in PR #3 comment 8004322240.

## 1. Owner feedback, recorded

Shano said P3.1 is "a lot better with noticeable improvements". That is not a blanket approval
and not a GPU benchmark. He has four requirements:

| # | Requirement | Kind |
|---|---|---|
| R1 | A **docked construction toolbar**: its own permanent strip below the playable view, never over the tower, never hidden or collapsed. The view keeps that height free. Camera bounds, mouse placement and zoom anchoring stay correct on resize, fullscreen and UI scaling, at the minimum window size, at 2560×1600 and at 4K. The clock and inspector must not hide build targets either. | UI only |
| R2 | **Smooth click-and-drag navigation**: keep wheel zoom, and add natural dragging in all four directions, including a discoverable left-button pan in Select mode. A click (inspect) and a drag (pan) are told apart by a threshold. Panning never steals build clicks or the lift-drag gesture. | UI only |
| R3 | **Lift shafts inside a lobby**, not only at its ends. This is the deferred construction-layer gap (P3 proposal: "construction layers and lifts through rooms (G1)"). Requirements: exact preview of footprint, conflicts and cost; never silently destroy an occupied unit or charge twice; keep room, people and route identity. Tested with a central lobby shaft, a mixed tower, several shafts, basements, support, undo/redo and save/load. | Construction rules + saves |
| R4 | **Flexible shafts**: a visible, intuitive way to extend an existing shaft up or down (shaft-end handles), keeping the car, riders, queues and identity. Preview the added floors and price. Legal underground extension. Save, undo and redo during live transfers. Do not imply service-floor selection exists. | Construction UI (+ R3 for passing through lobbies) |

## 2. What the code does today (reproduced at 3b514ec)

- **R1.** The tool bar (`hud.gd`, `BuildBar`) and the clock (`time_panel`) float over the world
  view at the bottom. Camera clamping (`camera_controller.gd`, `_clamp`) uses a fixed world margin
  and knows nothing about the HUD, so the lowest floors can sit underneath the tool bar. Shano's
  screenshot and our 2560×1600 capture
  (`wip-screenshots/p3.1-review-3b514ec/…`, toolbar over the basement row) show this.
- **R2.** The view pans with a middle- or right-button drag (right click also cancels a tool) and
  with WASD or the arrow keys; the wheel zooms toward the cursor. A left click in Select inspects.
  There is no left-button pan.
- **R3.** The placement rules allow **one room per cell**. Probe, with lobbies at bays 0, 6 and
  12: a lift at bay 7 is refused with *"Space is occupied by Lobby"*; a lift at bay 18 (past the
  last lobby) builds. The rule is in `TowerState._check_geometry` and is applied again by undo,
  redo and save loading.
- **R4.** The inspector has Extend/Shorten up/down buttons (S2), and their hover hint gives the
  price or the reason. Probe: lift at bay 18 over G–2, offices built on floors 1–2 on both sides,
  then an office on floor 3 **resting on the shaft top** (allowed, because a shaft supports what
  is above it). After that, *Extend up* is refused with *"Space is occupied by Office Suite"*.
  So in a normal play pattern a shaft becomes impossible to extend once anything is built on top
  of it. The only feedback is a disabled button and a hover hint inside the inspector. This is
  the likely cause of Shano's experience. It is both a rules problem (R3) and a discoverability
  problem (R4).

## 3. Proposed design

### U1: docked strip and natural panning (R1, R2). UI only.
- **Layout.** A full-width bottom strip, its own row in the HUD's container layout, holds the
  tools on the left and the clock and speed controls on the right. The world view is drawn only
  above it. The top bar stays as it is.
- **Camera.** The camera takes the "visible world rect" (window minus top bar and strip, in world
  units) from the HUD and recomputes it on resize, fullscreen and UI-scale changes. It is used
  for:
  - **clamping:** every built cell, including the deepest basement, can be brought fully into
    view above the strip;
  - **home framing;**
  - **zoom anchoring:** the point under the cursor stays put.

  Mouse-to-world conversion is unchanged (the same canvas transform), and clicks on the strip
  never reach the world.
- **Inspector and hint panel.** They stay at the top right. The camera allows panning far enough
  that any target can be moved clear of them, and the panel never overlaps the strip. If Shano
  prefers, it can dock as a right-hand column instead (decision D1).
- **Minimum size.** At the smallest supported window the strip keeps every tool reachable: tool
  buttons shrink to icon and key, and the full name moves to the hover hint. Checked at the
  minimum window, 1600×900, 2560×1600 and 3840×2160 at UI scales 1.0, 1.5 and 2.0.
- **Left-drag pan in Select.**
  - Press and move more than 6 screen pixels (scaled with the UI): pan. Release without moving:
    the click inspects, as today.
  - In build and demolish tools, left button stays "build/demolish" and lift drag is unchanged.
    Panning there uses the middle or right button, or **holding Space** (hand cursor) and
    dragging with the left button.
  - The help panel and the F1 controls list say so. The cursor shows a hand while panning.
- **Touchpads.** On Linux most touchpads send two-finger scrolling as wheel events, and those
  will keep zooming, as Shano asked. A tap-drag in Select pans, and Space plus drag pans in any
  tool. Pinch and two-finger pan gestures are used if the system delivers them (Godot magnify and
  pan gestures); this must be tried on Shano's laptop.
- **No simulation or save change.** The P3.1 neutrality hash test must still pass unchanged.

### U2: shaft-end handles and honest extension feedback (R4). Uses the existing resize.
- **Handles.** When a lift is selected, and on hover in Select, ▲ and ▼ handles are drawn at its
  top and bottom ends.
  - Dragging a handle previews the new span floor by floor: legal floors are ghosted in green
    with a running price or refund; the first conflicting floor is drawn red with its reason (for
    example "Office Suite on floor 4 is in the way").
  - Releasing applies the largest legal span, through the same `resize` the inspector uses, as
    one undoable step.
  - The inspector buttons stay and give the same reasons as visible text, not only as hints.
- **Identity.** The car, its riders, queues and transfers are preserved. A resize already goes
  through `_resize_car` (P2: it ends transfers and recommits due exits). New tests cover a resize
  during a live transfer, then undo, redo, save and reload, compared with the uninterrupted game
  (the P2 replay method).
- **Underground.** Extending down follows the existing basement rule (hangs from built space).
- **Scope limit.** No service-floor (stop) selection. The handles change only the shaft span.
  Stops stay "every floor the shaft spans" until a later slice.

### U3: construction layer, so lifts can pass through lobbies (R3). Rules, saves, network.
- **Model (recommended: overlay, not splitting).** Rooms get a layer:
  - *public floor* (lobby);
  - *transport* (lift shafts; stairs optionally later);
  - *unit* (office, flat, café).

  A transport structure may share cells with a public floor. Every other overlap stays illegal.
  The lobby stays **one room with the same id, price and walk path**. People walk across the
  shaft's cells on that floor, and the lift doors open onto the lobby.
- **Why not split the lobby?** Splitting cuts one room into two, changes room ids and refunds,
  breaks undo symmetry, and leaves an "interior" shaft that really is a wall between two lobbies.
- **Units in the way stay blocked.** Building or extending a shaft through an office, flat or
  café is refused, with that unit highlighted and named in the preview. Nothing is demolished or
  charged silently. A later option, only if Shano asks for it (D3), is a confirmed "demolish this
  vacant unit and extend", with the refund and cost shown.
- **Support and cost.** The shaft costs its normal price per floor. The lobby keeps its price
  (no refund or charge for the shared cells; shown in the preview, decision D2). Support:
  - a cell holding either structure is "built", so the rule is unchanged;
  - demolishing the lobby under a shaft is refused while the shaft relies on it, just as
    dependents work today.
- **Simulation.** A floor's walkable spans are the union of built cells, which is unchanged. A
  lift's door position on a lobby floor is its shaft centre, as today. No routing or transfer
  logic changes.
- **Neutrality.** Overlaps are impossible in existing towers, so behaviour there must be
  identical. The P3.1 neutrality test (transfer log, state, accounts) must pass unchanged.
- **Saves.**
  - Room records are unchanged, but the placement rule changes, so the save format moves to
    schema 8.
  - Older builds then refuse a save with an interior shaft with a clear "newer version" message,
    instead of calling it invalid.
  - Migration 7→8 changes no data.
  - Loading applies the layer rule and tamper tests cover it: a lift overlapping an office, a
    lobby overlapping a lobby, a café over a shaft.
- **Undo and redo.** Build, extend and demolish of an overlaid shaft are exact inverses. The
  lobby is never touched by them.
- **Tests.**
  - The exact preview footprint, conflicts and cost.
  - A central lobby shaft in an empty plot, and in a mixed tower with people riding.
  - Two shafts through one lobby.
  - Shafts through basement lobbies.
  - Extension blocked by a unit with the right message.
  - Undo and redo across the overlay.
  - Save and reload mid-transfer, replayed against the uninterrupted game.
  - Lobby demolition refused under a shaft.
  - Natural-day continuity with people crossing a lobby in front of an interior shaft.

## 4. Decisions for Shano (my recommendation first)
- **D1. Inspector:** keep the floating top-right panel with pan clearance (recommended), or dock
  it as a right-hand column (less tower width).
- **D2. Lobby cost under a shaft:** no change (recommended; simplest and honest), or refund the
  covered lobby share.
- **D3. Units in the way of a shaft:** always block with a clear reason (recommended for now), or
  offer a confirmed demolish of *vacant* units.
- **D4. Order:** see section 5.
- **D5. Stairs:** apply the same layer rule to stairs later (recommended as a follow-up, not in
  U3), or now.

## 5. Sequencing without destabilising P3.1, P3.2 or the verified transport
Each step is its own review gate with real-game screenshots and clips. None starts before
Shano's go-ahead.
1. **P3.1 independent review** (pending), with any fixes.
2. **U1** (strip, camera, panning). It touches only HUD, camera and input, and the neutrality
   test proves the simulation is untouched. Small; a good first step.
3. **U2** (handles and feedback). It uses the existing resize, and adds live-transfer resize,
   undo, save and replay tests.
4. **U3** (construction layer). A design review of section 3 first, then the implementation with
   schema 8. It goes **before P3.2**, so P3.2's new trips are designed and tested on the final
   construction rules and are not re-baselined twice.
5. **P3.2** and on, as approved.

If Shano would rather see P3.2 first, U1 and U2 are still independent of it. U3 can follow P3.2,
at the cost of re-running P3.2's route tests afterwards.

## 6. Acceptance criteria (summary)
- **U1:**
  - nothing in the world view is ever under the strip; every built cell can be brought into view
    and built on;
  - zoom stays anchored at the cursor; placement is exact after resize, fullscreen and UI-scale
    changes;
  - all tools are reachable at the minimum window and at 4K;
  - left-drag pans in Select, a still click inspects, and no build or demolish happens by
    accident in any tool (automated input tests plus a real-input QA scenario);
  - pause stops the simulation but not panning;
  - all four directions work at three zoom levels;
  - before and after screenshots, windowed and fullscreen, at 1600×900, 2560×1600 and 3840×2160;
    a panning clip;
  - the P3.1 neutrality test is unchanged.
- **U2:**
  - handles are visible on the selected shaft; the drag preview shows the exact floors, price and
    the first conflict with its reason;
  - the result matches the inspector buttons;
  - the car, riders, queues and ids are preserved;
  - a resize during a live transfer reloads and replays identically; undo and redo are exact.
- **U3:**
  - a central shaft builds inside a lobby; the lobby keeps its id and walk path;
  - units in the way are blocked with their name and nothing is changed;
  - costs are charged once;
  - schema 8 with tamper tests;
  - the neutrality test passes for existing towers;
  - natural-day continuity and lift-queue tests pass with interior shafts.

## 7. Not in scope
Service-floor selection, express lifts, art rollout, audio, purchases, merge, tag or release.
GPU measurements on Shano's laptop remain a separate gate.

## 8. Approved decisions (PR #3 comment 8004588709)
- **D1. Inspector docked on the right,** in its own reserved layout column (not my
  recommendation, which was to keep it floating; Shano chose the docked column). Neither the
  inspector nor the bottom strip (tools, clock, speeds) may cover the playable view or accept world
  build clicks. Responsive at the minimum window (1024×720), every supported UI scale, 16:10,
  ultrawide and 4K: the tower keeps enough area, and the panel scrolls when its content is taller
  than the space. Placement, clamping and zoom anchoring account for both reserved areas (bottom
  strip and right column).
- **D2.** Lobby price unchanged under a shaft.
- **D3.** Shaft placement and extension through offices, flats and cafés are **blocked**, with the
  unit highlighted and an explicit reason. No demolition, not even of vacant units, in this scope.
  Reserved vertical transport space and flexible floor layouts are to be planned separately, if
  needed.
- **D4. Order: P3.1 independent gate → U1 → U2 → U3 → P3.2.**
- **D5.** The stairs overlay comes later (not in U3).
- **Navigation (U1):**
  - keep wheel zoom;
  - Select: left-drag pans past a threshold, a still click inspects;
  - build tools: Space + left-drag pans;
  - middle and right drag and keyboard panning stay.
- **U1 evidence:** before/after screenshots and real gameplay clips showing every gesture, resize
  and fullscreen at 1024×720 (minimum), 1600×900, 2560×1600 and 3840×2160, labelled as a software
  rendering proxy (physical GPU later).
- **U2 additions:**
  - preview the actual extent and price that will be committed;
  - make a partial or blocked extension obvious before the button is released;
  - keep the existing car's identity and a valid passenger and queue state, including during
    live edits.
- **U3 design check before coding:** selection and inspection of overlapping rooms, cell
  indexing, support, undo/redo, saves, painting of a lobby and lift together with their
  footpaths, cost and route identity.


## 9. U1 implementation notes (started after James's P3.1 gate PASS, comment 8004886623)
- **Layout:**
  - top bar;
  - tower area;
  - inspector column docked on the right, 280 logical px: the room/tool panel in a vertical
    scroll area, then the cursor position, clock and speeds at its foot;
  - construction strip docked along the bottom, holding every tool.

  All docked areas are opaque. The first version kept the clock in the strip. The real-input QA
  run at 1024×720 then showed Lift Shaft and Demolish hidden under it (and Demolish at
  2560×1600), so the clock moved into the column and the layout test was tightened to require
  every tool fully visible.
- **Logical sizes.** The project stretches canvas items with a 1024×720 base, so the layout
  works in logical pixels:
  - 1024×720 at the minimum window;
  - 1280×720 at 1600×900 and 3840×2160;
  - 1152×720 at 2560×1600;
  - 1720×720 at 3440×1440;
  - interface sizes 0.9 and 0.8 enlarge it.

  Full tool labels fit from 1024 px. A compact one-line form and a visible scroll bar remain as
  fallbacks.
- **Camera.**
  - `CameraController.view_source` returns `Hud.world_rect()`;
  - clamping, Home, keyboard and scripted zoom, and resize/fullscreen/UI-scale recentring use
    that area;
  - `position` still means the world point at the window centre, so the screen↔world mapping is
    the canvas transform (tested against it).
- **Gestures:**
  - Select: left press past 6 logical px pans, and a still press inspects on release;
  - Space + left drag pans in every tool;
  - Space tap toggles pause on release (Pause key unchanged);
  - middle/right drag, keys and wheel unchanged;
  - presses, wheel steps and touchpad gestures outside the tower area never reach the world.
    Before U1, a wheel step over a HUD panel zoomed the tower; that is fixed.
- **No simulation, rules or save change.** The P3.1 neutrality test (transfer log, snapshot,
  accounts, balance hashes) runs unchanged in the suite.
- **Not testable here:** a physical touchpad (Linux usually sends two-finger scrolling as wheel
  steps, which zoom; pinch and pan gestures are handled only if the system delivers them), a
  real window manager's fullscreen (Xvfb has none), and GPU rendering. These need Shano's laptop.

## 10. U2 implementation notes (started after James's U1 gate PASS, comment 8024432000)
- **Plan (core, read-only).** `ShaftResizePlan.make(state, lift, end, floor)` steps one floor at
  a time from the dragged end towards the requested floor. Every step goes through
  `TowerState.check_resize`, the same check as the resize itself. It keeps the last legal span
  and stops at the first refusal. Each refusal is monotonic: money, overlap, plot limits,
  maximum or minimum height, rooms resting on a floor, support. So the plan is the largest legal
  span. It records the exact price or refund, the first blocked floor, a plain reason and the
  blocking room.
- **Reasons:**
  - "<Unit> on floor N is in the way.";
  - "The highest / deepest floor a Lift Shaft can reach is N.";
  - "Lift Shaft must span at least 2 floors.";
  - "Cannot shorten: N room(s) rest on or hang from the floors being removed.";
  - "Nothing is built under floor N to hold the shaft up." (raising a ground-floor bottom);
  - the resize's own money message.
- **Observed geometry.** With the current support rules, a unit over a shaft must rest on that
  shaft's top floor, so an upward overlap always blocks at the first floor. Partial extensions
  in practice come from money, plot limits and the maximum height. Tests cover each case.
- **Handles.** Grips sit just inside the end floors, with a fixed on-screen size (44×20 logical
  px, smaller only if a floor is drawn smaller). Pressing one points at the end floor itself, so
  a click without moving never resizes. The target is the floor under the pointer.
- **Input order:** fullscreen → dialogs → Space → handle drag → docked UI → left pan → camera →
  tools. A handle press is taken only in the Select tool without Space.
- **Preview.** The cursor tip goes beside the shaft's column, wrapped to fit inside the tower
  area, so the previewed floors stay visible.
- **Identity.** The resize goes through `_resize_car` as before. Tests resize mid-transfer (up,
  down into the basement, shortening the far end) and check that the same car object, riders,
  crossing, step, door, queues and position are kept. They then save on every one of 40 ticks;
  each reload restores exactly and, 600 ticks later, matches the uninterrupted original. Undo
  and redo are exact.
- **Not in U2:** service-floor (stop) selection, auto-scrolling at the edge of the view while
  dragging (zoom out or pan first), and lifts through lobbies (U3).


## 11. Owner requirement: continuous lobbies and whole-lobby demolition (PR #3 comment 8026795012)

### 11.1 Requirement, as recorded
- Lobby sections built next to each other become **one continuous connected lobby**, whatever
  the number or order of the sections. A bridge section between two lobbies joins both.
  Lobbies with a real gap stay separate.
- Demolish on **any** part of a connected lobby targets **the whole connected lobby** as one
  unit, never one section.
- If anything constructed stands on any part of it, the **whole demolition is refused** until
  that is removed: no partial demolition, no dangling floors, no way round it by clicking an
  apparently empty section. The reason is shown and the blocking structures are identified.
  Nothing changes on refusal: money, geometry, riders and history all stay as they are.
- Joins look seamless, with no repeated walls between sections.
- A lift crossing a lobby (U3) must not split it or make the demolished extent ambiguous. Lobby
  and shaft keep explicit, independent support and transport handling, and nothing unrelated is
  removed silently.

### 11.2 What the game does today (checked at 333f56f)
- Each lobby section is its own room, 6 bays wide, ground floor only. Sections that touch are
  drawn as separate rooms, each with its own end walls.
- Demolishing a section refuses only if something rests on **that section**. A section with
  nothing above it can be demolished alone, which splits a lobby and is exactly the bypass
  Shano describes.

### 11.3 Proposed design (to agree before coding)
- **Grouping is derived, not stored.** A connected lobby is a maximal run of lobby sections on
  the ground floor where each section's end bay equals the next section's first bay. It is
  computed from the existing rooms, so:
  - it is deterministic;
  - the order of building does not matter;
  - a bridge joins two groups at once, and undoing the bridge splits them again;
  - **saves need no schema change or migration**, and old saves group automatically.
  Sections keep their room ids, so routes, history and saves stay exact. One function,
  `TowerState.lobby_group(room_id)`, gives the group (sorted ids, bay span). Selection,
  inspection, the demolish preview, demolition, undo and drawing all use it, so they agree.
- **Building cost** is unchanged: one section costs one section's price (area added only). The
  build preview shows the group it will join ("joins Lobby bays 16–28 → 16–34").
- **Inspection.** Clicking any section selects and outlines the whole group. The inspector shows
  one lobby: bay span, number of sections, total construction cost, total refund, and what
  stands on it.
- **Demolition is one atomic action:**
  - the preview highlights the whole group with the exact total refund (the sum of each
    section's existing refund);
  - if anything stands on any section, the whole group is red, the blocking rooms are outlined,
    and the tip and toast name them (for example "Cannot demolish this lobby: Office Suite on
    floor 1 and Café on floor 1 stand on it");
  - rooms that hang below (basement rooms dug under the lobby) also block, because removing the
    lobby would leave them unsupported;
  - on success every section is removed in **one history entry** (new kind `DEMOLISH_GROUP`
    with the exact rooms and refunds), so one undo restores them all with the same ids and one
    redo removes them all again.
- **Drawing.** The lobby painter is told its left and right neighbours. It omits the inner end
  walls and continues the floor, ceiling and lighting across the join, so a group reads as one
  room. Neighbouring sections are repainted when a section is added or removed. Furniture stays
  seeded per section, deterministic and original.
- **People.** Removing a group goes through the same simulation sync as removing one room today
  (walkers re-plan, routes are rebuilt). A test covers removing a lobby while people are using it
  and replays a save made just before.

### 11.4 Lifts and lobbies (input to the U3 layer design)
- In U3 a shaft occupies a separate transport layer over lobby cells. The lobby cells under a
  shaft remain lobby cells, so **a shaft never splits a group**, and the group's extent is the
  lobby footprint only.
- **Support stays independent.** A shaft that starts on the ground floor stands on the ground,
  not on the lobby. Rooms above a lobby rest on the lobby or on the shaft cell by cell, exactly as
  today.
- **Recommended for demolition (decision L3):** a lobby group with a shaft or stairs standing
  inside it is **refused**, naming the shaft ("Lift Shaft (bays 28–30) stands inside this lobby:
  remove it first"). Nothing is removed silently, and lift identity, riders and queues cannot be
  affected. The alternative (keep the shaft standing on bare ground) is possible but leaves a lift
  with no lobby floor to load from, which is harder to explain.
- Lobby demolition never resizes or removes a shaft, and shaft edits never change a lobby group.

### 11.5 Decisions for Shano (recommendation first)
- **L1. Shortening a lobby.** Shano's rule allows only whole-lobby demolition, so there is no way
  to trim an end section. *Recommended:* keep the rule exactly. A later "lobby end handle" (like
  U2's shaft handles) can trim an end only when nothing stands on the trimmed part, if wanted.
- **L2. Building sections.** *Recommended:* keep 6-bay sections, which merge automatically.
  Optional later: a drag to lay several sections in one action.
- **L3.** A shaft or stairs inside a lobby blocks its demolition (see 11.4). *Recommended: yes.*

### 11.6 Sequencing and acceptance
- **Order (recommended):** U2 re-review → **L (connected lobbies)** as a small slice → U3 layer
  design check (with 11.4) → U3 → P3.2. L needs no schema change and defines what "the lobby"
  is before U3 puts shafts inside lobbies, so U3's identity and support rules are written
  against groups once rather than reworked.
- **Acceptance (failing tests first):**
  - adjacent placements in either direction and in any order merge;
  - bridges join, and gaps keep groups separate;
  - build cost charges only the added section;
  - one aggregate inspection from every section;
  - whole-group demolition from every original section, with the exact refund preview and
    refund, as one undo/redo step;
  - refusal when anything stands on any end or middle section, including multi-storey rooms
    and rooms spanning two sections, and for basement rooms below, with state JSON and ledger
    byte-identical;
  - demolition succeeds after the blockers are removed;
  - people using the lobby re-plan, and a save made before reloads and replays identically;
  - old saves load and group;
  - neutrality test unchanged;
  - seamless drawing, with no inner walls in a pixel probe.
- **Evidence:** real in-game stills and short clips showing a merge, the whole-group preview, a
  refused demolition with the blockers named, and a successful whole-lobby removal. Captures at
  1024×720, 1600×900, 2560×1600 and 3840×2160 (software proxy).

### 11.7 Approved (PR #3 comments 8028010396 and 8028307342)
- James supports L before U3, with derived maximal groups that keep section ids.
- Shano: "You have my approval." The decisions are:
  - **L1:** whole connected lobby demolition only, with no trimming;
  - **L2:** adjoining 6-bay sections, grouped automatically;
  - **L3:** an overlapping lift or stairs blocks lobby demolition, with an explicit reason and no
    silent removal of infrastructure.
- The whole demolition is refused while anything remains above any part of the lobby, or would
  otherwise be left unsupported.
- **James's extra checks:**
  - monetary bounds are checked before any change;
  - all-or-nothing refusal, commit, history and undo, including support below;
  - real old-save fixtures load;
  - routes reconnect without duplicating or dropping people;
  - an overhead room over one section blocks demolition from every other section;
  - bridge build, split on undo, and independent components;
  - rejections leave the simulation, ledger and history identical.

### 11.8 Implementation notes (slice L)
- **Grouping:** `TowerState.lobby_group`, derived on every call. There is no schema change and
  no migration, and the real v0.1.0 save groups correctly.
- **Refund:** the sum of each section's existing refund, checked against the money limit before
  anything changes.
- **History:** one DEMOLISH entry records every section. Undo validates all of them first; redo
  requires exactly the same sections to still form the lobby.
- **Blockers:** anything whose support uses a cell of any section, above or below, named by type
  and floor (up to three, then "n more"). In the preview they get an amber hatch, a dashed
  outline and a warning mark.
- **L3 today:** lifts and stairs cannot share lobby cells, so they cannot be inside a lobby. The
  named refusal for an overlapping shaft is part of U3's acceptance, together with the layer
  model in §11.4.
- **Drawing:** joined sides have no end wall. The first section is the entrance; the following
  sections are the lounge variant.

