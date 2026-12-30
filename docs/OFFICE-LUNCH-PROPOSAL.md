# Staggered office-worker lunch breaks: staged proposal

Owner request recorded by James in PR #3 (8169861858) and approved as a gameplay requirement in
8169883813. This is the plan for review: scope, stages, how it reuses M1, acceptance tests and
the review gate. Exact times and durations are tunable recommendations, not fixed owner values.

## 1. What happens today
- Office workers make two trips a day: they arrive (07:30, spread over 90 minutes) and go home
  (17:00, spread over 90 minutes). Between those they stay at their desks.
- The midday café crowd in earlier clips is **visitors**: each café plans `guests_per_day` (40)
  visitors spread from 10:00 to 20:00.
- Café takings are booked at midnight as `revenue_per_guest` ($30) for each guest served.
- No limit is enforced on how many people can be in a café at once: guests take the 8 seats, then
  unlimited standing places. "Full" therefore needs a definition (§3.3).

## 2. What the player will see
Around midday, office workers leave their desks a few at a time:
- Each walks, queues and rides the real stairs and lifts to a reachable café, eats, and comes back
  to the same desk. Desks empty and refill gradually; there is no single rush.
- The inspector shows what each worker is doing and where, for example "Lunch · Café 2, floor 4
  · back about 13:05", "Going to lunch · Café 2" or "Lunch at the desk · no café can be reached".
- A lunch is distinct from going home for the day: workers never leave the building at lunch,
  and the 17:00 departure is unchanged.

## 3. Design
### 3.1 Deterministic staggered schedule
- **Lunch window:** each worker gets a start time from a per-day, per-person hash. No random-number
  state is saved, the same as arrivals today.
  - Recommended window: 11:30 to 14:00, roughly bell-shaped around 12:30, using the sum of two
    hashes rather than a flat spread.
  - Recommended length: 30 to 60 game minutes at the café, also hashed. Travel time is extra and
    is real: it's whatever the trip takes.
- **No synchronised start:** within one office, starts are offset from each other, so a full office
  never leaves in the same minute. The test measures the busiest-minute share (§5).
- **Late arrivals:** a worker who arrived after their slot, or is still travelling in, takes a later
  slot within the window, or skips lunch if the window has passed.
- **Return deadline:** the café stay is shortened so the worker is back at their desk by about 14:30.
  It never runs into the 17:00 departure.

### 3.2 Choosing a café (congestion-aware, bounded)
- The candidate cafés are those reachable from the worker's office, scanned in a bounded,
  deterministic order.
- Score: estimated travel (the existing `LiftEstimate` and route cost), then expected crowding at
  the planned arrival time. Ties are broken by the hash.
- Crowding counts the guests already present and booked to arrive (lunch workers plus visitors
  inside), so one café isn't overloaded while another nearby sits empty.

### 3.3 "Full" and fallbacks
- **Full** (recommended): a café is full when its 8 seats plus 8 standing places, 16 at once, are
  all taken or booked. The number is one tunable value in `game_rules.json`. **Decision for
  review:** should this limit also apply to visitors? Recommendation: apply it to lunch workers
  only in L1, so visitor behaviour and income stay unchanged and can be compared.
- **A full café on arrival:** the worker re-chooses a reachable café with room (one re-choice at
  most). If none has room, they go back and eat at their desk.
- **No reachable café, or it's demolished or cut off mid-trip:** the worker re-plans, without being
  stranded or looping, and eats at the desk. The inspector gives the reason. Having no café is
  normal, not an error.
- **The office is demolished or cut off while they're out:** the same rule as today's displaced
  workers, applied from wherever they are.

### 3.4 Economy (decision for review)
Under today's rule, every guest served pays `revenue_per_guest`. A worker really visiting and
eating is a real guest, so **recommendation A** is that lunch guests count as served guests and
pay the same $30. This raises café income in towers with offices.

**Alternative B** keeps income neutral: lunch guests use up the café's existing daily
`guests_per_day` allowance, and the visitor plan shrinks to match.

Under either option, the Finances window shows lunch guests and visitors on separate lines, so
nothing is hidden. No purchase is invented: income comes only from guests who actually arrived
and were served.

### 3.5 Reuse of M1 (without expanding the approved M1 slice)
M1 builds a deterministic **outing** for the founder: a list of stops (destination, dwell, reason),
re-planned when a stop becomes unreachable, stored in format 13.

- **Shared:** a lunch is an outing with one stop and a return to the desk. If M1's format-13 outing
  record is keyed by person and doesn't depend on person kind, L1 needs **no new save format**.
  That design choice costs M1 nothing and adds no behaviour, so I'll take it when building M1.
- **Not shared:** in M1, only the founder makes outings. Worker scheduling, café choice, capacity
  and economy all belong to L1.
- **Hence the order:** L1 starts after M1 lands, so it builds on tested outing and re-plan code
  rather than a second copy.

