# Close and tower-scale stills of the MPFB test character from the walk scene. Created By Shane BlackbuRn
import sys, os, math
sys.path.insert(0, "/tmp/claude-0/s/683851239547/scratchpad/blender")
import mpfb_boot, bpy
from mathutils import Vector
mpfb_boot.boot()
OUT = sys.argv[sys.argv.index("--") + 1]; os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath="/tmp/claude-0/s/683851239547/scratchpad/blender/mh_walk.blend")
sc = bpy.context.scene; rig = bpy.data.objects["Human.rig"]; cam = sc.camera
sc.render.resolution_x, sc.render.resolution_y = 700, 1000; sc.cycles.samples = 32
for o in bpy.data.objects:
    if o.type == "MESH" and o.dimensions.x > 10: o.hide_render = True   # floor and wall off: transparent cut-out
sc.render.film_transparent = True
cam.data.lens = 85
for f, tag in ((1, "stand"), (93, "stride")):
    sc.frame_set(f)
    hip = rig.matrix_world @ rig.pose.bones["spine05"].head
    t = Vector((hip.x, hip.y, 0.9))
    for a in (0, 35):
        r = math.radians(a + (180 if f > 200 else 0))
        cam.location = t + Vector((math.sin(r) * 6.0, -math.cos(r) * 6.0, 0.35))
        cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(OUT, f"{tag}_{a:03d}.png"); bpy.ops.render.render(write_still=True)
print("DONE")
