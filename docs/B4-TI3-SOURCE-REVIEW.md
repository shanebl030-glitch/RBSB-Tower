# TI3 source review: turning round (180°) — findings and options for Shano (1 January 2027)

Started at Shano's request ("Start TI3 review"). This is a **review only**. Nothing is designed into the game or
built, and no new motion file was downloaded: 69_16 is one of the six trials already fetched, hash-checked and
licence-checked under B4-A (`docs/B4-MOTION-LICENCE-CHECK.md`). The renders use the neutral test character, are
private, and carry the CMU/NSF credit.

## 1. Where people turn round in the game today (real game, default test tower)
The sprite is simply **mirrored** in one frame whenever a person's facing changes. A private probe counted
every flip, classed by whether the person was walking or standing before and after:

| Flip | 08:00–08:30 | 11:30–12:30 (lunch) |
|---|---|---|
| Walking → walking (a route corner: out of a room door and away the other way, into a lift queue, onto the stairs, into a room) | 16 | 40 |
| Standing → walking (sets off the other way) | 7 | 18 |
| Walking → standing (stops, then faces the other way) | 13 | 42 |
| Standing → standing | 1 | 3 |
| **All** | **37** | **103** (53 people) |

- **How long they stand before setting off the other way:** median 1,653 ticks (55 s at 1×). 17 of 18 stood at
  least 96 ticks (3.2 s).
- **The moment is known in advance:** people in rooms carry `next_tick`, the tick they next set off.
- **How long they stand after a stop flip:** median 111 ticks (3.7 s). 11 of 42 stay under 48 ticks (1.6 s).

**What this means:** a turn on the spot takes seconds, and the simulation is not slowed for animation (decision
8139638309).
- At a **route corner while walking**, the simulation reverses instantly. A standing turn there would leave the
  drawn figure 150–300 px behind the real person, so it can't be used.
- A turn on the spot **can** be drawn for people who are **standing**:
  - **before they set off** the other way, timed back from `next_tick`;
  - **after they stop**, when they stay long enough.

## 2. The source: 69_16 "turn in place" (subject 69)
Plain-text analysis of the file (no code from it is run): 9.41 s at 120 fps, 343° of turning in total, made of
**four separate quarter-turns in the same direction**. There is no single 180° turn.

| Quarter-turn | Time | Length | Angle | Peak rate |
|---|---|---|---|---|
| 1 | 0.00–1.09 s | 1.09 s | +77° | 175°/s (already turning at frame 0: cut off) |
| 2 | 1.62–3.12 s | 1.49 s | +90° | 102°/s |
| 3 | 3.74–5.11 s | 1.37 s | +94° | 102°/s |
| 4 | 5.76–6.97 s | 1.22 s | +84° | 101°/s |

**Candidate 180°:** quarter-turns 2 and 3 back to back (frames 195–617, 1.62–5.14 s, **3.5 s**).
- **Angle:** 187° of heading.
- **Travel:** 179 mm of hip movement.
- **Pause:** 0.62 s between the two quarter-turns, nearly still (5°/s).
- **Foot slide:** 8–23 mm while a foot is planted in the raw source, before the leg pass. The approved 35_01 walk
  has 7.2 mm at worst after it.
- **Knees:** the earlier B4 bake with knee continuity still shows single 37–39 mm knee settles in the turning
  clips (`docs/B4-WALK-COMPARISON.md`).

## 3. Options
**A. 69_16 quarter-turns 2+3 (3.5 s).**
- **For:** one continuous real capture. The weight shifts and the pause read naturally, and there is no join.
- **Against:**
  - It is slower.
  - It needs about 24–32 more atlas cells per set, roughly 19–25 % more image memory per set (an estimate,
    not measured).
  - The founder needs his own variant, since his turns must be unique (8267662924). Proposed: quarter-turns 3+4
    of the same capture, rendered on his frozen spec, for his separate approval.

**B. The approved TI2 turn, then its mirror (3.2 s).**
- **For:** no new motion, no new cells. The founder automatically uses his approved TI2-F turn.
- **Against:** at the mirror join the back-facing stance is reflected, so the feet swap sides. That frame
  changes 12,104 px against 5,234 px for an ordinary step (2.3×), a visible jump. Fixing it would need authored
  work at the join.

**Mid-walk route corners (both options):** they stay an instant mirror. A proper walking turn-around would need
a different capture and its own source review. Nothing is downloaded without approval.

## 4. Recommendation and questions for Shano
1. **Motion:** option **A** (69_16), for the natural, continuous turn. Or option B if memory matters more than
   the join.
2. **Where it plays:** only for **standing** people, drawing only:
   - (a) before they set off the other way, timed from `next_tick`;
   - (b) after they stop and stay at least 3.5 s;
   - shorter stays keep today's instant change.

   The simulation, travel times and saves stay unchanged, as in TI2.
3. **Founder:** his own variant (quarter-turns 3+4 on his frozen spec), shown to him separately before use.

**Evidence (private, sent to Shano directly, never on GitHub):** `TI3-source-review-PRIVATE.mp4`. It shows
options A and B side by side in real time, plus an A feet close-up, on the neutral character.

No build, merge, release or beta is implied.

Created By Shane BlackbuRn

## 5. Update (same day): Shano rejected both; a research-based authored turn (TI3 v2)
Shano's verdict on options A and B: "not a natural foot turning and leg as well". Asked to look up how people
actually turn round and model that.

**Research used** (published standing-turn studies, healthy adults):
- Body parts start turning **top-down**: eyes, then head, then trunk, then pelvis, then the lead foot, then the
  trail foot.
- A 180° standing turn takes about **4 steps** in healthy adults, and about 1.7–3.0 s depending on pace.
- The foot on the turning side usually moves first.
- **Step turns** (a wide base, with weight kept between the feet) are preferred over pivoting on one foot.

Sources: the Sensors 2021 study of turn speed and whole-body coordination; the Applied Sciences 2022 study of
turn amplitude; the Scientific Reports 2023 study of sex differences in standing turns; Gait & Posture 2005
(180° standing turn, young and older women); Gait & Posture 2014 (segment onset when turning on the spot).
Exact latency tables could not be read, because the publishers' sites are blocked in this environment.

**TI3 v2:** an original turn, authored only from the approved standing pose. No new motion source and nothing
downloaded.
- **Timing:** 2.2 s. The head leads the pelvis by about 0.3 s (up to 37°), and the spine carries part of that lead.
- **Steps:** four lifted steps of 60°: left to 60°, right to 120°, left to 180°, then the right closes to 180°.
  - Before each lift the weight shifts over the standing foot.
  - The heel rises first and the foot lands flat.
  - Each foot follows a near-straight path, curving slightly away from the standing foot.
- **Centre:** the turn is about the spot between the feet.

**First attempt found faulty and fixed before showing:** rotating about the hip joint (which is in front of the
ankles) made the feet cross, with a 19 mm ankle gap.

**Measured on the baked neutral character:**
- The feet never cross: the ankle gap stays at least 95 mm.
- Planted feet move 16 mm/s at worst, which is effectively no sliding.
- The stepping foot lifts 43–61 mm.
- The start and end match the standing pose within 5.3 mm, the second turned exactly 180°.

**Private video sent to Shano:** `TI3-v2-authored-turn-PRIVATE.mp4`, in real time and at half speed.

Still a proposal: nothing is wired into the game.

Created By Shane BlackbuRn
