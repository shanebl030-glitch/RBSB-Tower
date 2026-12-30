# Asset and dependency provenance

| Item | Source | Licence | Notes |
|---|---|---|---|
| Godot Engine 4.7.2 (runtime/export templates) | godotengine.org | MIT | Engine; not committed to the repository |
| Interface font | Godot's built-in default font | Open Sans, bundled inside the engine binary — SIL OFL 1.1 (© 2020 The Open Sans Project Authors, per Godot 4.7.2 `COPYRIGHT.txt`) | No font file in the repository |
| All artwork (rooms, furniture, sky, skyline, street, icons) | Drawn procedurally at runtime by `src/presentation/*.gd` and `src/ui/tool_icon.gd` | Project-original | The only image files in the game are the logo below |
| RBSB-Tower logo (`assets/branding/rbsb-tower-logo.png`, main menu; `rbsb-tower-splash.png`, start-up splash) | Supplied by Shane BlackbuRn (owner), 2026-12-30; cropped/scaled only | Project-owned | Rights confirmation pending from the owner before any public release (data/asset_inventory.json) |
| Audio | None | — | Deferred to v0.8.0 |
| Documentation screenshots (`docs/screenshots/`) | Captured from the game by the in-build QA scenario | Project-original | Documentation only; excluded from exports |
| Test framework | Project-original (`tests/`) | Project-original | No GUT or other plugins |

No third-party game code, art, audio, maps or interface designs are used. A distribution licence for the game
itself has not been chosen yet (Shano's decision).
