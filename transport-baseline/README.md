# Transport baseline: synthetic old-limit tower (Created By Shane BlackbuRn)

Measurement evidence for the U4 retrofit proposal (docs/RETROFIT-PROPOSAL.md on
feature/0.2.0-living-tower). Godot 4.7.2, headless, source at ea726c4.

- measure-baseline.gd: builds a synthetic tower at the eaaffed limits (64 bays, G-29, B1-B3):
  9 lobbies; floors 1-9 offices (54), floors 10-29 apartments (80), 27 basement cafes; lift
  shafts B3-29 at bays 0 and 57 (and 60 with LIFTS=3). Full occupancy (564 people), 4 days.
- measure-experiment.gd + experiment-NOT-PROPOSED.diff: the same, run on a scratch copy with
  two EXPERIMENT-ONLY changes. They are not a proposal and not in the repository:
  (1) PEN>0 adds queue length x PEN seconds to boarding a lift when routes are planned, and
  turns off the route cache;
  (2) shafts may share cells with any room (to estimate interior retrofit lifts at the
  INTERIOR bays).
  With PEN=0 and no INTERIOR, the results equal the unmodified code day for day (runs A and B).
- run-*.log: raw output; SUMMARY.md: table (total shafts, corrected per-lift peaks); REPRO.md: exact commands, base SHA, environment and limits; column-sweep.*: placement feasibility sweep.
