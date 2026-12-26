# Rig and deformation checks for the MPFB test character, in the neutral stance:
# skeleton/shoulder alignment, arm rotations, skin weights, clothing deformation, A-pose images.
# Usage: mh_check.py -- OUT [walk.blend frames...]. Created By Shane BlackbuRn
import sys, os, math, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
argv = sys.argv[sys.argv.index("--") + 1:]; OUT = argv[0]; os.makedirs(OUT, exist_ok=True)
import mh_build, mh_neutral
rig, bm, used = mh_build.build()
vl = bpy.context.view_layer; vl.update()
rep = {}

def deg(a, b): return round(math.degrees(a.angle(b)), 1)
def evmesh(o):
    dg = bpy.context.evaluated_depsgraph_get(); e = o.evaluated_get(dg); me = e.to_mesh()
    vs = [o.matrix_world @ v.co for v in me.vertices]; fs = [tuple(p.vertices) for p in me.polygons]
    e.to_mesh_clear(); return vs, fs

# ---- 3. skin weights (rest data)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
W = {}
for o in meshes:
    arms = [m for m in o.modifiers if m.type == "ARMATURE"]
    names = {g.index: g.name for g in o.vertex_groups}
    bones = set(rig.data.bones.keys())
    unweighted, badsum, maxinf = 0, 0, 0
    for v in o.data.vertices:
        ws = [(names[g.group], g.weight) for g in v.groups if names.get(g.group) in bones and g.weight > 1e-4]
        if not ws: unweighted += 1; continue
        maxinf = max(maxinf, len(ws)); s = sum(w for _, w in ws)
        if abs(s - 1) > 0.02: badsum += 1
    # L/R symmetry: total weight per mirrored group pair
    tot = {}
    for v in o.data.vertices:
        for g in v.groups:
            n = names.get(g.group)
            if n in bones: tot[n] = tot.get(n, 0) + g.weight
    asym = []
    for n, t in tot.items():
        if n.endswith(".L"):
            r = tot.get(n[:-2] + ".R", 0)
            if max(t, r) > 5 and abs(t - r) / max(t, r) > 0.05: asym.append((n, round(t, 1), round(r, 1)))
    others = [m.type for m in o.modifiers]
    W[o.name] = {"verts": len(o.data.vertices), "armature_modifier": [(m.object.name if m.object else None, m.use_deform_preserve_volume) for m in arms],
                 "modifiers": others, "unweighted_verts": unweighted, "weight_sum_off_by_2pct": badsum,
                 "max_influences": maxinf, "LR_weight_asymmetry_over_5pct": asym[:8]}
rep["skin_weights"] = W

# ---- 1/2. skeleton alignment and arm rotations, in the neutral stance
N, J = mh_neutral.apply(rig)
masks = [m for m in bm.modifiers if m.type == "MASK"]
for m in masks: m.show_viewport = False
vl.update(); bvs, bfs = evmesh(bm)
for m in masks: m.show_viewport = True
vl.update()
tree = BVHTree.FromPolygons(bvs, bfs)
def inside(p):
    """Ray parity test against the body surface (6 directions, majority vote)."""
    votes = 0
    for d in (Vector((1, 0, 0)), Vector((-1, 0, 0)), Vector((0, 1, 0)), Vector((0, -1, 0)), Vector((0, 0, 1)), Vector((0, 0, -1))):
        n, o = 0, p.copy()
        for _ in range(20):
            hit = tree.ray_cast(o, d)
            if hit[0] is None: break
            n += 1; o = hit[0] + d * 1e-4
        votes += n % 2
    return votes >= 4
key = ["root", "spine05", "spine02", "neck01", "head", "clavicle.L", "upperarm01.L", "lowerarm01.L", "wrist.L",
       "clavicle.R", "upperarm01.R", "lowerarm01.R", "wrist.R", "upperleg01.L", "lowerleg01.L", "foot.L",
       "upperleg01.R", "lowerleg01.R", "foot.R"]
align = {}
for n in key:
    h = J[n][0]; loc, nrm, idx, dist = tree.find_nearest(h)
    align[n] = {"head": [round(x, 3) for x in h], "inside_body": inside(h), "depth_mm": round(dist * 1000, 1)}
