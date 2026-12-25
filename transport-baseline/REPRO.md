# Reproducibility record (Created By Shane BlackbuRn)

- Source: feature/0.2.0-living-tower at ea726c415cf717a83033105338eb4496e09e47dc (game code
  identical to b39304010d76, the build Shano tests).
- Engine: Godot 4.7.2.stable (nixpkgs build ed1daf0bf), headless, Linux x86-64 cloud container.
- Randomness: the simulation has no external seed; all variation comes from deterministic
  hashes of person and room ids (TowerSim.hash3). Same inputs give identical output; runs A
  and B reproduced day for day across two separate runs.
- Fixture: built by the script itself (see measure-*.gd): 64 bays, G-29, B1-B3; 9 lobbies at
  bays 3-56; floors 1-9 offices, 10-29 flats, B1-B3 cafes, all in bays 3-56; lift shafts B3-29
  at bay 0 and 57 (and 60 with LIFTS=3); INTERIOR adds B3-29 shafts at the listed left bays.
  Rooms are placed with restore_room and counters restored (no live construction, no costs).
  Then stage_full_occupancy (564 people), 4 days from day 1 07:00, sampled every minute. There
  is no warm-up: day 1 starts from a staged, already-occupied tower.
- Baseline (runs A, B): copy the repository at the SHA above, add measure-baseline.gd as
  res://tmp_measure.gd, run:
      LIFTS=2 godot --headless --path <copy> --script res://tmp_measure.gd
- Experiment (runs C-H): same copy plus experiment-NOT-PROPOSED.diff and measure-experiment.gd:
      LIFTS=<2|3> PEN=<0|60> INTERIOR=<bays, comma separated> godot --headless --path <copy> \
        --script res://tmp_measure.gd
  The experiment bypasses the U3 overlap rule; the tower's integrity check therefore reports
  "A lift shaft shares a cell with something other than a lobby." (printed, expected). It
  proves nothing about U4's validity, live construction, costs, rerouting during edits or
  migration: those are U4's own tests.
- column-sweep.py / column-sweep.txt: design arithmetic for U4 placement feasibility with the
  proposed rules (3-bay gap, no stairs or shaft overlap, rooms never block), on four fixtures.
- Limits: 564 people, not Shano's 657; figures are comparable in kind, not a guarantee of the
  same improvement in his tower. Only completed trips are averaged; people still waiting at the
  end of a day are not in that day's figures (completed-only bias), which T1 instrumentation
  must address.
