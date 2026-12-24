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


## 12. U3 layer design: lift shafts inside lobbies (for review before coding)

Gate: James 8029988378 (L PASS; prepare the U3 layer design before coding), Shano 8030021393.
Builds on §3 (U3 outline) and the approved decisions D2 (lobby price unchanged under a shaft),
D3 (no placement or extension through offices, flats or cafés, and no demolition) and D5 (no
stairs overlay in U3), plus §11.4 and L3. Nothing here is implemented. Created By Shane BlackbuRn

### 12.1 What the game does today (checked at 4571306)
- **One room per cell.** `TowerState._cells` maps each cell to one room id. `_check_geometry`
  refuses any overlap ("Space is occupied by Lobby"), and undo, redo and save loading apply it
  again.
- **Walking routes come from occupancy.** `TransportNetwork` builds a floor's walk segments from
  `is_occupied`, so people already walk across a shaft standing between two lobbies. Lift stops
  sit at the shaft centre (`lift_x`). Entrances (`lobby_points`) are lobby centres.
- **Support counts any built cell.** `support_floor_for_span` and `_dependents_on_cells` work
  cell by cell. `support_depth` gives the load order.
- **Old builds refuse newer saves.** `SaveCodec` refuses a newer save format with "This save was
  made by a newer version…" (it never misreads one).
- **Lobby groups are unchanged by L.** In the demo tower, lobby 16–27, shaft 28–30 and lobby
  31–42 are two lobby groups: the shaft is not lobby, so it separates them.

### 12.2 Layer model
- **Three layers, decided by the room's kind** (a validated `layer` field in `game_rules.json`,
  defaulting from the kind):
  - *floor:* lobby;
  - *transport:* lift shaft;
  - *unit:* office, apartment, café, and stairs, which stay exclusive (D5).
- **The only legal overlap is a lift-shaft cell on a lobby cell.** Every other overlap stays
  illegal: shaft and unit, shaft and stairs, shaft and shaft, lobby and lobby, lobby and unit.
  D3 holds: nothing is demolished or charged to make room.
- **Data.** `RoomInstance` is unchanged. `TowerState` keeps two cell indexes: `_cells` (floor
  and unit layers, one room per cell as today) and `_shaft_cells` (lifts).
- **No silent change of meaning.** Instead of a `room_at` that would quietly change meaning,
  there are explicit queries:
  - `base_at(b, f)`: the lobby, unit or stairs;
  - `shaft_at(b, f)`;
  - `rooms_at(b, f)`: top layer first;
  - `is_occupied`: either index.
  
  `room_at` is removed, so the compiler forces every one of its ~20 call sites (controller,
  structure layer, view, support, resize plan) to choose one. Each choice is listed in the PR.
- **Lobby identity and footprint are unchanged.** A lobby keeps its id, price, refund, footprint
  (including the cells under a shaft) and its connected group. `lobby_group` follows base-layer
  lobbies, so a shaft inside a lobby never splits it.
- **Shaft identity is independent.** It keeps its own id, its normal price per floor (including
  the lobby floor), its normal refund and its own support. Lobby price is unchanged (D2), and
  nothing is charged twice.

### 12.3 Support
- A cell is "built" if either index holds it, so the rule is unchanged.
  - A shaft starting on the ground floor stands on the ground, not on the lobby.
  - A shaft starting above ground rests on whatever is below, as today.
  - Rooms above rest cell by cell on the shaft top or the lobby.
- `_dependents_on_cells` looks at both layers. So a room resting on a shaft top inside a lobby
  blocks demolishing the shaft, and anything on the lobby blocks demolishing the lobby, exactly
  as today.
- The load order (`support_depth`) is unchanged: both structures on floor 0 are anchored by the
  ground.

### 12.4 Placement and extension (non-destructive)
- **Building a shaft over lobby cells** is allowed. The preview shows:
  - the exact footprint and floors;
  - the shaft price only;
  - "Inside Lobby, bays a–b. The lobby is unchanged."
