# MakeHuman (MPFB, CC0) test character driven by the walk-revision-1 gait.
#   1. Pose the MPFB skeleton in a relaxed neutral stance (arms hanging, feet under hips).
#   2. Build a simple control skeleton exactly on those joints (bone names the gait expects).
#   3. Solve/plant/bake the gait on the control skeleton (unchanged gait.py).
#   4. Per frame, apply each control bone's armature-space rotation to the matching MPFB bone
#      about the same joint centre, so joints (and feet) land where the gait put them.
#   5. Measure foot slide on the real deformed shoe mesh.
# Usage: mh_walk.py -- OUT VIEW_DEG [--norender]. Env: VP_SAMPLES, VP_RES, VP_END, VP_CAM="cx,dist".
# Created By Shane BlackbuRn
import sys, os, math, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy
from mathutils import Vector, Matrix, Quaternion
argv = sys.argv[sys.argv.index("--") + 1:]
OUT, VIEW = argv[0], float(argv[1]); os.makedirs(OUT, exist_ok=True)
SAMPLES = int(os.environ.get("VP_SAMPLES", 16)); RES = float(os.environ.get("VP_RES", 0.75))
import mh_build, anim, gait_mh as gait

t0 = time.time()
rig, bm, used = mh_build.build()
sc = bpy.context.scene; vl = bpy.context.view_layer
sc.render.fps = 24
PB = rig.pose.bones
for p in PB: p.rotation_mode = "QUATERNION"
REST = {b.name: b.matrix_local.copy() for b in rig.data.bones}
R3 = {n: m.to_3x3() for n, m in REST.items()}


import mh_neutral
vl.update()
N, J = mh_neutral.apply(rig)

# Shoe sole geometry in the neutral stance (heel and ball contact points).
dg = bpy.context.evaluated_depsgraph_get()
shoe = next(o for o in bpy.data.objects if o.name.endswith("shoes01"))
sm = shoe.evaluated_get(dg).to_mesh()
sv = [shoe.matrix_world @ v.co for v in sm.vertices]
shoe.evaluated_get(dg).to_mesh_clear()
zmin_shoe = min(v.z for v in sv)
feet = {}
for S, s in (("L", 1), ("R", -1)):
    vs = [v for v in sv if v.x * s > 0 and v.z < zmin_shoe + 0.015]
    heel_y = max(v.y for v in vs); toe_y = min(v.y for v in vs)
    xs_ = [v.x for v in vs]
    feet[S] = {"heel_y": heel_y - 0.012, "ball_y": toe_y + 0.30 * (heel_y - toe_y), "x": sum(xs_) / len(xs_),
               "toe_y": toe_y + 0.008, "heel_back_y": heel_y - 0.004, "xin": min(xs_, key=lambda x: abs(x)), "xout": max(xs_, key=lambda x: abs(x))}

# Reset MPFB pose; it will be keyed from the control skeleton.
for p in PB: p.matrix_basis = Matrix()
vl.update()

# ---------------------------------------------------------------- 2. control skeleton
ctl_data = bpy.data.armatures.new("ctl"); ctl = bpy.data.objects.new("ctl", ctl_data)
sc.collection.objects.link(ctl); vl.objects.active = ctl
bpy.ops.object.mode_set(mode="EDIT")
E = ctl_data.edit_bones
def bone(name, h, t, parent=None):
    b = E.new(name); b.head, b.tail = h, t
    if (b.tail - b.head).length < 1e-4: b.tail = b.head + Vector((0, 0, 0.05))
    if parent: b.parent = E[parent]
    return b
hip_c = J["spine05"][0]      # true pelvis joint (MPFB "root" is a placement bone 7 cm behind it)
bone("root", Vector((hip_c.x, hip_c.y, 0)), Vector((hip_c.x, hip_c.y, 0.1)))
bone("hips", hip_c, J["spine05"][0] + Vector((0, 0, 0.08)), "root")
bone("spine", J["spine05"][0], J["spine02"][0], "hips")
bone("chest", J["spine02"][0], J["neck01"][0], "spine")
bone("neck", J["neck01"][0], J["head"][0], "chest")
bone("head", J["head"][0], J["head"][1], "neck")
for S in "LR":
    bone(f"shoulder.{S}", J[f"clavicle.{S}"][0], J[f"upperarm01.{S}"][0], "chest")
    bone(f"upperarm.{S}", J[f"upperarm01.{S}"][0], J[f"lowerarm01.{S}"][0], f"shoulder.{S}")
    bone(f"forearm.{S}", J[f"lowerarm01.{S}"][0], J[f"wrist.{S}"][0], f"upperarm.{S}")
    bone(f"hand.{S}", J[f"wrist.{S}"][0], J[f"finger3-1.{S}"][0], f"forearm.{S}")
    bone(f"thigh.{S}", J[f"upperleg01.{S}"][0], J[f"lowerleg01.{S}"][0], "hips")
    bone(f"shin.{S}", J[f"lowerleg01.{S}"][0], J[f"foot.{S}"][0], f"thigh.{S}")
    bone(f"foot.{S}", J[f"foot.{S}"][0], J[f"toe3-1.{S}"][0], f"shin.{S}")