### 3.6 Saves
- Mid-trip and mid-lunch state goes into the shared outing record (format 13), plus the café
  booking needed to rebuild crowding.
- Restore validates every field (person, café, desk and times in range; bookings consistent with
  people).
- If L1 does need its own fields after all, it gets format 14 with the usual verified `pre-14` copy
  and an old-save load test.

### 3.7 Inspector
The existing person panel shows the activity, destination and reason, plus an estimate of when the
worker will be back. Office inspectors may add a line such as "8 of 12 at their desks · 4 at
lunch".

### 3.8 Performance
- Lunch adds about two trips per worker per day: roughly double the midday transport load.
- Decisions happen only at trip boundaries and look at a bounded set of cafés.
- Costs are measured at 660 and 948 people (b3-rush) before and after.

## 4. Stages
| Stage | Content |
|---|---|
| **L1a** (tests first) | Schedule, café choice, capacity, fallbacks and save/restore in the simulation core. Headless acceptance tests, below. |
| **L1b** | Inspector lines, the Finances split, the `game_rules.json` tunables, Help text. |
| **L1c** | Evidence: lunch distribution and queue comparisons (before/after, 660 and 948 people), Classic-only clips and stills, the full suite, CI, review report. |
| **L2** (later, separate approval) | Other break places, such as a break room, once such rooms exist. Visitors also obeying café capacity. |

Graphics: the MakeHuman sprites use only the approved walk and the held standing frame. Any
eating or sitting animation goes through the existing B4 MakeHuman acceptance gate. Evidence is
Classic-only until then.

## 5. Acceptance tests (L1a, headless, tests first)
1. **Distributed lunch:** on an ordinary office tower:
   - every worker who is in and has a reachable café takes exactly one lunch within the window;
   - departures are spread out: no single minute holds more than a set share (proposed 5%) of
     the day's lunch departures, and the same holds for arrivals back;
   - desks occupied over 11:00–15:00 vary smoothly and return to full.
2. **Return to work:** every lunch ends with the worker back at the same desk before the return
   deadline. Nobody leaves the building at lunch. The 17:00 departures are unchanged.
3. **No stranded workers:** after the window closes, no worker is in a lunch state, in transit
   for lunch, or waiting at a landing because of lunch.
4. **No scheduler-caused rush:** the peak landing queue in the lunch window stays below a
   bound, measured against the morning arrival peak in the same tower.
5. **Café balance:** with two reachable cafés, neither exceeds capacity, and the split follows
   travel and crowding (the nearer café is busier, the farther one not empty when the nearer is
   full).
6. **Fallbacks:**
   - one full café sends a worker to the second;
   - all cafés full means lunch at the desk;
   - no café means lunch at the desk;
   - a café demolished or cut off mid-trip means re-plan and lunch at the desk;
   - an office cut off at lunch follows today's displaced-worker rule;
   - none of these strands or loops anyone.
7. **Save/reload:** at 11:55 (some on their way), 12:30 (some eating, some queuing) and
   13:20 (some returning):
   - reload-and-continue matches no reload, tick for tick (state hash after several hours);
   - names are kept, and Find still finds each named person exactly once.
8. **Determinism:** two runs give identical lunches; different days give different valid
   lunches.
9. **Economy:** income from lunch guests equals guests served × `revenue_per_guest` under option
   A, or stays within the daily allowance under option B. Visitor figures are unchanged (A) or
   reduced by exactly the lunch guests (B).
10. **No regressions:** b3-rush at 660 and 948 people: tenant figures unchanged, transport
    figures measured before and after, simulation cost per tick reported. Full suite green.

## 6. Placement and review gate
**Order, keeping the approved installer work on schedule:**
1. The PKG2 `.bak` import enhancement (approved 8169883813).
2. M1.
3. PKG3.
4. **L1.**
5. PKG4.
6. `0.2.0~beta1`.

L1 goes into the first private beta only if it has passed its own gate by then. Otherwise it goes
into the next beta: PKG3/PKG4 and the beta are not held back for it.

**Gate:**
- L1a starts after this plan is reviewed, with James's or Shano's choices on §3.3 (capacity for
  lunch workers only) and §3.4 (economy A or B). Without an answer, I'll build the recommended
  choices behind the single tunable values, so either can be changed.
- At the L1 gate: acceptance results 1–10, lunch-distribution histograms and queue comparisons,
  Classic-only clips, the format round-trip and tamper results, and the cost measurements.


## 7. Decisions (Shano "Approved", recorded by James 8174395992)
- **Capacity (§3.3):** a café takes at most **16 lunch workers at once** at first. Visitors are
  unchanged for the first comparison. Both limits are tunable values. The L1 report also shows
  overall crowding (lunch workers and visitors together), not only the lunch-worker count.
- **Economy (§3.4): option A.** Each real, served lunch guest pays the existing $30 once per served
  visit, under the existing economy rules, with no double counting. Finances shows visitor and
  lunch takings on separate lines.
