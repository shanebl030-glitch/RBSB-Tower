# Blender pipeline feasibility test 1 (not the game)

Evidence for the Blender investigation requested by Shano and James. Everything here was made in
the cloud development container with official Blender 5.3.1 (`bpy` wheel from PyPI, published by
the Blender Foundation, GPL-3.0; SHA-256 840909a6f9295f38a9316372300cf2c98aa27831e1a75bf9e94d41c786c01177),
rendered with Cycles on the CPU (4 cores, no GPU), and shown in a throwaway Godot 4.7.2 project.

- `in-engine-godot-*.png`, `blender-godot-test.mp4`: IN-ENGINE Godot captures (software GL, llvmpipe).
- `room_back.png`, `room_front.png`: the two rendered room layers (128 px/m, 96 samples).
- `contact_*.png`, `sheet_walk_side.png`: rendered character frames (64 samples). Test mannequin, not final art.
- `*_stats.json`, `sprites.json`: render times, crops, foot anchors.
- `scripts/`: the exact scripts (all geometry, materials and animation are original and made by script;
  no downloaded models, textures or motion data).

The game repository, its art and its saves were not changed. Created By Shane BlackbuRn
