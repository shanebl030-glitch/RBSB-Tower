# Large-tower milestone: captured requirement (not approved scope)

Created By Shane BlackbuRn

Status: **requirement captured only.** This document records the owner's request (PR #3,
comment 8063111851, 25 Dec 2026) and what an implementation must satisfy. It authorises no
implementation, sets no approved limits and changes nothing in the current candidate. Agreed
order: safe-update correctness (SAFE-UPDATES-DESIGN, decisions D1–D9) and T1 load-aware transport
come first. A bounded expansion may be proposed earlier only with evidence that it is safe.

## 1. The owner's request

Shano has run out of plot. He wants:
- much deeper underground construction, for parking, services and shops;
- a substantially wider and taller tower;
- sky lobbies and transport planning, as agreed earlier (ROADMAP 0.4.0 "Big Tower": express
  lifts with transfer floors, service lifts, parking and basement services, a taller plot).

The illustrative targets are about **100+ above-ground floors**, **2–3× the current width** and
**15+ basement floors**. They are for review only, not approved limits.

## 2. Where the game is today (commit 6526a9b)

| | Now (`data/game_rules.json` → `plot`) | Illustrative target |
|---|---|---|
| Width | 64 bays | 128–192 bays |
| Above ground | 30 floors (G–29) | 100+ |
| Basement | 3 (B1–B3) | 15+ |

Room types carry their own `min_floor`/`max_floor` (cafés −3…29, offices and flats 1…29), so
these need to change along with the plot.

## 3. Requirements for any capacity increase

1. **Existing towers must keep loading, unchanged.** Today the loader refuses any save whose
   recorded plot differs from the rules: "The save was made for a different plot size and is not
   compatible" (`save_codec.gd`). Enlarging the plot without a migration would therefore lock
   every existing tower out. The rules are:
   - a save made for a smaller plot loads onto a larger plot with **identical coordinates**.
     Floor 0 stays ground level, bay 0 stays the left edge, new width is added on the right,
     new floors go above, and new basements go below (more negative floor indices);
   - the ledger, people and routes are untouched;
   - the save is written in the new format only when saved, keeping a verified pre-upgrade copy
     as every format step since U3 has done;
   - shrinking is never automatic.

   Tests: every fixture from format 1 to the current one, the owner-style rehearsal on a copied
   profile, and the old build refusing the new format without changing it.
2. **Construction and support** must stay correct at the new edges: the deepest basement, the top
   floor, the far right bay, long shafts and stair stacks.
3. **Camera and zoom:** the whole plot can be framed (Home) and panned with no dead zones, and
   distant zoom stays readable (level of detail) at 2560×1600 and at 1024×720.
4. **Routing and transport:** with more floors, distance-only routing and a single shaft class
   stop scaling. T1 load-aware choice must land first. Sky lobbies and express or transfer
   floors then need their own design and acceptance tests: nobody stranded, verify() clean every
   tick, bounded waits.
5. **Performance at each stage:** simulation tick cost, routing and reachability checks (U4d's
   `cut_off_by` is about 15 ms per call on the 200-room fixture), drawing and memory, all
   measured on fixtures at the stage's capacity. Real-GPU confirmation on Intel Arc and the RTX
   4060 is required before a stage counts as accepted. Software rendering in CI is not GPU
   evidence.
6. **Determinism and saves:** the same actions give the same tower at every size; the save size
   stays bounded; the corruption, interrupted-write and migration tests are extended.

## 4. Proposed staging (each stage is a separate gate with evidence)

| Stage | Capacity (proposal) | Precondition | Evidence before the next stage |
|---|---|---|---|
| 0 Measure | none (probes only) | none | scaling probes at 2× and 4× rooms and people; tick, routing, draw and memory |
| A Bounded | e.g. 96 bays, 60 floors, 6 basements | safe updates, T1, the plot migration above | migration and rehearsal tests, camera/LOD, performance on the owner's hardware |
| B Transport | sky lobbies, express and transfer floors, service lifts | stage A accepted | transport acceptance tests, wait distributions |
| C Full | toward 128–192 bays, 100+ floors, 15+ basements | stage B accepted | the same gates at full capacity |

