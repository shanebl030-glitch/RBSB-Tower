# Character checkpoint 1 (separate visual approval; not the game)

Original people made entirely by script in Blender 5.3.1 (official `bpy` from PyPI, Cycles on CPU):
one continuous skinned body mesh per person (Skin modifier over an anatomical node skeleton,
subdivided, automatic weights, dual-quaternion deformation), clothing hems drawn per pixel,
fitted hair shells, facial features on the head surface. Animation is keyframed procedurally with
leg IK (planted feet, heel-to-toe roll) and arm IK (hand contact with fork, plate, keyboard).
No downloaded models, textures, character packs or motion data.

- `turn_*.png`: turnaround, 4 people, 256 px/m, 64 samples. `portrait.png`: faces close up.
- `poses_walk.png`, `poses_seated.png`: key frames from the rendered sequences (48 samples).
- `character-checkpoint-1.mp4`: the sequences composited at close-up and normal game scales
  (studio lighting; NOT an in-engine capture).
- `*_stats.json`: render times. `scripts/`: the exact scripts.

Created By Shane BlackbuRn
