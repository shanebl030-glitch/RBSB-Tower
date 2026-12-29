# Shano as an active tower manager: staged proposal

Created By Shane BlackbuRn

**Status:** proposal for review (owner request 8163139089, James 8164558269). Nothing in it is
implemented. It does not change PKG2–PKG4, early plot expansion or any other gate. It authorises
no new animation, likeness work or publication.

## 1. What happens today, and why he "sits in the café"
- The founder (F1, decision 8133943552) arrives between 09:00 and 09:30 and walks, using the real
  stairs and lifts, to **one** café that can be reached from a lobby. He stays there until
  17:00–17:30, then leaves. The simulation gives him exactly one destination a day
  (`TowerSim._founder_arrives`).
- He is unique, permanently named Shano (read only), findable with Find while he is in the
  building, and kept in saves from format 10.
- No other person has a multi-stop day either: workers go office ↔ street, residents flat ↔ street,
  visitors café ↔ street. A manager day therefore needs a **new task scheduler for the founder**.
  It moves him with the existing route planner, stairs and lifts; he never teleports.

## 2. Real signals available now, and those that are not
| Signal | Exists today? | Use in the manager day |
|---|---|---|
| Lift landing queues (people waiting per shaft and floor) | **yes**, in the simulation | investigate the worst queue above a threshold |
| Rooms he has never visited (new construction) | **yes**, once he records his own visits | visit new rooms soon after they open |
| Vacant units awaiting a tenant; cut-off units that will lose tenants | **yes** (`move_in_time`, `unreachable_rooms`) | look at a vacant unit; for a cut-off unit, go to the nearest reachable point and say why |
| Busy cafés (shared spots in use) | **yes** | a short look in on a crowded café |
| Coverage (floors and rooms not inspected recently) | **yes**, from his own visit record | rounds over reachable floors, oldest first |
| Offices, apartments and cafés to inspect | **yes** | inspection destinations |
| Tenants and workers to talk to | **yes** (people in their rooms) | short conversations (M2) |
| Cleanliness, maintenance, security, satisfaction | **no** | future stage M4, once those systems exist; **never invented** |
| Maintenance or security staff | **no** | M4 |
| Several towers and walkways | **no** (later roadmap; early plot expansion is a first step) | M5 |
| A dedicated manager's office room | **no** | M3 (new room type; its look needs Shano's approval) |

## 3. Stages
### M1: a manager's day on today's systems (proposed next, after PKG2)
**A deterministic task scheduler for the founder only.** Each task is a destination, a dwell time
and a reason shown in plain language.

- **Tasks:**

  | Task | What he does | Rules |
  |---|---|---|
  | Office duties | works at his desk | He arrives there first, comes back between tasks, and does a final stint before leaving. **Desk:** a fixed spot in one reachable office, the lowest-id office he can reach; it stays his until it is demolished or cut off. With no reachable office he works from the main lobby ("no office yet: working from the lobby"). |
  | Inspection round | visits rooms on reachable floors | Oldest-visited first; never the same room twice in a row; skips rooms he can't reach. |
  | Investigate | goes to a real problem | Triggers: a lift queue over the threshold (he goes to that landing), a new room, a vacant or cut-off unit, a crowded café. Each has a cooldown so he doesn't oscillate between targets. |
  | Café break | a short break in a reachable café | **Bounded:** at most two a day, about 45 minutes in total, one of them around lunch. No café means no break, and that's not an error. |
  | Travel | walking, waiting, riding, on stairs | Uses the existing movement states; he queues and rides like everyone else. |

- **Choosing the next task:**
  - It's a scored, deterministic choice: urgency of real problems, then time since last visit,
    then distance.
  - Ties are broken by the existing per-day hashes, so there's no random-number state to save.
  - Decisions happen only at task boundaries, scanning a bounded number of candidates.
- **Re-planning:** if a destination is demolished, changed or becomes unreachable mid-trip, he drops
  that task (with a cooldown on the target) and picks the next. He never loops on an unreachable
  room and is never stranded.
- **Arrival rule:** he comes in whenever a lobby is reachable, not only when a café is, so he can
  work in a tower without a café.
