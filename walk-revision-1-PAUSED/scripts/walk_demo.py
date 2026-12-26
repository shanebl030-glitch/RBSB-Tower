# Walk revision demo: a person (or several) moving across a visible tiled floor under a fixed
# camera, so any foot sliding would be visible. Modes:
#   after  - locomotion v2 (gait.py): stand, start, walk loops, stop, turn, walk back, stop
#   before - the checkpoint-1 walk cycle moved at its nominal speed, for comparison
#   crowd  - four people with their own walking styles and phases
# Usage: walk_demo.py -- OUT MODE VIEW_DEG [draft]. Created By Shane BlackbuRn
import bpy, sys, os, math, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import human, anim, gait
from bpy_extras import anim_utils


def fcurves(obj):
    """F-curves of an object's action (Blender 5 slotted actions)."""
    ad = obj.animation_data
    if not ad or not ad.action: return []
    cb = anim_utils.action_get_channelbag_for_slot(ad.action, ad.action_slot)
    return list(cb.fcurves) if cb else []
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT, MODE, VIEW = argv[0], argv[1], float(argv[2])
SAMPLES = int(os.environ.get("VP_SAMPLES", "20")); RES = float(os.environ.get("VP_RES", "1.0"))
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.fps = 24
coll = bpy.data.collections.new("PEOPLE"); sc.collection.children.link(coll)
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "people_specs.py")).read())

STYLES = {
    "chen": gait.Style(frames=26, stride=1.0, arm=1.0, elbow=20, lean=3.0),
    "ava": gait.Style(frames=25, stride=0.95, arm=0.85, elbow=24, lean=2.0, pelvis_yaw=4.5, pelvis_roll=4.2, head_down=4),
    "ben": gait.Style(frames=28, stride=1.06, arm=1.15, elbow=16, lean=4.0, pelvis_yaw=3.5, pelvis_roll=3.0, thorax=6, lag=0.08),
    "dora": gait.Style(frames=29, stride=0.85, arm=0.7, elbow=28, lean=5.0, pelvis_roll=4.5, head_down=6, arm_out=8),
}
t0 = time.time(); report = {"mode": MODE}
people = []
if MODE == "after":
    tl = gait.Timeline([(0.6, 0, 90), (0.9, 0.55, 90), (3.4, 1, 90), (0.9, 0.3, 90), (0.6, 0, 90),
                        (2.6, 0.4, 270), (0.8, 1, 270), (2.2, 1, 270), (0.9, 0.3, 270), (0.7, 0, 270)])
    people.append(("chen", STYLES["chen"], tl, Vector((-3.0, 0, 0)), 0.0))
elif MODE == "crowd":
    for who, x0, y0, ph, d in (("ava", -4.2, 0.9, 0.3, 90), ("ben", 3.8, 0.0, 0.0, 270), ("dora", -3.6, -0.7, 0.6, 90), ("chen", 4.4, 1.6, 0.15, 270)):
        people.append((who, STYLES[who], gait.Timeline([(9.0, 1, d)], ease=0.01), Vector((x0, y0, 0)), ph))

floor_y = []
for who, st, tl, origin, ph in people:
    rig, body, parts = human.build(PEOPLE[who], coll); k = PEOPLE[who].height / 1.75
    R = anim.Rig(rig, coll, k); W = gait.Walker(R, st)
    frames = W.solve(tl, phase0=ph)
    rig.location = origin
    W.bake(frames)
    report[who] = W.measure(frames)
    report[who]["frames"] = len(frames)
    xs_path = [origin.x + fr["root"].x for fr in frames]
    report.setdefault("_x", []).extend([min(xs_path), max(xs_path)])
    floor_y.append(origin.y)
    end = len(frames)

if MODE == "before":
    rig, body, parts = human.build(PEOPLE["chen"], coll); k = PEOPLE["chen"].height / 1.75
    # Restore the checkpoint-1 walk exactly (its module is kept as anim_cp1.py).
    import anim_cp1
    R = anim_cp1.Rig(rig, coll, k); n = anim_cp1.walk(R)
    for o in [rig] + list(R.ctrl.values()):
        for fc in fcurves(o):
            fc.modifiers.new("CYCLES")
    rig.rotation_euler = (0, 0, math.radians(90))
    stride = 1.37 * k; end = 24 * 4
    rig.location = (-3.0, 0, 0); rig.keyframe_insert("location", frame=1)
    rig.location = (-3.0 + stride * (end / 24.0), 0, 0); rig.keyframe_insert("location", frame=1 + end)
    for fc in fcurves(rig):
        if fc.data_path == "location":
            for kp in fc.keyframe_points: kp.interpolation = "LINEAR"
    report["chen"] = {"note": "checkpoint-1 walk, in-place cycle moved at its nominal 1.37*k m/s", "frames": end}
    # Same foot-slide measurement as for the revision.
    pts = {S: {"heel": Vector((R.rest[f"foot.{S}"][0].x, 0.05, 0.0)), "ball": Vector((R.rest[f"foot.{S}"][0].x, -0.1, 0.0))} for S in "LR"}
    prev, slide, n3 = {}, 0.0, 0
    for f in range(1, end + 1):
        sc.frame_set(f)
        for S in "LR":
            b = rig.data.bones[f"foot.{S}"]
            for w_, p_ in pts[S].items():
                q = rig.matrix_world @ (R.pb[f"foot.{S}"].matrix @ b.matrix_local.inverted() @ p_)
                if (S, w_) in prev and prev[(S, w_)].z < 0.004 and q.z < 0.004:
                    dd = (Vector((q.x - prev[(S, w_)].x, q.y - prev[(S, w_)].y))).length
                    slide = max(slide, dd); n3 += dd > 0.003
                prev[(S, w_)] = q
    report["chen"].update({"max_slide_per_frame_mm": round(slide * 1000, 1), "frames_with_slide_over_3mm": n3})

