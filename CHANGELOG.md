# Changelog

All notable changes to RBSB-Tower. Created By Shane BlackbuRn.

## [0.2.0] "Living Tower" — in development (not released)

Approved development plan; delivered in slices on `feature/0.2.0-living-tower`. Nothing here is
released, and these entries describe work in progress.

### Interior depth stage 3: private development-build integration (2 January 2027; in development)
- Approved for private development-build integration only (James 8302881646). This is not final Stage 3 sign-off,
  not Stage 4, and not a public release.
- New setting: **Settings → Interiors (in development)**. The options are Classic, 2.5D A (tops only) and 2.5D B
  (side faces).
  - Classic is today's drawing and the rollback.
  - The private development build starts on 2.5D B. Every other build, including the private beta packages,
    starts Classic.
  - A choice made in Settings is kept.
- The Office Suite, Café, Apartment and Manager's Office get depth interiors in every layout: classic, re-laid
  around a shaft or stair flight, compact, and mirrored bench pairs. Lobbies, stairs and shafts stay Classic.
- Each room is drawn in three cached slices (back, middle, front), with two people bands between them. The
  DepthOrder contract now has 15 bands, and the audit checks each room's slice layers.
- Seated and lying people sit in their furniture's depth row:
  - They step into and out of their row at the end of the walk. Walkers stay on the front walk line.
  - Workers' hands rest on the desk top. Café table customers' hands rest on the table.
  - Counter customers are seen from behind on their stool. Their feet rest on the footrest ring, with their
    calves either side of the post.
  - Sleepers lie on their pillows under their half of the duvet.
- At night, every depth room's back-wall windows show the night: offices, cafés and the Manager's Office as well
  as flats.
- Saves are unchanged in every style; the setting is stored only in settings.cfg.
- The Settings rows now scroll when the window is short, so Close always stays on screen. CI's 2560×1600
  layout check caught Close off screen once the Interiors rows were added.
- Tests: `tests/unit/test_interior_depth.gd` (15 tests) and `tests/integration/test_interior_depth_game.gd`
  (6 tests). `tests/integration/test_depth_order.gd` is updated for the new bands.

### Interior depth stage 3: look preview, interaction corrections (2 January 2027)
- In the preview, workers and the manager now face their own monitors, with hands on their keyboards. Café
  customers face their tables, or sit facing the counter in a back view (a minimum pose addition, preview only,
  for review). Sleepers rest on their pillows under a shared duvet.
- Everything is placed from each seat's anchor and facing, mirrored places included.
- `PeopleArt.draw_person` has a new optional `hand_lift`. The default draws exactly today's figure, so the game
  is unchanged.
- Tests: `tests/unit/test_stage3_preview.gd`, now 9 tests.

### Interior depth stage 3: look preview only (2 January 2027)
- New `tools/stage3_preview.gd` draws the proposed 2.5D room look for review: orthographic, two depth rows,
  a floor band and furniture side faces. It covers the Office Suite, Apartment, Café and Manager's Office,
  by day and by night, at 100/200/300%.
- The game is unchanged. Production rollout waits for Shano's look approval. Details:
  `docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md`.
- Test: `tests/unit/test_stage3_preview.gd`. It checks that the projection is parallel and that places keep
  their game x positions and rows.

Created By Shane BlackbuRn

### Hotfix: saving after demolishing cafés (1 January 2027)
- **Fixed (critical, from Shano's playtest, reported by James):** after demolishing a café that had
  served visitors or lunch guests that day, every save until midnight was refused ("The daily accounts
  list visitors for a room that takes none."). The previous save was always left intact.
- **Fixed:** that café's takings for the day were silently left out of the day's income at midnight.
  They are now set aside when it goes and paid at close, and undo gives them back to the restored café.
- **Save format 19** is written only from such a demolition until that day closes. Other saves keep their
  format. Loading checks the new record strictly, and the first format 19 save keeps a `pre-19` copy of the
  slot. A format 19 file without a simulation block is refused (James's review). Details: `docs/SAVES.md`.
- Regression tests: `tests/integration/test_cafe_demolish_save.gd`, 8 tests. It reproduced the refusal on the
  current source and on beta 10's source before the fix.

Created By Shane BlackbuRn

### Interior depth stage 2: furniture contact anchors (1 January 2027)
- `FurnitureAnchors` gives every seat, bed and desk a contact anchor taken from the drawn furniture. Its surface
  heights are now the single source for both the art and where people sit and lie.
- Tested over classic, re-laid and compact rooms: every sitter lands on a seat, every sleeper on a bed or sofa,
  every desk sitter's knees fit under the desk. Every anchor is checked against the real recorded art.
- **Fixed:**
  - sofas were drawn 6 px taller than people sit (sitters sank 7 px); the seat is lower, the back height
    unchanged;
  - sleepers no longer sink into shrunk beds in re-laid flats;
  - the compact office bench's end places face inwards;
  - studio sofa-bed sleepers stay on the sofa.
- Drawing only: simulation and saves unchanged, founder unchanged. Details:
  `docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md`, stage 2.

Created By Shane BlackbuRn

### Interior depth stage 1: written layer-order contract and audit (1 January 2027)
- `DepthOrder` writes down which layer may draw what, back to front, and audits a live view against it.
  It checks the layer order, rooms in their bands, night glass, translucent dimming and no opaque structure
  over a room's people.
- Tested in the real game for every room type at day, dusk, night and dawn, at 100, 200 and 300 %. The audit
  is shown to catch each kind of break.
- No drawing change: the audit found nothing beyond the night glass already fixed. The four unnamed view
  layers now have names.
- Details: `docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md`, stage 1.

Created By Shane BlackbuRn

### Fix: night window glass no longer covers people indoors (owner playtest, 1 January 2027)
- At night the dark glass of the flats' windows was drawn above the people layer, covering the heads and
  bodies of anyone in front of a window while their legs stayed visible.
- The glass now has its own layer, over the rooms and behind the people. The dimming of unlit rooms is
  unchanged.
- **Drawing only:** simulation and saves unchanged.
- Test: `test_p32_view::test_night_window_glass_is_drawn_behind_the_people`.
- Staged proposal for interior depth, furniture contact and varied people:
  `docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md`.

Created By Shane BlackbuRn

### TI3: people turn round on the spot instead of flipping (approved by Shano for integration, 1 January 2027)
- Shano rejected both proposed sources as unnatural. A new turn was authored from published research on
  how people turn round on the spot (original motion, from the captured standing pose only):
  - the head leads, then the chest and hips;
  - four lifted 60° steps, inside foot first;
  - no sliding, and the feet never cross;
  - 2.2 s at 1×.
- MakeHuman people standing in a room now turn round with it before setting off the other way (for the
  door or their next place), and after walking in when their place faces the other way.
  - Elsewhere, or when there isn't time, the change stays instant as before.
  - The founder keeps his instant change until his own variant is approved.
- **Drawing only:** the simulation, travel times and saves are unchanged. Private sprite frames only.
- Checked at 1×, 3× and 10×, at 60 and 30 fps, and across pause, save and reload.
- Tests: `test_ti3_turn`, `test_ti3_turn_drawing`. Details: `docs/B4-TI3-SOURCE-REVIEW.md` §5–6.

Created By Shane BlackbuRn

### TI2 timing: the lift turn at its natural pace (approved by Shano, 1 January 2027; after beta 9)
- Shano's beta 9 playtest: the turn at the lift was too fast at normal speed (0.57 s to face the
  doors, 0.33 s to turn back).
- The turn to the doors now plays at the motion's real duration (about 1.6 s at 1×; proportionally
  faster at 3× and 10×).
- The turn back starts as the person's car arrives, predicted by the car's own rules
  (`LiftCar.ticks_until_open_for`, read-only). It finishes before the doors are open, falling back to
  the door opening as before.
- When the car arrives too soon for a natural turn, the person stands and steps in instead of
  flicking round.
- **Drawing only:** queue order, boarding, travel times and saves are unchanged. `plan_step_from` and
  `_heading_at_open` are pure refactors, so the prediction and the simulation share one rule.
- Tests: `test_lift_open_prediction`, `test_ti2_timing`, plus `times_s` checks in `test_ti2_pivot`.

### TI1-F, TI2, TI2-F: starting, stopping and turning at the lift (approved by Shano; private beta 9)
- **TI1-F (accepted):** the founder's own private set gains his own start, stop and settle, as
  everyone else got in TI1. He no longer snaps between walking and standing.
- **TI2 (accepted, v2):** the person at the head of a lift queue stands, turns on the spot to face
  the doors (back to the camera) and waits. As their car's doors open they turn back round, then step in.
  - Only queue heads turn; everyone else is drawn as before.
  - If the car leaves without them, they turn to the doors again.
- **TI2-F (accepted, v3):** the founder's turn is his own motion, not the generic one. The planted foot
  swivels on its ball and the knee stays over the toes.
- **Drawing only:** the simulation, travel times, saves and settings are unchanged, and a set without a
  pivot draws exactly as before.
- The motion data and sprite sets are private and never committed (CMU motion data terms).
- Tests: `test_ti2_pivot`, `test_ti2_pivot_drawing`, `test_ti1f_founder`, `test_ti2f_founder_pivot`.

### IS1–IS3: interior stairs through rooms (approved 8211901247; for review)
- A stair flight may now pass through a lobby (away from its entrance), café, office, flat or the
  Manager's Office, like a lift shaft does, for **$2,000 extra per room it passes through**.
- No silent room loss: every room passed through must keep all its places (desks, seats, home
  places, the manager's desk) and its way in. Otherwise the placement is refused, naming each
  room and what it would keep, and the preview outlines them under "Would lose places".
- Never through another flight or a lift shaft, never over a lobby's entrance, never unsupported.
  A new room still cannot be built over a standing flight.
- The preview lists each room passed through and what it keeps; rooms re-lay their furniture
  around the flight, and at night they are dimmed except where the flight stands.
- Undo, redo, demolition (half the base price back) and Move this flight ($4,000 + $2,000 per room
  passed) follow the same rules. Undoing a demolition is refused if a flight built since would
  cost the room its places.
- Save format 18 while a flight passes through a room; a verified pre-18 copy is kept. Older
  builds refuse format 18; every other tower keeps its earlier format, byte for byte.

### Follow Person (approved 8211901247; for review)
- A **Follow** button in a person's panel, and a "Follow the person I choose" tick in Find
  (Find Shano too), keep the view on that person as they walk, climb stairs, ride lifts and cross
  between buildings. The view glides to them (no snapping) and keeps your zoom; zooming still works.
- A chip at the top of the view reads "Following <name>" with a Stop button. Stop, Esc, Home,
  panning by hand, or Find someone else stops following. The person stays selected.
- Off site (Shano after his day, workers at home): the view holds where they were last seen and
  the chip says they have left the building; it glides back when they return. If they leave the
  tower for good (their room demolished, a visitor gone home) following stops with a short note.
- Presentation only: the simulation and save files are unchanged (tested byte-identical).

### ST1–ST2: street routes between separate buildings (approved 8211901247; for review)
- People (Shano included) now walk between separate buildings: down to a ground-floor lobby, out
  of its entrance, along the street and in through the other building's entrance. No teleporting:
  a building with no ground-floor entrance is still unreachable. One-building towers are unchanged.
- Someone on the street when an entrance is demolished re-plans from where they stand.
- Save format 17 while a tower has a street (separate buildings with entrances); a verified
  pre-17 copy is kept. Older builds refuse format 17; one-building towers keep the older format.
- ST2: people on the street walk along a pavement drawn between the buildings, stepping down out
  of one lobby entrance and up into the other, in the sky's light (dimmer at night). Find centres
  on them there. Someone re-planned while on the pavement goes in by an entrance, never through
  the front of a building.
- Stair climbers in every tower are now drawn on a continuous path onto and off the flight (they
  used to jump 18 px when stepping on).

### Founder desk target measured over three days (owner decision 8211901247)
- The founder's 30–45% desk target is now judged over at least three days, with every day at
  least 25%, as M1-T always described it. Measured: 28.1%, 33.3%, 33.3% (31.5% overall). His
  behaviour is unchanged; the earlier lunch rush moved one café check on day 1.

### B3.4: the lift wait estimate sees full cars (approved 8209922145)
- The shaft inspector's estimated wait, and the lunch café choice, now allow for cars that arrive
  full because people on the floors they reach first got on, and for queues whose front has
  already waited longer than a round trip. Everyday route choice is unchanged (B3.2).
- Measured on the b3-rush towers: the average under-read fell by half to two thirds; on the
  jammed one-shaft tower 156 people are still queued at midnight instead of 220, and on the
  two-shaft tower 240 workers set off for lunch and gave up instead of 280. Ordinary towers are
  unchanged. No save change.

### L1 tuning: lunch set-offs spread over 11:30–13:30 (approved 8209922145)
- Lunch slots are now spread evenly over 11:30–13:30 instead of bunched around 12:30 (the first
  L1 averaged two hashes, a bell). On the 144-worker QA tower the most staff away at once fell
  from 115 (80%) to 74 (51%); set-offs now run 11:30–13:30 and everyone is back by 14:30.
- Fixed: when someone left a lift queue without boarding (giving up on a lunch, or rerouting at
  the landing), the people behind jumped forward a whole place; they now walk up to it.

### MakeHuman people on by default in private builds (owner decision, 2026-12-30)
- A build with Shano's private sprite sets installed beside it (the private `.deb` or tarball)
  now starts with People style *MakeHuman (preview)*, so his own model and the realistic people
  show without visiting Settings. Builds without the sets (every public build) and all editor or
  test runs still start with *Classic*, which stays the rollback.
- A style picked in Settings is recorded as the player's choice (`people_style_chosen` in
  settings.cfg) and always kept. Settings files from earlier builds stored "classic" without the
  player choosing it, so that value now follows the new default; a stored "makehuman" is kept.

### Shano's RBSB-Tower logo (owner request, 2026-12-30)
- The main menu shows Shano's gold RBSB-Tower name plate in place of the plain-text title (the name
  stays as its hover hint), and the game starts with the logo on its dark splash screen, scaled to half
  the window's width at any size. Two image files in `assets/branding/`, listed in the asset
  inventory (owner-supplied; rights confirmation pending before any public release).

