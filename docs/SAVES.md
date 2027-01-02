# Saved games

## Location

| OS | Folder |
|---|---|
| Linux (incl. Mint) | `~/.local/share/RBSB-Tower/saves/` |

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

- Connected lobbies (slice L) are derived from the saved rooms and add nothing to the file; schema 7 is unchanged and every older save groups its touching lobby sections on load.
- **Lifts inside lobbies (U3) and format 8.** Format **8** is written only while at least one lift
  shaft stands inside a lobby; any other tower is written as format **7**, exactly as before, so it
  still opens in the previous build. Removing the last such shaft makes the next save format 7
  again. Format 8 adds no fields: it only allows a shaft and a lobby to share cells. The file's own
  format is kept through validation, so a file that declares 7 or older is refused if it has a
  shared cell, even with a recomputed checksum. Every loaded layout must also give every connected
  lobby an entrance (2 free adjacent bays).
- **Copy before the first format 8 save.** When a slot holds a valid format 7 (or older) save and
  the game is about to replace it with a format 8 save, it first copies the old file to
  `slot_N.v7-K.rbsbsave` (K = 1, 2, …) in the same folder, reads the copy back and compares it
  byte for byte. If that copy cannot be made or checked, the save is refused and the slot is not
  touched. These copies are **never overwritten or deleted by the game**. Re-using a slot for
  another tower, or going 8 → 7 → 8, adds a new numbered copy; the highest number is the one made
  for the latest upgrade, and older numbers belong to earlier towers or upgrades. A retry with
  the same old file reuses the identical newest copy instead of adding one. To go back to the
  previous build with a tower that has a shaft in a lobby, remove those shafts and save (format
  7), or copy a `slot_N.v7-K.rbsbsave` file over `slot_N.rbsbsave` with the game closed. The game
  has no restore button for these copies yet; the planned safe updater (Beta 2 stage 6) is where
  one belongs.
- **Limit:** the previous build (format 7) cannot open a tower that still has a shaft inside a
  lobby. It refuses the file with "made by a newer version" and leaves it untouched.
- **Lifts through rooms (U4, in development) and format 9.** Format **9** is written only while at
  least one lift shaft passes through a room other than a lobby (a café, office or flat); a tower
  whose shafts stand only in lobbies stays format 8, and any other tower format 7. Removing the
  last such crossing makes the next save 8 or 7 again. No room field changes. Format 9 adds two
  fields to `state`, covered by the checksum: `lift_gap_bays` (the lift spacing in force when it
  was written, today 3) and `legacy_close_pairs` (shafts from older towers that stand closer than
  that spacing: `[lower id, higher id, first floor, last floor]`, sorted, no repeats). On load the
  list must match the layout exactly under the stored spacing; a file declaring 8 or older is
  refused if a shaft passes through a non-lobby room, even with a recomputed checksum. Older files
  have their close pairs worked out from the layout when they load (nothing is moved). If a later
  version changes the spacing, the stored value is used to check the file and the pairs are
  worked out again under the new spacing, so a valid save is not rejected for a policy change.
- **Copy before the first format 9 save.** When a slot holds a valid format 8 (or older) save and
  the game is about to replace it with a format 9 save, it first keeps a verified copy as
  `slot_N.pre-9-K.rbsbsave`, under exactly the same rules as the `v7` copies above (never
  overwritten, refused save if the copy fails, a new number for each later 8 → 9 step). A 7 → 9
  step makes only the `pre-9` copy, which then holds the format 7 file. To go back to a build that
  reads only format 8, remove the crossings and save, or copy the newest `pre-9` file over
  `slot_N.rbsbsave` with the game closed. Builds before U4 refuse a format 9 file with "made by a
  newer version" and leave it untouched.
- **Lunch breaks (L1, in development) and format 16.** Format **16** is written from the first
  office worker's lunch break on, and kept for good (a slot steps up once). It adds, inside `sim`:
  `lunches` (`day`, `done`: workers whose lunch is over today, `active`: each lunch under way as
  `[person, café, phase, until, length, eaten, rechosen, why]`), `book.lunch_visits` (`[café, lunch
  guests served today]`) and `lunch_guests`/`lunch_income` in every day report. A file declaring 15
  or older is refused if it holds any of them, even with a recomputed checksum; older files load
  with no lunch under way and zero lunch takings. Before the first format 16 save replaces an older
  valid save, a verified copy is kept as `slot_N.pre-16-K.rbsbsave` (same rules as the copies
  above). Builds before L1 refuse a format 16 file with "made by a newer version" and leave it
  untouched; to go back, copy the newest `pre-16` file over `slot_N.rbsbsave` with the game closed
  (progress since that copy is lost).
