# M1-T (a roaming manager) and M3 (Shano's own office): proposal for review

Requests: James 8176057676 (too much time at one office), 8176090097 (dedicated Manager's Office) and
8176131536 (Shano approves M3 for the next update, delivered as an installable `.deb`). Nothing
here changes prices, art, the B4 animation gate or the release rules. The decisions marked
**for Shano** need his approval before they are final.

**Owner decision (Shano, 2026-12-29, "Approve as proposed"):**
- the Manager's Office footprint (6 bays, floors 1–29) and economy ($60,000 to build, $200 a day
  upkeep, no rent) are approved;
- beta1 is a manually installed private `.deb`, with PKG3 moving to beta2.

Still open: the look (preview to come; the gold logo shown both ways for Shano to choose), and
James's review of M1-T.

Created By Shane BlackbuRn

## 1. Measured: where his day goes today (M1 as accepted, commit `028e157`)
Tool: `tools/m1_day_audit.gd`. It samples the founder every game second for three days on the
b3-rush towers (synthetic, deterministic, no real save) and splits his time:
- **desk:** in his office outing;
- **round** and **investigate:** inside the target room, after arriving. Walking past a room is
  never counted;
- **café:** in a break outing;
- **travel:** walking, waiting, riding or on stairs;
- **idle:** in a room with no outing (never seen).

It also counts the rooms and floors he actually reached, and his desk stints (each new desk
outing). The tower checks (`verify()`) passed every day, and there was never more than one
founder at once.

**Modest tower** (`--top=5`: G–5, offices on 1–4, two lifts, 180 people; 32 rooms he could
inspect, on 5 floors):

| Day | On site | Desk | Round | Investigate | Café | Travel | Rooms reached | Floors | Desk stints |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 09:21–17:22 | 68.8% | 5.0% | 0.0% | 9.4% | 16.8% | 3 | 3 of 5 | 6 |
| 2 | 09:13–17:20 | 71.8% | 7.9% | 0.0% | 5.1% | 15.2% | 5 | 4 of 5 | 7 |
| 3 | 09:07–17:05 | 73.2% | 6.3% | 0.0% | 5.2% | 15.3% | 4 | 4 of 5 | 6 |

**Stress tower** (`--top=20`: G–20, 660 people; 122 rooms on 20 floors):

| Day | On site | Desk | Round | Investigate | Café | Travel | Rooms reached | Floors | Desk stints |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 09:21–21:08 | 25.5% | 1.3% | 2.1% | 6.4% | 64.8% | 2 | 2 of 20 | 5 |
| 2 | 09:13–21:09 | 32.0% | 3.6% | 0.0% | 3.5% | 60.9% | 3 | 3 of 20 | 5 |
| 3 | 09:07–17:05 | 43.4% | 2.0% | 2.4% | 5.2% | 47.0% | 2 | 2 of 20 | 4 |

Speed: 36.6 µs per tick (modest) and 140.8 µs per tick (stress). These are tool timings on this
machine, not owner hardware.

**What this shows:**
- Shano's observation is right, and it is how M1 is designed, not a bug. He considers anything
  other than his desk **only while at his desk** (`FounderDay.decide`, `at_desk`). Every outing
  is a single stop followed by a return to the desk, and each desk stint lasts 30–60 minutes
  (`OFFICE_MIN` 1800 + `OFFICE_SPREAD` 1800). So in the modest tower about 70% of his day is at
  the desk and only 5–8% is spent inspecting: 3–5 of 32 rooms a day.
- In the stress tower the time goes on travel instead. Each single-stop round trip crosses the
  busy lifts twice. On days 1 and 2 he leaves at about 17:00 but reaches the street only at
  about 21:08, because he is stuck in the evening rush. He reaches 2–3 of 20 floors.
- The desk is always the **lowest-id reachable office**, which in practice is usually Floor 1,
  Office 1. That matches what Shano saw.

## 2. M1-T: proposed tuning (a small M1 follow-up, with its own review gate)
The goal is a proactive, roaming manager. The all-day café is not to be swapped for an all-day
desk, and there is to be no aimless movement.

1. **Office blocks at fixed points.** A morning admin block on arrival (30–45 min), a short
   midday block after lunch (15–25 min), and the existing final stint from 16:15. Between them,
   short desk checks of 10–20 min replace the 30–60 min stints.