bpy.ops.object.mode_set(mode="OBJECT")
ctl.hide_render = True
CMAP = {"hips": ["root"], "spine": ["spine05"], "chest": ["spine02"], "neck": ["neck01"], "head": ["head"]}
for S in "LR":
    CMAP.update({f"shoulder.{S}": [f"clavicle.{S}"], f"upperarm.{S}": [f"upperarm01.{S}"],
                 f"forearm.{S}": [f"lowerarm01.{S}"], f"hand.{S}": [f"wrist.{S}"],
                 f"thigh.{S}": [f"upperleg01.{S}"], f"shin.{S}": [f"lowerleg01.{S}"], f"foot.{S}": [f"foot.{S}"]})
MAP = {m: c for c, ms in CMAP.items() for m in ms}

# ---------------------------------------------------------------- 3. gait on the control skeleton
coll = sc.collection
k = mh_build_h = (J["head"][1].z) / 1.75
R = anim.Rig(ctl, coll, k)
st = gait.Style(frames=27, stride=1.0, arm=0.95, elbow=16, lean=2.5, pelvis_yaw=4.0, pelvis_roll=3.2, head_down=2.5, arm_out=5.0)
W = gait.Walker(R, st)
for S in "LR":
    ank = R.rest[f"foot.{S}"][0]
    W.pts[S] = {"heel": Vector((feet[S]["x"], feet[S]["heel_y"], zmin_shoe)),
                "ball": Vector((feet[S]["x"], feet[S]["ball_y"], zmin_shoe)),
                # clearance-only points: the real shoe outline
                "toe": Vector((feet[S]["x"], feet[S]["toe_y"], zmin_shoe)),
                "heel_back": Vector((feet[S]["x"], feet[S]["heel_back_y"], zmin_shoe)),
                "ball_in": Vector((feet[S]["xin"], feet[S]["ball_y"], zmin_shoe)),
                "ball_out": Vector((feet[S]["xout"], feet[S]["ball_y"], zmin_shoe))}
tl = gait.Timeline([(0.6, 0, 90), (0.9, 0.55, 90), (3.4, 1, 90), (0.9, 0.3, 90), (0.6, 0, 90),
                    (2.6, 0.4, 270), (0.8, 1, 270), (2.2, 1, 270), (0.9, 0.3, 270), (0.7, 0, 270)])
frames = W.solve(tl)
end = W.bake(frames)
report = {"control_skeleton": W.measure(frames)}

# ---------------------------------------------------------------- 4. transfer to MPFB, bake keys
order = [b.name for b in rig.data.bones]   # parents precede children
CR3 = {b.name: b.matrix_local.to_3x3() for b in ctl_data.bones}
ID = Matrix.Identity(3)
for f in range(1, end + 1):
    sc.frame_set(f)
    D = {c: ctl.pose.bones[c].matrix.to_3x3() @ CR3[c].inverted() for c in CMAP}
    DN = {}
    for n in order:
        b = rig.data.bones[n]
        Db = D[MAP[n]] if n in MAP else (DN[b.parent.name][0] if b.parent else ID)
        DN[n] = (Db, Db @ N[n])
        P = DN[b.parent.name][1] if b.parent else ID
        L = R3[n].inverted() @ P.inverted() @ DN[n][1] @ R3[n]
        PB[n].rotation_quaternion = L.to_quaternion()
        PB[n].keyframe_insert("rotation_quaternion", frame=f)
    # MPFB root rotates about its own head; place it so the pelvis joint lands on the control hips.
    H = ctl.pose.bones["hips"].head
    off = REST["spine05"].translation - REST["root"].translation
    Hr = H - DN["root"][1] @ off
    PB["root"].location = R3["root"].inverted() @ (Hr - REST["root"].translation)
    PB["root"].keyframe_insert("location", frame=f)

