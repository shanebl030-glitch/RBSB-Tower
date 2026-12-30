# Follow Person (approved 8211901247; implemented, for review)

Owner request (James, PR #3 comment 8210081979): follow Shano, or any named person, around the
tower with the camera. A small camera/UX feature, reviewed on its own.

## 1. Smallest integration point

Presentation only; the simulation and saves are untouched.
- `SimLayer.people_layout()` already gives each drawn person's feet (Find uses it to centre the
  view, `GameController.focus_person`), and `CameraController.centre_on()` moves the view.
- A small `CameraFollow` helper (new, in `src/presentation/`) holds the followed person's id. Every
  frame it reads that person's drawn position and eases the camera centre towards it (bounded
  speed, no snapping), keeping the current zoom. Zooming is allowed while following.
- It follows the person id, never a name, so a rename (or Shano's fixed name) changes nothing.

## 2. UX

- A **Follow** button in the selected person's panel (next to the existing ones) and in each Find
  result. It turns into **Stop following**.
- While following, a small HUD chip reads "Following <name>" with a Stop button; Esc stops too.
- Panning by mouse, keys or touch stops following (the player has taken the camera back). Pause,
  time speeds, selecting other things and the person panel all work normally; the followed person
  stays selected.

## 3. When the person cannot be shown

- **Riding a lift:** followed inside the car (the car's drawn position), stairs likewise.
- **Off site (gone home, stranded):** the camera stays where they were last drawn and the chip says
  "<name> has left the building". When they come back in, the camera eases to them (a real
  position, never an invented one). Stop works at any time.
- **Removed** (their room demolished, tenant gone): following stops with a short message.
- **Separate buildings:** once street routes exist (separate proposal), they are followed along the
  pavement; until then, they are only ever inside one building.
- Never a crash, a jump to a made-up place, or a different person.

## 4. Tests (written first)

- Unit (`CameraFollow` with a recorded position track): eases to the target with a bounded step
  per frame; holds still while the target is absent; resumes smoothly; stops when the id is removed;
  survives a rename; never changes zoom.
- Integration (game flow): select the founder, Follow, run a day through lift rides, stairs, the
  office and a café: the camera stays within a set distance of his drawn position on every frame
  he is drawn, never moves while he is away, a pan stops following, and the save file is
  byte-identical with and without following.
- QA clip of following Shano for a morning (Classic people on GitHub; MakeHuman only privately).

Proposed order: after the street-route fix (so following across buildings works) and before the
B4 animation gates. About one review cycle.

## 5. As built

Matches §1–§4 with these choices (all reversible):
- `CameraFollow` (src/presentation/camera_follow.gd) keeps an offset from the person that decays
  exponentially (rate 8/s, at most 2,400 world px/s), so the view glides in when following starts
  or when they come back, then stays exactly on them however fast they move. It aims at the middle
  of the figure, as Find does.
- Find has one **"Follow the person I choose"** tick (remembered while the game runs) instead of a
  Follow button on every result row; it applies to the results and to Find Shano. Find without the
  tick, Home, or any hand pan stops following.
- Esc first stops following (the person stays selected); the next Esc deselects as before.
- People who are in the tower but not drawn at that moment (rare) hold the view, and the chip says
  so. Visitors and workers removed with their room stop following with a toast; Shano going home
  holds (his id comes back next morning).

Tests: tests/unit/test_fp1_camera_follow.gd (5), tests/integration/test_fp2_follow_person.gd (9),
incl. a whole Shano day through to the next morning (lift, room, walking, off site, return), a
pavement crossing between two buildings, and a save byte-identical with and without following.
Mutation checks: no pan stop, no Esc stop, no removed-person stop, and snapping instead of easing
each fail a test.

Created By Shane BlackbuRn
