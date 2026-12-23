# P2 review 7980106966: evidence for 2e6d0b1

Created By Shane BlackbuRn. Captured in a cloud container: Xvfb at 1600x900, llvmpipe (software
rendering), Godot 4.7.2 export, `--write-movie --fixed-fps 30` at 1x. No physical GPU was used.

## Queue clips (finding 3)
- Scenario `--qa=p2-queue`. A mixed tower is built by mouse from an empty plot, with nothing
  staged: 9 lobbies; 2 shafts B1-10; 3 basement cafés; and, on each of floors 1-10, a flat, a café
  and 4 offices.
- The run finds the first Day 2 ground-floor boarding with 2+ waiting each way (tick 148700,
  17:18:20, car 13). It films the lobby from 300 s before to 300 s after (600 ticks, 20 s).
- Before (1d673ff drawing) and after (2e6d0b1) are the same simulation. Both have build hash
  `0bf429cb…`, the same boarding tick, and identical transfer logs (`cmp`). Only the drawing differs.
- In "before", waiters swap sides whenever someone boards. In "after":
  - people going up queue left and people going down queue right;
  - the line moves up behind each boarder;
  - people walking up stop at the door edge on their own side;
  - people getting off step out of their slot.
- Movie frames sample whole ticks only (alpha 0). Between-tick continuity is covered by
  `test_lift_queue_continuity.gd`: 86,400 quarter-tick samples, at most 6 px between samples, with
  one 9 px car-step correction.

## Rush clip (16/16 kept)
- Scenario `--qa=p2-rush`: build hash `f598c5a1…`, the same as in the 1d673ff evidence.
- Car 11 leaves G full at tick 117045 (Day 2, 08:30:45). The still shows all 16 riders drawn.
- The transfer log is byte-identical to the run on beb85a1.