# ---------------------------------------------------------------- 5. measure on the real shoes
def shoe_pts():
    dg = bpy.context.evaluated_depsgraph_get()
    me = shoe.evaluated_get(dg).to_mesh(); out = [shoe.matrix_world @ v.co for v in me.vertices]
    shoe.evaluated_get(dg).to_mesh_clear(); return out
# which shoe each vertex belongs to (rest side)
side = ["L" if v.co.x > 0 else "R" for v in shoe.data.vertices]
JOINTS = ["foot.L", "foot.R", "lowerleg01.L", "lowerleg01.R", "wrist.L", "wrist.R", "lowerarm01.L", "lowerarm01.R", "head", "spine05"]
jpos = {n: [] for n in JOINTS}
prev, worst, n3, low, hist, scuff = None, 0.0, 0, 9.0, [], []
for f in range(1, end + 1):
    sc.frame_set(f); pts = shoe_pts(); zf = min(p.z for p in pts)
    if zf < low:
        low = zf; li = min(range(len(pts)), key=lambda i: pts[i].z); Sx = side[li]
        fw = (rig.matrix_world.to_3x3() @ PB[f"foot.{Sx}"].matrix.to_3x3()).col[1].normalized()
        a_ = rig.matrix_world @ PB[f"foot.{Sx}"].head; rel = pts[li] - a_
        lowinfo = {"frame": f, "foot": Sx, "along_foot_m": round(rel.dot(fw), 3),
                   "sideways_m": round(rel.dot(Vector((0, 0, 1)).cross(fw).normalized()), 3)}
    ank = {S: rig.matrix_world @ PB[f"foot.{S}"].head for S in "LR"}
    for n in JOINTS: jpos[n].append(rig.matrix_world @ PB[n].head)
    on = {i for i, p in enumerate(pts) if p.z < 0.005}
    if prev is not None:
        for S in "LR":
            sp = (ank[S] - prev[2][S]).length
            common = [i for i in on & prev[1] if side[i] == S]
            d = max(((Vector((pts[i].x - prev[0][i].x, pts[i].y - prev[0][i].y))).length for i in common), default=0.0)
            if sp < 0.015:     # planted / pivoting foot
                worst = max(worst, d); n3 += d > 0.003; hist.append((round(d * 1000, 2), f, S))
            elif common:       # moving foot with sole within 5 mm of the floor
                scuff.append((round(d * 1000, 1), f, S))
    if 160 <= f <= 200 and prev is not None:
        fr_ = frames[f - 1]
        report.setdefault("turn_debug", []).append([f, round(fr_["u"], 3), round(fr_["A"], 2), round(fr_["heading"], 1),
            {S: [round((ank[S] - prev[2][S]).length * 1000, 1), round(min(pts[i].z for i in range(len(pts)) if side[i] == S) * 1000, 1),
                 "IK" if S in fr_.get("ik", {}) else "-"] for S in "LR"}])
    prev = (pts, on, ank)
# Pops: second difference of joint positions (a smooth motion changes speed gradually).
pops, jmax = [], {}
for n, ps in jpos.items():
    m = 0.0
    for i in range(1, len(ps) - 1):
        a2 = (ps[i + 1] - 2 * ps[i] + ps[i - 1]).length; m = max(m, a2)
        if a2 > 0.02: pops.append((round(a2 * 1000, 1), i + 1, n))
    jmax[n] = round(m * 1000, 1)
pel = jpos["spine05"]
spd = [((pel[i + 1] - pel[i]).xy).length * 24 for i in range(len(pel) - 1)]
steady = [spd[i] for i in range(48, 108)]   # full-speed stretch of the first leg (t = 2.0-4.5 s)
report["pelvis_speed_m_s_steady"] = {"min": round(min(steady), 3), "max": round(max(steady), 3), "mean": round(sum(steady) / len(steady), 3)}
report["joint_pops"] = {"frames_over_20mm_per_frame2": len(pops), "worst": sorted(pops, reverse=True)[:8], "max_per_joint_mm": jmax}
rootx = [frames[i]["root"].x for i in range(len(frames))]
report["shoe_mesh"] = {"planted_max_slide_per_frame_mm": round(worst * 1000, 2), "frames_with_slide_over_3mm": n3,
                       "lowest_shoe_point_mm": round(low * 1000, 1), "frames": end,
                       "worst_frames": sorted(hist, reverse=True)[:6],
                       "lowest_where": lowinfo, "swing_scuff_frames": len(scuff), "swing_scuff_examples": sorted(scuff, reverse=True)[:6]}
