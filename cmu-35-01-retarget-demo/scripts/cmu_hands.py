# Per-frame finger clearance against the clothing (mh_hands method) for a baked walk .blend.
# Usage: cmu_hands.py -- BLEND OUTJSON [STEP]. Created By Shane BlackbuRn
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy, numpy as np
from mathutils.bvhtree import BVHTree
argv = sys.argv[sys.argv.index("--") + 1:]; bpy.ops.wm.open_mainfile(filepath=argv[0]); OUTJ = argv[1]
STEP = int(argv[2]) if len(argv) > 2 else 1
sc = bpy.context.scene; vl = bpy.context.view_layer
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
bm = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == rig and any(m.type == "MASK" for m in o.modifiers))
jeans = next(o for o in bpy.data.objects if o.name.endswith("male_casualsuit03"))
bones = set(rig.data.bones.keys()); gi = {g.index: g.name for g in bm.vertex_groups}
def dom(v):
    g = [g for g in v.groups if gi[g.group] in bones]
    return gi[max(g, key=lambda x: x.weight).group] if g else None
masks = [m for m in bm.modifiers if m.type == "MASK" and m.show_viewport]
IDX = {}
for S in "LR":
    hg = {n for n in bones if n.endswith("." + S) and n.startswith("finger") and not n.startswith("finger1-1")}
    IDX[S] = [v.index for v in bm.data.vertices if dom(v) in hg]
res = {"L": [], "R": []}; worst = {"L": (9, None), "R": (9, None)}
for f in range(sc.frame_start, sc.frame_end + 1, STEP):
    sc.frame_set(f)
    for m in masks: m.show_viewport = True
    vl.update(); dg = bpy.context.evaluated_depsgraph_get()
    je = jeans.evaluated_get(dg); jm = je.to_mesh()
    tree = BVHTree.FromPolygons([jeans.matrix_world @ v.co for v in jm.vertices], [p.vertices[:] for p in jm.polygons]); je.to_mesh_clear()
    for m in masks: m.show_viewport = False
    vl.update(); dg = bpy.context.evaluated_depsgraph_get()
    he = bm.evaluated_get(dg); hm = he.to_mesh()
    for S in "LR":
        w, nin = 9.0, 0
        for i in IDX[S]:
            p = bm.matrix_world @ hm.vertices[i].co
            loc, nrm, fi, dist = tree.find_nearest(p)
            if loc is None: continue
            sd = (p - loc).dot(nrm)
            if (p - loc).length > 1.5 * abs(sd) + 0.002: continue      # open cloth edge, not a penetration
            if p.z < 1.0:
                if sd < 0: nin += 1
                w = min(w, sd)
        res[S].append((f, round(w * 1000, 1), nin))
        if w < worst[S][0]: worst[S] = (w, f)
    he.to_mesh_clear()
for m in masks: m.show_viewport = True
out = {S: {"min_clearance_mm": round(worst[S][0] * 1000, 1), "at_frame": worst[S][1],
           "frames_with_any_vertex_inside": sum(1 for r in res[S] if r[2] > 0), "frames_checked": len(res[S]),
           "per_frame": res[S]} for S in "LR"}
json.dump(out, open(OUTJ, "w"))
print("HANDS", {S: {k: v for k, v in out[S].items() if k != "per_frame"} for S in "LR"})
