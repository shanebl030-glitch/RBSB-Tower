# Walk revision 1: PAUSED by Shano (not approved, not merged, not released)

Shano paused all character modelling and animation work: the script-made characters do not meet
his graphical quality expectations. An alternative Meshy -> Blender -> Godot workflow is to be
investigated and approved by Shano and James before any further work. This folder preserves the
state at the pause.

## State at pause
- Locomotion v2 (`scripts/gait.py`): joint-angle gait (hip/knee/foot-pitch curves), body position
  solved so the support foot is locked, IK foot planting with heel-to-ball pivot and smooth release,
  swing clearance guard, turns by stepping, pelvis rotation/obliquity, trunk counter-rotation,
  relaxed lagging arms. Per-person styles.
- Measured (reports/*.json): no frame with a floor-contact point sliding > 3 mm, across
  start/walk/stop/turn/walk-back/stop and a 4-person crowd. Chen: 1.06 m/s, stride 1.14 m,
  pelvis vertical 27 mm, lateral 38 mm. The checkpoint-1 walk also measured 0 mm slide: its problem
  was stiffness, not sliding.
- Neck/shoulder proportion tweak in `scripts/human.py` (checkpoint-1 versions kept as *_cp1.py).
- Videos: `walk-revision-1-before-after.mp4` (side by side; NOTE the before and after cameras differ in
  scale in this cut, and the three-quarter "after" shows the edge of the old set);
  `walk-revision-1-crowd.mp4`.
- Interrupted: matched-camera re-renders (`final5.sh`). Before views were re-rendered; the
  three-quarter after view stopped at 156/326 frames. The side-by-side was NOT rebuilt.

## Not done
No in-engine test, no 1x/3x/10x speeds, no room integration. Studio renders only.

Created By Shane BlackbuRn