- **Street routes (ST1, in development) and format 17.** Format **17** is written while the tower
  has a street: lobby entrances on two or more separate stretches of ground floor (separate
  buildings). It adds no field: a route leg may be `[3, 0, 0, x, lobby]`, a walk along the street
  to that lobby's entrance at `x`, and someone on such a leg may stand over open ground. It follows
  the layout, not the time of day, so a slot does not switch format daily; a tower with one
  building keeps its older format. A file declaring 16 or older is refused if any route holds a
  street leg, even with a recomputed checksum; a format 16 two-building tower (saved by beta 5,
  whose people never used the street) loads, and its people then use the street. Before the first
  format 17 save replaces an older valid save, a verified copy is kept as
  `slot_N.pre-17-K.rbsbsave`. Builds before ST1 refuse a format 17 file with "made by a newer
  version" and leave it untouched; to go back, copy the newest `pre-17` file over
  `slot_N.rbsbsave` with the game closed (progress since that copy is lost).
- **Takings of cafés demolished today (save hotfix, 1 January 2027) and format 19.**
  - **The fault:** found in Shano's playtest and reported by James (PR #3, 8293104018). Demolishing a café
    that had served visitors or lunch guests that day left its entry in today's accounts.
    - Every save until midnight was then refused at verification: "The daily accounts list visitors for a
      room that takes none." The previous save stayed untouched.
    - At midnight that café's takings were silently left out of the day's income.
  - **Now:**
    - The gone café's visitors and lunch guests are set aside as `book.closed`, one
      `[room id, type, visitors, lunch guests]` entry per café, and paid at close like any café's.
    - An undo that brings the same room back (ids are never reused) gives them back to it.
  - **When format 19 is written:** only while such a record exists, that is from the demolition until the day
    closes. After midnight the slot is written in its own older format again.
  - **Strict loading:**
    - Each record must name an id that was issued and is not a standing room, of a type that takes visitors,
      with something earned.
    - Ids must be ascending and there may be at most 10,000 records.
    - A file declaring 18 or older is refused if it holds the record. A format 19 file without it, or with an
      empty list, is refused.
    - A format 19 file with no simulation block is refused (James 8296104020): format 19 is never a
      layout-only save. Older layout-only saves still load.
  - **Side effect:** loading a format 19 file marks lift re-choices, the founder's day and lunch breaks as
    seen, as for any file of format 16 or later, so later saves of that tower are format 16 or newer.
  - **Safety copy:** before the first format 19 save replaces an older valid save, a verified copy is kept as
    `slot_N.pre-19-K.rbsbsave`.
  - **Going back:** builds before the hotfix (beta 10 and earlier) refuse a format 19 file with "made by a
    newer version" and leave it untouched. Save again after midnight, or copy the newest `pre-19` file
    over `slot_N.rbsbsave` with the game closed (progress since that copy is lost).
- UTF-8 JSON with `format`, `schema_version` (**7**, **8** while a lift stands inside a lobby, or **9** while a lift passes through another room), `game_version`, `saved_at_unix`, the
  `state`, and a SHA-256 `checksum` of the canonical state.