### L1: staggered office-worker lunch breaks (James 8200721284; awaiting review)
- Every office worker in at lunchtime takes one lunch break a day, at their own time between
  11:30 and 14:00 (a bell-shaped spread around 12:30; late arrivals soon after sitting down, until
  13:45), for 30 to 60 minutes, back at the same desk by about 14:30 at the latest. Desks empty and
  refill gradually; evening departures are unchanged.
- They walk or ride to the best café with room (nearer floors first, travel time plus crowding; at
  most 16 lunch guests per café at once, `lunch_capacity` in `data/game_rules.json`), and lunch at
  their desk when no café can be reached, every café is full, or the lifts are jammed (a café more
  than 15 minutes away by the live estimate, or still waiting for the lift on their own floor after
  10 minutes). A café demolished or cut off mid-lunch sends its guests back to their desks.
- Each served lunch guest pays the café's $30 once (option A): Finances shows café visitor and
  lunch takings on separate lines and today's lunch guests; visitors are unchanged.
- Inspectors: a worker shows "Going to lunch / At lunch: Café, Floor N · until about HH:MM / Back
  from lunch / Lunch at the desk until about HH:MM: <reason>"; Find shows "At lunch"; an office
  counts only staff at their desks and how many are at lunch; a café shows its lunch guests of its
  16. Help has a "Lunch breaks" row. Workers at lunch are drawn in the café; empty desks go dark.
- Save format **16**, written from the first lunch break on (for good); `slot_N.pre-16-K` keeps a
  verified copy of the first upgraded slot's older file. Format 15 and older saves load, and their
  workers lunch from the next lunchtime. Classic graphics only; no eating animation (B4 gate).
- Drawing: someone leaving a lift queue without boarding walks out of their queue place, and the
  founder stepping off a car at the very landing he is looking into steps out of his slot (both
  were jumps of 15-31 px, found by the continuity tests with lunchtime traffic).

### Release signing, Option A: Shano's offline, passphrase-encrypted key (awaiting review)
- `tools/release/rbsb-release`: makes, checks and uses one release key on the owner's own computer
  (RSA-3072, encrypted PKCS#8 with AES-256 and PBKDF2-SHA256 at 600,000 rounds, by the system OpenSSL);
  signs a package description only after checking the package beside it and the key's validity
  for that beta in the trust file; writes rotation and revocation trust files; `self-test`.
- The passphrase is typed without echo and reaches OpenSSL only through a pipe; never an argument,
  environment variable, output or file. Nothing is overwritten; failures leave no partial output.
- `docs/RELEASE-SIGNING.md`: review and rebuild steps, key making, signing, backup, recovery,
  rotation and revocation. 79 checks (`tools/tests/test_release_key.sh`), run in CI on four systems;
  CI's PKG3 helper inputs are now signed with this tool. No production key exists: TEST keys only.
- Tool 1.1 (James's review 8198582718): passphrases over 512 UTF-8 bytes are refused (OpenSSL
  silently keeps only 1023 bytes), for terminal and descriptor input alike, and descriptor input
  must be exactly one line; signing and verification read a private copy of the validated
  description bytes, never the user's path.

### Security fix: commands never pass through a shell (found during PKG3 testing)
- On Godot 4.7.2, `OS.execute` runs a command through `/bin/sh` with each argument inside double
  quotes, so `$…`, `$(…)` and backquotes in an argument were interpreted. A folder named, for
  example, `$(…)` and chosen in the import dialog could have run a command as the player; it also
  made `dpkg-query`'s `${Version}` arrive empty, so the installed game could not see its own version.
- Every command the game, the updater and the tools run now goes through `SafeExec`, which passes
  arguments literally (execvp; measured), with the same results contract as before. A guard test
  forbids direct `OS.execute`/`OS.create_process` anywhere but `SafeExec`. Tests prove hostile
  folder names reach `stat`, `cp`, `df`, `dpkg-deb` and `dpkg` unchanged and run nothing.

### PKG3: Install an update from a file (beta package; James 8181541594; design §23.7f)
- **Updates…** in the main menu and the pause menu: the installed version, build and how the game
  is installed, and **Install from File…** (a `.deb` with its signed description `.manifest.json`
  and signature `.sig` beside it). There is no online check (that is PKG4, off by default).
- Enabled only in the installed beta package that carries a release key; a folder copy, or a build
  without a key, says why instead ("Not set up yet: this build has no release key…").
- Before anything is installed: the description must verify (RSA-3072, trusted key, canonical
  JSON, kind `deb`, beta number = sequence), the package must be exactly the signed file (name,
  size, SHA-256, and what `dpkg-deb` reads inside), and newer than the installed version. Then
  **Save first** if the open tower has unsaved changes; a verified backup of all saves; the new
  build, unpacked privately and never installed, must open every save with its own reader.
- The game never runs as administrator: it hands the three files to a small reviewed helper
  (`/usr/libexec/rbsb-tower-beta/install-update`) through polkit, which asks for the
  administrator password every time. The helper copies the files into a root-owned folder,
  checks everything again against the keys installed with the package, and runs exactly
  `apt-get install` on its copy. The package system must then report the new version; the game
  offers **Restart Now** or **Quit** (never carrying on over the replaced files).
- Cancelled, refused or failed at any step: the installed game and the saves are unchanged, and the
  dialog says which step stopped and why.
- The package now depends on `pkexec | policykit-1`, `openssl` and `python3` (all on stock Mint).
- Tested with throwaway TEST keys only: no real signing key exists yet (decision open: option A
  or B in §23.7f). The polkit password dialog itself and the restart are checked on Shano's
  machine; CI cannot show them.

### M3: Shano's own Manager's Office (James 8176090097; owner approvals 8176910414, 8178713835)
- New room, **Manager's Office** (build menu, key 7; the strip button reads "Manager" so every
  tool still fits the 1024 px minimum window): 6 bays, floors 1-29, $60,000, $200 a day
  upkeep, no rent, no staff, no visitors. **One per tower**: a second is refused with where the
  first one is. A lift shaft may not pass through it.
- While it stands and a lobby can reach it, it is **his desk**: his office blocks, desk checks and
  final stint are spent there, at his chair; his circuits are unchanged and never inspect it. Not
  built, cut off or demolished: the M1 rule (the lowest-id reachable Office Suite, else a lobby).
  Built mid-day, he moves his desk there at his next desk spell; reconnected, he returns.
- Demolished while he is inside it, on his way to it, on a circuit or overnight: one founder all
  along and no outing to a room that is gone; inside it with no floor left under him he goes home
  for the day (the recorded M1 rule) and is back the next morning at an ordinary desk.
- Look approved as preview B, with an original **"RBSB-TOWER" plaque** (drawn in code; not any
  workplace logo). Lit while he is in; his screen while he works at his desk. In the Classic style
  he sits and types at his chair; with his own (private MakeHuman) sprite set he stands at the
  desk, because a seated MakeHuman pose is not finished (B4 gate): no new Classic fallback.
- The room inspector says whether he is in; his own panel says "Working in his office."
- **Save format 15** is written only while his office stands (an M1-T build, format 14, would not
  know the room and now says the save is from a newer version). The first format 15 save of a
  format 14 slot keeps a verified `slot_N.pre-15-K` copy. Two offices in a file are refused.
- **Fix:** the simulation's own consistency check now uses the founder's stand point (as the rest
  of the code does), so a founder standing at a chosen point in a room is not reported as
  misplaced. Found by the M3 tests.
- Tests: `test_m3_manager_office` (21), `test_m3_presentation` (6); the pending M1 current-room
  demolition check (8174395992) is one of them. QA scenario `m3-office` (in-game stills). Updated
  guards: the catalogue order, and "newest format" checks now name 15 (the founder's day itself
  is still format 14 without his office).

### M1-T: Shano roams the tower instead of sitting at one desk (James 8176057676; review gate)
- Measured first with `tools/m1_day_audit.gd` (3 days, synthetic towers): about 70% of his day at
  the desk and 5-8% inspecting in a modest tower, because every outing was one stop and then a
  30-60 minute desk stint.
- Now his day has office blocks (a 30-45 minute morning block, a 15-25 minute midday block after
  lunch, 10-20 minute desk checks, the final stint from 16:15) and **circuits of 3-5 stops** from
  room to room. Real issues come first; then rooms not seen today, nearest floor first mid-circuit.
  With his own landing over the queue alert level he stays on his floor (unless that queue is the
  reason). No field work starts from 16:15. Breaks, cooldowns and one founder are unchanged.