- **Anything else in the way refuses**, with the blocking room named and outlined (the same
  amber outline as L).
- **Extension** (U2 handles and inspector buttons) uses the same layered check, so a shaft can be
  extended down from the lobby floor into basements, or up from a basement through the lobby.
  `ShaftResizePlan` only changes what counts as a conflict.
- **Laying a lobby section over an existing shaft** (decision U3-A, below) is the same overlap
  seen from the other side. It is needed so a lobby can be built around a central shaft that was
  placed first.

### 12.5 Selection and inspection (unambiguous)
- **A shared cell targets the shaft** for Select hover, inspect and the Demolish tool, because
  the shaft is the top layer. The outline covers only the shaft, and the tip says
  "Lift Shaft, floors G–6 (inside Lobby, bays 0–17)". The lobby is never the target from a
  shared cell, so a demolish click there can only ever affect the shaft.
- **The lobby is selected** from any lobby cell outside a shaft. A 6-bay section always has free
  cells, because a shaft is 3 bays wide.
- **Cross-links in the inspector:**
  - shaft: "Stands inside: Lobby, bays 0–17 [Select lobby]";
  - lobby: "Lift shafts inside: Lift Shaft, bays 7–9 [Select]".
- The U2 handles are unchanged: they belong to the shaft.

### 12.6 Demolition (L3)
- **A lobby is refused** while any shaft has a cell on any of its cells, with each shaft named
  and outlined together with the other blockers:
  "Cannot demolish this lobby: Lift Shaft (bays 7–9) stands inside it. Remove it first."
  Nothing is removed silently.
- **Demolishing a shaft inside a lobby** follows today's rules (refused while something rests on
  its top). The lobby is untouched, and its cells read as plain lobby again.
- **Undo and redo** of build, extend and demolish are exact inverses, re-validated against the
  layered rule. A lobby demolition is never undone into a state that hides a shaft conflict.

### 12.7 People, routes and replay
- **No routing or transfer code changes.**
  - Walk segments are still the union of occupied cells.
  - Stops are still at the shaft centre, so on the lobby floor people walk through the lobby to
    the shaft.
  - Entrances stay at lobby centres. Moving them would change existing towers' routes.
- **Neutrality.** Existing towers contain no overlaps, so their behaviour must stay bit-identical:
  - the P3.1 neutrality test passes unchanged;
  - a new check compares transfer-log, state and accounts hashes on the demo tower and L's busy
    tower against the pre-U3 build.
- **Interior shafts get the P2 replay method:**
  - live transfers through a lobby-floor stop;
  - save every tick, reload, and replay against the uninterrupted game;
  - undo and redo mid-transfer;
  - natural-day queue continuity with people crossing the lobby in front of the shaft.

### 12.8 Drawing
- **Draw order.** Transport visuals are drawn above floor rooms (fixed z order), whatever the
  build order.
- **Lobby furniture avoids shafts.** The lobby painter is given the spans covered by shafts, and
  places the door, desk, benches, prints and plants outside them (deterministic). The entrance
  door moves to the first free span. The lobby is redrawn when a shaft over it is added,
  removed or resized. Join flags (L) are unchanged.
- **The shaft's lobby-floor storey** shows its doors opening onto the lobby, with the lobby's back
  wall continuing on both sides. People and queues are drawn as today, in front of both.

### 12.9 Saves: schema, migration and rollback
- **Room records are unchanged.** Schema 8 means only "layered placement rule".
  - A schema ≤ 7 file containing an overlap is refused as invalid (tamper protection).
  - A schema 8 file is validated with the layered rule.
  - Migration 7→8 changes no data.
- **Writer (decision U3-B, recommended): write 8 only when the tower contains an interior shaft,
  and 7 otherwise.** Towers without one stay openable by older builds, including Shano's
  `eaaffed7d29f` candidate. A tower with one is refused by older builds with the existing
  "newer version" message, never misread. The alternative is always writing 8, which is simpler
  but makes every new save unreadable by older builds.
