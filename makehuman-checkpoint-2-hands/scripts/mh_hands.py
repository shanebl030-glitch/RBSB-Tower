# D-B4: hand and finger refinement check for the MPFB test character (isolated).
# Usage: mh_hands.py -- OUT VARIANT(before|after) [--norender]. Measures hand proportions on the
# shaped body and renders hand close-ups plus a full-body view. Created By Shane BlackbuRn
import sys, os, math, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]; OUT, VAR = argv[0], argv[1]; os.makedirs(OUT, exist_ok=True)
import mh_build, mh_neutral
VARIANTS = {
    "before": {"targets": {}, "curl": 1.0, "thumb": 10.0, "bases": ((2, 14), (3, 18), (4, 22), (5, 26)),
               "profile": ((1, 1.0), (2, 1.3), (3, 1.0))},
    "after": {"targets": {f"hands/{s}-hand-scale-decr": 0.30 for s in "lr"} |
                         {f"hands/{s}-hand-fingers-length-incr": 0.45 for s in "lr"} |
                         {f"hands/{s}-hand-fingers-diameter-decr": 0.50 for s in "lr"} |
                         {"hands/measure-wrist-circ-decr": 0.35},
              "arm_out": 0.20, "wrist_out": 0.22, "curl": 1.0, "thumb": 12.0, "bases": ((2, 9), (3, 13), (4, 17), (5, 21)),
              "profile": ((1, 0.9), (2, 1.5), (3, 1.15))},
}
V = VARIANTS[VAR]
spec = dict(mh_build.SPEC); spec["targets"] = V["targets"]
rig, bm, used = mh_build.build(spec)
for k in ("ARM_OUT", "WRIST_OUT"):
    if k.lower() in V: setattr(mh_neutral, k, V[k.lower()])
    if os.environ.get(k): setattr(mh_neutral, k, float(os.environ[k]))
rep_pose = {"arm_out": mh_neutral.ARM_OUT, "wrist_out": mh_neutral.WRIST_OUT}
mh_neutral.CURL, mh_neutral.THUMB, mh_neutral.BASES, mh_neutral.CURL_PROFILE = V["curl"], V["thumb"], V["bases"], V["profile"]
vl = bpy.context.view_layer; vl.update()

# ---- measurements in the rest pose (bones are fitted to the shaped body)
Bn = rig.data.bones; W = rig.matrix_world
def P(n, tail=False): return W @ (Bn[n].tail_local if tail else Bn[n].head_local)
mods = [(m, m.show_viewport) for m in bm.modifiers]
for m, _ in mods: m.show_viewport = False            # shaped body only: no clothing masks, no armature
vl.update(); dg = bpy.context.evaluated_depsgraph_get()
ev = bm.evaluated_get(dg); me = ev.to_mesh()
stature = max(v.co.z for v in me.vertices) - min(v.co.z for v in me.vertices)
rep = {"pose": rep_pose, "variant": VAR, "targets": V["targets"], "stature_m": round(stature, 3)}
for S in ("L", "R"):
    wr = P(f"wrist.{S}"); tip = P(f"finger3-3.{S}", True)
    hand_len = (tip - wr).length
    mid_len = (tip - P(f"finger3-1.{S}")).length
    k2, k5 = P(f"finger2-1.{S}"), P(f"finger5-1.{S}")
    across = (k5 - k2).normalized(); along = (tip - wr).normalized(); normal = along.cross(across).normalized()
    kmid = (k2 + k5) / 2
    gi = {g.index: g.name for g in bm.vertex_groups}
    hand_groups = {n for n in gi.values() if n.endswith("." + S) and (n.startswith("finger") or n.startswith("wrist") or n.startswith("metacarpal"))}
    bones = set(Bn.keys())
    def dom(v):
        g = [g for g in v.groups if gi[g.group] in bones]
        return gi[max(g, key=lambda x: x.weight).group] if g else None
    assert len(me.vertices) == len(bm.data.vertices)
    vs = [me.vertices[v.index] for v in bm.data.vertices if dom(v) in hand_groups]
    palm_groups = {n for n in hand_groups if not (n.startswith('finger1-') or n.startswith('metacarpal1'))}
    pvs = [me.vertices[v.index] for v in bm.data.vertices if dom(v) in palm_groups]
    band = [W @ v.co for v in pvs if abs((W @ v.co - kmid).dot(along)) < 0.012]
    width = max(c.dot(across) for c in band) - min(c.dot(across) for c in band) if band else 0
    thick = max(c.dot(normal) for c in band) - min(c.dot(normal) for c in band) if band else 0
    rep[S] = {"hand_length_mm": round(hand_len * 1000), "hand_length_pct_stature": round(100 * hand_len / stature, 1),
              "middle_finger_mm": round(mid_len * 1000), "middle_finger_pct_hand": round(100 * mid_len / hand_len, 1),
              "palm_width_at_knuckles_mm": round(width * 1000), "palm_width_pct_hand": round(100 * width / hand_len, 1),
              "palm_thickness_at_knuckles_mm": round(thick * 1000), "hand_verts": len(vs)}
