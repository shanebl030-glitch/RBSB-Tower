# Re-import the exported GLB and measure: pelvis travel over the loop, facing, height. Created By Shane BlackbuRn
import sys, bpy, json
glb = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); sc = bpy.context.scene
act = rig.animation_data.action; print("ACTION", act.name, act.frame_range[:], "bones", len(rig.pose.bones))
pb = rig.pose.bones.get("spine05") or rig.pose.bones[0]
out = {}


for f in (1, 7, 14, 20, 27):
    sc.frame_set(f); h = rig.matrix_world @ pb.head; t = rig.matrix_world @ rig.pose.bones["head"].tail if "head" in rig.pose.bones else h
    out[f] = [round(v, 3) for v in h]
print("PELVIS", json.dumps(out)); print("ROOT_OBJ", [o.name for o in bpy.data.objects if o.parent is None], [tuple(round(v,3) for v in o.location) for o in bpy.data.objects if o.parent is None])
sc.frame_set(1); print("TOES", [tuple(round(v,3) for v in rig.matrix_world @ rig.pose.bones[n].tail) for n in ("toe1-1.L",) if n in rig.pose.bones], "FOOT", tuple(round(v,3) for v in rig.matrix_world @ rig.pose.bones["foot.L"].head))
