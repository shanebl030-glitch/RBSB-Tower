# MakeHuman (MPFB) test character, interim checkpoint 1

Approved scope (Shano, revised plan from James 8104901572): one free MakeHuman/MPFB test
character, built in isolation. No purchase, no Meshy, no game changes, no merge or release.
This is an interim checkpoint: character and rig checks are done; **the walk is not ready**
(see "Motion status").

All images are Blender 5.3.1 Cycles studio renders made headless in the cloud session. **Not in-engine.**
No raw 3D assets (models, textures, .blend files) are published here, only renders, numbers and scripts.

## Character
- Official MPFB source (GPLv3 code, CC0 bundled assets), GitHub makehumancommunity/mpfb2 @ 30c159e.
- Clothes, hair, skin, eyes: "hm08-mh_system_CC0.zip" from GitHub Makehuman-2/MH2_Asset_Repository_CCO,
  release "CC0", SHA-256 344e7caee49f3b39d4c5474f32157ea819ff10a40edebd65c259e7d7e8cc3986. Data only (no scripts).
- Male office worker, 1.78 m: striped button shirt and jeans, brown leather shoes, short hair, middle-aged skin.
  Shirts with the MakeHuman logo were avoided.
- MPFB ran fully offline (its online-access setting is off).

## Shano's five checks
| Check | Result | Evidence |
|---|---|---|
| Skeleton and shoulder alignment | **Pass.** All 93 joint bones sit within 1 mm of MPFB's joint markers in the shaped body (shoulders, elbows, wrists, clavicles, spine, neck, head, hips, knees, ankles). The 11 exceptions are mid-limb twist bones, mid-neck segments and the placement bone, which start there by design. Shoulders: 0.0 mm height difference and 0.0 mm left/right mirror error; width 0.389 m. | `scripts/mh_joint.py`, `images/xray_000.png`, `images/xray_090.png` |
| Arm bone rotations | **Fixed.** The first attempt (`images/first-attempt-arms-wrong.png`) applied fixed angles to MPFB's A-pose rest, which already bends the elbows forward, so the forearms crossed. Arms are now posed by aiming each segment: upper arm 9.4° from vertical, elbow bend 8°, identical left and right. | `reports/rig_check.json` (arms_neutral) |
| Skin weights | **Pass, with notes.** All 10 meshes are bound to the rig; 0 unweighted vertices on every mesh; body weights all sum to 1. The shirt has 2 vertices and the shoes 6 whose weights sum more than 2% away from 1. Some left/right weight totals differ by 5–38% on the shirt (upper leg, wrist, pelvis groups) and by 5–9% on the body; to inspect visually in motion. | `reports/rig_check.json` (skin_weights) |
| Clothing deformation | **Neutral pose: clean** at shoulders, front and back (close-ups). MPFB hides the skin under clothes, so skin cannot poke through there. My automatic poke-through test was unreliable (it flagged the open collar) and is **not** used as evidence. Deformation **in motion** still needs checking once the walk is fixed. | `images/neutral_shoulders_*.png` |
| Neutral A-pose before animation | **Pass.** Relaxed arms, legs straight under the hips (2° thigh lean, 0.26 m ankle spacing), feet forward, fingers gently curled. Animation is transferred relative to this pose. | `images/neutral_*.png` |

## Tower scale (`images/tower-scale-sheet.png`)
At 120 and 80 px the MakeHuman character reads as a real adult; the checkpoint-1 figures read as
mannequins. At 40 px both are tiny silhouettes. The thin shirt stripes disappear below about 120 px.
Images are reduced from studio renders, not rendered in-engine at that size.

## Motion status: NOT READY (honest)
The paused walk-revision-1 gait was retargeted onto this skeleton exactly: real joints match the
control skeleton to the millimetre. Measuring on the **real deformed shoe mesh** and adding new
smoothness checks found defects the old measurements missed (they were also present in walk revision 1):
- **Fixed:** pelvis surging forward and back within each step (0.5–1.5 m/s; now 1.10–1.25 m/s);
  a too-fast U-turn (now about two steps); a foot jumping 11 cm when re-planted mid-glide; planted-foot
  slide reduced to a maximum of 5.0 mm (2 frames over 3 mm).
- **Not fixed:** the knee snaps forward at toe-off (up to 120 mm/frame² jump, once per stride): the pinned
  foot is several centimetres behind where the leg's motion puts it, so the straight knee is held back and
  then springs. Also one left-foot pop at the start of the turn, swing-foot scuffs at the turn, and soles
  dipping up to 6 mm into the floor.
- Three patches to the angle-curve + foot-pinning design have not removed the knee snap, so I stopped
  patching. **No walk video is published**, because it would show these defects.

## Recommended next step (needs approval)
**A.** Rebuild the leg motion foot-placement-first: plan footholds, give the pelvis a smooth path, solve the
legs by IK to planted feet, with explicit heel-strike/roll/toe-off. Removes this class of defect by design.
Procedural, no new dependency or account. **Recommended.**
**B.** Retarget licensed motion capture instead (e.g. Mixamo onto MPFB's Mixamo-compatible skeleton). Needs
Shano's Adobe account, a rights check and separate approval, per James.

Created By Shane BlackbuRn
