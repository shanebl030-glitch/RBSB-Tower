# Architecture (v0.1.0)

```
project.godot            engine config (Godot 4.7.2, Compatibility renderer, 1024x720 logical base)
data/game_rules.json     plot size, economy and room catalogue (data, validated on load)
src/core/                deterministic simulation — no nodes, rendering, input or files
  game_rules.gd          strict parser/validator for data/game_rules.json
  room_type.gd           immutable room definition
  room_instance.gd       placed room value (id, type, bay, floor, width)
  tower_state.gd         authoritative state + placement/demolition rules + signals
  construction_history.gd exact undo/redo (session only)
  action_result.gd       success/failure result with stable codes and player-facing text
  json_int.gd, money.gd  strict JSON integers; integer currency formatting
  sim/                   people and lifts (0.2.0 S3; docs/SIMULATION.md)
    transport_network.gd walkable floor segments, stair/lift landings, cached route search
    person.gd, lift_car.gd plain data + collective-control lift logic
    tower_sim.gd         ticks people and cars; schedules; keeps up with tower changes; snapshot
    day_book.gd          today's figures and 28 closing reports (S5)
    sim_restore.gd       strict validation when loading a saved simulation
src/persistence/         files only — no rendering or input
  save_codec.gd          versioned, checksummed JSON save format; validation; migration hook
  save_store.gd          slot files, atomic replace, verified temp file, protected backup
  settings_store.gd      user preferences (ConfigFile)
src/presentation/        draws the state; never mutates it
  tower_view.gd          room visuals in sync with TowerState signals; on-screen animation only
  room_art.gd, paint.gd  original procedural vector artwork (no bitmap assets)
  room_visual.gd         cached static interior + animated layer + construction reveal
  structure_layer.gd     roofs/parapets/facade columns derived from the layout
  ground_layer.gd        street scenery and construction grid
  backdrop.gd            screen-space sky, parallax skyline, clouds
  camera_controller.gd   zoom-to-cursor, pan, clamping
  placement_preview.gd   ghost/highlight for the active tool
  effects.gd             dust and collapse effects (cosmetic)
  sim_layer.gd           people, queues and lift cars drawn from TowerSim each frame (S4, prototype art)
  people_art.gd, seven_seg.gd  figures and floor-indicator digits (S4, prototype art)
src/ui/                  theme, HUD, dialogs, hover hints — report intent through signals only
                         (finances_dialog.gd: accounts, occupancy, traffic; room_status.gd: live inspector text)
                         (hover hints replace engine tooltips; see hover_tip.gd for why)
src/app/                 GameController (wiring + input routing), input bindings, main scene
src/qa/qa_driver.gd      command-line-only QA scenarios inside the real build
src/qa/demo_towers.gd    fixed towers built through the normal rules for QA and save checks
tests/                   dependency-free runner, unit tests, integration tests
tools/                   build, test, smoke and screenshot scripts
```

## Data flow

```
input ──► GameController ──► ConstructionHistory ──► TowerState ──(signals)──► TowerView / HUD
                     │                                    ▲
                     └──► SaveStore ──► SaveCodec ────────┘ (decode builds a fresh, validated TowerState)
```

- **Simulation boundary:** `TowerState` is the only owner of rooms and money. Every mutation is validated and
  is all-or-nothing; failed requests return an `ActionResult` and change nothing. Money is integer-only.
- **Presentation boundary:** views subscribe to `room_added`, `room_removed` and `changed`. Room visuals
  derive their look from a deterministic seed, so a loaded tower looks identical.
- **Persistence boundary:** the codec works on plain dictionaries and constructs a `TowerState` via
  `restore_room`, which applies the same geometry rules as building.
- **Input safety:** HUD panels and modal dialogs consume mouse events; the world only acts on unhandled input,
  the controller additionally ignores presses, wheel steps and gestures outside the tower view area
  (`Hud.world_rect()`), and all world input is ignored while any dialog is open.
- **Docked HUD (U1):** top bar, inspector column (right) and construction strip (bottom) reserve their space;
  the camera's `view_source` returns the remaining tower area, and clamping, Home and zoom without a cursor
  are computed for it. `CameraController.position` keeps Camera2D's meaning (world point at the window
  centre), so screen↔world conversion is the canvas transform.
- **Connected lobbies (slice L):** `TowerState.lobby_group(id)` derives the connected lobby from
  the rooms (sections joined end to end on one floor, sorted by bay); nothing extra is stored.
  `check_demolish`/`demolish` treat a lobby as its whole group: `group_blockers` collects every
  room resting on or hanging from any section, a refusal returns them in `ActionResult.blockers`,
  and success removes every section in one layout change with the summed refund
  (`ActionResult.rooms`). `ConstructionHistory` stores all sections in one DEMOLISH entry;
  `revert_demolish_group` validates every section before restoring any. Presentation reads the
  same group for the hover/demolish preview (`PlacementPreview.show_target(..., blockers)`) and
  the inspector; `TowerView` gives each lobby `RoomVisual` its join flags (`RoomArt.JOIN_*`) and
  redraws neighbours when a section is added or removed.
