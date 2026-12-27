# Render views of a baked CMU walk .blend: scene (floor with world-fixed 0.5 m marks, back wall, lights) and cameras.
# Usage: cmu_render.py -- BLEND OUTDIR VIEW FRAMES [RES] [SAMPLES]
#   VIEW: profile_follow | profile_fixed | tq_follow | tq_fixed | front_close | hand_L | hand_R | feet_close
#   FRAMES: "a:b:step" or comma list. Created By Shane BlackbuRn
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy, numpy as np
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=argv[0]); OUT = argv[1]; VIEW = argv[2]; FR = argv[3]
RES = float(argv[4]) if len(argv) > 4 else 1.0; SAMPLES = int(argv[5]) if len(argv) > 5 else 32
os.makedirs(OUT, exist_ok=True)
sc = bpy.context.scene; rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); PB = rig.pose.bones
frames = list(range(*[int(x) for x in FR.split(":")])) if ":" in FR else [int(x) for x in FR.split(",")]
# pelvis path (for following cameras: straight constant-speed line fitted to the pelvis, so the camera never bobs)
fr_all = list(range(sc.frame_start, sc.frame_end + 1)); pel = []
for f in fr_all: sc.frame_set(f); pel.append(tuple(rig.matrix_world @ PB["spine05"].head))
pel = np.array(pel); A = np.vstack([fr_all, np.ones(len(fr_all))]).T
fit = [np.linalg.lstsq(A, pel[:, k], rcond=None)[0] for k in range(2)]
def pel_line(f): return Vector((fit[0][0] * f + fit[0][1], fit[1][0] * f + fit[1][1], 0))
y0, y1 = pel[:, 1].max() + 0.6, pel[:, 1].min() - 0.6
# ---- materials and set
def mat(name, col, rough=0.6):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
    b.inputs[0].default_value = col; b.inputs["Roughness"].default_value = rough; return m
fm = bpy.data.materials.new("floor"); fm.use_nodes = True; nt = fm.node_tree
ch = nt.nodes.new("ShaderNodeTexChecker"); ch.inputs["Scale"].default_value = 2.0     # 0.5 m squares, world-fixed
ch.inputs["Color1"].default_value = (0.30, 0.21, 0.14, 1); ch.inputs["Color2"].default_value = (0.20, 0.14, 0.09, 1)
tc = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(tc.outputs["Object"], ch.inputs["Vector"])
bs = nt.nodes["Principled BSDF"]; nt.links.new(ch.outputs["Color"], bs.inputs["Base Color"]); bs.inputs["Roughness"].default_value = 0.6
bpy.ops.mesh.primitive_plane_add(size=1); fl = bpy.context.active_object; fl.name = "floor"; fl.scale = (16, 40, 1)
bpy.ops.object.transform_apply(scale=True); fl.data.materials.append(fm)
mk = mat("marks", (0.85, 0.82, 0.75, 1))
y = math.floor(y1 * 2) / 2
while y <= y0:                                    # white floor lines every 0.5 m across the path (fixed in the world)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0.55, y, 0.0005)); c = bpy.context.active_object
    c.scale = (0.5 if abs(y - round(y)) < 1e-6 else 0.25, 0.012, 0.001); c.data.materials.append(mk); y += 0.5
wall = mat("wall", (0.70, 0.62, 0.52, 1))
bpy.ops.mesh.primitive_plane_add(size=1, location=(3.0, 0, 4.0), rotation=(0, math.radians(90), 0)); w = bpy.context.active_object
w.scale = (8, 40, 1); w.data.materials.append(wall)
def light(name, loc, rot, energy, size, color):
    ld = bpy.data.lights.new(name, "AREA"); ld.energy = energy; ld.color = color; ld.size = size
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o); return o
L1 = light("key", (-3, 1, 4.0), (0, -40, 15), 700, 4, (1, 0.93, 0.84))
L2 = light("fill", (-4, -3, 2.0), (0, -70, -30), 220, 5, (0.85, 0.9, 1))
L3 = light("top", (0, 0, 3.2), (0, 0, 0), 250, 6, (1, 0.97, 0.92))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.12, 0.11, 0.1, 1)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "AgX"
cy = sc.cycles; cy.max_bounces = 4; cy.diffuse_bounces = 2; cy.glossy_bounces = 2; cy.transmission_bounces = 2
cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.04; sc.render.use_persistent_data = True
def place(target, az, dist, h, lens):              # az 0 = from the character's right (-X), 90 = from its front (-Y)
    a = math.radians(az); cam.data.lens = lens
    cam.location = target + Vector((-dist * math.cos(a), -dist * math.sin(a), h))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    for l, base in ((L1, Vector((-3, 1, 4))), (L2, Vector((-4, -3, 2))), (L3, Vector((0, 0, 3.2)))):
        l.location = Vector((base.x, target.y + base.y, base.z))
mid = Vector((0, (y0 + y1) / 2, 0.85))
W, H = {"front_close": (720, 900), "hand_L": (720, 720), "hand_R": (720, 720), "feet_close": (1280, 540)}.get(VIEW, (1280, 720))
sc.render.resolution_x, sc.render.resolution_y = int(W * RES), int(H * RES)
for f in frames:
    sc.frame_set(f)
    if VIEW == "profile_follow": place(pel_line(f) + Vector((0, 0, 0.88)), 0, 4.6, 0.35, 50)
    elif VIEW == "tq_follow": place(pel_line(f) + Vector((0, 0, 0.88)), 40, 4.6, 0.55, 50)
    elif VIEW == "profile_fixed": place(mid, 0, 7.4, 0.35, 50)
    elif VIEW == "tq_fixed": place(mid + Vector((0, 0.3, 0)), 32, 8.2, 0.9, 50)
    elif VIEW == "front_close": place(pel_line(f) + Vector((0, 0, 0.75)), 90, 3.2, 0.1, 50)
    elif VIEW == "feet_close": place(pel_line(f) + Vector((0, 0, 0.18)), 0, 2.4, 0.05, 50)
    elif VIEW in ("hand_L", "hand_R"):
        S = VIEW[-1]; hc = (rig.matrix_world @ PB[f"wrist.{S}"].head + rig.matrix_world @ PB[f"finger3-3.{S}"].tail) / 2
        place(hc, 0 if S == "R" else 180, 0.75, 0.05, 85)
    sc.render.filepath = os.path.join(OUT, f"{VIEW}_{f:04d}.png"); bpy.ops.render.render(write_still=True)
print("DONE", len(frames))