- Schema history: **1** = v0.1.0 (construction only). **2** = v0.2.0 in development (adds basements to the
  plot, the game clock, and lifetime operating income/expenses to the ledger). **3** = adds an optional
  `sim` block inside `state` (covered by the checksum): every person, their route and position, the lift
  queues and each car's position, direction and doors (see docs/SIMULATION.md). A save without it starts
  the people afresh. **4** = the `sim` block also records which units are let and the daily accounts
  (today's figures and the last 28 closing reports). A schema 3 save with people is upgraded with every
  unit let (as schema 3 implied) and empty accounts; a schema 3 save without people is unchanged. Since slice S4 the game writes the `sim` block on every save, and a loaded game starts paused.
  Since slice S5 the daily accounts and trip and lift-wait statistics are saved with it.
  **5** (P1) = each person also records `boarded_at` and `trip_since`. The accounts record lift waits
  counted at boarding (schema 4 waits included the ride), ride and whole-trip times, re-planned and
  abandoned trips, and a `wait_basis` for each day: *measured*, *legacy* (closed before schema 5) or
  *partial* (the day an older save was upgraded).
  **6** (P2) = each lift car also records its transfer state: the `step` of the person crossing its
  doors, who is `crossing`, the stop direction, the committed batch still to get off and on, and
  each rider's slot in the car. `crossing` may be −1 (someone who got off and has since left the
  game). Loading checks who is crossing and that every rider due out at an open stop is still in
  the batch (P2 review). Someone who just got off must still hold their slot in the car (the evidence
  that they got off that car). Development schema-6 saves made by builds before 2236838 while
  someone was stepping out of a car (a 4 s window per exit) freed that slot at once and are
  rejected with a message; schema 6 has not been released, and saves upgraded from schema 5 are
  unaffected (nobody is mid-transfer after the upgrade).
  **7** (P3.1) = each person also records `spot` (the place they hold in their room: a desk, a
  place at home, a café seat or standing place; −1 when not in a room) and `room_since` (the tick
  they came in, or last failed to set off; −1 = already in place). Both are for drawing only: no
  simulation decision reads them. Loading checks that only people in a room hold a spot, that it is
  legal for the room (an office's 6 desks, a flat's 3 places, a café's seats and standing places
  up to 4,095), that nobody shares one, that workers and residents hold their own (their rank by id
  in their unit), and that nobody came in in the future.
- **Atomic write:** the new save goes to a `.tmp` file, which is read back and fully validated; only then is
  the previous valid save copied to `.bak` and the `.tmp` renamed over the slot. An interruption at any step
  leaves the old save loadable (on Linux the final rename is atomic).
- **Validation before restoring:** every field is type- and range-checked, every room is re-placed through the
  game's placement rules (bounds, floor rules, overlap, support above and below ground), the balance must
  equal starting capital − construction + refunds + income − expenses, the clock must be in range, and the
  checksum must match. Any failure rejects the whole file with a clear message; the current
  game is not changed.
- A damaged slot never overwrites a valid backup. When a slot can't be loaded but its backup can, the Load
  dialog offers **Load backup**.
- Saves from a **newer** schema are refused with an explanation. Older schemas are upgraded one version at a
  time when loaded. **1 → 2** first verifies the v0.1.0 file's own checksum (a damaged old save is refused,
  never "repaired"), then keeps every room and money value unchanged and adds: clock = day 1, 07:00; income
  and expenses = 0; the plot's basement count. The upgraded game is written as schema 2 only when you next
  save; the original file stays untouched until then, and the previous save is kept as `.bak` as usual.
  A real save written by v0.1.0 (`tests/fixtures/save_schema1_v0.1.0.json`) is part of the test suite.
  **2 → 3** verifies the schema-2 checksum and changes nothing else (a schema-2 file that claims to contain
  a `sim` block is refused).
  **4 → 5** verifies the schema-4 checksum, then adds the new fields without inventing anything:
  - each person gets `boarded_at` and `trip_since` = -1 (unknown), so a ride or trip already under way
    is not timed (a waiting person's queue start was always recorded and still counts);
  - closed days keep every figure, are marked *legacy* (their waits included the ride), and record
    the new figures as -1 (not recorded);
  - today's ride-inclusive wait figures are dropped and today is marked *partial*; its trip and
    move-in counts are kept.
  **5 → 6** verifies the schema-5 checksum, then gives every car the transfer state. Schema 5 moved
  everyone at a stop in one tick, so nobody was ever mid-transfer: step 0, nobody crossing, an empty
  batch, slots filled in passenger order. A car with its doors open carries on in its dwell,
  admitting late arrivals until the hold limit, as before (its old timer, which included the transfer
  time, is limited to the dwell).
  **6 → 7** verifies the schema-6 checksum, then gives everyone in a room their spot (workers and
  residents their own; café guests numbered from 0 in id order, however many there are, since P3.1
  imposes no café capacity) and `room_since` = −1, so they are drawn in place. Nobody else gets a
  spot. Nothing else changes.
  Schema 3 saves pass through 3 → 4 → 5 → 6 → 7.
- **The people and lifts are validated as strictly as the rooms:** each person must belong to an existing
  room that fits who they are, each room must have exactly its number of residents or staff, every route
  must be a connected chain over stairs and lifts that exist, every queue and passenger list must agree with
  the people's own states, and lift cars must match the shafts. Anything inconsistent rejects the file.
- v0.1.0 cannot open schema-2 saves (it refuses them with a "newer version" message), so keep a copy of the
  `saves` folder if you may want to go back to v0.1.0.
- Undo/redo history is session-only and is not saved.