- **Lifts inside lobbies (U3):** `TowerState` keeps two cell indexes, the base layer
  (`_cells`, every structure but lifts) and the shaft layer (`_shaft_cells`). `base_at`,
  `shaft_at` and `rooms_at` read them; `room_at` is the pointer target (shaft first). Insert and
  erase touch only a room's own layer. `_check_geometry` allows exactly one shared cell, a lift
  over a lobby, except when restoring a save older than format 8. Support is "held by another
  structure" (`_held_by_other`), and `_dependents_on_cells(removing, cells)` only reports a
  dependent whose support cell would be left empty. `_entrance_check(removing, adding)`
  evaluates U3-E on the layout that would result from any mutation (build, resize,
  `apply_resize`, `revert_build`, `revert_demolish_group`, redo through `check_build`) and in
  `verify_integrity` (load). `entrance_point(section)` feeds `TransportNetwork.lobby_points`.
  Presentation: lift visuals live in `TowerView.shafts_root` (between rooms and people), and
  each lobby section has a `RoomArt.LobbyLayout` (shaft spans, entry x, door) when a shaft
  stands in its group, else null for the classic drawing. `Hud` builds inspector links from
  `lobby_groups_for_shaft` / `shafts_in_group`.
- **Lift-shaft handles (U2):** `ShaftResizePlan` (core, read-only) plans a drag of one shaft end:
  the largest span `TowerState.check_resize` allows towards the requested floor, its price,
  the first blocked floor, a plain reason and the blocking room. `ShaftHandles` (presentation)
  draws the grips and the preview. `GameController` routes handle presses before panning and
  applies the plan through `ConstructionHistory.resize`, the same path as the inspector buttons.
  The simulation follows through its usual `sync`/`_resize_car`.

## Placement rules (v0.1.0)

A room may be built only if: its type exists; it is fully inside the 64-bay × 30-floor plot; its type allows
the floor (Lobby: ground only; Office and Apartment: floor 1+; Café: any); it overlaps nothing; every bay
beneath it is occupied (floors above ground); and the balance covers the cost. Demolition is refused while any
room rests on the room. Refund = 50% of cost, rounded down.

## Multi-storey structures (0.2.0 slice S2)

Stairs and lift shafts are rooms with a `height` (stairs 2, lifts 2–33) that occupy every cell of
their span. Support depends on the span: entirely above ground it rests on the storey below its
bottom; entirely underground it hangs from the storey above its top; crossing floor 0 it is
anchored by the ground. Anything may rest on a shaft top. A shaft costs `cost + cost_per_floor ×
height`; extending charges `cost_per_floor` per added floor and shortening refunds the refund
percentage of it per removed floor; a floor can't be removed while something rests on or hangs
from it. Saves restore structures in `TowerState.support_depth` order, so every structure's
support is restored before it whatever the file order.

## People and lifts (0.2.0 slice S3)

`TowerSim` owns the people and lift cars of one `TowerState` and advances them one tick at a time,
deterministically (integer hashes instead of a random generator; id order wherever order could
matter). It watches `TowerState.layout_revision` and re-syncs routes, cars and occupants after any
change. Since S4 the GameController ticks it from the clock at the chosen speed (`advance_time`, never while
a dialog is open) and `SimLayer` draws it, interpolating between ticks; `RoomStatus` (src/ui) writes
the live inspector text. Since S5 it also lets units, closes each day at midnight (rent, café
takings, upkeep booked into the ledger) and keeps the `DayBook`; `FinancesDialog` (src/ui) shows
it. Save schemas 3 and 4 store `TowerSim.snapshot()` and `SimRestore` validates it on load. Details: docs/SIMULATION.md.

## Room lighting and day/night (0.2.0 slice P3.2)

Presentation only; nothing in the simulation or the save changes (a test runs a 3-day tower with
and without lighting queries and compares the transfer hash, the snapshot and the save).
`RoomLighting` (src/presentation) derives each room's `LightState` from the simulation's spot
holders (`TowerSim.spot_holders`) and clock: offices lit while anyone holds a spot, a desk's
monitor only while its desk is held; flats lit while a resident is home and awake, the TV only for
an awake sofa holder, curtains only while someone is awake; cafés lit in the interim visitor window
(until P3.4) or while anyone is inside, a table's cup steaming only for a seated customer.
Residents sleep from a bedtime (22:00-00:30) to a wake time (05:45-06:45) hashed from their id and
the day. Lobbies, stairs and lifts are public lighting (always lit). `daylight(t)` is a smoothstep
curve (dawn 05:30-07:30, dusk 18:30-20:45).
`TowerView.refresh_lighting` (when the clock has moved, at most 30 Hz) reads rooms only, never the
whole population: it hands each `RoomVisual` its `LightState` (the animated layer draws ceiling
beams, lamps, screens, TV, steam and curtain movement from it; fittings stay in the static mesh),
and fills `LightingLayer` (between the people and the building frame): a night-blue shade over
unlit private rooms (12% by full day, 78% at night), night glass over flat windows, street-lamp
glows, and the separate safety layer (exit-sign glow on stairs, always on). Ground and frame are
tinted at night. `Backdrop` takes the time through `time_source` and blends night, twilight and
day sky colours, moves the sun and moon, shows stars and lights the skyline windows from dusk.

## Deliberately deferred

(Section written for v0.1.0; 0.2.0 slices since add the clock, stairs, lifts, the people
simulation, occupancy and the daily accounts above.) Audio, satisfaction, rent setting, debt and
bankruptcy are not implemented and nothing in the UI implies that they work.