2. **Circuits instead of single stops.** After a desk block he sets out on a circuit of **3–5
   stops** and goes from stop to stop without returning to the desk. The next stop is chosen
   from where he is now:
   - real issues first: a lift queue at or above the alert level, a vacant or cut-off unit, a
     crowded café, a room new today. All existing cooldowns still apply;
   - then coverage: the rooms he visited longest ago;
   - ties go to the nearest floor, measured as floor distance from where he stands, so one
     circuit stays on a few neighbouring floors and avoids crossing the lifts repeatedly;
   - a stop he can't route to is cooled down and skipped, as now. If no stop can be reached, the
     circuit ends and he goes back to the desk.
3. **Transport sense.** He skips a stop whose shaft queue is over the alert level, unless that
   queue is the reason for the stop. Circuits do not start in the last 30 minutes before he
   leaves, so the evening rush doesn't keep him until 21:00. *Inferred:* this should remove most
   of the late departures. It will be measured.
4. **Unchanged:** at most two breaks and 45 minutes in total; arrival times; one founder, never
   teleported or duplicated; the inspector's honest reasons; deterministic behaviour.
5. **Honest counting.** A stop counts only after he arrives and starts its dwell. Passing a room
   never counts.

**Targets, to be measured before and after on both towers over 3+ days:**
- desk 30–45% of his time on site (owner decision 8211901247: judged time-weighted over at least
  three days, with every day at least 25% and at most 45%; see §2.2);
- field (round and investigate) 25–40%, where reachable work exists;
- in the modest tower, at least 3 of 5 floors and at least 12 distinct rooms a day;
- in the stress tower, travel below 45% and on-site time ending by about 18:00;
- simulation cost within +5% µs per tick of the current figures.

**Save format:** the circuit adds two small fields (stops left, circuit start). It shares
**format 14** with M3, with the usual migration from 13, round-trip and tamper tests.

### 2.1 M1-T as built (for James's review)
Implemented as proposed in `src/core/sim/founder_day.gd`, with one addition found while testing:
the busy-landing rule covers **every** stop on another floor (vacancies, cafés, new rooms), not
only routine rounds, unless that queue is the reason for the stop. In the one-shaft 660-person
tower he had chosen a crowded café on floor 16 from a landing with 74 waiting, and was still
travelling at 16:00. Breaks are exempt. The rule applies at the desk too.

**Measured after** (same tool, same towers, 3 days):

| Tower | Desk | Field | Café | Travel | Rooms reached | Floors | On site |
|---|---|---|---|---|---|---|---|
| Modest, before | 68.8–73.2% | 5.0–7.9% | 5.1–9.4% | 15.2–16.8% | 3–5 | 3–4 of 5 | to ~17:20 |
| **Modest, after** | **33.9–37.7%** | **27.7–30.9%** | 5.1–9.4% | 26.3–29.0% | **16–19** | **4–5 of 5** | to ~17:20 |
| Stress, before | 25.5–43.4% | 3.4–4.4% | 3.5–6.4% | 47.0–64.8% | 2–3 | 2–3 of 20 | to ~21:08 (2 days), 17:05 |
| Stress, after | 11.8–16.9% | 10.4–13.1% | 3.5–6.3% | 66.6–68.9% | 8–11 | 3–4 of 20 | to ~21:15 (3 days) |

Speed: 36.1 µs per tick (modest; 36.6 before) and 146.6 (stress; 140.8 before, +4%).

**Targets:**
- **Modest tower: all met.** Desk 30–45%, field 25–40%, at least 12 rooms, at least 3 floors.
- **Stress tower: travel and departure not met.**
  - Every day he is back at his Floor 1 desk by 16:27 for the final stint. Going down one floor
    to the street then takes until about 21:10, because 660 people leave through two shafts and
    the tower has no stairs. B3 measured staff waits of up to 14,284 s (about 4 h) in this tower;
    he queues like everyone else.
  - The circuits also add travel there. Each circuit's first stop goes to the floor he has seen
    least today, which is far up the tower and a lift trip each way.
  - Possible remedies, for review rather than taken now:
    - weight the first stop by distance as well, which costs coverage;
    - have him leave before the evening rush, which changes his hours;
    - rely on the player: more lifts, stairs, or a Manager's Office placed mid-tower (M3).
  - Narrowing the field of stops to hit the target would be tuning to the test, so I haven't.