The figures are illustrative until Shano approves a stage.

## 5. Stage 0 results: measurement-only scaling probe (25 Dec 2026)

**How it was measured:**
- `tools/scale_probe.gd` at commit 60dde78 plus this probe. It is test tooling: the plot and the
  floor limits are changed in memory only, and the game is unchanged.
- Headless Godot 4.7.2, **simulation only, no rendering**, on a cloud container CPU (Intel Xeon
  2.1 GHz, 4 threads). This is not Shano's laptop, and it is **not GPU evidence**.
- Synthetic fixture:
  - lobbies across the ground floor;
  - offices on the lower third, flats above, cafés on every basement floor;
  - full-height lift shafts every 27 bays, one shaft class, no sky lobbies (today's transport
    model);
  - full occupancy, measured over the morning rush (07:30–08:30, 3,600 ticks) and midday
    (12:00–12:30, 1,800 ticks).

| Scale | Plot (bays × floors + basements) | Rooms | Lifts | People | Rush ms/tick, mean (worst) | Midday ms/tick, mean (worst) | Still waiting after the rush | Save size | Save / load ms | Memory |
|---|---|---|---|---|---|---|---|---|---|---|
| today | 64 × 30 + 3 | 169 | 3 | 630 | 0.036 (1.1) | 0.024 (0.1) | 121 | 126 KB | 17 / 114 | 7 MB |
| a | 96 × 60 + 6 | 499 | 4 | 2,347 | 0.15 (5.4) | 0.037 (0.4) | 729 | 637 KB | 80 / 535 | 30 MB |
| b | 128 × 100 + 15 | 1,185 | 5 | 6,356 | 0.78 (24.9) | 0.066 (6.8) | 2,035 | 2.2 MB | 260 / 1,695 | 93 MB |
| c | 192 × 100 + 15 | 2,073 | 8 | 11,133 | 1.63 (28.8) | 0.12 (12.5) | 3,627 | 3.9 MB | 473 / 3,013 | 156 MB |

**What this shows:**
1. **Save size is a hard limit today.** Saves are capped at 4 MiB (`SaveCodec.MAX_FILE_BYTES`),
   and scale c's save is already 3.9 MB (94%) at mid-morning. A larger or busier tower would
   produce saves the game refuses to read. Stage A must first raise the cap with a reviewed
   bound, make the encoding smaller (per-person records), or both. Old builds would still refuse
   the larger files, which matches the "newer version" behaviour.
2. **Transport, not the CPU, is the binding constraint.** With one shaft class and
   distance-only routing, the people still waiting after the rush grow from 121 to 3,627. This
   confirms the agreed order: T1 load-aware routing, then sky lobbies and express or transfer
   floors, before large plots open.
3. **Simulation cost grows faster than the tower.** From today to c, people grow 17.7× and
   rush cost per tick grows about 45×. At 10× speed (300 ticks per real second), scale c's
   average rush cost uses about half of each second on this CPU. **Worst-case ticks of 25–29 ms
   would show as hitches at high speed.** Profiling the rush spikes (re-planning bursts are
   suspected, not yet proven) is part of T1 and stage A.
4. **Loading takes 3 s and saving 0.5 s at scale c.** Saving blocks the game while it runs, so
   it needs a progress indication or a cheaper encoding before stage A.
5. `stage_full_occupancy` takes 27 s at scale c. It is a test helper, not gameplay, but how
   people move into a large tower needs measuring once that exists.
6. **Not measured yet:** drawing cost at distant zoom with 11,000 people, camera framing on
   huge plots, and reachability checks (U4d `cut_off_by`) on plots this size. These are next
   for stage 0, in software, and on Shano's GPUs only with his consent.

**Reproduce:**

```bash
godot --headless --path . --script res://tools/scale_probe.gd
```