- **Inspector** (the existing person panel): his activity, destination and reason, e.g.
  "Investigating a lift queue · Lift A, floor 3 · 14 people waiting", or "Café break (2 of 2
  today)". Find and the read-only name are unchanged.
- **Saves:**
  - **format 13**, written only once he has task state: the current task, its target, the
    dwell end, the reason, a bounded visit record, the breaks used, and cooldowns;
  - older saves load unchanged, and he simply starts a fresh task at his next decision;
  - restore validates all of it;
  - the first format 13 save keeps the usual verified `pre-13` copy.
- **Scope limits:**
  - ordinary people's behaviour is unchanged, and so is the transport;
  - he is not counted in population, business or waiting figures (as today);
  - with MakeHuman sprites he uses only the approved walk and the held standing frame. No new
    animation, retarget or likeness work, and no switch to Classic as a stand-in.

**M1 acceptance tests (tests first):**
1. **An ordinary day** (offices, flats, cafés, two shafts):
   - he arrives, goes to the office first, and makes inspection rounds over distinct reachable floors;
   - he takes at most 2 breaks, ≤ 45 minutes in total, and spends ≤ 20% of his day in cafés (today ≈ 95%);
   - he returns to the office between rounds and leaves at the end of the day;
   - no destination twice in a row.
2. **A real rush queue** (the b3-rush tower): a landing queue over the threshold makes him
   investigate that landing within a set time, and the inspector reason names the shaft and floor.
3. **New construction:** a room built during the day becomes one of his next visits.
4. **Fallbacks:**
   - no office: he works from the lobby;
   - no café: no breaks;
   - neither: he still comes in when a lobby is reachable.
5. **Disruption:** a target demolished or cut off mid-trip makes him re-plan without stranding or
   looping; his desk office demolished moves him to another office.
6. **Save/reload** mid-trip, mid-task and mid-break: running on matches running without the
   reload, tick for tick (state hash after several hours). Find still finds him, and he is never
   duplicated.
7. **Determinism:** two runs give identical days; different days give different valid rounds.
8. **No regressions:** tenant and transport figures unchanged apart from his own single lift
   use (b3-rush at 660 and 948 people, measured); the simulation cost per tick within noise.
9. **Evidence:** Classic-only QA clips of a day at 10× and inspector stills on the wip branch. A
   private owner beta for Shano to judge how it feels.

### M2: interactions
- Short conversations with workers at their desks or residents at home: he stands near them, and
  both inspectors say so ("Talking with Sam").
- The other person's schedule is unchanged. If they leave, the conversation ends.
- Visits to newly let units to "welcome" the tenant.
- Shown with the held standing frame only, until talking animation is separately approved (B4 gate).

### M3: a Management Office room
A buildable room type that becomes his base, with its own original art and economy. Its look and
price need Shano's approval. Until then, M1's desk in an ordinary office is used.

### M4: maintenance, cleanliness, security and satisfaction
Each becomes a source of manager tasks only when that system exists in the simulation and has
been approved on the roadmap. Nothing is simulated or shown for them before that.

### M5: several towers
Cross-tower inspection rounds over real walkways, plus handling of disconnected towers, once
multi-tower building exists.

## 4. Placement in the roadmap (recommendation)
1. **PKG2** import (in progress; approved).
2. **M1**, after its scope is approved here. It is self-contained (founder only, new save fields)
   and adds no risk to the package work.
3. **PKG3, PKG4**, then the first packaged private beta `0.2.0~beta1`. It would include M1, so
   Shano can judge the manager day in his own tower.
4. **Early plot expansion** under its own gate. M2 can follow it or run alongside.
5. **M3–M5** when their dependencies exist.

The alternative is to keep early plot expansion before M1. That delays the manager day to a
later beta.

**Approved 8169883813:** M1 scope and placement accepted, and M1 goes into the first packaged
private beta. Staggered office-worker lunches are planned separately in
[OFFICE-LUNCH-PROPOSAL.md](OFFICE-LUNCH-PROPOSAL.md). They reuse M1's outing record, keyed by
person, but do not widen M1.

## 5. Review gate
- M1 starts only after this scope is approved.
- At the M1 gate: the acceptance results above, the before/after café share, the cost
  measurements, the format 13 round-trip and tamper results, and Classic-only evidence.
- M2–M5 each come back with their own scope.
