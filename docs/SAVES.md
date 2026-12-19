# Saved games

## Location

| OS | Folder |
|---|---|
| Linux (incl. Mint) | `~/.local/share/RBSB-Tower/saves/` |
| Windows | `%APPDATA%\RBSB-Tower\saves\` |

The Save/Load dialog shows the exact folder on your machine. Settings are stored separately in
`settings.cfg` in the parent folder.

Files per slot (1–3):

| File | Meaning |
|---|---|
| `slot_N.rbsbsave` | The current save |
| `slot_N.rbsbsave.bak` | The previous valid save of that slot (created when you overwrite it) |
| `slot_N.rbsbsave.tmp` | Only exists if a save was interrupted; safe to delete, ignored by the game |

## Backing up

Close the game and copy the whole `saves` folder somewhere safe. To restore, copy the files back.

## Format and safety

- UTF-8 JSON with `format`, `schema_version` (currently **1**), `game_version`, `saved_at_unix`, the
  `state`, and a SHA-256 `checksum` of the canonical state.
- **Atomic write:** the new save goes to a `.tmp` file, which is read back and fully validated; only then is
  the previous valid save copied to `.bak` and the `.tmp` renamed over the slot. An interruption at any step
  leaves the old save loadable (on Windows the rename briefly removes the old file first; the `.bak` copy
  covers that window).
- **Validation before restoring:** every field is type- and range-checked, every room is re-placed through the
  game's placement rules (bounds, floor rules, overlap, support), the balance must match the construction
  ledger, and the checksum must match. Any failure rejects the whole file with a clear message; the current
  game is not changed.
- A damaged slot never overwrites a valid backup. When a slot can't be loaded but its backup can, the Load
  dialog offers **Load backup**.
- Saves from a **newer** schema are refused with an explanation. Older schemas are upgraded through a
  migration pipeline (none exist yet because schema 1 is the first).
- Undo/redo history is session-only and is not saved.