rep["joint_alignment"] = align
sh = {S: J[f"upperarm01.{S}"][0] for S in "LR"}
rep["shoulders"] = {"height_diff_mm": round((sh["L"].z - sh["R"].z) * 1000, 1), "mirror_error_mm": round((sh["L"] - Vector((-sh["R"].x, sh["R"].y, sh["R"].z))).length * 1000, 1),
                    "width_m": round(sh["L"].x - sh["R"].x, 3)}
down = Vector((0, 0, -1)); arms = {}
for S in "LR":
    u = J[f"lowerarm01.{S}"][0] - J[f"upperarm01.{S}"][0]; f = J[f"wrist.{S}"][0] - J[f"lowerarm01.{S}"][0]
    xr = rig.pose.bones[f"lowerarm01.{S}"].matrix.to_3x3().col[0]; xr_u = rig.pose.bones[f"upperarm01.{S}"].matrix.to_3x3().col[0]
    arms[S] = {"upperarm_from_vertical_deg": deg(u, down), "elbow_bend_deg": deg(u, f),
               "forearm_twist_vs_upperarm_deg": deg(xr, xr_u),
               "upperarm_dir": [round(x, 3) for x in u.normalized()], "forearm_dir": [round(x, 3) for x in f.normalized()]}
rep["arms_neutral"] = arms
legs = {}
for S in "LR":
    t = J[f"lowerleg01.{S}"][0] - J[f"upperleg01.{S}"][0]; s = J[f"foot.{S}"][0] - J[f"lowerleg01.{S}"][0]
    legs[S] = {"thigh_from_vertical_deg": deg(t, down), "knee_bend_deg": deg(t, s), "ankle_gap_m": None}
legs["ankle_gap_m"] = round(J["foot.L"][0].x - J["foot.R"][0].x, 3)
rep["legs_neutral"] = legs

# ---- 4. clothing deformation: skin through cloth and cloth through shoes/floor
def poke(cloth_name, body_vs, body_tree_src):
    co = next(o for o in meshes if o.name.endswith(cloth_name))
    cvs, cfs = evmesh(co); ctree = BVHTree.FromPolygons(cvs, cfs)
    # body vertices that MPFB keeps visible (not masked) and that lie closer to the cloth's outside
    vis = bm.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    # cloth faces touching an open edge (cuffs, collar, hems) are excluded: skin is meant to show there
    from collections import Counter
    ec = Counter(tuple(sorted((f[i], f[(i + 1) % len(f)]))) for f in cfs for i in range(len(f)))
    bverts = {v for e, c in ec.items() if c == 1 for v in e}
    near_edge = set()
    for fi, f in enumerate(cfs):
        c = sum((cvs[i] for i in f), Vector()) / len(f)
        if any((cvs[b] - c).length < 0.03 for b in bverts if abs(cvs[b].z - c.z) < 0.03):
            near_edge.add(fi)
    n_out, worst, where = 0, 0.0, []
    for v in vis.vertices:
        p = bm.matrix_world @ v.co
        loc, nrm, idx, d = ctree.find_nearest(p, 0.03)
        if loc is None or idx in near_edge: continue
        s = (p - loc).dot(nrm)
        if s > 0.001: n_out += 1; worst = max(worst, s); where.append([round(x, 2) for x in p])
    bm.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh_clear()
    return {"skin_through_cloth_verts_excl_openings": n_out, "worst_mm": round(worst * 1000, 1), "examples": where[:6]}
rep["clothing_neutral"] = {c: poke(c, None, None) for c in ("male_casualsuit03", "shoes01")}
lo = min(evmesh(next(o for o in meshes if o.name.endswith("shoes01")))[0], key=lambda v: v.z).z
rep["clothing_neutral"]["lowest_shoe_point_mm"] = round(lo * 1000, 1)

