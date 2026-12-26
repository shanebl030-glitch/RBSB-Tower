# MakeHuman test character: checkpoint 2 (D-B4 hands) + motion-source licence check

Approved by Shano: "I approve D-B4 and the licence and compatibility investigations of Quaternius and CMU,
including restricted network access to those two websites." No animation files downloaded, nothing bought,
nothing integrated. Renders, numbers, scripts and page notes only. Blender 5.3.1 Cycles studio renders, **not in-engine**.

## D-B4 hands (MPFB CC0 controls only)
| | Before | After |
|---|---|---|
| MPFB settings | none | hand scale −0.30, finger length +0.45, finger diameter −0.50, wrist girth −0.35 (both hands) |
| Hand length (wrist joint to middle fingertip) | 202 mm | 208 mm |
| Middle finger (knuckle joint to tip) / hand length | 96 mm / 47% | 107 mm / 52% |
| Palm width at knuckles (thumb excluded) / hand length | 94 mm / 47% | 88 mm / 42% |
| Palm thickness at knuckles | 34 mm | 32 mm |
| Relaxed curl | stiff, even | softer cascade (index least, little finger most), thumb 12° |
| **Fingers vs jeans (new automatic check)** | **24–34 mm inside the thigh, 220+ finger vertices** | **10–14 mm clear, 0 inside** |
| Arm/hand pose | upper arm 9.4° from vertical, hand along the leg | upper arm 11°, hand angled 12° off the thigh |
| Skeleton alignment re-check | 93/104 within 1 mm | 93/104 within 1 mm (every finger bone; the 11 others are twist/neck/placement bones, by design) |

Lengths are measured between bone joints, which are not the same landmarks as hand-survey tables (wrist and
finger creases), so compare before/after rather than against survey averages.

**Found and fixed:** the first close-ups showed the fingertips sinking into the jeans, in the original pose too.
I added a check that measures every finger vertex against the clothing surface on the posed mesh. It also
caught two false alarms of its own (wrist and thumb base under the shirt cuff, and the cuff hem's open
edge), which are now excluded by rule rather than by tuning. The original pose still fails it (−28 mm); the
new one passes.

**Still to judge:** the finger spread may read slightly wide from the outside view. Deformation in motion can
only be judged once there is a walk.

## Motion sources: licence and compatibility (pages read only)
### Quaternius Universal Animation Library
- Kit page licence field: **CC0**; "Free to use in personal, educational and commercial projects (CC0 License)".
  "A portion of the kit is completely free." FAQ: "each kit uses either CC0 or the QAL License"; the kit's
  licence is "also included as a .txt file in the download" (to verify after approval).
- Site FAQ: "none of the assets have any AI usage at all, this is all handmade by a human using Blender".
  So **hand-keyed animation, not motion capture**.
- Free "Standard" version (image in `source-check/`): includes **WALK Normal** and **WALK Formal**, idles, sitting.
  Not in the free version: TURN 90 LEFT/RIGHT, walk start/stop.
  The red "has root-motion and non-root-motion versions" mark is **not** on the walks, so whether the free walk
  includes root motion is unconfirmed.
- Universal humanoid rig, FBX/GLB/Blend, built for retargeting: technically compatible with our Blender pipeline.
- Download is through itch.io (not reachable from this session) and comes as one pack, not a single clip.
### CMU Graphics Lab Motion Capture Database
- **Blocker:** mocap.cs.cmu.edu is now allowed by the session's network, but every secure connection is reset
  at the far end, and plain-HTTP fetches are refused (405) by the session's proxy. I could not read the terms
  page myself. The terms James quoted (8105935338) are not re-verified by me.
- Known from general knowledge (unverified this session): real motion capture, 120 Hz, ASF/AMC skeleton, with
  many walking trials. Would need careful foot-contact clean-up.

Created By Shane BlackbuRn
