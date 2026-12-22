# RBSB-Tower — P2 evidence pack 1 (lift transfers, drawing)

Created By Shane BlackbuRn

- **Commit:** `ad0805e` on `feature/0.2.0-living-tower`. Code under test: P2 part 1 `1b9d6ab`
  and part 2 `c293bd0`; `0827ca0` and `ad0805e` change only the QA scenario.
- **Renderer:** Godot 4.7.2, Compatibility renderer, Xvfb software OpenGL.
  **This is not GPU evidence.** Nothing here was run on physical hardware.
- **How it was made:** `--qa=p2-lift`, the exported Linux build.
  - A new game, then 17 rooms built with the mouse through the normal build tools: four lobbies,
    a café, six offices and six apartments. The G–6 lift shaft is built by press, drag and release.
  - **No staging:** no `stage_full_occupancy`, and no game time passes while building (asserted).
  - Tenants move in by themselves: 12 units, 54 people.
  - The run looks ahead on a copy for the first natural stop where 2 or more get off and 2 or
    more get on. It found day 3, 07:49:53, ground floor.
- **Repeatable:** the same build-state hash (`d39523b4…`) and the same stop at 1024×720, 1600×900
  and 2560×1600. The `transfers-*.jsonl` files agree tick for tick for the stop.

## Files

| File | What it shows |
|---|---|
| 01-stop-1x-1600x900.mp4 | 20 s at the game's 1× speed (1 game second per frame at 30 fps): queue, two getting off and walking away, two boarding one at a time, the car leaving, later stops on other floors |
| 02-stop-slow8x-1600x900.mp4 | The same stop slowed 8× (frames repeated, none invented) |
| 03-stop-overlay-slow8x-1600x900.mp4 | The same, with the diagnostic overlay (QA aid, not a game feature: per-car state, id>destination tags) |
| 04–09 (1024×720), 10–15 (2560×1600) | Stills of the same stop from a reload of a save taken 45 s before it: first exit, second exit, first boarding (plain and overlay), whole block, zoomed out |
| transfers-*.jsonl | Every door crossing in the filmed window: tick, clock, person, car, floor, on/off, destination, aboard after, waiting after |
| run-*.json | Rooms built, build-state hash, stop tick, clip frame range, badge shown, verify() result (empty = consistent) |

## The stop, from transfers-1600x900.jsonl

| tick | clock | person | event | floor | goes to | aboard after | waiting here after |
|---|---|---|---|---|---|---|---|
| 200993 | 07:49:53 | 4 | off | G | G | 1/16 | 2 |
| 200997 | 07:49:57 | 3 | off | G | G | 0/16 | 2 |
| 201001 | 07:50:01 | 39 | on | G | 5 | 1/16 | 1 |
| 201005 | 07:50:05 | 30 | on | G | 2 | 2/16 | 0 |
| 201059 | 07:50:59 | 30 | off | 2 | 2 | 1/16 | 0 |
| 201121 | 07:52:01 | 39 | off | 5 | 5 | 0/16 | 0 |

- Off before on.
- One person through the doors every 4 s.
- Nobody else crossed during anyone's 4 s.

## Results

- QA `p2-lift`: PASS at 1024×720, 1600×900 (plain and overlay) and 2560×1600.
- Full test suite at `c293bd0`: 194 passed, 0 failed (17,594 checks). CI passed on `c293bd0`.
- Zoomed out:
  - at 1024×720, the camera's minimum zoom gives a screen scale of 0.25; riders are simple
    shapes and the car shows "×2", matching the 2 aboard;
  - at 2560×1600 the scale is 0.56, so riders are drawn in full and countable by eye, and
    correctly no badge is shown.

## Known limitations

- Software GL under Xvfb only; no physical GPU or Linux Mint desktop test.
- A small tower with one car. This natural stop has 2 off and 2 on. A full car (16 riders,
  three rows) is so far shown only by the staged drawing test (`test_lift_drawing.gd`), not by
  natural play.
- The "×N" badge sits on the car and covers the rider shapes beneath it.
- Overlay tags of people standing close together are stacked; at a dense queue they can still be
  hard to read.
- The QA tooltip panel ("Select") is visible at top right in every capture.
- No sound: no audio is approved yet.
