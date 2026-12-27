# Build the PoC's PRIVATE assets from the approved seam-blended loop (never committed to public GitHub):
#   assets/walk_sprites.png + walk_meta.json : 34-frame profile walk cycle (30 fps) rendered with a constant-speed camera,
#       so a sprite moved at the captured mean speed keeps its planted feet still on the floor.
#   assets/walk_lod.glb : reduced-detail skinned character + the same cycle, travel removed (in place).
# Usage (Blender python): export_assets.py -- LOOP_BLEND OUT_ASSETS_DIR. Created By Shane BlackbuRn
import sys, os, json, math
sys.path.insert(0, "/tmp/claude-0/s/683851239547/scratchpad/blender")
import mpfb_boot, bpy, numpy as np
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]; BL, OUT = argv[0], argv[1]; os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=BL)
sc = bpy.context.scene; rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); PB = rig.pose.bones
L = 136; FPS_OUT = 30; STEP = 120 // FPS_OUT
pel = []
for f in range(1, L + 2): sc.frame_set(f); pel.append(tuple(rig.matrix_world @ PB["spine05"].head))
pel = np.array(pel); d = pel[L] - pel[0]; speed = float(np.linalg.norm(d[:2]) / (L / 120.0))
# head-top height (for scale) from the evaluated meshes at frame 1
sc.frame_set(1); dg = bpy.context.evaluated_depsgraph_get(); top = 0.0
for o in bpy.data.objects:
    if o.type == "MESH" and o.visible_get():
        e = o.evaluated_get(dg); m = e.to_mesh(); top = max(top, max((o.matrix_world @ v.co).z for v in m.vertices)); e.to_mesh_clear()
# ---- sprites: orthographic profile (camera on the character's right; facing -Y shows as facing screen-right)
CW, CH, MARGIN = 160, 256, 8
pxm = (CH - 2 * MARGIN) / top                              # pixels per metre so head-top-to-sole fills the cell height minus margins
cam = bpy.data.objects.new("scam", bpy.data.cameras.new("scam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = CH / pxm
sc.render.resolution_x, sc.render.resolution_y = CW, CH; sc.render.film_transparent = True
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 64; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"
def light(name, loc, rot, energy, size):
    ld = bpy.data.lights.new(name, "AREA"); ld.energy = energy; ld.size = size
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o); return o
lights = [light("k", (-3, 1, 4), (0, -40, 15), 700, 4), light("f", (-4, -3, 2), (0, -70, -30), 220, 5), light("t", (0, 0, 3.2), (0, 0, 0), 250, 6)]
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True; sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.5, 0.5, 0.5, 1)
sc.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.4
zc = (CH / 2 - MARGIN) / pxm                               # sole line MARGIN px above the bottom edge
frames = list(range(1, L + 1, STEP))
for k, f in enumerate(frames):
    sc.frame_set(f); line = pel[0] + d * (f - 1) / L       # constant-speed camera
    cam.location = Vector((line[0] - 6.0, line[1], zc)); cam.rotation_euler = (math.radians(90), 0, math.radians(-90))
    for l, base in zip(lights, ((-3, 1, 4), (-4, -3, 2), (0, 0, 3.2))): l.location = Vector((base[0], line[1] + base[1], base[2]))
    sc.render.filepath = os.path.join(OUT, "_spr", f"f{k:02d}.png")
    if not (os.path.exists(sc.render.filepath) and os.environ.get("SPR_REUSE") == "1"): bpy.ops.render.render(write_still=True)
meta = {"credit": "Created By Shane BlackbuRn", "source": "CMU 35_01 stride (frames 121-256), approved retarget + 0.2 s seam blend",
        "frames": len(frames), "fps": FPS_OUT, "grid": [9, 4], "cell_px": [CW, CH], "char_height_px_in_cell": round(top * pxm, 2),
        "sole_y_px_in_cell": CH - MARGIN, "char_height_m": round(top, 4), "speed_mps": round(speed, 4), "stride_m": round(float(np.linalg.norm(d[:2])), 4),
        "anim_name": "walk_loop", "note": "private asset: not for public distribution"}
# ---- GLB: remove travel (in place), strip invisible-at-game-scale parts, reduce detail
act = rig.animation_data.action
from bpy_extras import anim_utils
R3root = rig.data.bones["root"].matrix_local.to_3x3()
inplace = pel[:L] - d[None, :] * (np.arange(L)[:, None] / L)            # pelvis with the travel removed
c0 = Vector((float(inplace[:, 0].mean()), float(inplace[:, 1].mean()), 0.0))   # centre the character on its origin
for f in range(1, L + 2):
    sc.frame_set(f); off = c0 + Vector((d[0], d[1], 0.0)) * ((f - 1) / L)
    PB["root"].location = PB["root"].location - R3root.inverted() @ off; PB["root"].keyframe_insert("location", frame=f)
for o in list(bpy.data.objects):
    if o.type == "MESH" and any(s in o.name for s in ("teeth", "tongue", "eyelashes", "eyebrow")): bpy.data.objects.remove(o)
for o in bpy.data.objects:
    if o.type == "LIGHT" or o.type == "CAMERA": o.hide_render = True
tris = {}
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    if o.data.shape_keys: bpy.ops.object.shape_key_remove(all=True, apply_mix=True)   # bake the current shape mix
    for m in list(o.modifiers):
        if m.type == "SUBSURF": o.modifiers.remove(m)
        elif m.type == "MASK": bpy.ops.object.modifier_apply(modifier=m.name)
    dm = o.modifiers.new("dec", "DECIMATE"); dm.ratio = 0.22 if o.name == "Human" else 0.5
    bpy.ops.object.modifier_move_to_index(modifier="dec", index=0); bpy.ops.object.modifier_apply(modifier="dec")
    tris[o.name] = sum(len(p.vertices) - 2 for p in o.data.polygons); o.select_set(False)
meta["glb_triangles"] = tris; meta["glb_triangles_total"] = sum(tris.values())
act.name = "walk_loop"
sc.frame_start, sc.frame_end = 1, L + 1                  # frame 137 == frame 1 (in place), so the loop wraps exactly
for o in bpy.data.objects: o.select_set(o.type in ("MESH", "ARMATURE"))
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "walk_lod.glb"), export_format="GLB", use_selection=True, export_animations=True,
                          export_frame_range=True, export_force_sampling=True, export_apply=False)
json.dump(meta, open(os.path.join(OUT, "walk_meta.json"), "w"), indent=1); print("META", json.dumps(meta))