- **Gate:** L1 follows its own implementation and review gate. The installer (PKG3/PKG4) and the
  first private beta are not delayed for L1.

## 8. Implementation notes (L1a/L1b, for review)
Decisions taken while building, each reversible and tunable in `src/core/sim/lunch.gd`:
- **Workers keep their office.** `room_id` stays the office; a `Lunch` record holds the café and
  `TowerSim.place_of()` says where a worker actually is (the café while going or eating). Drawing,
  spots, lighting, inspectors and save validation all read `place_of`.
- **Jammed lifts (`TOO_BUSY`, found during regression testing).** On the B3 rush tower (~660 people
  on one shaft) lunch trips queued for hours and lunches were still under way at 18:30. Now a café
  more than `MAX_TRIP` = 15 min away by the live route estimate is passed over, and anyone still
  waiting for the lift on their own floor `MAX_WAIT` = 10 min after setting off gives up and lunches
  at the desk. Every lunch on that tower is now over by 16:00. **Known limitation:** the B3 live
  wait estimate under-reads a saturated shaft whose cars arrive full from the ground floor
  (estimates 7–14 min against actual trips of 15–140 min measured), so many still set off and then
  give up; the afternoon lift queue on that tower stays longer than with no lunches (181 waiting at
  16:00 against 82). Proposed follow-up (B3, separate approval): let the estimate see full cars.
  **Update (B3.4, approved 8209922145):** the café choice now uses an estimate that sees full cars
  (docs/B3-TRANSPORT-PROPOSAL.md section 9). On the one-shaft rush tower lunch set-offs fell from
  184 to 149 and the people waiting for the lift at 16:00 from 192 to 163; on the two-shaft tower,
  those who set off and then gave up fell from 280 to 240. (The 181/82 figures above predate the
  L1 tuning; 192 is the same measure on the same tower just before B3.4.)
- **Deciding ahead (`DECIDE_LEAD` = 3 min).** A worker going to a café decides 3 minutes before
  leaving the desk (the café's place is held), so the painter, told by `TowerSim.stays_at_wake()`
  which wake-ups are departures, walks them to the door smoothly; a desk lunch or its end never
  starts a walk-out. 3 min covers crossing the widest room (12 bays) with margin (tested).
- **Café inspector:** "Visitors now: N · Today: N" and "Lunch: N of 16 · Today: N", one line each,
  so the inspector keeps its height and the Demolish button stays in view at 1024×720; the café's
  takings are in Finances (visitor and lunch lines).
- **Drawing continuity (found by the natural-morning continuity test).** Someone who gives up on
  a lift queue walks from the place they were drawn in the queue instead of jumping to the landing
  (presentation memory in `SimLayer`, nothing saved; at high speed, when they may already have
  ridden elsewhere, there is no walk-out). Separately, a latent M1 case surfaced by the busier
  lunchtime lifts: the founder looking into a queue arrives the moment he steps off the car, and is
  now drawn stepping out of his slot like everyone else instead of appearing at the landing.
- **Save format 16** (`SaveCodec.LUNCH_VERSION`): `sim.lunches` = {day, done, active}, `book.lunch_visits`,
  and `lunch_guests`/`lunch_income` in each day report; a pre-16 file is given an empty record and
  zeros and is refused if it holds any of them.

Created By Shane BlackbuRn

## 9. L1 tuning (approved by Shano via James, 8209922145)

- **Set-offs spread evenly over 11:30-13:30.** The first L1 drew each worker's slot as the mean
  of two hashes over 11:30-13:30: a bell that sent most staff out within about 40 minutes of
  12:30. On the 144-worker QA tower that meant set-offs 11:50-13:10 and **115 of 144 (80%) away
  at once** at 12:50. The window itself was already 11:30-13:30; it is the shape that changed:
  one hash per person and day now spreads slots evenly over it.
- **Measured, same tower and seed:** set-offs 11:30-13:30, returns 12:15-14:30, **peak 74 of 144
  (51%) away** at 12:55; still 144 café lunches, 0 at the desk, every lunch over by 14:30.
  (`l1-lunch` QA scenario.)
- Unchanged and confirmed: the 15-minute trip and 10-minute queue thresholds, the 3-minute
  advance decision, café takings in Finances, back at the desk by 14:30.
- **Saves:** a worker's wake-up time is saved, so a game saved mid-morning by an earlier build
  finishes that day's lunches on its stored times and uses the even spread from the next day.
  Nobody lunches twice or misses lunch (the "lunched today" set is saved too).
- **Drawing:** the new timing surfaced a queue jump the first L1 never hit in the continuity
  test: when someone left a queue without boarding (giving up on a lunch, rerouting at the
  landing), everyone behind moved up a whole place (11 px) in one frame. They now walk up to
  their new places (`SimLayer._queue_shift`); `test_u4_queues` covers it.