- **Old saves with shafts between lobby sections are loaded unchanged.**
  - Nothing is moved, merged or deleted.
  - Their lobbies stay separate groups (the shaft's cells are not lobby cells).
  - State is byte-identical after load, and replay matches.
  
  This is tested with a demo-tower save, the real v0.1.0 fixture, and a generated schema 7 save
  with lobby | shaft | lobby and live riders (decision U3-C).
- **Rollback:**
  - Code: revert the U3 commits. There is no data migration to undo.
  - Saves: schema 7 saves never change format. Schema 8 saves are refused cleanly by older
    builds, so the safe path back is a pre-update backup (the Beta 2 stage 6 updater design
    makes those automatic).
- **Tamper tests** load each of these and expect a refusal with nothing loaded:
  - a shaft overlapping an office, flat, café, stairs or another shaft;
  - a lobby overlapping a lobby;
  - a schema 7 file with an interior shaft;
  - a shaft hanging unsupported inside a lobby.

### 12.10 Tests (written first, shown red)
- **Rules:**
  - a central shaft in a lobby (alone, and in the mixed demo tower);
  - two shafts in one lobby;
  - a shaft through the lobby from a basement;
  - extension up and down through the lobby floor;
  - blocked by each unit type and by stairs, with the blocker named and state byte-identical;
  - price charged once;
  - the lobby's id, cost and group unchanged;
  - a lobby section laid around an existing shaft (if U3-A).
- **L3:** lobby demolition refused from every section while any shaft is inside it, naming the
  shaft, with nothing changed; allowed after the shaft is removed.
- **Selection:**
  - a shared cell targets the shaft in Select, Demolish and hover;
  - inspector cross-links;
  - a demolish click on a shared cell never touches the lobby.
- **History:** undo and redo across every overlay action, including a redo refused after an
  external change.
- **Saves:** schema 8 round trip; schema 7 written when there is no overlap; the old-save
  fixtures byte-identical; every tamper case.
- **Simulation:** neutrality hashes on existing towers; live-transfer replay at a lobby-floor
  stop; a natural day with people crossing in front of the shaft.
- **Drawing:**
  - transport is drawn above the lobby whatever the build order;
  - lobby furniture is outside shaft spans;
  - neighbours and the lobby are redrawn on shaft add, remove and resize.

### 12.11 Evidence
Real running-game captures, through real input, at 1024×720, 1600×900, 2560×1600 and
3840×2160, labelled as a software proxy:
- before (today's "Space is occupied by Lobby" refusal);
- the interior-shaft preview and the built shaft;
- people crossing in front of the shaft;
- a shaft extended down through the lobby floor;
- an office blocking placement or extension;
- a refused lobby demolition naming the shaft;
- shaft removal leaving a plain lobby;
- save, reload and continue.

There will also be a short clip.

### 12.12 Decisions for Shano (recommendation first)
- **U3-A:** a lobby section may be laid over an existing shaft (the same overlap, from the other
  side). *Yes.*
- **U3-B:** write save format 8 only when an interior shaft exists, so other towers stay
  openable by older builds. *Yes.*
- **U3-C:** in old saves, a shaft standing *between* two lobby sections stays a separator: no
  automatic merge, move or deletion. With 6-bay sections and a 3-bay shaft gap, the two lobbies
  cannot be joined without rebuilding one of them. *Keep as is.*
- **U3-D:** a click on a shared cell targets the shaft, and the lobby is reached from its free
  cells or the inspector link. *Yes.*

### 12.13 Slicing
One review gate. The commits are staged:
1. core layer rules, support, history and saves (tests first);
2. selection, preview, inspector and drawing;
3. QA scenario, captures and clip.

U3 covers lift shafts only (D5: stairs stay exclusive). No routing changes and no new feature
scope.

### 12.14 Owner decisions (Shano, 24 Dec, in the Claude Code session)
Shano: "Approve U3-A to U3-D". This records:
- **U3-A:** a lobby section may be laid over an existing shaft;
- **U3-B:** save format 8 is written only when an interior shaft exists;
- **U3-C:** in old saves, a shaft between two lobby sections stays a separator, with no automatic
  merge, move or deletion;
- **U3-D:** a shared cell targets the shaft; the lobby is reached from its free cells or the
  inspector link.

James's technical design review of §12 is still required before implementation starts.

### 12.15 Resolutions to James's design review (8030253673; Shano approved the clarifications 8030300599)
These replace §12.5's claim that a section always has free cells, and sharpen §12.3, §12.7 and
§12.9. U3-A to U3-D are unchanged. One new, narrow refusal (U3-E) is added for Shano to
confirm.

#### R1. Coverage, entrances and navigation
- **Coverage can be total.** Two shafts (for example bays 0–2 and 3–5) can cover a whole 6-bay
  section, and one shaft can touch two sections of one lobby, or two separate lobbies (for
  example lobby A ending at bay 5, empty bay 6, lobby B from bay 7, and a shaft over bays 5–7).
- **Entrance spans.** Each lobby section has at most one entrance span: its uncovered run of at
  least **2 adjacent bays** (64 px, room for the revolving door and a person) that is nearest
  the section centre, with ties going left. A section with no such run has no entrance.
  - The entrance point (`lobby_points`) of an uncovered section is **exactly today's**: its
    centre.
  - The point moves only when a shaft covers the centre cell. It moves to the middle of the
    entrance span, in sim x units, rounded down.
- **U3-E (new refusal, recommended).** A placement or extension is refused if it would leave
  any connected lobby with **no entrance span**, saying "This would block every entrance of
  Lobby, bays a–b: leave 2 free bays." Nothing changes on refusal.
  - It applies to: building a shaft, extending a shaft into the lobby floor, and laying a lobby
    section over shafts (U3-A).
  - It does not restrict anything else: full coverage of one section is allowed while the lobby
    keeps an entrance elsewhere, and partial overlap at either end is allowed.
  - It narrows U3-A and shaft placement only in the case that would wall a lobby off. It does
    not change U3-B, U3-C or U3-D.
- **Navigation from every shared cell (U3-D).**
  - A shared cell targets the shaft.
  - The shaft inspector lists **every connected lobby it overlaps** (one or two), sorted by
    first bay, each with "Select lobby". Clicking it selects that whole lobby group with the
    outline.
  - The lobby inspector lists every shaft inside it.
  - Every lobby keeps an entrance (U3-E), so it always has at least 2 free bays to click as
    well. A fully covered section is reached through its group.

#### R2. Real arrivals and departures, versus drawing
- **Where people arrive and leave** (`_depart`, `_at_goal`, `_replan`) is `lobby_points`,
  derived as in R1. Nobody arrives or leaves inside a shaft span, and the revolving door is
  drawn on the entrance span of the group's first section that has one.
- **People walk in front of the shaft.** On the lobby floor they are drawn in front of the
  shaft's lobby-floor storey, never inside the car. They board only at the shaft's stop, as
  today.
- **Existing towers keep their exact route coordinates, order and hashes.** Points stay in
  room-id order, and an uncovered section's point is unchanged. Existing towers have no
  coverage, so the neutrality hashes must match.
- **Overlapping layouts do change an entrance coordinate**, and I won't claim otherwise. When a
  shaft is added, resized or removed over a section centre, the network is rebuilt in
  `sync()`:
  - people on their way out re-plan to the new points;
  - people walking on the lobby floor stay walkable (shaft cells count as occupied) and re-plan;
  - people waiting outside arrive at the new points;
  - nobody is at a removed point when it moves, because arrival at a point ends the trip in the
    same tick.
- **Saves.** Points are derived from the rooms and never stored, so a reload derives the same
  points.
- **Tests:**
  - live trips while a shaft is added, resized and removed over a centre, with ids conserved and
    snapshot validation;
  - save every tick and replay;
  - removing the overlap restores the original points exactly, compared with a tower that never
    had it.

#### R3. Support, structure and undo
- **The rule: actual support after the operation.** A structure resting on or hanging from a
  cell blocks an operation only if that cell would be **left empty**. The owner rule says
  "…or would otherwise be unsupported".
  - Without overlap, a cell has one occupant, so this is the same as today's rule for every
    existing tower.
  - Example: a basement room hanging under a shared ground cell does not block removing the
    shaft, because the lobby still holds that cell.
- **L3 stays unconditional and separate.** A lobby with any shaft cell on any of its cells is
  refused for demolition, whatever support says, naming each shaft.
- **The same check everywhere:** `check_demolish`, `check_resize` (shortening frees cells),
  `revert_build`, `revert_demolish_group`, redo, `apply_resize`, and load. On load, each
  structure's support cells must be held by **another** structure. A shaft's own old cells
  never support it during a resize (`ignore_id`).
- **Indexes.**
  - `_insert`, `_erase` and `_replace` touch only the room's own layer, so they never delete the
    other occupant.
  - `verify_integrity` checks that each room's cells are in its layer's index only, that every
    overlap is lift over lobby, that each index's size equals the sum of its rooms' areas, and
    that there are no stale or orphan cells.
  - Refused operations leave both indexes and the state JSON byte-identical.
- **Tests:**
  - a lobby spanning two shafts;
  - a shaft spanning two sections;
  - a shaft touching two separate lobbies;
  - partial overlap at each end;
  - two independent ids;
  - blocker identification;
  - a room on the shaft top, and a basement room under a shared cell, when removing each layer;
  - resize shortening off a lobby cell;
  - undo, redo and load of each case;
  - the old layout unchanged after every refused mutation.

#### R4. Save versions and compatibility
- **The input version is kept through validation.** `decode` records the file's original
  `schema_version` before migrating and passes it to state building. The layered rule applies
  only if that version is at least 8.
  - A file declaring 7 or lower with an overlap is refused, even with a recomputed checksum
    (tested).
  - Migration 7→8 adds no data.
- **The writer picks the version by content (U3-B).** It writes 8 if the tower has any shaft
  cell on a lobby cell, otherwise 7. It goes back to 7 as soon as the last overlap is removed.
  - The snapshot holds room ids, positions and route legs, which are re-planned on every layout
    change. So a schema 7 save written after the overlap is gone references nothing that older
    code cannot rebuild.
- **The pre-upgrade copy is kept.** The first time a slot whose current file is format 7 or
  lower is about to be written as format 8, its old file is copied once to `slot_N.v7.rbsbsave`.
  - That copy is never overwritten. The normal `.bak` rotation is unchanged.
  - Restoring it is manual until the Beta 2 stage 6 updater adds a recovery option. Its path is
    documented in SAVES.md.
- **Real cross-version tests, using the old executable built from `eaaffed7d29f`** (save format
  7; simulation and save code unchanged since):
  - a populated schema 7 save from the U3 build, with people mid-journey and full accounts,
    loads in the old build, and its state and snapshot match;
  - a save written as 7 again after removing the last overlap loads in the old build;
  - a schema 8 save is refused cleanly by the old build ("newer version"), with the file left
    untouched.
- **Limits.** An older build cannot open a tower that still has an interior shaft: going back
  needs the `.v7` copy, a format 7 save, or removing the interior shafts first. Shano's own save
  remains a later real acceptance check (Beta 2 stage 8).

#### Updated test matrix (red first)
| Area | Cases |
|---|---|
| Overlap rule | Shaft over lobby: centre, either end, partial, over two sections, touching two lobbies; two shafts in one section; lobby section laid over a shaft (U3-A); refused against every unit type, stairs and shafts, blocker named; price charged once |
| Entrances (U3-E) | Centre point unchanged when uncovered; point moves to the nearest 2-bay span; full coverage of one section allowed while another entrance remains; refusal when the last entrance would go (shaft build, extension, lobby over shaft); refusal leaves state byte-identical |
| Selection | Shared cell targets the shaft (hover, inspect, demolish); inspector lists one or two lobbies and links to the correct group; lobby lists its shafts; demolish on a shared cell never touches the lobby |
| Support and history | Actual post-operation support for every listed operation; L3 refusal from every section; layer-local insert, erase and replace; integrity cardinalities; undo, redo and load of each case |
| Simulation | Neutrality hashes on existing towers; live trips through add, resize and remove over a centre; nobody arrives inside a shaft; save every tick and replay; overlap removal restores original points |
| Saves | Version kept through validation; tampered schema 7 overlap refused; 7 when no overlap and back to 7 after the last one; the `.v7` copy; real old-executable loading of 7 and clean refusal of 8 |
| Drawing | Transport above lobby; door on the first entrance span; furniture outside shaft spans; redraw on shaft changes |

#### 12.16 Owner decision U3-E (Shano, 24 Dec, in the Claude Code session)
Shano: "Approve U3-E". A shaft build, a shaft extension into the lobby floor, or a lobby
section laid over shafts is refused if it would leave any connected lobby with no entrance span
(2 free adjacent bays). Nothing changes on refusal. U3-A to U3-D are unchanged. Implementation
still waits for James's clearance of §12.15.


#### 12.17 Implementation notes (U3 implemented after James's clearance 8043626329)
- As designed in §12.15, with James's acceptance details: U3-E is evaluated on the resulting
  connected groups of every mutation and on load; every entrance point lies in a free run of at
  least 2 bays (an uncovered centre is kept only when both bays it touches are free); a section
  without such a run contributes no point; every entrance of a lobby group with a shaft has a
  visible cue (revolving door on the first, glazed entry with a sign on the others).
- **One refinement to R4:** the pre-upgrade copy is numbered, `slot_N.v7-K.rbsbsave`, not a single
  `slot_N.v7.rbsbsave`. This follows James's request that a copy from a different or earlier
  tower is preserved but not presented as the current snapshot. Each upgrade gets its own copy,
  none is ever overwritten, and the highest K is the current one.
- **Found while capturing evidence:** at low zoom a 2-floor shaft is covered by its end grips, so a
  click could not open it. A grip click without a drag now opens the shaft (nothing changes),
  with a test. This touches U2's behaviour only for a click that previously did nothing.
- **Found by a test:** `rooms()` and the save checksum ordered rooms by floor and bay only. A
  shaft and a lobby can now share a first cell, so the room id breaks the tie. No two rooms could
  share a first cell before, so existing saves and checksums are unchanged.
- **Cross-version check:** the exact `eaaffed7d29f` export cannot run an external script (a
  release template ignores `--script`). Its `.pck` was therefore run on the same 4.7.2 engine with
  the checker script. It loaded format 7 saves from the U3 build (mid-journey, and after
  removing the last interior shaft) with identical state, snapshot and 600-tick replay hashes,
  and refused format 8 cleanly, leaving the file untouched.

- **After James's QA 8045486728:** (1) live inspector refreshes kept hiding and rebuilding the
  link and lift buttons, which cancelled a held press. They now keep unchanged controls. The
  live figures sit above the controls (Shano chose this over placing them below) in a fixed-height
  block sized from `RoomStatus.live_line_choices` (the longest text of every line, measured at the
  column width), so they never move a button. Tests use real pointer events held across a refresh.
  (2) The §12.4 tip and the blocker outline for refused placement were missing, and both are now
  wired: `_check_geometry` reports every occupant in `ActionResult.blockers`, and the message is
  unchanged. The §12.5 Select-hover tip was also missing and is added, on the shaft and on its
  end grip (a short shaft at low zoom is all grip).