- Modest tower, after: desk 34-38%, inspecting 28-31%, 16-19 rooms and 4-5 of 5 floors a day.
  Stress tower (660 people, two lifts): 8-11 rooms a day (was 2-3), but travel is 67-69% and he
  reaches the street about 21:10, queuing in the evening lift rush like the staff. Not yet solved.
- **Save format 14** adds his circuit counter. The first format 14 save of a format 13 (M1) slot
  keeps a verified `slot_N.pre-14-K` copy, which the M1 builds can still open.
- **Fix (latent since M1):** a founder cooldown that had run out was trimmed only at his next
  decision, so after he went home an evening save could hold one that the loader refuses. The
  save's read-back check then refused the save ("could not be verified"; the previous save was
  kept, so nothing was lost). Run-out cooldowns are no longer written. This can affect the M1
  private builds; saving in daytime avoids it there.
- Tests: `test_m1t_circuits` (9); the M1 day test's "back to the office between every task" rule
  is replaced by "at most one circuit and a break".

### PKG2.2: the tower import works on Mint 21 / Ubuntu 22.04 (owner condition 8169883813)
- The import's backup used a rename option only in coreutils 9.4, so on Mint 21 / Ubuntu 22.04
  (coreutils 8.32) the import refused. It now works there with the same safety:
  - the updater layer checks which options `mv` and `cp` support;
  - on 8.32 a no-replace rename is allowed only within one mount (findmnt mount ID), where it
    can't turn into a copy; anything else is refused before any change;
  - exclusive copies use `cp -n` where `--update=none` doesn't exist;
  - nothing about backup durability or never overwriting changed.
- Tests: `test_pkg22_old_coreutils` (9), the updater suites run with Ubuntu 22.04's real 8.32
  tools, the bind-mount test repeated with 8.32, and the package lifecycle test now expects the
  import to succeed on Ubuntu 22.04 and Mint 21. Not yet tested on a real Mint 21 machine.

### Fix: save scripts now handle the installed beta's own folder
- `find-my-saves.sh`, `backup-my-saves.sh` and `copy-saves-to-test-profile.sh` now also look in
  `~/.local/share/RBSB-Tower-Beta`, where the installed beta package (PKG1) keeps its tower, and
  name it "installed beta".
- `backup-my-saves.sh` used to fail there with `tar: RBSB-Tower: Cannot stat`: it archived a folder
  literally named RBSB-Tower. It now archives the folder that holds the saves, under its own name,
  and the manifest's restore line names it. It always stopped with an error and kept no partial
  backup, and the original saves were only read.
- Found while checking the owner's save-import steps for the interim M1 test build. CI now checks
  the installed-beta case: found, backed up (with and without `--from`), and copied.

### M1: Shano's manager day (owner approval 8169883813; docs/FOUNDER-MANAGER-PROPOSAL.md)
- Shano no longer sits in a café all day. He arrives about 09:00 whenever a lobby can be reached,
  and goes to his desk: the lowest-id office he can reach, or the lobby when there is none.
- Between stints at his desk (30–60 minutes) he makes **inspection rounds** of offices and
  flats, spread over the floors, and **looks into real problems**:
  - a lift queue of 10 or more (he goes to that landing);
  - an empty unit that is about to be let;
  - a café with every seat taken;
  - a room built that day.
  Each of these has a cooldown.
- He takes at most two **café breaks** (lunch around 12:00–13:30, perhaps one after 15:00; 45
  minutes in all), and works only at his desk from 16:15 until he leaves.
- If his destination is demolished or cut off, he picks something else from where he is. With no
  way anywhere, he goes home and returns the next day.
- The inspector shows his task, where he is or is heading, why, and until when. In offices and
  lobbies he stands at his point and takes nobody's desk; "Inside now" counts him.
- Deterministic (per-day hashes, no random state), and identical across save and reload.
- **Save format 13** from his first task on: his outing and his day (desk, breaks, remembered
  visits, cooldowns), all validated on load. The first format 13 save of a slot keeps a verified
  `pre-13` copy. Older saves load, and he decides afresh a minute later.
- Still not population, not a paying guest, and not in any waiting or trip figure.
- Tests: `test_m1_founder_day` (15 tests). F1's café-day tests are replaced by their
  M1 counterparts. QA scenario `m1-founder` / `m1-founder-movie` (Classic figures).

