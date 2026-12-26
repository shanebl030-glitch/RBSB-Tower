# Pose / action check for one character: renders selected frames of each action, studio-lit,
# with the props the hands must touch (chair, table, plate, fork, keyboard).
# Usage: poses.py -- OUT [person] [actions] [view_deg] [frames|all]. Created By Shane BlackbuRn
import bpy, sys, os, math, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import human, anim
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]; WHO = argv[1] if len(argv) > 1 else "chen"
ACTS = (argv[2] if len(argv) > 2 else "walk,idle,sit_eat,sit_type").split(",")
VIEW = float(argv[3]) if len(argv) > 3 else -90
WHICH = argv[4] if len(argv) > 4 else "key"
SAMPLES = int(os.environ.get("VP_SAMPLES", "16")); PXM = float(os.environ.get("VP_PXM", "220"))
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = anim.FPS
coll = bpy.data.collections.new("PEOPLE"); sc.collection.children.link(coll)
props = bpy.data.collections.new("PROPS"); sc.collection.children.link(props)
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "people_specs.py")).read())
spec = PEOPLE[WHO]
rig, body, parts = human.build(spec, coll)
k = spec.height / 1.75
R = anim.Rig(rig, coll, k)


def box(name, loc, size, m, coll=props):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o = bpy.context.active_object; o.name = name
    o.scale = size; o.data.materials.append(m)
    bv = o.modifiers.new("bv", "BEVEL"); bv.width = 0.008; bv.segments = 2
    for c in o.users_collection: c.objects.unlink(o)
    coll.objects.link(o); return o


wood = human.mat("wood", "#8a5a3a", 0.45); chrome = human.mat("chrome", "#c8c8cc", 0.2)
white = human.mat("plate", "#f4f2ec", 0.3); black = human.mat("kb", "#2a2c30", 0.5)
chair = [box("seat", (0, 0.06, anim.SEAT_H - 0.02), (0.44, 0.42, 0.04), wood),
         box("back", (0, 0.27, anim.SEAT_H + 0.25), (0.42, 0.03, 0.42), wood)]
for x in (-0.19, 0.19):
    for y in (-0.13, 0.25):
        chair.append(box("leg", (x, y, (anim.SEAT_H - 0.04) / 2), (0.03, 0.03, anim.SEAT_H - 0.04), wood))
table = [box("top", (0, -0.44, anim.TABLE_H - 0.015), (1.1, 0.6, 0.03), wood)]
for x in (-0.5, 0.5):
    for y in (-0.69, -0.2):
        table.append(box("tleg", (x, y, (anim.TABLE_H - 0.03) / 2), (0.04, 0.04, anim.TABLE_H - 0.03), wood))
plate = box("plate", (0.06, -0.27, anim.TABLE_H + 0.006), (0.22, 0.22, 0.012), white, coll=props)
kb = box("keyboard", (0, -0.29, anim.TABLE_H + 0.012), (0.42, 0.14, 0.02), black)
# Fork held in the right hand.
fork = box("fork", (0, 0, 0), (0.008, 0.16, 0.006), chrome, coll=coll)
hb = rig.data.bones["hand.R"]
fork.parent = rig; fork.parent_type = "BONE"; fork.parent_bone = "hand.R"
fork.location = (0.0, -0.02, -0.03)  # bone space: along the hand towards the fingers
fork.rotation_euler = (math.radians(90), 0, math.radians(20))

area = lambda n, loc, rot, sz, en, c: (lambda ld: (setattr(ld, "size", sz), setattr(ld, "energy", en), setattr(ld, "color", c),
                                        sc.collection.objects.link(bpy.data.objects.new(n, ld)),
                                        setattr(bpy.data.objects[n], "location", loc), setattr(bpy.data.objects[n], "rotation_euler", rot)))(bpy.data.lights.new(n, "AREA"))
area("key", (-3, -4, 3.5), (math.radians(55), 0, math.radians(-35)), 3, 900, (1, 0.93, 0.85))
area("fill", (4, -4, 1.5), (math.radians(75), 0, math.radians(40)), 4, 300, (0.82, 0.88, 1))
area("rim", (0, 3, 2.6), (math.radians(-60), 0, 0), 4, 450, (1, 1, 1))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.05, 0.06, 1)
bpy.ops.mesh.primitive_plane_add(size=12); bpy.context.active_object.is_shadow_catcher = True

cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"; cd.ortho_scale = 2.0
cam = bpy.data.objects.new("cam", cd); sc.collection.objects.link(cam); sc.camera = cam
ang = math.radians(VIEW)
cam.location = Vector((0, -10, 0.95)); cam.rotation_euler = (math.radians(90), 0, 0)
sc.render.resolution_x = int(2.0 * PXM); sc.render.resolution_y = int(2.0 * PXM)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.render.film_transparent = True; sc.view_settings.view_transform = "AgX"
sc.render.image_settings.color_mode = "RGBA"
# Turn the person and props, not the camera, so "view" means the same for every action.
pivot = bpy.data.objects.new("pivot", None); sc.collection.objects.link(pivot)
for o in [rig] + list(props.objects):
    o.parent = pivot if o.parent is None else o.parent
pivot.rotation_euler = (0, 0, math.radians(VIEW))

stats = {}
for act in ACTS:
    seated = act.startswith("sit")
    for o in chair: o.hide_render = not seated
    for o in table: o.hide_render = not seated
    plate.hide_render = act != "sit_eat"; fork.hide_render = act != "sit_eat"; kb.hide_render = act != "sit_type"
    n = getattr(anim, act)(R)
    frames = list(range(1, n + 1)) if WHICH == "all" else [1 + round(i * n / 4) for i in range(4)]
    d = os.path.join(OUT, act); os.makedirs(d, exist_ok=True)
    t = time.time()
    for f in frames:
        sc.frame_set(f); sc.render.filepath = os.path.join(d, f"f_{f:04d}.png")
        bpy.ops.render.render(write_still=True)
    stats[act] = {"frames": len(frames), "s_per_frame": round((time.time() - t) / len(frames), 2)}
json.dump(stats, open(os.path.join(OUT, "pose_stats.json"), "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, f"{WHO}_actions.blend"))
print("STATS", stats)
