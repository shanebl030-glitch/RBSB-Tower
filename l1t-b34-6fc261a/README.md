# L1 tuning and B3.4 (commits 610200c, ff6e085, 6fc261a)

Synthetic test towers only; Classic people only. No private likeness, save or package here.

- `l1t-away-before-after.png`: staff away at lunch on day 1 of the 144-worker `l1-lunch` QA
  tower, same seed. Before (bell around 12:30): peak 115 of 144 (80%) at 12:50. After (even
  spread 11:30-13:30): peak 74 of 144 (51%) at 12:55. Before data:
  `../l1-lunch-1c1d832/l1-lunch.json`; after: `l1-lunch.json` here.
- `l1-lunch-*.png`: the QA scenario's stills after the change (café at 12:35, a worker at lunch,
  the office at 12:35, after lunch at 15:00, Finances on day 2 with café takings).
- `b34-before-after.md`: B3.4 before (610200c) and after on the b3-rush towers (~660 people, one,
  two and four lift shafts), from the JSON files in `b3-rush-before/` and `b3-rush-after/`
  (`tools/b3_rush.gd`). Honest limits: the jammed towers stay jammed (capacity), readings over
  twice the actual wait rose, and the four-shaft tower's tail is slightly worse (p95 2,586 ->
  2,778 s, waits of an hour or more 64 -> 73) from changed lunch traffic alone.
- The ordinary `l1-lunch` tower's result file is byte-identical before and after B3.4.

Created By Shane BlackbuRn