# ---- 5. images: neutral A-pose turnaround + X-ray with skeleton
sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"; sc.render.resolution_x, sc.render.resolution_y = 600, 900
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.82, 0.8, 0.77, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.35
bpy.ops.mesh.primitive_plane_add(size=20); fl = bpy.context.active_object
fm = bpy.data.materials.new("fl"); fm.use_nodes = True; fm.node_tree.nodes["Principled BSDF"].inputs[0].default_value = (0.55, 0.52, 0.48, 1); fl.data.materials.append(fm)
def light(n, loc, rot, e, s, col):
    d = bpy.data.lights.new(n, "AREA"); d.energy = e; d.size = s; d.color = col
    o = bpy.data.objects.new(n, d); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o)
light("key", (-2.2, -2.8, 3.2), (50, 0, -38), 650, 2.5, (1, 0.95, 0.88))
light("fill", (2.8, -2.2, 1.8), (70, 0, 52), 220, 3, (0.88, 0.92, 1))
light("rim", (0.5, 3, 2.6), (-55, 0, 170), 380, 2, (1, 1, 1))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); cam.data.lens = 70; sc.collection.objects.link(cam); sc.camera = cam
def shoot(name, a, dist=4.6, tz=0.92):
    r = math.radians(a); t = Vector((0, 0, tz))
    cam.location = t + Vector((math.sin(r) * dist, -math.cos(r) * dist, 0.15))
    cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(OUT, name); bpy.ops.render.render(write_still=True)
if os.environ.get("NO_IMG"):
    json.dump(rep, open(os.path.join(OUT, "rig_check.json"), "w"), indent=1); print("CHECK", json.dumps(rep)); sys.exit(0)
for a in (0, 35, 90, 180): shoot(f"neutral_{a:03d}.png", a)
shoot("neutral_shoulders_front.png", 0, 1.6, 1.35); shoot("neutral_shoulders_back.png", 180, 1.6, 1.35)
# X-ray: meshes as faint glass, skeleton as red sticks with yellow joints
xm = bpy.data.materials.new("xray"); xm.use_nodes = True; nt = xm.node_tree
bsdf = nt.nodes["Principled BSDF"]; bsdf.inputs["Base Color"].default_value = (0.8, 0.85, 0.9, 1); bsdf.inputs["Alpha"].default_value = 0.18
for o in meshes:
    o.data.materials.clear() if False else None
    for i in range(len(o.material_slots)): o.material_slots[i].material = xm
    if not o.material_slots: o.data.materials.append(xm)
rm = bpy.data.materials.new("bone"); rm.use_nodes = True; rm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.9, 0.05, 0.03, 1)
rm.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (0.9, 0.05, 0.03, 1); rm.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 2
ym = bpy.data.materials.new("joint"); ym.use_nodes = True; ym.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (1, 0.8, 0.05, 1); ym.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 3
chain = [("root", "spine05"), ("spine05", "spine02"), ("spine02", "neck01"), ("neck01", "head")]
for S in "LR":
    chain += [("spine02", f"clavicle.{S}"), (f"clavicle.{S}", f"upperarm01.{S}"), (f"upperarm01.{S}", f"lowerarm01.{S}"),
              (f"lowerarm01.{S}", f"wrist.{S}"), (f"wrist.{S}", f"finger3-1.{S}"), ("root", f"upperleg01.{S}"),
              (f"upperleg01.{S}", f"lowerleg01.{S}"), (f"lowerleg01.{S}", f"foot.{S}"), (f"foot.{S}", f"toe3-1.{S}")]
hd = J["head"][1]
for a_, b_ in chain + [("head", None)]:
    p, q = J[a_][0], (J[b_][0] if b_ else hd)
    d = q - p
    bpy.ops.mesh.primitive_cylinder_add(radius=0.008, depth=d.length, location=(p + q) / 2)
    c = bpy.context.active_object; c.rotation_euler = d.to_track_quat("Z", "Y").to_euler(); c.data.materials.append(rm)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.016, location=p); bpy.context.active_object.data.materials.append(ym)
for a in (0, 90): shoot(f"xray_{a:03d}.png", a)
json.dump(rep, open(os.path.join(OUT, "rig_check.json"), "w"), indent=1)
print("CHECK", json.dumps(rep))