**Tests:** `tests/unit/test_m1t_circuits.gd` (9; the ninth covers the fix below):
- circuits of 3–5 stops, with no room twice in a circuit;
- the office blocks and their lengths, and no field work from 16:15;
- the modest-tower targets over 3 days, with the old break limits;
- the busy-landing rule, as a direct probe. A mutation turning it off is caught;
- a reload mid-circuit gives the same next decisions;
- the circuit counter is checked on load (range, type, missing in 14, forged in 13), and M1
  format 13 files still load;
- the first format 14 save keeps a byte-identical `pre-14` copy of an M1 save.

**A latent M1 defect, found and fixed:**
- A cooldown that had run out was trimmed only at his next decision. After he went home, an
  evening save could therefore hold one that the loader refuses, and SaveStore's read-back check
  then refused the save. The previous save was kept, so nothing was lost.
- Expired cooldowns are no longer written (`FounderDay.to_dict`). A test written first covers it.
- The room-life save test exposed it once circuits set more cooldowns. It can affect the M1
  private builds.

Also changed in `test_m1_founder_day`: the M1 rule "back to the office between every task" is
replaced by "at most one circuit and a break". The check that format 13 is the newest now reads
14.

## 3. M3: the Manager's Office (approved in principle, 8176131536; details for Shano)

| Item | Proposal |
|---|---|
| Name | **Manager's Office** (build menu, Office category) |
| Footprint **(for Shano)** | 6 bays wide, 1 floor (an Office Suite is 8, a café 6). Floors 1–29, like offices. |
| Cost **(for Shano)** | $60,000 to build. Upkeep $200 a day. **No rent.** The real price is the rent it gives up: an Office Suite earns $3,000 a day on 8 bays. |
| Capacity | Shano only. It never counts as lettable office space, never has tenants, and never takes a share of office rent. No invented staff. |
| How many | **One** at a time. Building a second is refused with the reason ("Shano already has an office — demolish it first to move"). A later "Move office" action could relocate it, but it is not in this slice. |
| His base | When it exists and he can reach it, it is his desk: morning block, desk checks, midday block, final stint. With M1-T he still spends the day on circuits, not sitting there. |
| Fallback | Not built, unreachable or demolished: today's rule (the lowest-id reachable Office Suite, else the lobby). The next decision follows the existing demolition recovery (§4). |
| Inspectors | The room inspector: "Reserved for Shano — Manager's Office", with his current status (in the office / on rounds: 3 of 5 stops / at lunch / gone home). The founder inspector names his base, and Find lists it. |
| Look **(for Shano)** | Original art in the game's own room style, with no copied designs: a desk with chair and computer, storage shelves, a small meeting table with two chairs, a window and a name plate reading "Shano — Manager". The RBSB-Tower gold logo on the wall is an **option for Shano** to approve. Presentation only, no animation beyond what already exists (B4 gate unchanged). |
| Lighting | The same occupancy and day/night rules as other rooms: lit while he is in, dim otherwise. |

**Preview:** an original still of the room, empty and with him at the desk (Classic figure; the
MakeHuman visuals stay private), comes next. Nothing is buildable in the game until Shano
approves the footprint, price and look.

**Tests, written first:**
- building, the one-office limit and its reason, access and reachability;
- he uses it as his base, and falls back when it is unreachable;
- reassignment when it is demolished: while he is inside, on his way to it, on a circuit, or
  overnight. No stranding, no duplicate founder, no teleporting;
- naming and Find;
- no effect on office income, occupancy or tenants;
- format 14 save and reload, the 13 → 14 migration, tamper refusal, and old saves loading
  unchanged;
- the pending **M1 current-room demolition recovery** check (8174395992) is covered here as well.

### 3.1 M3 as built (for James's review)

Owner decisions: footprint and price approved as proposed (8176910414); look approved as preview
B, with the original "RBSB-TOWER" plaque (8178713835).

