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
