# ST1–ST3 street routes: review-gate evidence (build 9fe522e)

Synthetic two-building fixture only (QA scenario `street-routes`, the same tower as
`tests/unit/test_st1_street_routes.gd`). Classic people. 1600×900. No owner save was used.

- Left building: lobbies at bays 0 and 14, café, stairs, office L and the Manager's Office.
- Right building: lobbies at bays 34, 42 and 48, stairs, and office R (six staff, no café).
- Bays 22–33 between them are open ground.

| File | What it shows |
|---|---|
| `street-routes-1-pavement.png` | An office-R worker mid-way along the pavement between the buildings at 11:37, going to lunch. |
| `street-routes-1b-both-buildings.png` | The same moment, zoomed out: both buildings, the gap, and the pavement drawn across it. |
| `street-routes-2-walker-panel.png` | Their panel: "Going to lunch: Café, Ground floor / Now: Walking". |
| `street-routes-3-founder-crossing.png` | Shano mid-crossing at 11:59, "Task: Inspection round / Heading for: Office Suite, Floor 1". |
| `before-st2-founder-at-the-wall-e1c1aad.png` | Before ST2 (ST1 only): the old capture caught walkers at the building wall, with no pavement across the gap. |
| `street-routes-lunch-3x-classic-9daf2ae.mp4` | 90 s clip of 11:30–13:45 at 3×. Seven people were filmed crossing (office R's six staff and Shano), and verify was clean (`street-routes-movie.json`). |
| `street-unreachable-office-panel.png` | The unreachable case: the right building has cafés instead of lobbies on its ground floor, so it has no entrance and there is no street. Nobody walks in through a wall, and office R stays vacant: "no tenant will move in until it can be reached from a ground-floor lobby". |
| `street-routes.json`, `street-unreachable.json` | Scenario results: format 17, verify `[]`, has_street false / reachable false in the unreachable case. |

Before/after on the same fixture (day 1 to day 2 18:00, measured at ST1):

| | 6fc261a (beta 5) | ST1+ |
|---|---|---|
| Founder minutes in right-building rooms | 0 | 85 |
| Office R café lunches | 0 | 12 |
| Office R desk lunches (no café reachable) | 12 | 0 |

Created By Shane BlackbuRn