ev.to_mesh_clear()
for m, sv in mods: m.show_viewport = sv
vl.update()
rep["note"] = "Bone-based lengths (wrist joint to middle fingertip; knuckle joint to fingertip) are not the same landmarks as anthropometric surveys (wrist crease, finger crease), so compare before/after, not survey tables."
N, J = mh_neutral.apply(rig); vl.update()
# ---- clearance: posed hand surface vs jeans/thigh surface (negative = hand inside the jeans)
from mathutils.bvhtree import BVHTree
dg = bpy.context.evaluated_depsgraph_get()
jeans = next(o for o in bpy.data.objects if o.name.endswith("male_casualsuit03"))
je = jeans.evaluated_get(dg); jm = je.to_mesh()
tree = BVHTree.FromPolygons([jeans.matrix_world @ v.co for v in jm.vertices], [p.vertices[:] for p in jm.polygons])
masks = [m for m in bm.modifiers if m.type == 'MASK' and m.show_viewport]
for m in masks: m.show_viewport = False
vl.update(); dg = bpy.context.evaluated_depsgraph_get()
he = bm.evaluated_get(dg); hm = he.to_mesh(); assert len(hm.vertices) == len(bm.data.vertices)
gi = {g.index: g.name for g in bm.vertex_groups}; bones = set(Bn.keys())
def dom(v):
    g = [g for g in v.groups if gi[g.group] in bones]
    return gi[max(g, key=lambda x: x.weight).group] if g else None
for S in ("L", "R"):
    hg = {n for n in bones if n.endswith("." + S) and n.startswith("finger") and not n.startswith("finger1-1")}   # fingers only (thumb base excluded: under the cuff): wrist/palm sit inside the cuff by design
    idx = [v.index for v in bm.data.vertices if dom(v) in hg]
    worst, n_in, wat = 9.0, 0, None
    for i in idx:
        p = bm.matrix_world @ hm.vertices[i].co
        loc, nrm, fi, dist = tree.find_nearest(p)
        if loc is None: continue
        sd = (p - loc).dot(nrm)
        if (p - loc).length > 1.5 * abs(sd) + 0.002: continue   # offset not along the normal: open cloth edge (hem, cuff), not a penetration
        # the shirt/jeans normals point outward; only count points near the leg, not the cuff
        if p.z < 1.0 and sd < 0: n_in += 1
        if p.z < 1.0 and sd < worst: worst = sd; wat = (dom(bm.data.vertices[i]), tuple(round(x, 3) for x in p), tuple(round(x, 3) for x in loc), fi)
    rep[S]["worst_at"] = wat if worst < 0 else None
    rep[S]["hand_vs_clothes_min_mm"] = round(worst * 1000, 1); rep[S]["hand_verts_inside_clothes"] = n_in
je.to_mesh_clear(); he.to_mesh_clear()
for m in masks: m.show_viewport = True
vl.update()
json.dump(rep, open(os.path.join(OUT, f"hands_{VAR}.json"), "w"), indent=1); print("HANDS", json.dumps(rep))
if "--norender" in argv: sys.exit(0)

# ---- renders
sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = int(os.environ.get("VP_SAMPLES", 48)); sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.82, 0.8, 0.77, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.35
def light(n, loc, rot, e, s, col):
    d = bpy.data.lights.new(n, "AREA"); d.energy = e; d.size = s; d.color = col
    o = bpy.data.objects.new(n, d); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o)
light("key", (-2.2, -2.8, 3.2), (50, 0, -38), 650, 2.5, (1, 0.95, 0.88))
light("fill", (2.8, -2.2, 1.8), (70, 0, 52), 220, 3, (0.88, 0.92, 1))
light("rim", (0.5, 3, 2.6), (-55, 0, 170), 380, 2, (1, 1, 1))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
PB = rig.pose.bones
hc = (rig.matrix_world @ PB["wrist.R"].head + rig.matrix_world @ PB["finger3-3.R"].tail) / 2
def shoot(name, t, offset, lens, rx, ry):
    sc.render.resolution_x, sc.render.resolution_y = rx, ry; cam.data.lens = lens
    cam.location = t + Vector(offset); cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(OUT, f"{VAR}_{name}.png"); bpy.ops.render.render(write_still=True)
shoot("hand_outside", hc, (-0.55, -0.05, 0.02), 85, 700, 700)    # back of right hand, from the character's right
shoot("hand_front", hc, (-0.08, -0.55, 0.02), 85, 700, 700)      # from the front
shoot("hand_inside", hc, (0.12, -0.35, -0.30), 85, 700, 700)     # palm side, from below and in front
shoot("body_035", Vector((0, 0, 0.92)), (math.sin(math.radians(35)) * 4.6, -math.cos(math.radians(35)) * 4.6, 0.15), 70, 600, 900)
print("DONE")
