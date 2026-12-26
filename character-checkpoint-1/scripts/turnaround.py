# Character prototype turnaround: four original people (varied builds, skin, hair, clothes) at
# front, three-quarter, side and back views, studio-lit, orthographic, transparent background.
# Created By Shane BlackbuRn
import bpy, sys, os, math, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import human
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1]
SAMPLES = int(os.environ.get("VP_SAMPLES", "64"))
PXM = float(os.environ.get("VP_PXM", "256"))
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
coll = bpy.data.collections.new("PEOPLE"); sc.collection.children.link(coll)

exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "people_specs.py")).read())
PEOPLE = list(PEOPLE.values())
rigs = []
t0 = time.time()
for i, sp in enumerate(PEOPLE):
    rig, body, parts = human.build(sp, coll)
    rig.location = (i * 0.85, 0, 0)
    rigs.append(rig)
    # A relaxed standing pose: arms slightly away from the body, elbows a little bent.
    pb = rig.pose.bones
    for S, s in (("L", 1), ("R", -1)):
        pb[f"upperarm.{S}"].rotation_euler = (0, math.radians(s * 4), math.radians(0))
        pb[f"forearm.{S}"].rotation_euler = (math.radians(8), 0, 0)
build_s = time.time() - t0

# Studio lighting: warm key upper left, cool fill, rim from behind.
def area(name, loc, rot, size, energy, rgb):
    ld = bpy.data.lights.new(name, "AREA"); ld.size = size; ld.energy = energy; ld.color = rgb
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = rot; sc.collection.objects.link(o)

area("key", (-2, -4, 3.2), (math.radians(55), 0, math.radians(-28)), 3.0, 900, (1.0, 0.93, 0.85))
area("fill", (5, -4, 1.5), (math.radians(75), 0, math.radians(40)), 4.0, 300, (0.82, 0.88, 1.0))
area("rim", (1.3, 3, 2.6), (math.radians(-60), 0, 0), 4.0, 500, (1.0, 1.0, 1.0))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.05, 0.06, 1)
# Floor shadow catcher.
bpy.ops.mesh.primitive_plane_add(size=12, location=(1.3, 0, 0)); fl = bpy.context.active_object; fl.is_shadow_catcher = True

cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"
W = 0.85 * len(PEOPLE); Hh = 1.95
cd.ortho_scale = W
cam = bpy.data.objects.new("cam", cd); sc.collection.objects.link(cam)
cam.location = ((len(PEOPLE) - 1) * 0.85 / 2, -10, Hh / 2 - 0.02); cam.rotation_euler = (math.radians(90), 0, 0)
sc.camera = cam
sc.render.resolution_x = int(W * PXM); sc.render.resolution_y = int(Hh * PXM)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.render.film_transparent = True; sc.view_settings.view_transform = "AgX"
sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"

stats = {"build_s": round(build_s, 1), "views": {}, "samples": SAMPLES, "px_per_m": PXM}
for view, rz in (("front", 0), ("three_quarter", -40), ("side", -90), ("back", 180)):
    for r in rigs: r.rotation_euler = (0, 0, math.radians(rz))
    sc.render.filepath = os.path.join(OUT, f"turn_{view}.png")
    t = time.time(); bpy.ops.render.render(write_still=True); stats["views"][view] = round(time.time() - t, 1)
json.dump(stats, open(os.path.join(OUT, "turn_stats.json"), "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "people.blend"))
print("STATS", stats)
