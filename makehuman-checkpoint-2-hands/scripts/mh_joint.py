import sys, os
sys.path.insert(0, "/tmp/claude-0/s/683851239547/scratchpad/blender")
import mpfb_boot, bpy
from mathutils import Vector
import mh_build
rig, bm, used = mh_build.build()
bpy.context.view_layer.update()
groups = [g.name for g in bm.vertex_groups]
print("GROUPS non-bone", [g for g in groups if g not in rig.data.bones][:60])
idx = {g.index: g.name for g in bm.vertex_groups}
for m in bm.modifiers: m.show_viewport = (m.type == "ARMATURE")
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get(); me = bm.evaluated_get(dg).to_mesh()
co = [v.co.copy() for v in me.vertices]
print("evaluated verts", len(co), "base", len(bm.data.vertices), "shape keys", len(bm.data.shape_keys.key_blocks) if bm.data.shape_keys else 0)
acc = {}
for v in bm.data.vertices:
    for g in v.groups:
        n = idx[g.group]
        if n.startswith("joint-") and g.weight > 0.5:
            a = acc.setdefault(n, [Vector(), 0]); a[0] += co[v.index]; a[1] += 1
cent = {n: a[0] / a[1] for n, a in acc.items()}
print("JOINT HELPERS", len(cent))
worst = 0
for b in rig.data.bones:
    h = rig.matrix_world @ b.head_local
    d, n = min(((h - (bm.matrix_world @ c)).length, n) for n, c in cent.items())
    if b.name in ("root","spine05","spine02","neck01","head","clavicle.L","upperarm01.L","lowerarm01.L","wrist.L","upperleg01.L","lowerleg01.L","foot.L","upperleg01.R","foot.R","clavicle.R","upperarm01.R"):
        print(f"  {b.name:14s} nearest helper {n:28s} {d*1000:6.1f} mm")
    worst = max(worst, d) if not any(k in b.name for k in ("oris","tongue","levator","special","risorius","temporalis","oculi","orbicularis","jaw","breast")) else worst
print("WORST body bone head to nearest joint helper mm", round(worst*1000,1))
rows = []
for b in rig.data.bones:
    if any(k in b.name for k in ("oris","tongue","levator","special","risorius","temporalis","oculi","orbicularis","jaw","breast")): continue
    h = rig.matrix_world @ b.head_local
    d, n = min(((h - (bm.matrix_world @ c)).length, n) for n, c in cent.items())
    rows.append((d, b.name, n))
rows.sort(reverse=True)
print("OUTLIERS", [(round(d*1000,1), b, n) for d, b, n in rows[:12]])
print("COUNT under 1mm", sum(d < 0.001 for d, _, _ in rows), "of", len(rows))
