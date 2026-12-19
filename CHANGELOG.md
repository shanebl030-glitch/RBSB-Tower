# Changelog

All notable changes to RBSB-Tower. Created By Shane BlackbuRn.

## [0.1.0] — unreleased (in review)

Construction foundation. Pre-alpha; not yet approved for release.

### Added
- Godot 4.7.2 project (Compatibility renderer), offline, no network access.
- New game with $2,000,000 starting capital on a 64-bay × 30-floor plot.
- Four room types defined in `data/game_rules.json`: Lobby (ground floor), Café (any floor),
  Office Suite (floor 1+), Apartment (floor 1+), each with its own width and cost.
- Placement preview with cost, balance after construction and an explicit reason for every rejected
  placement (out of bounds, floor not allowed, overlap, unsupported, insufficient funds).
- Demolition with a deterministic 50% refund; rooms supporting other rooms cannot be removed.
- Exact undo/redo of construction and demolition (session only).
- Original procedural high-definition artwork: furnished, lit interiors, glazing, roofs and rooftop
  equipment, street scenery, parallax sky and skyline; animated details (revolving doors, screens,
  steam, televisions, curtains, clouds) and construction/demolition effects.
- Camera: smooth zoom toward the cursor (25%–300%), mouse and keyboard panning, reset view, resizable
  window and fullscreen (F11).
- HUD with balance, construction spending, tools, room inspector and construction budget panel.
- Three save slots with versioned, checksummed, validated saves, atomic writes, automatic backup of the
  previous save and backup recovery.
- Main menu, pause menu, settings (fullscreen, V-Sync, grid, FPS counter), controls help and About
  (Created By Shane BlackbuRn).
- Automated unit/integration tests, headless smoke test, in-build QA scenarios (screenshots/layout,
  soak, benchmark), cross-process save/load check, CI workflow and reproducible build script
  (which also writes `build/SHA256SUMS.txt`).
- QA report (`docs/QA-REPORT-0.1.0.md`) and genre research note (`docs/GENRE-RESEARCH.md`).

### Fixed during review preparation
- The placement cost tip could cover the info panel's build instructions near the right edge.

### Not included (planned)
- Game clock, income, running costs and tenants (0.2.0); people, elevators and stress (0.3.0);
  progression, hotels and shops (0.4.0);
  audio (0.8.0).
