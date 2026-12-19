# Asset and dependency provenance

| Item | Source | Licence | Notes |
|---|---|---|---|
| Godot Engine 4.7.2 (runtime/export templates) | godotengine.org | MIT | Engine; not committed to the repository |
| Interface font | Godot's built-in default font | Open Sans, bundled inside the engine binary — SIL OFL 1.1 (© 2020 The Open Sans Project Authors, per Godot 4.7.2 `COPYRIGHT.txt`) | No font file in the repository |
| All artwork (rooms, furniture, sky, skyline, street, icons) | Drawn procedurally at runtime by `src/presentation/*.gd` and `src/ui/tool_icon.gd` | Project-original | No image files are used |
| Audio | None | — | Deferred to v0.8.0 |
| Documentation screenshots (`docs/screenshots/`) | Captured from the game by the in-build QA scenario | Project-original | Documentation only; excluded from exports |
| Test framework | Project-original (`tests/`) | Project-original | No GUT or other plugins |

No third-party game code, art, audio, maps or interface designs are used. A distribution licence for the game
itself has not been chosen yet (Shano's decision).