| Item | As built |
|---|---|
| Room | `manager_office` in `data/game_rules.json`, **last** in the catalogue so the keys of the existing tools do not change; key 7. New optional rules fields `max_per_tower` (1), `founder_base` (true) and `short_name` ("Manager": the build-strip label, so all ten tool buttons stay fully visible in the 1024 px minimum window; its hint and everything else say "Manager's Office"), all validated strictly. |
| Limit | `TowerState.check_build` refuses a second one (`LIMIT_REACHED`): "Only one Manager's Office per tower: there is already one on floor N." Redo goes through the same check; `verify_integrity` (and so every load) refuses more than one. |
| Shafts | A lift shaft may **not** pass through it (`shaft_may_pass` false): its furniture has no re-laid version. |
| His base | `FounderDay.pick_desk`: his office while it stands and can be reached from a lobby; otherwise the M1 rule. His desk outings there end at his chair (`FounderDay.manager_desk_x`, saved as the outing's goal point), so his trips start and end at the chair, not at the door. |
| Recovery | The existing M1 rules: re-planning when a target goes, a new desk at the next desk spell, and with no floor left under him (his room demolished around him) home for the day and back the next morning. Tested in all four states plus the M1 current-room check. |
| Presentation | Lit while he is in; his screen while he works at his desk. Classic: seated and typing at his chair. His own sprites (private MakeHuman build): standing at his desk, no new Classic fallback (B4 unchanged). Lettering is an original 5 x 7 block alphabet (`Paint.block_text`), because the room renderer (ArtMesh) has no text drawing. |
| Inspectors | Room: "Shano is in his office." / "...out of his office, somewhere in the tower." / "...out: he works here from about 09:00 to 17:00.", plus a line when it can't be reached. His panel: "Working in his office.", place "Manager's Office, Floor N". |
| Saves | **Format 15, not 14 as proposed:** a format 14 (M1-T) build does not know the room and would fail with "unknown room type". Format 15 is written only while his office stands, so towers without one stay readable by M1-T builds. `slot_N.pre-15-K` keeps the first upgraded slot's format 14 file. |

**Deviations from §3, for review:**
- the room inspector does not show his circuit progress ("3 of 5 stops") or lunch; it says only
  whether he is in, out in the tower, or gone home (kept to the inspector's fixed line slots);
- Find lists people, not rooms: Find Shano works as before, wherever he is;
- format 15 instead of 14 (above);
- no lift shaft through his office.

## 4. Revised sequence (for review)

| Stage | What | Gate |
|---|---|---|
| PKG2.2 | Import on Mint 21 / Ubuntu 22.04 (`028e157`) | James's review |
| M1-T | Circuits and office blocks; measured before and after | James's review of the measurements |
| M3 | Manager's Office: preview, then implementation after Shano approves | Shano: footprint, price, look. James: tests |
| beta1 | **`rbsb-tower-beta_0.2.0~beta1_amd64.deb`**, private, with checksum | Owner authorisation to deliver |
| PKG3 | In-game Updates dialog, install from file, polkit hand-off | Its own gate |
| PKG4 | Private update channel; setup steps presented for owner review first | Owner decision; nothing is created |
| L1 | Staggered lunches, at its own gate, on its own schedule | Its own gate |

**A sequencing concern, reported rather than decided:**
- The earlier plan put PKG3 and PKG4 before the first installable beta. PKG4 needs the D11
  private channel, which is approved in principle only: no repository or credentials may be
  created. Keeping that order would hold the `.deb` back indefinitely.
- **My recommendation:** beta1 is a manually installed `.deb`. Shano installs it with
  `sudo apt install ./rbsb-tower-beta_0.2.0~beta1_amd64.deb` and removes it the same way. Later
  betas upgrade over it with the same command; the package's upgrade path is already tested in
  CI. PKG3 then arrives in beta2, where "install from file" gets a real upgrade to test
  (beta1 → beta2).
- If PKG3 has to be in beta1, beta1 waits for the PKG3 gate. I'd report that delay rather than
  rush PKG3.

**Also for Shano:** a private beta1 that shows his MakeHuman likeness means the `.deb` contains
the private atlases. That `.deb` is delivered only privately (never on GitHub or CI), like the
earlier private archives. A Classic-only `.deb` is what CI builds and tests.

### 2.2 Desk-share measurement (owner decision, Shano via James 8211901247)
After the L1 lunch spread (lunches from 11:30) the café fills earlier, so on day 1 of the modest
tower he investigates the crowded café at 11:46 instead of 13:08 and his day reshuffles: desk
28.1% that day, 33.3% and 33.3% on days 2 and 3, **31.5% over the three days**. His rules are
unchanged. Decision (option 1, no behaviour retune): the 30–45% desk target is judged
time-weighted over at least three days on site, as this section always described it, and every
day must still be 25–45% at the desk; the per-day field, rooms, floors and breaks checks are
unchanged. `test_m1t_circuits.desk_share_problems` is the rule, with its own cases showing real
violations still fail (a three-day share of 28.0% or 45.6%, one day at 23.9% or 47.8%, fewer than
three days, an empty day).