report["character"] = {"height_m": round(J["head"][1].z, 3), "assets": used, "skin": mh_build.SPEC["skin"],
                       "macro": mh_build.SPEC["macro"], "rig": mh_build.SPEC["rig"]}
report["solve_s"] = round(time.time() - t0, 1)

# ---------------------------------------------------------------- scene and render
fm = bpy.data.materials.new("floor"); fm.use_nodes = True; nt = fm.node_tree
ch = nt.nodes.new("ShaderNodeTexChecker"); ch.inputs["Scale"].default_value = 1.0
ch.inputs["Color1"].default_value = (0.30, 0.21, 0.14, 1); ch.inputs["Color2"].default_value = (0.17, 0.12, 0.08, 1)
tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (4, 4, 4)
nt.links.new(tc.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs[0], ch.inputs["Vector"])
bs = nt.nodes["Principled BSDF"]; nt.links.new(ch.outputs["Color"], bs.inputs["Base Color"]); bs.inputs["Roughness"].default_value = 0.55
bpy.ops.mesh.primitive_plane_add(size=1); fl = bpy.context.active_object; fl.scale = (40, 16, 1)
bpy.ops.object.transform_apply(scale=True); fl.data.materials.append(fm)
wmat = bpy.data.materials.new("wall"); wmat.use_nodes = True; wmat.node_tree.nodes["Principled BSDF"].inputs[0].default_value = (0.70, 0.62, 0.52, 1)
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 3.0, 4.0), rotation=(math.radians(90), 0, 0)); wall = bpy.context.active_object
wall.scale = (40, 8, 1); wall.data.materials.append(wmat)
def light(name, loc, rot, energy, size, color):
    ld = bpy.data.lights.new(name, "AREA"); ld.energy = energy; ld.color = color; ld.size = size
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o)
light("key", (-2, -3, 4.0), (40, 0, -25), 700, 4, (1, 0.93, 0.84))
light("fill", (3, -4, 2.0), (70, 0, 35), 220, 5, (0.85, 0.9, 1))
light("top", (0, 0.5, 3.2), (0, 0, 0), 250, 6, (1, 0.97, 0.92))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.12, 0.11, 0.1, 1)
ORIGIN = Vector((-3.0, 0, 0))
for o in (rig, ctl): o.location = ORIGIN
for c in R.ctrl.values():
    pass  # controllers are parented to ctl
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); cam.data.lens = 50; sc.collection.objects.link(cam); sc.camera = cam
xs = [ORIGIN.x + x for x in rootx]; cx = (min(xs) + max(xs)) / 2; width = (max(xs) - min(xs)) + 1.6
dist = max(5.0, width * 50 / 36 / (1.0 if VIEW == 0 else 1.15))
if os.environ.get("VP_CAM"): cx, dist = map(float, os.environ["VP_CAM"].split(","))
report["camera_cx_dist"] = [round(cx, 4), round(dist, 4)]
a = math.radians(VIEW); target = Vector((cx, 0.2, 0.85))
cam.location = target + Vector((dist * math.sin(a), -dist * math.cos(a), 0.55))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.render.resolution_x = int(1280 * RES); sc.render.resolution_y = int(540 * RES)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"
cy = sc.cycles; cy.max_bounces = 4; cy.diffuse_bounces = 2; cy.glossy_bounces = 2; cy.transmission_bounces = 2
cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.04; sc.render.use_persistent_data = True
sc.frame_start, sc.frame_end = 1, int(os.environ.get("VP_END", end))
sc.render.filepath = os.path.join(OUT, "f_####")
json.dump(report, open(os.path.join(OUT, "walk_report.json"), "w"), indent=1)
print("REPORT", json.dumps({k_: v for k_, v in report.items() if k_ != "character"}))
if os.environ.get("VP_SAVE"):
    bpy.ops.wm.save_as_mainfile(filepath=os.environ["VP_SAVE"])
if "--norender" not in argv:
    t1 = time.time(); bpy.ops.render.render(animation=True)
    print("RENDER", round((time.time() - t1) / (sc.frame_end - sc.frame_start + 1), 2))
