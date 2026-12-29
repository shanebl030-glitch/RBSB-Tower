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
### M1: a manager's day on today's systems (approved 8169883813; accepted 8174395992)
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

#### M1 implementation decisions (made while building; for review at the M1 gate)
Choices the approved scope left open, fixed here before the tests were written.

- **The outing record** (`Outing`, `src/core/sim/outing.gd`) is keyed by person and doesn't
  depend on person kind, so L1 can reuse it. It holds:
  - the task (office, round, investigate, break);
  - the target room and an optional point inside it (`goal_x`, used for a lift landing);
  - the dwell end;
  - a reason code with up to three numbers (for example shaft, floor and queue length), turned
    into text only by the inspector. No free text is saved.

  Only the founder has one in M1.
- **Where he stands:** in a café he takes a guest spot, as today. In any other room (his desk
  office, the lobby, a room on a round, the room holding a lift landing) he holds **no spot**.
  He is drawn standing at his point with the held standing frame, so tenants' desks and homes
  are never taken. Restore accepts that only for the founder.
- **His desk** is the lowest-id office reachable from a lobby. It's re-checked at every decision,
  and replaced only when demolished or cut off. With no reachable office he works from the main
  lobby (the lowest-id lobby): "No office yet: working from the lobby".
- **Rounds** visit offices, flats and cafés on reachable floors. Lobbies, stairs and shafts aren't
  rooms to inspect. A room never visited counts as the oldest (so a newly built room comes up
  next), and never the same room as the previous round. Ties are broken by a per-day hash. At
  most 4 candidates are route-checked per decision. An unreachable one gets a 1-hour cooldown.
- **Investigations**, in this order of urgency:

  | Signal | Trigger | Cooldown |
  |---|---|---|
  | Lift queue | 10 or more waiting at one landing | 2 h on that landing |
  | Cut-off unit | a let unit cut off | 4 h on that unit |
  | Vacant unit | a reachable unit not let | 4 h on that unit |
  | Crowded café | all 8 seats taken | 3 h on that café |

  The queue signal is also checked every 5 game minutes while he works at his desk, and ends
  that desk stint early. It's the only interruption. Everything else waits for a task boundary.
- **Pattern and dwell** (all hashed per day):
  - office 30–60 min, and he returns to the office between other tasks;
  - round 6–10 min;
  - investigation 10–15 min;
  - breaks: a lunch break of 25 min, offered from 12:00 to 13:30, and possibly an afternoon break
    of 20 min after 15:00; at most 2 a day and 45 min in total;
  - from 16:15 only office work, ending at his leave time (about 17:00).
- **Disruption:** if his target is demolished or cut off while he travels or stands there, he
  re-plans from where he is: the target gets a cooldown and he picks the next task. If he can't
  reach anything from where he stands, he leaves the building as anyone stranded does, and comes
  back the next day.
- **Arrival:** about 09:00, whenever a lobby is reachable, going to his desk (or the lobby) first.
  The absence reason now names a missing lobby rather than a missing café.
- **Format 13:** written from his first task on, for good, like formats 11 and 12. It carries
  everything format 12 does (zoning included) plus `outings` and `founder_day` (desk, day,
  breaks, the last target, a bounded visit record of at most 256 rooms, and cooldowns). The first
  format 13 save of a slot keeps a verified `pre-13` copy. When an older save is loaded with him
  inside, he makes a fresh decision a minute after loading.
- **Signals for tests and the inspector:** `founder_decided(task, room, reason)`. It's a signal
  only, never saved.
- **Replaced F1 tests:** the café-all-day expectations (in a café at 10:00, rotating between
  cafés, going home when his café is demolished, absent without a café, "a founder in a lobby is
  forged") change by this approval. Each is replaced by its M1 counterpart in the same file, and
  identity, no-duplicate, economy-neutral and travel-not-counted tests are kept as they are.

#### M1 as built: differences from the decisions above (for the M1 gate)
Found while making the tests pass; each is small and reversible.

- **Rounds visit offices and flats only.** Cafés are covered by his breaks and the crowded-café
  signal. Including them in rounds pushed his café time towards the 20% limit.
- **Rounds spread over the floors.** Among rooms visited equally long ago, the floor he has been
  to least today comes first (then the day's hash). With hash ties alone, an ordinary day's three
  or four rounds could land on two floors.
- **No cut-off signal.** A unit is cut off exactly when no route from a lobby reaches it, so he
  could never get there either. The room inspector already reports it. The reason code stays
  reserved in the save format.
- **Vacant units** count only when a move-in is planned (the game plans one only for a unit that
  can be reached).
- **Order of urgency at each desk decision:** lift queue, lunch break (in its window), a vacant
  unit (one built before today), a crowded café, a room built today (the "new construction"
  signal), an afternoon break, then rounds. At most 4 of these are route-checked.
- **One investigation of a kind per 2 hours** (vacant, crowded café), on top of the
  per-target cooldowns, so a tower with many vacant units doesn't turn his day into a vacancy
  tour.
- **Standing in a room that is demolished** leaves him no floor to stand on: he is stranded, goes
  home for the day and returns the next morning. That is the recorded disruption rule. When his
  desk is demolished while he is elsewhere, he takes another office as his desk at his next
  decision. Acceptance test 5 is split into these two cases.
- **"Inside now"** (the room inspector and the zoomed-out room badges) counts him when he stands
  in an office, flat or lobby without a spot. He is inside, even though he takes nobody's place.
- **The decision signal** also carries the reason's numbers:
  `founder_decided(task, room, reason, detail)`.
- **Inspector:** "Task", "At" or "Heading for", "Why" and "Until about hh:mm". While he travels,
  the existing "Now: Walking / In a lift" line remains.
- **Existing tests changed by this slice** (each is listed in the M1 report with its reason):
  - format assertions that meant "the zoning format" now name `SaveCodec.ZONING_VERSION` (12),
    and "the newest format" is 13;
  - tests that keep him away with the never-saved `founder_visits` hook set it on the loaded copy
    too;
  - tests whose towers had no café now see him come in, so they count staff (not everyone)
    or name the founder's exclusion where the game already excludes him;
  - the founder-sprite test counts his walking frames, not lift rides (riders are drawn by the
    car painter for everyone);
  - room spot checks follow the "no spot outside cafés" rule.

#### M1 acceptance (Shano "Approved", recorded by James 8174395992)
Accepted on 767/767 tests and CI, including format 13 and the differences above. Noted: ordinary
riders' average waits rise by 3.8% at 660 people and 1.2% at 948. Still open, to be tested before
the packaged beta is accepted:
- **Demolition of the room he stands in:** explain clearly that taking him out of a room
  that no longer exists (and sending him home) is an unavoidable fallback, not ordinary
  movement. Show that he is never left stranded for good and never duplicated (he comes back
  the next morning, once, and can be found).
- Performance on Shano's hardware.
- The private MakeHuman visuals when he stands, rides and works (no new likeness or animation
  approval is implied).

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
