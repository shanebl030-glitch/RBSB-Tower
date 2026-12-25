# Room life: investigation and proposal (request 8077856611)

Status: **investigation and proposal only**. Nothing here is implemented. Recorded as an approved
improvement on Shano's request, to be scheduled through review. It does not interrupt SU2b.

Created By Shane BlackbuRn

## 1. The request
- Residents, office staff and café staff should show believable daily activity:
  - residents sleep in their beds at night, with varied bedtimes, and do things at home;
  - office staff move about at their desks.
- It must be deterministic from simulation time, smooth at 1×, 3× and 10×, and survive save and
  reload.
- It must stay cheap, with level of detail (Shano's Alienware runs hot).
- Lighting should reflect the activity.

## 2. What exists today (read from the code at 2b7d9d8)

| Layer | What it does | Where |
|---|---|---|
| Daily schedule (simulation) | Deterministic arrival and leaving times per person and day:<br>- workers arrive 07:30–09:00 and leave 17:00–18:30;<br>- residents leave 07:00–09:00, and stay home one day in three;<br>- residents return 17:30–20:00;<br>- visitors come 10:00–20:00 for 20–40 min. | `src/core/sim/tower_sim.gd` `_next_arrival`, `_next_leave` (`hash3(pid, day, salt)`) |
| In-room place | Each worker or resident owns one spot, and café guests take the lowest free seat. A person has only `spot` and `room_since`; there is **no in-room activity state**. | `room_spots.gd`, `person.gd`, `tower_sim.gd own_spot` |
| Spot positions | Office: a desk chair. Apartment: spots 0 and 1 on the sofa, spot 2 and up standing in the kitchen. Café: seats, then standing places. | `room_art.gd spot_place` |
| Drawing in rooms | The figure walks from the door to its spot after arriving and sits down over 1 s. It walks out before leaving. Otherwise it is **static**: sitting or standing, with no idle motion. | `sim_layer.gd room_view`, `people_art.gd draw_person` |
| Sleep (lighting only) | P3.2 already gives each resident a deterministic bedtime and wake time per day (`bedtime`, `wake_time`, `asleep`). It is used only to darken a flat when everyone there is asleep. | `src/presentation/room_lighting.gd` |
| Bed | Drawn in the bedroom of every flat; nobody uses it. | `room_art.gd _apartment` |
| Speed and LOD | Figures are positioned from `sim.now()` plus a frame `alpha`, so motion is continuous at any speed. In-room figures are drawn from `FAR_ZOOM` (0.22) up and replaced by "N inside" badges below `DETAIL_ZOOM` (0.55). The layer redraws each frame while the simulation runs. | `sim_layer.gd` |

### Missing schedule or frozen visual?
**A missing activity schedule, not a frozen visual.**
- The animation that exists (walking in, sitting down, walking out) runs correctly and smoothly
  from simulation time at every speed.
- What is missing is any decision about *what someone does while in the room*.
- One visible inconsistency follows: at night a flat goes dark because its residents are
  "asleep" by the lighting model, while their figures still sit upright on the sofa in the dark.
  The sleep schedule exists in the presentation layer but the pose never reads it.
- Office staff are seated at the same desk all day. Café guests sit until they leave.
- There are no café staff people at all. The café is staffed only in its art; café hours are
  planned for P3.4.

## 3. Proposal: one scoped slice, "RL1"
Principle: **activity is a pure function of (person id, day, time of day, room type, spot)**,
computed in presentation. Like `RoomLighting.asleep` today, it adds **no simulation state and no
save-format change**. Reload is therefore exact by construction: the same save at the same tick
draws the same activity. Simulation results (arrivals, lifts, money) cannot change, and a
neutrality test proves it.

**RL1 contents (residents and office staff):**
1. `RoomActivity.at(person, tick, room)` returns one of:
   - flat: `sleep`, `sofa`, `kitchen`, `table`, `tv`;
   - office: `desk`, `printer`, `chat`, `window`;
   - each with the time its current block started.

   The blocks are seeded per person and day (varied bedtimes reuse `bedtime` and `wake_time`),
   with a minimum block length of 20–40 game minutes so nobody flickers at 10×. Office staff
   leave their desk for one or two short trips a day (printer, chat), within working hours.
2. **Places:** the flat gets a bed place per resident (two in the double bed, in a fixed order)
   and a kitchen, TV and table place. The office gets a printer or water-cooler place, from the
   existing furniture positions in `room_art.gd` and `RoomLayout` for retrofitted rooms.
3. **Poses:**
   - lying in bed (a new compact pose, under the cover);
   - sitting (exists);
   - standing (exists);
   - walking between places, using the existing door-to-spot walk, timed from the block's start,
     so it is continuous at any speed and after reload.
4. **Lighting from activity:**
   - a flat's living area is lit while someone is up there;
   - its bedroom lamp is on for about 10–15 minutes around bedtime, then off;
   - the TV glows while someone watches;
   - an office stays lit while anyone is in it, as now.

   All of this derives from the same function, so light and pose always agree.
5. **LOD and cost:**
   - activity is computed only for people the in-room painter already draws: on screen, and at
     zoom ≥ `DETAIL_ZOOM`, or ≥ `FAR_ZOOM` for the coarse pose;
   - it costs a few integer hashes per drawn person per frame and no per-tick simulation work;
   - below `DETAIL_ZOOM` the badges stay, with no poses;
   - at 10× only block changes matter, and walks between places are capped in length;
   - the existing frame cap and quality settings apply;
   - the benchmark scene gets an "occupied at night" variant so CPU and GPU cost is measured
     before and after on the same hardware, the owner's Alienware included when available.

**Tests:**
- determinism: the same tick gives the same activity across a save and reload, through the codec;
- distribution: everyone's bedtime falls within the window, the spread is real, and nobody is in
  two places;
- no flicker: no block shorter than its minimum at any speed, with sampled 1×, 3× and 10×
  sequences continuous in position;
- neutrality: simulation snapshots are identical with and without the painter;
- LOD: no activity is evaluated off screen or below the zoom limit;
- lighting and pose agree for every flat at every sampled tick.

**Evidence:**
- real captures of the same flat block at 22:00, 01:00 and 07:30;
- an office at 10:00 and 15:00;
- a short 10× clip;
- benchmark numbers before and after on CI (software), with GPU numbers on Shano's hardware
  marked as such.

## 4. Roadmap placement (proposed)
- **After SU2b review**, and alongside or after the shaft floor numbering (approved for the next
  beta), as its own reviewed slice. It touches only presentation: `sim_layer`, `people_art`,
  `room_art`, `room_lighting`, and a new `room_activity`.
- **Café staff (RL2) waits for P3.4 café hours**, which already plans opening times. Adding staff
  people before then would mean inventing a schedule twice.
- Neither slice changes the save format, so neither depends on the updater stages.

## 5. Compromises and open choices for Shano
1. **Presentation-only activity (recommended).** Cheap, needs no save change, and reload is
   exact by construction. The cost is that activity cannot affect the economy; for example, a
   resident asleep cannot be "disturbed".
   - The alternative is simulation-side activity states, saved in format 10. They would allow
     gameplay effects later, but they cost a save migration, tick work for every person, and
     more updater/migration testing.
   - Recommendation: presentation now. Promote to simulation only if a gameplay feature needs it.
2. **Bed places:** a flat's bed holds two. A third resident sleeps on the sofa bed, as the studio
   layout already does.
3. **Office motion stays modest:** one or two short trips a day per person. Constant wandering
   would cost more and look busy at 10×.
4. **Café staff (RL2) only with P3.4.**