# Floor with 25 cm tiles so any sliding shows; warm interior palette.
fm = bpy.data.materials.new("floor"); fm.use_nodes = True; nt = fm.node_tree
ch = nt.nodes.new("ShaderNodeTexChecker"); ch.inputs["Scale"].default_value = 1.0
ch.inputs["Color1"].default_value = (0.30, 0.21, 0.14, 1); ch.inputs["Color2"].default_value = (0.17, 0.12, 0.08, 1)
tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (4, 4, 4)
nt.links.new(tc.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs[0], ch.inputs["Vector"])
bs = nt.nodes["Principled BSDF"]; nt.links.new(ch.outputs["Color"], bs.inputs["Base Color"]); bs.inputs["Roughness"].default_value = 0.55
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 0, 0)); fl = bpy.context.active_object; fl.scale = (40, 16, 1)
bpy.ops.object.transform_apply(scale=True); fl.data.materials.append(fm)
# Back wall for context.
wm = human.mat("wall", "#d9cfc0", 0.9)
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 3.0, 4.0), rotation=(math.radians(90), 0, 0)); wall = bpy.context.active_object
wall.scale = (40, 8, 1); wall.data.materials.append(wm)

def light(name, kind, loc, rot, energy, size, color):
    ld = bpy.data.lights.new(name, kind); ld.energy = energy; ld.color = color
    if kind == "AREA": ld.size = size
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = rot; sc.collection.objects.link(o)
light("key", "AREA", (-2, -3, 4.0), (math.radians(40), 0, math.radians(-25)), 700, 4, (1, 0.93, 0.84))
light("fill", "AREA", (3, -4, 2.0), (math.radians(70), 0, math.radians(35)), 200, 5, (0.85, 0.9, 1))
light("top", "AREA", (0, 0.5, 3.2), (0, 0, 0), 250, 6, (1, 0.97, 0.92))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.12, 0.11, 0.1, 1)

cd = bpy.data.cameras.new("cam"); cd.lens = 50
cam = bpy.data.objects.new("cam", cd); sc.collection.objects.link(cam); sc.camera = cam
a = math.radians(VIEW)
x0p, x1p = (min(report["_x"]), max(report["_x"])) if "_x" in report else (-3.0, 3.0)
cx = (x0p + x1p) / 2; width = min(float(os.environ.get("VP_WIDTH", "99")), (x1p - x0p) + 1.6)
dist = max(5.0, width * 50 / 36 * (1280 / 540) / (1280 / 540) / (1.0 if VIEW == 0 else 1.15))
if os.environ.get("VP_CAM"):
    cx, dist = map(float, os.environ["VP_CAM"].split(","))
report["camera_cx_dist"] = [round(cx, 4), round(dist, 4)]
target = Vector((cx, 0.2, 0.85))
cam.location = target + Vector((dist * math.sin(a), -dist * math.cos(a), 0.55))
d = (target - cam.location); cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
sc.render.resolution_x = int(1280 * RES); sc.render.resolution_y = int(540 * RES)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"; sc.render.image_settings.file_format = "PNG"
cy = sc.cycles; cy.max_bounces = 4; cy.diffuse_bounces = 2; cy.glossy_bounces = 2; cy.transmission_bounces = 0
cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.04; sc.render.use_persistent_data = True
sc.frame_start, sc.frame_end = 1, int(os.environ.get('VP_END', end))
sc.render.filepath = os.path.join(OUT, "f_####")
report.pop("_x", None)
report["solve_s"] = round(time.time() - t0, 1)
json.dump(report, open(os.path.join(OUT, "walk_report.json"), "w"), indent=1)
print("REPORT", json.dumps(report))
if "--norender" not in argv:
    t1 = time.time(); bpy.ops.render.render(animation=True)
    report["render_s_per_frame"] = round((time.time() - t1) / end, 2)
    json.dump(report, open(os.path.join(OUT, "walk_report.json"), "w"), indent=1)
    print("RENDER", report["render_s_per_frame"])
