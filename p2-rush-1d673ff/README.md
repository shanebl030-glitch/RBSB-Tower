# RBSB-Tower — P2 evidence pack 2: natural rush hour, two cars, a genuinely full car

Created By Shane BlackbuRn

- **Commit:** `1d673ff` on `feature/0.2.0-living-tower`. The game code is unchanged since
  `c293bd0`; this commit adds the QA scenario `p2-rush` only.
- **Renderer:** Godot 4.7.2, Compatibility renderer, Xvfb software OpenGL. **Not GPU evidence.**
- **How it was made:** `--qa=p2-rush`, the exported Linux build.
  - A new game, then 69 rooms built with the mouse through the normal tools on an empty plot:
    9 lobbies and 60 offices (10 storeys, 6 a floor). Two lift shafts, G–10, are built by press,
    drag and release.
  - Starting capital 7,000,000 for the build, via `--qa-capital`; the rules are otherwise unchanged.
  - **Nothing is staged.** No game time passes while building (asserted).
  - On Day 1 tenants move in by themselves: 40 of the 60 offices by the next morning, 240 people.
  - Day 2 is the ordinary 07:30–09:00 arrivals.
  - The run looks ahead on a copy for the first car to leave the ground floor with all 16 aboard:
    **car 11, Day 2 08:30:45.**
- **Repeatable:** the same build-state hash (`f598c5a1…`) and the same full departure at
  1024×720, 1600×900 (plain and overlay) and 2560×1600.

## Files

| File | What it shows |
|---|---|
| 01-rush-1x-1600x900.mp4 | 11.7 s at the game's 1× (30 game seconds per real second). Queues at both lifts, both cars loading, car 11 leaving full, both cars climbing, people getting off at floors 1, 2, 4, 5 and 7. |
| 02-rush-slow6x-1600x900.mp4 | The loading and departure slowed 6× (frames repeated, none invented) |
| 03-rush-overlay-slow6x-1600x900.mp4 | The same with the diagnostic overlay (QA aid, not a game feature) |
| 04–07 (1024×720), 08–11 (2560×1600) | Stills: the full car one tick before its doors close (plain and overlay), both shafts, zoomed out. Taken from a reload of a save made 150 s before. |
| transfers-1600x900.jsonl | Every door crossing in the filmed window |
| cars-1600x900.jsonl | Each car's position, doors, aboard and waiting, every 5 s |
| run-*.json | Rooms built, build hash, full departure tick, clip frames, verify() (empty = consistent) |

## Stops in the filmed window (transfers-1600x900.jsonl, grouped per car)

| car | floor | first crossing | off | on | aboard after | gap between crossings |
|---|---|---|---|---|---|---|
| 11 | G | 08:29:26 | 0 | **16** | **16/16** | 4 s |
| 10 | G | 08:29:44 | 0 | 11 | 11/16 | 4 s |
| 11 | 1 | 08:31:12 | 1 | 0 | 15/16 | – |
| 10 | 2 | 08:31:18 | 4 | 0 | 7/16 | 4 s |
| 11 | 5 | 08:32:22 | 2 | 0 | 13/16 | 4 s |
| 10 | 4 | 08:32:24 | 3 | 0 | 4/16 | 4 s |
| 10 | 5 | 08:33:18 | 2 | 0 | 2/16 | 4 s |
| 11 | 7 | 08:33:20 | 3 | 0 | 10/16 | 4 s |

- Car 11 left with 16 aboard and **1 person still waiting** (genuinely full).
- Car 10 took everyone in its own queue (0 left).
- Both cars loaded at the same time, each one person every 4 s.
- Several people got off at each upper stop, one at a time, then walked away.

## Results

- QA `p2-rush`: **PASS** at all four captures. The checks:
  - every room built by mouse;
  - no time passed while building;
  - a car left full (16 boarded one at a time at that stop);
  - both cars carried riders at the same time;
  - all 16 riders drawn in the full car;
  - zoomed-out badges ("×11", "×16") equal the riders aboard at 1024×720 (none at 2560×1600,
    where riders stay full-size);
  - verify() clean.

## Known limitations

- Software GL under Xvfb only. No physical GPU or Linux Mint desktop test.
- An offices-only tower: no apartments, so no mixed up-and-down morning traffic in this capture.
- The camera is fixed during the clip; at 1× the loading takes about 2 real seconds.
- In the overlay, the 16 tags of a full car stack up the shaft.
- The QA hint panel ("Select") is visible at top right.
- No sound: no audio is approved for the game.