### PKG2.1: optionally import a slot's backup too (owner approval 8169883813; SAFE-UPDATES-DESIGN §23.7d)
- When a slot of the earlier beta has a healthy save **and** a healthy, different backup (the save
  before its last), the import dialog shows the backup on its own row ("Slot N: its backup
  (optional)"), labelled with its own save time and format.
- It is always Skip until the player chooses. It can go only into its own free slot, where it
  becomes an ordinary save. It can't share a slot with anything chosen.
- It is checked, placed and verified exactly like a save, after the same single snapshot. The
  source stays untouched. A backup identical to its save, or one that doesn't load, isn't offered.
- Tests: 4 new unit tests and 1 integration test. Mutation checks: removing the duplicate rule or
  the shared-slot rule each makes the tests fail.

### PKG2: import towers from an earlier standalone beta (owner approval 8164558269; SAFE-UPDATES-DESIGN §23.7c)
- **Main menu → Import from an Earlier Beta** (only in the beta package, whose data lives in its own
  folder):
  - lists the standalone betas' towers with day, people, named count and format;
  - the player picks a free slot for each, or skips it;
  - occupied slots are never offered or written;
  - a verified backup of this game's saves is taken first;
  - each copy is read back and checked (same bytes, people and names);
  - the earlier beta's folder is never changed.
- Unreadable and newer saves are shown and skipped. A damaged save can be imported from its good
  backup. Settings are imported only when the beta has none. "Choose Folder…" imports from
  another folder.
- The scripts the backup needs moved from `updater/` to `src/updater_core/`, so the game carries
  no `updater/` code (test enforced). A partly excluded folder had made exports differ.
  `tools/pck_diff.py` names the differing entries of two packs.
- The import needed coreutils 9.4 (Mint 22 / Ubuntu 24.04); on older systems it refused before
  copying anything. Lifted by PKG2.2.
- Tests: `test_profile_import`, `test_pkg2_import_flow`, plus an import step in the package
  lifecycle test.

### PKG1: the beta as a Debian package (owner approval 8162255336; SAFE-UPDATES-DESIGN §23)
- **`tools/deb.sh --beta N`** builds `rbsb-tower-beta_<version>~beta<N>_amd64.deb` from the exported
  game. It is reproducible (two builds are byte-identical) and lintian reports no errors or warnings.
  - The game goes in `/opt/rbsb-tower-beta`; the launch command is `/usr/games/rbsb-tower-beta`.
  - The menu entry is "RBSB-Tower (Beta)". It prefers the discrete GPU and has two extra actions:
    "Play on NVIDIA GPU" and "Play on Default Graphics".
  - Also included: the icon in the standard hicolor location, a manual page, and the licence notices.
  - The package has **no maintainer scripts**, so installing or removing it never touches home folders.
  - The launcher refuses to run the game as root.
- **Separate beta data folder:** the packaged game keeps saves and settings in
  `~/.local/share/RBSB-Tower-Beta`, chosen by an `override.cfg` beside the binary. Godot ignores
  one in the working folder. The normal `~/.local/share/RBSB-Tower` folder is never written.
- **The game says how it is installed:** the main menu adds "beta package" to the build line;
  About and the system report show the install mode, the install folder and the data folder.
- **Private sprites only on request:** the git-ignored people and founder sprite sets are added
  only with `--private-atlases`. The file is then named `*.PRIVATE.deb` and is never published.
  CI builds Classic-only packages.
- **Lifecycle test** (`tools/tests/test_deb_lifecycle.sh`, run on a throwaway system with a
  synthetic named save). It covers install, upgrade, downgrade (refused unless allowed), a
  truncated package (refused, nothing changed), an interrupted dpkg run (recovered with
  `dpkg --configure -a`), remove, reinstall, purge and reinstall. After each step:
  - the saves and settings are checked to be byte-identical;
  - the installed game loads the tower through its own Load path and finds each named person
    (new QA scenario `pkg-find`).

  CI runs it on clean Ubuntu 22.04, Ubuntu 24.04, Linux Mint 21 and Linux Mint 22 containers.
- Not yet built: importing towers from standalone betas (PKG2), the Updates dialog (PKG3) and the
  online check (PKG4). The menu entry, icon, GPU choice and password prompt still need testing on
  Shano's machine.

### Owner report: names not found after reload (8146982663, 8147417833)
- **Cause not yet established.** The report could not be reproduced on the beta build (4f3b2ce).
  It was tried in the simulation, through the save store and through the full game UI, including
  a restart. No save or load behaviour was changed. What is new helps find the cause and protects
  against the likely ones:
  - **the game shows which slot the open tower belongs to:** "Slot N" or "Not saved yet" in the
    top bar, and "This tower" on that slot in the Save and Load dialogs. Every filled slot also
    shows its game day and time, its people and how many are named, so two similar towers can be
    told apart;
  - **the build's commit** is shown on the main menu, in About and in the system report.
    `tools/build.sh` stamps it at export; a run from source says "build not recorded";
  - `find-my-saves.sh` / `--save-info` report **how many people are named** in each save (never
    the names themselves).
- **New regression tests** of the whole workflow, as requested: name a resident and two office
  workers in the panel, Find, save, load (in game and after a restart), Find again; a named
  resident who is out of the building (found, and shown as out); a tenant who moved out for good
  (not found, before or after reloading); both people styles; the founder; and names through
  formats 10 → 11 → 12 in one slot. With names dropped on load (a deliberate mutation), 6 of the
  7 fail.

### B3.3: choose which floors each lift stops at (decision 8145681557)
- **Shaft inspector, "Stops at":** one button per floor. Click a floor to have the lift pass it
  without stopping (an express run at normal speed), and click again to stop there again. It is
  free and undoable (Ctrl+Z / Ctrl+Y). Passed floors are drawn on the shaft with a dim number, no
  call buttons and a striped band, and the inspector lists them.
- **Nobody can be stranded:**
  - the ground floor and both ends of a shaft always stop (their buttons are locked);
  - a floor cannot be passed if that would cut anyone off from a room they can reach now; the
    inspector names the rooms;
  - people already riding to a floor that is now passed get off at the next floor the lift
    serves, in the direction they were going, and walk or ride on from there;
  - people queuing at a now-passed floor go another way. Nobody is lost, and no trip is given up
    in any test or benchmark.
- **Rush-hour benchmark**, before/after, at 660 and 948 people (docs/B3-TRANSPORT-PROPOSAL.md
  §8). Whether zoning helps depends on the split the player picks and on how many shafts there are:
  - with 4 shafts and a split balanced by office floors, 19 in 20 waited under 25 min instead of
    43 (660 people), and under 130 min instead of 169 (948 people);
  - with 2 shafts it does not help: the 95th-percentile wait stays flat or gets worse (up to 13%
    worse at 948 people), because two cars cannot carry the crowd whichever floors they serve;
  - a badly balanced split (half of the floors, but most of the offices, in one zone) makes waits
    worse;
  - the longest single wait rose in both balanced 4-shaft runs (117 → 139 min, 244 → 279 min).
- **Save format 12**, written from the first time a floor is passed, and kept from then on.
  Until then saves are written exactly as before. The first format 12 save keeps a verified copy
  of the older file (`slot_N.pre-12-K`), which the B3.2 beta can open. Older saves load
  unchanged, with every floor served. This is format 12, not the 11 the proposal named, because
  format 11 already shipped in the private B3.2 beta, and that build must refuse a zoned save
  instead of misreading it.
- **Not changed:** car speed, capacity, the 15 s dwell (B3.4 is still deferred) and queue drawing.
  A tower with no zones behaves exactly as in B3.2: the benchmark's saved tower is byte-identical.

### B3.2: people choose the lift with the shorter wait (decision 8141511833)
- **Route choice uses each lift's live estimated wait** instead of a fixed minute: queued people,
  free space, where the car is and its stops on the way. It applies when a trip is planned, and
  once more on reaching the landing. There, a person switches to another lift, or to the stairs,
  only when that is clearly faster (by more than 90 s), and only once, so nobody hops between
  queues.
- **Rush-hour benchmark** (660 people, same trips in both columns):
  - with 4 shafts, 19 in 20 waited under 43 min instead of 76, and the longest wait fell from
    184 to 117 min; the peak queues are now 47–54 instead of 13–104;
  - with 2 shafts, queues are balanced (230 : 204 instead of 255 : 197), but waits barely change:
    two cars cannot carry that crowd (B3.3 zoning is the next lever);
  - no trips were given up. Details in docs/B3-TRANSPORT-PROPOSAL.md §7.
- **Save format 11**, written from the first time anyone switches lifts at a landing (for good,
  like formats 9 and 10). Until then, saves are written in the older formats exactly as before.
  The first format 11 save keeps a verified copy of the older file (`slot_N.pre-11-K`), which the
  previous build can open. Older saves load unchanged, through a tested migration, with
  validation and tamper checks.
- **Fixed before release:** with the new format, a first save with the founder or a name stopped
  keeping its `pre-10` copy. This is now tested.
- **Fixed (older bug, found by B3.2's tests):** shortening a shaft could leave a rider who got on
  at a removed floor with an impossible ride, and with it a save that would not load. They now
  ride from the nearest end, or get off there and re-plan.
- The simulation costs about 3 to 4 times as much per tick in a rush. This is measured in the
  cloud container; owner-hardware figures come from the beta benchmark.

### B3.1: lift waits measured and explained (decision 8139694408)
- **Finances (B), "Lift waits today":**
  - how many people boarded;
  - the times under which half, and 19 in 20, waited;
  - the longest wait, and the share who waited over 2 minutes;
  - the worst hour to board, and waits by hour;
  - each shaft's longest queue and when it happened;
  - trips given up, and re-routes;
  - yesterday's 19-in-20 figure.

  These are counted from the game's own boardings and are never saved. A game opened mid-day is
  counted from that moment, and says so.
- **The shaft inspector** names the longest queue and gives an estimated wait for a newcomer
  there, labelled as an estimate. When that wait is over 2 minutes, it gives a plain reason: over
  a carful waiting, the car busy the other way, or its stops on the way.
- **No change to how people or lifts behave, or to saves.** Observing changes nothing (tested).
- **Benchmark:** `tools/b3_rush.gd`, a deterministic 660-person rush-hour tower. It records the
  baseline that B3.2 and B3.3 will be measured against (docs/B3-TRANSPORT-PROPOSAL.md §6).


- In the MakeHuman people style, the founder is drawn with his own sprite set, rendered from his
  frozen, approved model with the same walk and pipeline as the generic people. It is used for
  him only, never for an ordinary person. The two sets are marked so that neither loader accepts
  the other's.
- The set is a private file (G5). It is not in the repository, any export or public evidence.
  The private package carries it in `founder_atlas/` beside the game.
- Without it (or in Classic style), he is his Classic figure. That figure is now in the colours of his
  approved outfit (black polo, jeans) and at his recorded 1.80 m. He is never drawn as the
  generic sprite. Sitting, typing and riding stay Classic for everyone, as in B1.
- The set changes nothing in the simulation or saves (test). Tests: `test_fs1_founder_atlas` (2),
  `test_founder_sprites` (4, real scene).

### F1/N1/F2: the founder Shano, person names and Find (decisions 8133943552, 8133982444)
- **One founder, Shano.** He is not a random person and never appears as an ordinary one.
  - Each day he arrives at about 09:00 (a fixed, repeatable time) at a café that can be reached
    from a lobby, spends the day there and leaves after 17:00.
  - He keeps the same id across days and saves.
  - With no reachable café he is not in the building, and the game says why.
  - He pays nothing and is not population, a café visit, or part of the day report's trips,
    waits and rides.
  - His look is a fixed outfit in Classic figures. It is not a likeness: his private likeness
    stays out of the repository.
- **Click a person** (Select tool) to see them in the inspector: name, role, where they work or
  live (or the café he is in today) and what they are doing.
  - Office workers and residents can be given a name (Enter to accept, empty to clear).
    Names are tidied of extra spaces.
  - Names are up to 24 letters, digits, spaces and `' . & -`. Anything else is refused with a reason.
  - "Shano" is reserved in any letter case.
  - Visitors cannot be named (they leave after their visit).
  - The founder's name is read-only. The simulation and save validation enforce this, not only the screen.
  - The selected person has a gold ring.
- **Find (Ctrl+F or the Find button).**
  - *Find Shano* centres the view on him at a readable zoom, selects him and pulses a ring with
    his name for four seconds. If he is not in the building it says why and when he is due,
    and never creates him.
  - A name search lists everyone whose name contains the text (Shano first), each with role,
    room, floor and activity, so repeated names are told apart. Choosing one goes to them.
- **Save format 10** records the founder's id and the names.
  - A tower where he has never been and nobody is named is still written in format 9.
  - Older saves load with no founder yet and no names, and a pre-10 backup copy is kept before
    the first format 10 write.
  - Saves that forge a second founder, give his id to someone else, rename him or name a
    visitor are refused.
- Earlier "no behaviour change" checks for P3.1, P3.2 and RL1 now run with the founder kept away
  (a test-only switch, never saved; play always has him). A separate test covers his effect.
- Tests: `test_f1_founder` (14), `test_n1_names` (7), `test_people_panel` (6, real scene input).

### B1: sprite people preview (People style setting; awaiting B1 evidence review)
- New Settings choice **People style**: *Classic* (the original drawn figures, the default and the
  rollback) or *MakeHuman (preview)*: pre-rendered 3D people drawn from 48/96/192 px walk atlases.
  - The frame comes from the distance walked, so feet keep pace at pause, 1×, 3× and 10×.
  - The sprite size tier follows the on-screen height; above 192 px it is magnified (measured
    up to 1.53× at 300% zoom in a 2560×1600 window with three tiers; 1.02× with the 288 px tier).
  - A standing person shows a held passing pose, which is a labelled placeholder in Settings.
    Sitting, sleeping, typing and lift riders stay Classic for now.
- The atlases are private files that are not in the repository yet. When they are missing,
  the MakeHuman choice is greyed out and Settings says it is not installed.
- A 288 px tier was added (decision 8131443412) for 2560×1600 at high zoom. The 48/96/192 px
  atlases are unchanged.
- Each walking person starts the walk cycle at their own fixed phase (from their id), so people
  side by side no longer step in unison. One stride is still one cycle, so feet stay planted.
  People standing in a queue still share the one placeholder held pose (no standing capture yet).
- Exports never embed `private_assets/`. A private package ships the atlases in a `people_atlas/`
  folder next to the executable, so the public build stays free of them.
- About credits MakeHuman (CC0) and the CMU motion capture database while the people are
  installed, and only then. Licence record: `docs/B1-SPRITE-LICENSING.md`.
- zoom-compare benchmark: `--qa-people-style` and `--qa-office-floors` options (for the
  600/1,000-person runs).
- No change to the simulation, the economy or the save format. Created By Shane BlackbuRn

### RL1: room life (docs/ROOM-LIFE-INVESTIGATION.md §6; presentation only, awaiting review)
- Residents now live through the evening and night instead of standing still:
  - they watch TV, cook, lounge and potter in the bedroom;
  - they get ready for bed, then actually lie down to sleep: two in the double bed, a third on
    the sofa under a blanket;
  - they wake, have breakfast and leave for work.
  Each person keeps a varied but repeatable routine.
- Office staff sit typing at their desks and make one or two short trips a day: to a colleague's
  desk, to the plant, or to the meeting room.
- Lighting follows what people are doing:
  - in a lit flat, the part where someone sleeps stays dark;
  - the TV glows only while someone is watching;
  - the bedside lamp is on while someone gets ready for bed.
- Every move is a walk, smooth at 1×, 3× and 10×. A save reloads to exactly the same picture.
- No change to the simulation, the economy or the save format. Created By Shane BlackbuRn

### Numbered lift shafts (docs/SHAFT-FLOOR-NUMBERS.md; drawing only)
- Lift shafts are now dark and steel-panelled, with a large grey floor number (`G`, `1`, `2`...,
  `B1`, `B2`...) centred on the rear panel at every landing, drawn in an original vector stroke
  style that stays sharp at every zoom.
- The car hides its floor's number as it passes and carries its own lit floor indicator on top.
  The landing-door leaves and the per-landing indicator boxes are gone, following the approved
  concept. Call lamps still light up where people wait.
- No change to routing, capacity, construction, the simulation or saves.

### SU2b: safe save-game backups, validation and recovery (SAFE-UPDATES-DESIGN §14.7; sandbox only, no user interface yet)
- **Backups (snapshots):** a complete, verified, read-only copy of every save, `.bak`, `.tmp`,
  numbered copy and the settings, with each file's original permissions and exact time recorded.
  It is refused cleanly on low disk space, or when a save changes while it is being copied.
- **Telling saves apart:** saves are checked by the target version's own loader, run on a copy in
  a throwaway folder with a time limit:
  - the game's new `--check-save` mode, or the 0.2.0 test build's `--save-info`;
  - every case gets its own answer: missing, empty, too new, openable (with the tower's day and
    time), damaged (with the reason) or unreadable;
  - a test checks that both readers agree with the real Load on formats 1–9 and on damaged saves.
- **Rollback plans:** for every slot, the plan decides what to keep, what to restore from the
  backup and what to set aside. A tower made in a newer version is kept aside, and nothing is
  overwritten silently. When both versions have progress, the player chooses.
- **Restores:**
  - one crash-safe transaction, with a fresh backup first;
  - every replaced file is set aside rather than deleted;
  - restored files get back their original permissions and times;
  - a kill or failure at any step, a real full disk included, leaves exactly the old or the new
    saves.
- **Journal hardening (James 8077934920):** stricter record checks, no clean-up of folders the
  transaction did not create, symlinked folders refused, and folders flushed to disk before the
  journal is discarded. Renames can no longer turn into copies across bind mounts.
- **Hardening (James 8080338494):**
  - a save reader's answer is trusted only with the exit status its protocol gives, and only when
    it gives exactly one clear verdict;
  - a tower and its `.bak` always come from the same timeline (an orphan `.bak` is set aside, never
    paired with another tower);
  - a restore never removes or adopts a file it did not make, even one with identical bytes (it is
    kept and reported);
  - a move that reports failure is never trusted.
- **Not yet:** there is no menu for this yet. Test fixtures only; nothing touches real saves,
  installs or migrates. The session lock (SU3) and key custody (SU4) are still to come.

### SU2a: crash-safe update journal (SAFE-UPDATES-DESIGN §14.6; sandbox only, not used by the game)
- **Journal:** a write-ahead update journal with recovery. A crash or a failed write at any step
  leaves the update files exactly as before, or exactly as after, never a mixture. This includes a
  crash during recovery itself.
- **Staging a release:** one transaction stages a verified release (trust record, floor and key
  rotation) into a read-only version folder. Retries never apply a key rotation twice. Changed
  staged files and revoked keys are refused.
- **Replacing a folder:** stage, set the old folder aside under a unique name, then place the new
  one (§8.6). Nothing is ever overwritten.
- **Tightened:** a release may only retire its signing key, never revoke it; revocation is a
  trust reset.
- **Fixed:** read-only folders are moved correctly for a normal user. This was found by running the
  tests as an unprivileged user.
- **Hardening after James's review (8077064547):**
  - a cancelled release's folder is always removed, even after a crash just after the commit;
  - folders keep their exact permissions when set aside or rolled back (a 0750 folder had become
    0700);
  - a damaged or unreadable journal is refused before anything is touched;
  - a failure whose recovery is still pending no longer claims "nothing was changed";
  - renames across filesystems are refused instead of becoming a copy.
- **Not yet:** test keys and throwaway folders only. Nothing installs, migrates or touches real
  saves.

### U4a: lifts through occupied rooms, core rules (RETROFIT-PROPOSAL rev 2 §15; owner approval 8054674565; work in progress)
- A **lift shaft may pass through a café, office or flat**, as well as a lobby, in either build
  order and at any position, with no room-size condition. The room keeps its id, tenants, staff,
  rent and takings; nobody is evicted and nothing is demolished. Room types opt in through
  `shaft_may_pass` in the rules. Stairs and other shafts still block a shaft.
- **Lift spacing (Shano's decision): 3 clear bays edge to edge** between shafts on every floor they
  share (`lift_min_gap_bays`, default 3, limit 0–8). Shafts on floors they don't share need no
  gap. A 64-bay floor holds up to 11 shafts. Refusals name the near shaft, the floors and the
  clearance ("needs 3 clear bays, has 2") and outline it.
- **Older closer shafts are kept (grandfathered):** found when an older save loads; they can be
  shortened or removed but never extended closer; undo restores the exact earlier state.
- **No room is ever left without floor space:** a new room wholly covered by shafts (only possible
  over grandfathered neighbours) is refused with the shafts named; existing rooms are never
  removed or changed.
- **Where people arrive in a crossed room:** its centre while uncovered, otherwise the middle of
  the uncovered stretch nearest the centre. Rooms that no shaft crosses behave exactly as before.
- **Save format 9** while a shaft crosses a non-lobby room, with a verified `pre-9` copy before
  the first such save (see docs/SAVES.md).
- Tests changed with the rule: the U3 test that a café or office blocks a shaft now checks the U4
  matrix; "unit in the way" tests use stairs; U3 tests that need shafts closer than 3 bays use a
  0-bay gap to stand in for older layouts.
- **Not yet in this slice:** acceptance measurements and footage (U4c); moving a stair flight
  (U4d).

### Safe updates SU1: verification core (tooling only; not in the game, no real key)
- New `updater/` (excluded from the game export):
  - canonical JSON;
  - the strict manifest schema;
  - RSA-3072 signature checks;
  - the trust state (rotation, revocation, trust reset, anti-replay floor with staged, active,
    installed, removed and cancelled records);
  - a strict streaming ustar reader that stages into a fresh private folder.
- New tests, written first and seen failing: T2 (`test_su1_manifest`), T1 and T6
  (`test_su1_trust`), T3 (`test_su1_ustar`).
- New `tools/tests/test_update_package.sh` runs end to end in CI: a reproducible ustar update
  package, signing with a throwaway test key, verification, staging identical to GNU tar's
  extraction, and refusals.
- Found while building it:
  - Godot's `decompress_dynamic` hangs on data after a gzip stream, so streaming is used instead;
  - Godot's file open follows dangling symlinks, so every path is checked first.

### Safe updates: decisions recorded; SU1 primitives check (tooling only)
- Shano accepted D1–D9. `docs/SAFE-UPDATES-DESIGN.md` revision 4 answers James's SU1 points
  (a)–(d).
- New `tools/su1/primitives_check.sh` (run in CI) shows at the system-call level:
  - no-replace rename, exclusive creation, fsync and locking work with stock coreutils and
    util-linux;
  - Godot `Crypto` verifies and makes RSA-SHA256 signatures, cross-checked with OpenSSL;
  - bounded gunzip refuses a decompression bomb.
- Two findings shape the updater: Godot never calls fsync, and `DirAccess.rename` silently
  replaces existing files.
- Test keys only. No game change, no real key, no install.

### About & Credits: motto line removed (owner request 8064023051)
- The line "Quality. Honesty. Integrity." is no longer shown on the About & Credits screen, at
  Shano's request. "RBSB — Respect Between Solid Brothers", every name and role, the
  third-party acknowledgements and "Created By Shane BlackbuRn" are unchanged. `test_credits`
  now checks that the line is absent (red before the change).

### Upgrade tooling: edge cases from James's review 8062585603 (tests first)
- `find-my-saves.sh` read only the first word of a shortcut's command, so a shortcut starting
  `env __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia …/play-test-profile.sh` (the
  owner's) was reported as "unknown". It now splits the command the way the Desktop Entry
  Specification does, skips `env` and its NAME=value words, and shows them ("with: …").
- `copy-saves-to-test-profile.sh`: if the test profile's saves folder already existed but was
  empty, the checked copy was moved INSIDE it (`saves/.copy-XXXX/…`), so the game would not have
  seen the saves. An empty folder is now replaced and the copy renamed into place (`mv -T`). A
  file there, or a folder holding only folders, is refused with nothing changed.
- `install-desktop-entry.sh --nvidia-offload` (with or without `--test-profile`) keeps the NVIDIA
  PRIME choice in the menu entry. A second option was silently ignored before; unknown or
  combined-with-`--remove` options are now refused.
- Tests: `test_save_scripts.sh` 65 checks (root and ordinary user), `test_desktop_entry.sh`.
- docs/LARGE-TOWER-REQUIREMENTS.md records the owner's large-tower request (8063111851) as a
  future requirement. It authorises no implementation.

### Upgrading from a build played with its test profile (James 8061732211, owner 8061782515)
- **Found in review:** the backup and copy scripts only looked in the normal profile
  (~/.local/share/RBSB-Tower). A tower played with an older build's `./play-test-profile.sh`
  lives in that build's `test-profile/` instead, so the scripts could back up and copy a stale
  tower without saying so. Fixed, with a regression that failed on the old scripts.
- `find-my-saves.sh` (new; reads only): every place holding saves, newest first, each slot
  with its game day and time, balance, rooms, people, format and when saved (read by the game
  itself with a throwaway data folder, `-- --save-info=FILE`), and what each RBSB-Tower shortcut
  or menu entry starts and which saves it opens.
- `backup-my-saves.sh --from <folder>` and `copy-saves-to-test-profile.sh --from <folder>`: say
  where the tower is (a build folder, its test-profile, or a saves folder). With saves in more
  than one place and no `--from`, both refuse and list the places. Copying shows each slot and
  asks for confirmation (`--yes` for scripts). The backup's name and MANIFEST record where it
  came from and where to restore it.
- `install-desktop-entry.sh --test-profile`: the menu entry starts `play-test-profile.sh`, so it
  opens the same tower as a shortcut to that script; the installer says which saves an entry
  opens.
- TEST-NOTES rewritten for this path: find, back up and copy from the old build's test profile,
  confirm day and balance before launch, keep the old build and shortcut, switch in the same
  kind of place, restore into the folder the MANIFEST names.
- Tests: `test_save_scripts.sh` (56 checks: the owner's layout with a stale normal profile,
  refusals, `--from` forms, every file unchanged, shortcut report, throwaway data folder),
  `test_desktop_entry.sh` (`--test-profile`), `test_save_summary` (3), CI smoke with a real
  v0.1.0 save in an old build's test profile.
- **Demolishing stairs under a rider (regression added):** `test_u4d_flight_live` now demolishes
  a flight while someone riding the lift plans to walk to it, with and without another flight.
  Both fail with the U4d rider fix disabled ("route walks where there is no floor"; the save is
  refused) and pass with it, so the earlier "inferred" coverage is now tested.

### About & Credits (owner-approved, Issue #4; UI only)
- **About & Credits** replaces About in the main and pause menus: "RBSB — Respect Between Solid
  Brothers", the motto *Quality. Honesty. Integrity.*, and the credits, with roles exactly as
  approved:
  - Shane BlackbuRn: Creator & Creative Director;
  - Claude (Anthropic): AI Development & Software Engineering;
  - James (ChatGPT / OpenAI): AI Design, Quality Assurance & Technical Review;
  - Godot Engine and third-party contributors.
- It says who is the human author and which helpers are AI, and that naming Anthropic, OpenAI
  and Godot is an acknowledgement, not an endorsement. "Created By Shane BlackbuRn" stays.
- **Third-party notices** opens inside the game. The text is the same as the package's
  THIRD-PARTY-NOTICES.txt; both now come from one place (`ThirdPartyNotices`). The text scrolls
  on small windows, so Close is always on screen.
- **Fixed (all dialogs):** Tab and Shift+Tab could move keyboard focus out of a dialog to the
  menu underneath. Focus now wraps inside the top dialog.
- Changes no simulation or save code. Tests: `test_credits` (6). QA scenario `credits`.

### U4d: move a stair flight (work in progress)
- **Move this flight ($4,000):** a new button in the stair-flight inspector. The flight follows the
  pointer along its own floors. The preview is green with the fee and the balance after, or red
  with every conflict named and outlined:
  - rooms, stairs or shafts in the way;
  - missing support below;
  - rooms resting on the flight where it stands;
  - rooms that people can reach now but could not after the move;
  - people on the flight.
  A click moves it in one undoable step and charges $4,000 once. A refused click charges nothing
  and keeps the move open. Esc, a right click or another tool cancels. Undo and redo reverse and
  re-apply the place and the fee exactly.
- **Only when the flight is clear:** if anyone is on the flight or crossing its bays, the move (and
  its undo or redo) is refused with the count and "try again when the flight is clear". Nothing
  waits to happen later.
- **Reachability is compared with before:** no room that can be reached now may become
  unreachable. Rooms already cut off do not block a move. The check uses the simulation's own
  floors, landings and lobby entrances.
- **Fixed (found while testing U4d):** someone riding a lift when the tower changed could keep a
  plan to walk where a floor no longer was. A save made at that moment was refused on load, and the
  walk crossed a missing cell. Such riders now re-plan when they get off. `verify()` now checks
  every route as loading does, so the tests catch it.
- Help: a "Move a stair flight" row. The fee is `economy.stair_move_fee` in the rules (4000).
- **Fixed (found in the U4d footage):** after a build, demolition, shaft resize or flight move
  the Undo and Redo buttons could show the state from before it (for example, Undo greyed out
  right after building, until something else refreshed the bar). The bar now refreshes after the
  action is recorded. Ctrl+Z always worked; only the buttons were stale.
- The stair inspector now counts "On these stairs or crossing them", the same people the move
  rule counts. Its demolish button reads "Demolish these stairs".
- Known limitation: a fully stacked stair column cannot be moved in either order (the lower
  flight holds up the upper one). Staggered flights can be moved one at a time.
- QA scenario `u4d-move`: stills and a clip from the exported game, driven by the real pointer.

### U4c: acceptance evidence for lifts through rooms (work in progress)
- **Measurement harness** (`tools/transport_measure.gd`, test tooling, not exported): observes the
  simulation without changing it (tested byte-for-byte) and reports completed and still-pending
  trips, ages of people still waiting (sampled every minute), wait percentiles overall and by floor
  and direction, re-plans, abandonments, full-car pass-bys and boardings per lift per hour, after a
  discarded warm-up day. `tools/measure_retrofit.gd` runs the before/after protocol on the dense
  G–29/B3 fixtures (`tools/transport_fixtures.gd`, including a staggered stair chain).
- **Before/after on the same workload** (564 people, days 2–4): 90th-percentile lift wait 9,771 s
  with the 2 edge lifts, 2,475 s with 2 interior shafts retrofitted, 1,172 s with 4; no room,
  tenancy or daily income changed; built before the run or live at the morning rush, the measured
  days match (wait percentiles identical; one still-waiting percentile differs by 1 s).
- **Live edits at the dense rush** (new tests): build, extend, shorten and demolish a shaft
  through occupied rooms with exact costs and refunds, every original room and tenancy kept, no
  resident or member of staff lost, `verify()` clean on every tick; the same actions give the same
  tower; saving before or after a retrofit and carrying on a day matches carrying on directly.
- **Zoom never changes the simulation** (new test), and a `zoom-compare` QA scenario plus
  `tools/zoom_compare.sh` for a short Intel/NVIDIA comparison on the owner's laptop (see
  docs/HARDWARE-TESTING.md).
- **"+N" queue count more legible:** 15 px digits (was 11) in a brighter amber box, raised to
  clear heads; tested at every zoom.
- QA scenario `u4-movie` records day and night rush footage from the exported game.

### U4b: drawing, queues, preview and inspector for lifts through rooms (work in progress)
- **Crossed rooms are re-laid, not cut.** Desks, tables, stools, sofas, kitchens and beds are
  laid out again in the uncovered stretches, shared in proportion and scaled no smaller than
  70%; if they cannot fit, a documented compact layout is used (bench row, standing ledge,
  studio sofa). A plant fills a short niche and the entrance sign sits where people arrive.
  People use the re-laid places; night lighting dims only the uncovered room, never a shaft;
  flat windows and café steam follow the new layout.
- **Passage plate** across the shaft at each landing it serves, so the lift reads as a core.
- **Capped queues:** a queue stops halfway to the next lift on the same side, or at the built
  edge; the rest are counted with a "+N" badge. Nobody is lost or drawn twice.
- **Preview:** a legal drag lists what it passes through ("Passes through: Office Suite ×4
  (floors 1–4). They stay open.") and how far the shaft can reach, and outlines those rooms. A
  refused drag names the near shaft, outlines it, and marks the nearest columns that fit with
  dashed green outlines ("Nearest columns that fit G–4: bays 20 and 32"). Handle drags name the
  rooms too.
- **Inspector:** a crossed room says "A lift passes through (bays a–b). The room stays open." and
  links to the shaft; a shaft lists the rooms it passes through (with links) and any older,
  closer neighbour ("Closer than the 3-bay spacing … built before the rule.").
- **Help:** a new "Lift through rooms" row.
- QA scenario `u4-wip` (exported build) records genuine WIP stills and checks.

### P3.2: room state follows occupancy, day and night (P3 proposal §4/§6/§9.4; awaiting James's review)
- **Lights follow real presence at the actual time.** An office is lit while anyone is in it, and
  each desk's monitor is on only while its worker sits there. A flat is lit while a resident is
  home and awake; its TV is on only while an awake resident sits on the sofa, and its curtains move
  only while someone is home and awake. Nothing is lit or animated without a present person who
  explains it (checked every 2 game minutes over a whole day in the tests).
- **Sleep:** residents go to bed between 22:00 and 00:30 and wake between 05:45 and 06:45, spread
  per person and per day, so lights go out one by one. A sleeper stays at their place in the dark
  flat (a bed pose comes with P3.3); the flat's inspector says "(N asleep)".
- **Cafés (interim until P3.4):** lit and steaming during the visitor window (10:00–20:00) or
  while anyone is inside; a table steams only while a customer sits at it. The inspector shows
  "Open (interim)" / "Closed (interim)" and Help gives the hours.
- **Public and safety lighting kept:** lobbies, stairs and lift shafts are always lit; the exit
  signs on stairs glow green as a separate, labelled safety layer (Help).
- **Day and night:** a gradual sky (night, dawn, day, dusk) with the sun's and moon's arcs, stars
  and skyline windows lit after dusk; unlit rooms are only slightly dimmer by day and dark at
  night; flat windows show the night; the street and frame darken and the street lamps come on.
- **Help** gains rows for room lights and the safety layer, and its rows now scroll when they do
  not fit the window, so Close stays on screen at every size and UI scale (found by CI at
  2560×1600). After James's QA (8051410943): under Godot 4.8 the last row could not be scrolled
  into view, because the grid reported its height with each fractional row truncated but laid
  the rows out rounded up. Help rows now have whole-pixel heights, and the scroll range is grown
  to the rows' real extent after every layout. Tested on 4.7.2 and 4.8, headless and rendered.
- No simulation, behaviour or save change (format 8 unchanged; identical transfer hash, snapshot
  and save with or without lighting). Provisional artwork.

### U3: lift shafts inside lobbies (design §12/§12.15, owner decisions U3-A to U3-E; design cleared by James 8043626329; awaiting James's review)
- A **lift shaft may stand inside a lobby**, in either build order (a lobby section can also be
  laid over a shaft). Both keep their own ids, prices and refunds. It is the only shared cell:
  stairs, rooms and other shafts still cannot overlap anything.
- **Every connected lobby keeps an entrance (U3-E):** a free run of at least 2 adjacent bays. A
  shaft build, an extension into the lobby floor, a lobby laid over shafts, an undo, a redo or
  an undone demolition that would leave a lobby without one is refused with "This would block
  every entrance of Lobby, bays a–b: leave 2 free bays." Nothing changes on refusal.
- **Where people arrive and leave:** a lobby section without a shaft over its centre keeps
  exactly its old entrance point, so towers without a shaft in a lobby route exactly as before. A
  covered centre moves to the middle of the nearest free 2-bay run, and a fully covered section
  is no entrance. People re-plan when a shaft is added, resized or removed, and nobody arrives or
  leaves inside a shaft.
- **Pointing and inspecting:** a shared cell targets the shaft (hover, inspect, demolish). The
  shaft's inspector has a link to every lobby it stands in (one shaft can touch two across an
  empty bay), and a lobby's inspector links to each shaft in it, directly under the description.
  A click on a lift's end grip without dragging now opens that lift (nothing changes), so a short
  shaft whose grips cover it at low zoom can still be inspected.
- **Fixes after James's QA (8045486728):** the inspector no longer hides and rebuilds its link
  and lift buttons on its live refresh (4 times a second), which swallowed a click held across a
  refresh. Unchanged links keep their buttons. The live figures (people, the lift's car) sit
  straight under the details, above the links and buttons (Shano's choice), in a block whose
  height is fixed per room type: room for the longest text each line can take, measured in the
  panel's own font and width. Changing figures therefore never move a button. The build preview now
  gives the approved §12.4 feedback: "Inside Lobby, bays a–b. The lobby is unchanged." (both
  lobbies for a shaft across two), "Around Lift Shaft, … The shaft is unchanged." for a lobby laid
  around a shaft, and for a refused placement every structure in the way is outlined in amber and
  listed. Select hover on a shaft in lobbies says which (§12.5), also on its end grip.
- **Structure:** support is judged on the layout after the change (a cell the lobby still holds
  keeps supporting); a lobby cannot be demolished while a shaft stands in it, and the shaft is
  named and outlined (L3).
- **Drawing:** shafts are drawn above lobbies and below people. A lobby with a shaft is furnished
  only outside the shaft spans, with the revolving door on its first real entrance and a glazed
  entry with a green sign on every other entrance. Lobbies without a shaft look exactly as before.
- **Saves:** format **8** is written only while a shaft stands in a lobby, otherwise format 7, so
  such towers still open in the previous build (checked with the exact `eaaffed7d29f` export). The
  first format 8 save over an older-format slot first keeps a verified copy,
  `slot_N.v7-K.rbsbsave`, that is never overwritten. See docs/SAVES.md.

### L: connected lobbies and whole-lobby demolition (Shano's 8026795012, L1–L3 approved 8028307342; awaiting James's review)
- Lobby sections built end to end form **one connected lobby**, whatever the order or direction
  they were built in. A section between two lobbies joins them, undoing it splits them again,
  and a gap or any other room keeps lobbies apart. Each section still costs one section's price.
- **Demolishing any section targets the whole connected lobby (L1).** It is one action with the
  exact summed refund and one undo/redo step. Undo restores every section with its original id.
- It is **refused as a whole** while anything stands on, or is dug below, any part of the lobby.
  The preview outlines every blocker, and the tip and toast name them ("Cannot demolish this
  lobby: Office Suite on floor 1 is on it or below it. Remove it first."). A refusal changes
  nothing: money, rooms, people and history stay as they were. A refund that would pass the
  money limit is refused before any change.
- L3: a lift or stairs cannot stand inside a lobby today (one room per cell). The explicit
  refusal for an overlapping shaft arrives with U3, which is where overlap becomes possible.
  Lobby demolition never removes or resizes a shaft or stairs beside it.
- The inspector shows one lobby from any section: span, number of sections, total cost and
  refund, blockers, and a "Demolish this lobby" button. The Select hover outlines the whole lobby.
- The lobby build preview says which lobby a section joins, or that it bridges two.
- **Seamless joins:** no end walls between sections. The first section is the entrance (door,
  feature wall, reception); the sections after it continue the hall as a lounge (original art).
- **No save-schema change:** groups are derived from the rooms, so old saves group by themselves.
  This is tested with the real v0.1.0 save, whose two touching lobbies sit under one office.
- Tests: 12 core and 7 scene tests, written first and failing on the old behaviour. They cover
  every build order, bridges, gaps, refusal from every section for blockers over either end or
  the middle and across sections (multi-storey, basement below), the money limit, undo when
  the space was reused, the old save, and a busy lobby removed while people walk through it.
  In that case nobody is lost or duplicated, everyone re-routes, and saves replay exactly.
- QA `l-lobbies`: real input at 1024×720, 1600×900, 2560×1600 and 3840×2160 (software
  renderer), with a pixel probe at each join and a before/after against the pre-L build.

### U2: lift-shaft end handles with an honest preview (Shano's R4; cleared by James 8028010396)
- In the Select tool, the selected lift (or the lift under the cursor) shows grips at its top and
  bottom ends. Dragging one previews, before release, exactly what will happen:
  - added floors in green, removed floors in amber;
  - the first floor that cannot change in red, with the unit in the way outlined;
  - a tip beside the shaft giving the new floors and the exact price or refund, and, if the drag
    asks for more than is possible, where it stops and why (for example "Office Suite on floor
    7 is in the way", "Not enough money…", the plot's highest floor, the minimum height, rooms
    resting on a floor, or nothing built under a raised bottom).
- Releasing applies the largest legal span through the same resize the inspector uses, as one
  undoable step. A blocked release changes nothing and says why. Esc, a right click, a release
  over docked UI or a dialog cancel. Space + drag still pans. Wheel zoom works during a drag.
- The inspector's Extend/Shorten buttons use the same plan, and each refusal is also written out
  under them (not only as a hover hint).
- The lift's car, riders, queues, transfer in progress and ids are kept when it is resized,
  including mid-transfer. Tests check undo, redo and save/reload replay against the uninterrupted
  game. No simulation, rules or save-format change. Service-floor selection is not part of this
  (later slice).
- Fixed in U1 (James 8024432000): `test_a_tall_inspector_scrolls_inside_its_column` no longer
  races the inspector's live refresh.

### U1: docked construction UI and natural panning (Shano's Linux Mint feedback; cleared by James 8024432000)
- The construction tools, cursor position, clock and speed buttons live in a full-width strip
  docked along the bottom, and the room inspector in a column docked on the right (Shano's
  choice, D1). Both, and the top bar, are opaque and reserve their space: the tower is shown only
  in the area left over and is never hidden behind them. The inspector scrolls inside its column;
  in a narrow window the tools drop their second line (key and price stay in the hover hint).
- The camera works on that tower area: every edge of the plot and the deepest basement can be
  dragged into view above the strip and left of the inspector, Home centres the tower area, zoom
  stays on the point under the cursor, and the view keeps its centre through resize, fullscreen
  and interface-size changes.
- **Panning:** in the Select tool, press and drag with the left button (a press that moves less
  than 6 px is still a click and inspects). With any tool, hold Space and drag with the left
  button; nothing is built or demolished. Tapping Space still pauses and resumes (on release).
  Middle or right drag, WASD and the arrow keys still pan, and the wheel still zooms. Build,
  demolish and lift-drag clicks are unchanged.
- Fix: mouse wheel steps over the HUD no longer zoom the tower; presses over docked UI never reach
  the world.
- New QA scenario `--qa=u1-ui` drives every gesture through the engine's input with real events,
  at any resolution, plus all interface sizes and fullscreen.
- No simulation, rule or save change: the P3.1 behaviour-neutrality hashes are unchanged.

### P3.1: people visible in their rooms (behaviour-neutral; awaiting James's review)
- Everyone in a room is now drawn there: workers at their own desk (offices redrawn with six desks
  in two staggered rows of three), residents on the sofa or in the kitchen, café guests on the
  lowest free seat (four table seats and four counter stools), then standing places along the
  counter when the seats are full (no café capacity is imposed in P3.1). They sit down at desks,
  seats and the sofa.
- Coming in and setting off are walks between the room's door point and the spot at walking
  speed, timed so they join the corridor walk with no jump. A departure that finds no route walks
  them back in. These walks are drawing only and take no simulation time.
- Zoomed out (figures too small to read) each occupied room shows an exact count (teal border; lift
  cars keep the amber "×N"). The room inspector shows "Inside now: N", the same number.
- **Behaviour unchanged:** over two natural days of the review tower, every lift transfer, the
  simulation state (without the new fields), the accounts and the balance are identical to P2
  (598e6b8), checked by hash in the test suite.
- **Saves: schema 7** adds `spot` and `room_since` per person, validated on load; schema 6 saves
  upgrade (see docs/SAVES.md).
- New QA scenario `--qa=p3-rooms`: the review tower built by mouse, then office arrivals, café
  lunch, flats in the evening and at night, and the whole tower by day and night, with a
  "provisional artwork" label. The game has no day/night lighting yet (a later P3 slice).

### Packaging (P3.1 private test candidate; game files unchanged from 3b514ec)
- `play-test-profile.sh` starts the game with its own saves, settings and logs in
  `./test-profile` inside the package folder, so testing never touches the normal saves.
- The package now ships `THIRD-PARTY-NOTICES.txt` (Godot's MIT licence and every bundled
  component's licence, including Open Sans under SIL OFL 1.1, written from the engine itself) and
  `PCK-CONTENTS.txt` (the engine's listing of every file inside the game data), plus
  `TEST-NOTES.txt` with a checklist and known limitations. Every file is in `SHA256SUMS.txt`.
- Asset gate: Godot packs are now checked through that listing (media and engine imports inside
  must be listed in-game assets) instead of being flagged and left unchecked. CI checks the
  launcher's isolation and runs the asset gate on the extracted package.

### P2 status
- P2 (truthful lift transport) passed James's independent technical gate at 598e6b8 and was
  accepted by Shano on 2026-12-23. Nothing is released. The next step is `docs/P3-PROPOSAL.md`
  (room life, routines, occupancy truth), which awaits Shano's approval.

### Fixed (P2 review 7980106966)
- **Saves:** loading now rejects a lift car whose `crossing` is someone who could not be crossing
  (a never-issued id, someone in their room, on another floor, in another car or queued), and a
  stop whose committed batch has lost a rider due out (which let someone board ahead of them).
  Someone who gets off and then stops existing mid-transfer (their room demolished) is recorded as
  −1, not a dangling id. Someone who just got off must still hold their car slot, so an unrelated
  person on the same floor cannot be passed off as them (review 7983061483); a re-plan during the
  transfer keeps the slot.
- **Shaft shortened under an open stop:** riders whose ride now ends on this floor are committed to
  get off first, even if the stop's batch was finished; nobody boards ahead of them.
- **Queues no longer jump:** people going up queue left of the doors and people going down right,
  each keeping their side; the line moves up smoothly behind a boarder; a boarder starts from where
  they stood; someone walking up arrives at the door edge on their side (not inside the doorway)
  and steps out to their place; someone getting off steps out of their slot.
  Cars passing a floor are drawn moving through it.
- **Tests:** tamper regressions for both save findings (written first, failing before the fix);
  the whole-stop save test now compares each reload with the original game run uninterrupted;
  a shortened-shaft-mid-stop test; a deleted-while-crossing test; a six-hour natural continuity
  test (both directions queueing, nobody drawn moves over 6 px between quarter-tick samples);
  pause and mid-transfer reload keep the picture.
- New QA scenario `--qa=p2-queue`: a mixed tower with basement cafés, built by mouse, where a
  lobby queue naturally holds both directions; films that lobby for 20 s at 1x.
- **Asset inventory check** rewritten (`tools/asset_inventory_check.py`, inventory schema 2):
  NUL-separated paths, media found by content as well as extension, video/3D/archive formats,
  duplicate records, structured provenance and approval, licence policy, a `--release` mode and a
  `--package` manifest-vs-package mode, with a self-test.

### Changed (P2, part 2: drawing the lift truthfully)
- **Every rider is drawn** (was at most 8 of 16), each in a stable slot in three staggered depth
  rows (6 front, 5 middle, 5 back), so heads stay visible and nobody jumps when someone leaves.
- **Exactly one painter per person:**
  - queue: a back lane, slightly raised and shaded, so people walking out pass in front;
  - a boarder crossing the doors: moves from the head of the queue to their slot over their 4 s;
  - riders: drawn by the car;
  - walkers and climbers: the front lane.
  Someone getting off is a walker from the moment they cross.
- **Zoomed out** (riders drawn as simple shapes): an exact "×N" count on each car with riders.
- **Diagnostic overlay** (QA/review aid, labelled on screen, off by default; F3 or `--qa-overlay`):
  - per car: id, floor, direction, doors, aboard/capacity, getting off, waiting here and per floor;
  - per person at close zoom: an id > destination tag.
- New QA scenario `--qa=p2-lift`. It builds a tower from an empty plot with the mouse (no staging),
  finds the first natural stop where 2+ get off and 2+ get on, films it, logs every door crossing
  to `p2-transfers.jsonl`, and takes stills of that stop.
- Tests:
  - `test_lift_drawing_layout.gd`: 16 slots inside the car, distinct, 6/5/5;
  - `test_lift_drawing.gd`: through a rush, no one drawn twice, nobody drawn who isn't travelling,
    and every rider drawn (the car's own count is checked, so a drawing cap would fail);
  - the zoomed-out badge is exact, with none on an empty car;
  - pan, zoom and the overlay leave the simulation identical.

### Changed (P2, part 1: one person through the lift doors at a time)
- People get on and off a lift car **one at a time**, every 4 s (was all at once). Each car fixes a
  batch when its doors open: everyone getting off first, in boarding order, then the people waiting
  for the stop's direction, in arrival order, up to the room left. Latecomers board only after the
  batch, while there is room and the doors have been open under 90 s, so no stop stays open longer
  than 90 + 33 × 4 + 15 s.
- People leaving one stop now walk away at least 4 x-units apart. Before, several often overlapped
  as one figure.
- Each wait and ride is timed to that person's own crossing tick.
- Riders keep a stable slot in the car, for drawing (next part).
- R2 tower, day 1 (fresh, no staging), before (4827bc4) → after:
  - trips 07–10: 48 → 48; trips 16–19: 147 → 146 (−0.7 %);
  - average wait 50 → 57 s, ride 73 → 78 s, trip 224 → 237 s;
  - closest same-direction walkers from one stop: 0 → 4 x-units.
- Save **schema 6**: each car's transfer state (step, crossing, stop direction, batch, slots) is
  saved and strictly validated. Schema 5 saves upgrade with nobody mid-transfer.
- `TowerSim.transferred` signal (instrumentation only, never saved).
- Tests:
  - `tests/unit/test_lift_transfers.gd` (13 tests): one at a time, off before on, capacity,
    mixed destinations, late arrivals, the hold limit, adversarial arrivals with first-come-first-
    served fairness, slots, crossing/step rules, all-day walking gaps, shaft edits mid-transfer,
    the midnight boarding;
  - in `test_sim_save.gd`: saves on every tick of a whole stop, 13 transfer-state tamper cases,
    and the schema 5 upgrade in every door state.

### Added (asset licensing gate, owner follow-up on PR #3)
- `data/asset_inventory.json`: every media file in the repository, with its SHA-256, origin, author,
  source, licence, edits and owner QA status. It also lists the engine components (Godot, MIT; Open
  Sans, OFL 1.1) and the material that was rejected or is reference-only.
- `tools/tests/test_asset_inventory.sh`, a CI step that fails on an unlisted, missing or changed
  media file.
- `docs/ASSET-LICENSING.md`: the rules, the audit, and the status of the audio candidates.
  `docs/QUALITY.md` gains asset-licensing and audio gates.
- Audit result: all game art is project-made (drawn in code, no image files) and there is no audio.
  Open item before any release package: ship the MIT and OFL notice texts inside the package.

### Added (slice S1: simulation kernel)
- Basements: up to 3 levels (B1–B3) under the plot. A basement room must be dug under built space
  (every bay above it built); the space above cannot be removed while a basement hangs from it.
  Cafés may be built in basements. The ground under the plot is drawn as a cross-section.
- Deterministic game clock (1 tick = 1 game second; day 1 starts at 07:00) with frame-rate-independent
  stepping for 1×/3×/10× and a per-frame cap. Not yet shown in the HUD (slice S5).
- Operating ledger: lifetime income and expenses alongside construction and refunds; expenses never
  push the balance below zero and no total can exceed the loadable range.
- Room data for later slices: rent, upkeep, occupants and guest capacity (not yet used in play).
- Save schema 2 with migration from schema 1 (v0.1.0 saves load unchanged; see docs/SAVES.md).
- Floor names: G, 1, 2 … and B1, B2 … in the status line, room info and placement rules.

### Added (slice S2: stairs and lift shafts)
- Stairs (2 bays, link a floor with the one above) and lift shafts (3 bays, 2 to 33 floors). A
  shaft costs a base price plus a price per floor served; key 5 / 6 or the tool bar.
- Lift placement by press-drag-release over the floors to serve, with a live preview and exact
  cost; a click builds the shortest shaft. Releasing over the HUD or pressing Esc cancels.
- Lift inspector: Extend up/down and Shorten top/bottom, charging or refunding exactly one floor.
  Each button explains when it is unavailable (for example, a room rests on that floor).
  Undo/redo restores size and money exactly.
- Multi-storey support rules: anything may rest on a shaft or stairwell top; a structure crossing
  the ground is anchored by it; structures can't be removed or shortened from under others.
- Detailed original artwork for both: concrete shaft, guide rails, counterweight, machine room,
  ropes, landing doors, a lit car; stairs with block walls, flights, handrails and exit signs.
- Saves store a structure's height (one-storey rooms are unchanged, so existing saves still load).
- Not yet: lift cars do not move and nobody uses stairs or lifts (slices S3/S4). The car is drawn
  parked at the lowest floor and labelled as such in the inspector.

### Added (slice S3: people, routes and lifts — simulation only, not yet drawn)
- A deterministic people simulation (docs/SIMULATION.md): office staff arrive in the morning and go
  home in the evening, residents go out and come back (and sometimes stay in), café visitors come
  and go through the day. Everyone walks along built floors and takes the quickest route by stairs
  and lifts; rooms nobody can reach are recorded.
- Lift cars with collective control: a car carries up to 16 people, stops for riders' floors and
  for people waiting to travel its way, turns when nothing lies ahead, and holds its doors for late
  arrivals only for a bounded time. Resizing or removing a shaft in use puts riders down safely and
  everyone re-plans.
- Save schema 3: an optional, fully validated record of every person, route, queue and lift car, so
  a game saved mid-journey continues exactly. Schema 2 saves upgrade unchanged.
- Slice S4 (below) runs and draws the simulation; slice S5 adds occupancy and the daily economy.

### Added (slice S4: the tower comes alive — gameplay in progress, prototype art)
- The game clock runs while playing: a time panel with pause, 1×, 3× and 10× (Space pauses and
  resumes; [ and ] or , and . change speed). Time stands still while any dialog is open, and a
  loaded game starts paused. (Brought forward from slice S5.)
- People, lift queues, stair climbers and lift cars are drawn from the simulation every frame,
  smoothed between ticks: cars move between floors, doors open and close, floor indicators and
  call lamps follow the car and the waiting people.
- The lift inspector shows the car's floor, direction, doors, riders and queue live; rooms show
  who is in.
- Saves now include the people and lifts (schema 3 `sim` block): a game saved mid-journey
  continues exactly, including after a restart.
- Pace retune so movement reads at 1×: slower walking, stairs and lift travel, and realistic door
  timings (docs/SIMULATION.md).
- **Art status:** the drawing of people, cars, rooms and sky is a prototype and is *not* visually
  approved. A CGI-style art direction is being agreed on PR #3 before any art is rolled out.

### Added (slice S5: occupancy and the daily economy)
- Offices and apartments start vacant. Once a unit can be reached from a ground-floor lobby, a
  tenant moves in within two game hours and the new staff or household walk in from the street. A
  unit nobody can reach for a whole day loses its tenants. Vacant units are dimmed with a hanging
  sign (a plain indicator, not final art); the inspector says when the tenant arrives, or why none
  will.
- The day closes at midnight: rent from every let unit, café takings for every visitor actually
  served, and upkeep for every structure are booked into the ledger. The balance never goes below
  zero; any shortfall is reported. A toast summarises each day.
- **Finances** (B or the top-bar button) replaces the construction-only budget panel: yesterday and
  the last seven days by room type, staff, residents and units let, today's visitors, trips and
  lift waits, a seven-day history and the lifetime ledger. Fits the 1024×720 minimum window.
- The top bar shows the population (staff and residents) instead of construction spending; the
  inspector shows each room's rent, takings and upkeep.
- Save schema 4: occupancy and the daily accounts (28 days of reports) are saved and strictly
  validated. Schema 3 saves with people upgrade with every unit let; older saves start with every
  unit vacant.

### Added (slice S6, first part: settings, system report, menu entry)
- Settings: **Interface size** (100%, 90%, 80%: smaller leaves more room for the tower; the
  interface always fits the window) and **Frame rate cap** (off, 30, 60, 120, 144). Both are saved;
  unknown values in the settings file are ignored.
- **System report** (Menu > About > System report, or `./RBSB-Tower.x86_64 -- --system-report`):
  renderer, GPU, driver, OS, CPU, memory and display, flagging software rendering. Copy or save it;
  nothing is sent anywhere and it holds no personal paths.
- **Application menu entry:** `install-desktop-entry.sh` in the game folder adds RBSB-Tower to the
  desktop menu (Games) for the current user, without sudo; `--remove` takes it out again. It never
  overwrites or removes an entry it did not create. An original application icon (also the window
  icon; provisional, like all current art).
- Not in this part: graphics quality presets and the renderer decision, which wait for the agreed
  art direction.

### Fixed (P1: passenger bookkeeping, after the owner playtest audit)
- A lift never answered a call from B1: floor -1 doubled as the "no request" value. When B1 was the
  nearest call, the idle car stopped answering every call, so one person waiting on B1 could freeze
  the lift for the whole tower. "No request" now has its own value outside every floor. Tested from
  every floor B3–8 with the car parked at each floor, plus competing, reversed and basement-only calls.
- The lift wait included the ride: it was measured from joining the queue to getting off (one
  measured case: 25 s queueing and a 45 s ride were recorded as a 70 s wait). It is now counted the
  moment someone boards. Ride time (boarding to getting off) and whole-trip time (setting off to
  arriving) are recorded separately, as are re-planned and abandoned trips. Finances shows today's
  average and longest wait, average ride and average trip, or "none yet".

- New QA scenario `--qa=b1-pickup`: a basement-café tower built through the normal rules with
  no staging. It waits for a café visitor to call the lift from B1 and checks the car collects
  them; with `--write-movie` it films the close-up. It runs in CI on the exported build.
- A flaky integration check (lift selection by click) is now deterministic: the test framed the
  tower by setting the camera zoom without its target, so the camera kept easing and the click
  landed elsewhere about half the time (reproduced on the previous commit as well).

- (P1 correction, found by independent QA) A rider whose shaft was shortened under them was put
  down at the new end and their cut-short ride was recorded as a completed ride. Their ride is
  now no longer timed from the moment it is cut short, and the trip counts as re-planned or
  abandoned. Tested with and without a save and load between the shortening and the stop.

### Changed (P1)
- Save schema 5: each person records when they boarded and when their trip began, and the daily
  accounts gain ride, trip, re-plan and abandoned figures. Each closed day says how its lift
  figures were obtained. Schema 4 saves load: their closed days are kept but marked legacy (their
  waits included the ride, and the new figures are "not recorded", never invented). The upgrade day
  counts only what happens after loading, and riders already in a car are not timed. See
  docs/SAVES.md.

### Changed
- Room catalogue descriptions no longer mention behaviour that is not implemented.
- The rent, upkeep and occupant numbers in the room catalogue are now used in play; they are first
  estimates and will be balanced in later milestones.

### Fixed
- Removing a lift shaft while its car carried several riders set only some of them down (the loop
  skipped riders while they were taken out of the car). Found by a new integration test.
- `--fullscreen` on the command line was overridden by the saved window setting at startup; it now
  wins for that session and is not saved unless a setting is changed.
- Money actions that would push the balance or a lifetime total past the storable maximum are
  refused (previously demolition at the limit produced an unsaveable game).
- Clock stepping gives the exact tick count for equal frame schedules (7 or 144 fps gave 29/30).

### Testing tools
- Benchmark records the GPU actually used, renderer, driver, resolution, refresh rate, vsync and
  frame cap; new `--qa-vsync` and `--qa-max-fps` options.
- `bench-this-pc.sh` in test builds: non-destructive benchmark on the default GPU and, when present,
  with NVIDIA render offload. See docs/HARDWARE-TESTING.md.
- 2560×1440 and 2560×1600 (16:10) added to the screenshot/layout matrix; 1024×768 and 2560×1600
  now run in CI.
- `bench-this-pc.sh` validates each measurement separately (exit status, timeout, fresh result, GPU
  actually used, fullscreen, vsync and cap) and ends with COMPLETE/INCOMPLETE and a matching exit
  status; covered by a mocked-GPU regression test and a CI run against the real game.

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
- Intermittent "Invalid polygon data, triangulation failed" engine error (root cause: Godot re-triangulates
  polygons in absolute float32 coordinates, so tiny clipped slivers such as the lobby floor sheen could
  flip winding and be rejected). All filled shapes now go through one path that triangulates in local
  coordinates and skips invisible slivers; regression tests reproduce the engine behaviour.
- Rendering: room art, animation layers, ground and structure are drawn as batched meshes and the backdrop
  is clipped to what is visible (dense benchmark: about 1,440 → 307 draw calls; software-rendered frame
  time and memory reduced; GPU performance not measured).
- Exports are now byte-reproducible: the main scene's root node had no fixed `unique_id`, so each
  export got a random one and every `.pck` checksum differed (this was the local/CI pack mismatch).

- Hovering any button logged two engine errors ("Attempt to disconnect a nonexistent connection")
  when its tooltip closed. Root cause: a defect in the official Godot 4.7.2 release export templates
  (reproduced with a minimal project; the debug template and editor are unaffected), triggered by any
  engine tooltip popup. Buttons now use the game's own hover hints (`src/ui/hover_tip.gd`, same delay
  and behaviour, also set as the accessibility description); no engine popups are created.
- A dialog opened and closed within one frame logged a `grab_focus` engine error.

- Saving over an existing slot read that file in full before checking its size; every save-file read
  now goes through one size-checked reader (review finding; regression tests added).

### Changed
- **Linux Mint (x86-64) is the only target platform** (owner decision, 2026-12-19). Windows export
  preset, CI templates and Windows candidate package removed; earlier Windows evidence is kept in the
  QA report history.

### Development tooling
- Versioned, reproducible test-candidate packages (`tools/package.sh`) with README, run/rollback
  steps and SHA-256 checksums; CI builds, verifies, smoke-tests and uploads them for every commit.
- CI tests the exact pushed commit and prints it, and checks that a second export is byte-identical.
- Large-tower soak mode (`--qa-soak-rooms`, `--qa-capital`) and per-minute frame/memory/error timeline.
- Test fixtures live in a folder private to each test run (`user://test_runs/<pid>`), emptied at
  start and removed at the end, so stale files or concurrent runs cannot cause false failures.
- Hover-hint QA matrix (`--qa=hints`) run on the exported release build in CI.
- QA harness fix: simulated mouse-wheel input now sends press and release like a real mouse (the
  press-only events left a HUD button holding mouse focus and caused stray tooltip engine errors in
  the soak; not reachable with real hardware input).

### Not included (planned)
- Game clock, income, running costs and tenants (0.2.0); people, elevators and stress (0.3.0);
  progression, hotels and shops (0.4.0);
  audio (0.8.0).
