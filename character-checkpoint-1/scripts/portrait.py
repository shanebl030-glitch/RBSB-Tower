# Close-up head and shoulders of each person, for checking faces. Created By Shane BlackbuRn
import bpy, sys, os, math
OUT = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, "people.blend"))
sc = bpy.context.scene
for r in [o for o in bpy.data.objects if o.type == "ARMATURE"]: r.rotation_euler = (0, 0, math.radians(-20))
cam = sc.camera; cam.data.ortho_scale = 3.4; cam.location.z = 1.52
sc.render.resolution_x = 1600; sc.render.resolution_y = 300
sc.cycles.samples = int(os.environ.get("VP_SAMPLES", "24"))
sc.render.filepath = os.path.join(OUT, "portrait.png"); bpy.ops.render.render(write_still=True)
