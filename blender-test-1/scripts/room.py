# RBSB-Tower Blender feasibility test: one apartment living room, built entirely by script
# (original geometry and materials, no downloaded assets), rendered with Cycles on the CPU in
# two depth layers for Godot: BACK (room, furniture behind people) and FRONT (pieces people pass
# behind). Created By Shane BlackbuRn
import bpy, math, sys, time, json, os
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp"
SAMPLES = int(os.environ.get("VP_SAMPLES", "96"))
PX_PER_M = float(os.environ.get("VP_PXM", "128"))

W, H, D = 6.0, 2.9, 3.2       # room width, height, depth (m); the open front is at y = 0
CAM_DIST = 9.0                # camera distance in front of the opening

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
col_back = bpy.data.collections.new("BACK"); sc.collection.children.link(col_back)
col_front = bpy.data.collections.new("FRONT"); sc.collection.children.link(col_front)


def mat(name, rgb, rough=0.6, metal=0.0, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    return m


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92) if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def box(name, x0, x1, y0, y1, z0, z1, m, coll=col_back, bevel=0.0):
    """Axis box: x across, y depth (0 front .. D back), z up."""
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.active_object
    o.name = name
    o.location = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    o.scale = ((x1 - x0), (y1 - y0), (z1 - z0))
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        b = o.modifiers.new("bevel", "BEVEL"); b.width = bevel; b.segments = 3
    o.data.materials.append(m)
    for c in o.users_collection: c.objects.unlink(o)
    coll.objects.link(o)
    return o


def cyl(name, x, y, z0, z1, r, m, coll=col_back):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=z1 - z0, location=(x, y, (z0 + z1) / 2), vertices=24)
    o = bpy.context.active_object; o.name = name
    o.data.materials.append(m)
    for c in o.users_collection: c.objects.unlink(o)
    coll.objects.link(o)
    return o


# --- materials (night, lights on) -----------------------------------------------------------
m_wall = mat("wall", srgb("#e9dcc8"), 0.85)
m_wall_side = mat("wall_side", srgb("#e2d3bd"), 0.85)
m_floor = mat("oak", srgb("#a8784c"), 0.45)
m_ceil = mat("ceiling", srgb("#efe9df"), 0.9)
m_skirt = mat("skirting", srgb("#f4f0e8"), 0.5)
m_sofa = mat("sofa", srgb("#4f6f66"), 0.9)
m_cush = mat("cushion", srgb("#d9b65a"), 0.9)
m_wood = mat("walnut", srgb("#5e3f2a"), 0.5)
m_black = mat("tv", srgb("#0e0f11"), 0.25)
m_screen = mat("screen", (0, 0, 0), 0.2, emit=srgb("#7fa8d8"), strength=3.0)
m_rug = mat("rug", srgb("#7d5f78"), 1.0)
m_metal = mat("steel", srgb("#b9bcc0"), 0.3, 0.9)
m_counter = mat("counter", srgb("#f2efea"), 0.35)
m_cab = mat("cabinet", srgb("#d9d2c6"), 0.55)
m_city = mat("night_city", (0, 0, 0), 1.0, emit=srgb("#1b2a4d"), strength=1.0)
m_frame = mat("frame", srgb("#f2efea"), 0.4)
m_shade = mat("lampshade", srgb("#f3e6c8"), 0.9, emit=srgb("#ffd9a0"), strength=1.5)
m_plant = mat("leaf", srgb("#3f7a3c"), 0.7)
m_pot = mat("pot", srgb("#c46f4d"), 0.6)

# --- shell: floor, back wall with window, both side walls, ceiling -------------------------------
box("floor", -0.2, W + 0.2, 0, D, -0.1, 0, m_floor)
box("back_wall", -0.2, W + 0.2, D, D + 0.1, 0, H, m_wall)
box("wall_left", -0.1, 0, 0, D, 0, H, m_wall_side)
box("wall_right", W, W + 0.1, 0, D, 0, H, m_wall_side)
box("ceiling", -0.2, W + 0.2, 0, D, H, H + 0.1, m_ceil)
box("skirting", 0, W, D - 0.02, D, 0, 0.09, m_skirt)
# Window: a dark city plane behind a framed opening (cut by making the wall in pieces).
bpy.data.objects.remove(bpy.data.objects["back_wall"])
wx0, wx1, wz0, wz1 = 0.6, 2.9, 0.95, 2.35
box("bw_l", -0.2, wx0, D, D + 0.1, 0, H, m_wall)
box("bw_r", wx1, W + 0.2, D, D + 0.1, 0, H, m_wall)
box("bw_b", wx0, wx1, D, D + 0.1, 0, wz0, m_wall)
box("bw_t", wx0, wx1, D, D + 0.1, wz1, H, m_wall)
box("city", wx0 - 0.5, wx1 + 0.5, D + 0.6, D + 0.62, 0, H + 0.5, m_city)
for i, (bx, bw, bh) in enumerate([(0.7, 0.4, 1.9), (1.2, 0.3, 1.4), (1.6, 0.5, 2.2), (2.2, 0.35, 1.6), (2.6, 0.4, 2.0)]):
    box(f"tower{i}", bx, bx + bw, D + 0.55, D + 0.58, 0, bh, mat(f"tw{i}", srgb("#10182c"), 1.0))
    for k in range(int(bh / 0.18)):
        for j in range(int(bw / 0.12)):
            if (i * 7 + k * 3 + j * 5) % 4 == 0:
                box(f"lit{i}_{k}_{j}", bx + 0.03 + j * 0.12, bx + 0.08 + j * 0.12, D + 0.545, D + 0.55, 0.2 + k * 0.18, 0.26 + k * 0.18,
                    mat(f"win{i}{k}{j}", (0, 0, 0), 1, emit=srgb("#ffcf86"), strength=2.0))
box("sill", wx0 - 0.05, wx1 + 0.05, D - 0.12, D, wz0 - 0.04, wz0, m_frame)
box("mullion", (wx0 + wx1) / 2 - 0.025, (wx0 + wx1) / 2 + 0.025, D + 0.02, D + 0.06, wz0, wz1, m_frame)
for nm, a, b2, c, d in [("frame_t", wx0, wx1, wz1 - 0.04, wz1), ("frame_b", wx0, wx1, wz0, wz0 + 0.04)]:
    box(nm, a, b2, D + 0.02, D + 0.06, c, d, m_frame)
# Curtains.
for cx in (wx0 - 0.25, wx1 + 0.02):
    box(f"curtain{cx:.1f}", cx, cx + 0.23, D - 0.14, D - 0.06, wz0 - 0.1, wz1 + 0.25, mat("curtain", srgb("#c8b392"), 1.0), bevel=0.03)

# --- living room: rug, TV unit + TV on the left facing right, sofa facing it ---------------------
box("rug", 0.5, 3.4, 0.6, 2.6, 0.0, 0.012, m_rug)
box("tv_unit", 0.15, 0.6, 0.9, 2.3, 0, 0.45, m_wood, bevel=0.01)
tv = box("tv", 0.32, 0.38, 1.0, 2.2, 0.62, 1.3, m_black)
box("tv_screen", 0.385, 0.39, 1.03, 2.17, 0.65, 1.27, m_screen)
cyl("tv_stand", 0.35, 1.6, 0.45, 0.62, 0.03, m_black)
# Sofa side-on (seat depth across x), facing the TV.
box("sofa_base", 2.3, 3.2, 0.8, 2.6, 0, 0.42, m_sofa, bevel=0.05)
box("sofa_back", 3.0, 3.25, 0.8, 2.6, 0.3, 0.95, m_sofa, bevel=0.06)
box("sofa_arm_f", 2.3, 3.2, 0.7, 0.85, 0.2, 0.62, m_sofa, bevel=0.06)
box("sofa_arm_b", 2.3, 3.2, 2.55, 2.7, 0.2, 0.62, m_sofa, bevel=0.06)
box("cushion", 2.85, 3.0, 1.9, 2.3, 0.42, 0.78, m_cush, bevel=0.06)
# Coffee table between them.
box("coffee", 1.2, 1.9, 1.2, 2.1, 0.36, 0.4, m_wood, bevel=0.01)
for (lx, ly) in [(1.25, 1.25), (1.85, 1.25), (1.25, 2.05), (1.85, 2.05)]:
    cyl(f"cleg{lx}{ly}", lx, ly, 0, 0.36, 0.02, m_metal)
# Floor lamp in the back corner, lit.
cyl("lamp_pole", 3.55, 2.75, 0, 1.55, 0.015, m_metal)
cyl("lamp_base", 3.55, 2.75, 0, 0.03, 0.15, m_metal)
cyl("lamp_shade", 3.55, 2.75, 1.45, 1.75, 0.2, m_shade)
# Kitchen run along the back wall on the right, upper cabinets, fridge.
box("base_cab", 4.0, 5.95, D - 0.62, D, 0, 0.88, m_cab, bevel=0.005)
box("worktop", 3.98, 5.97, D - 0.64, D, 0.88, 0.92, m_counter, bevel=0.005)
for i in range(3):
    box(f"upper{i}", 4.05 + i * 0.62, 4.62 + i * 0.62, D - 0.35, D, 1.5, 2.2, m_cab, bevel=0.005)
cyl("tap", 4.9, D - 0.15, 0.92, 1.2, 0.012, m_metal)
cyl("pan", 4.4, D - 0.35, 0.92, 1.0, 0.13, m_black)
# Plant in the front right corner.
cyl("pot", 5.6, 0.5, 0, 0.4, 0.17, m_pot)
for i in range(9):
    a = i / 9 * 6.283
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.16, location=(5.6 + math.cos(a) * 0.12, 0.5 + math.sin(a) * 0.12, 0.62 + (i % 3) * 0.12))
    o = bpy.context.active_object; o.scale = (1, 1, 1.6); o.data.materials.append(m_plant)
    for c in o.users_collection: c.objects.unlink(o)
    col_back.objects.link(o)

# Dining chair behind the table (BACK layer: people sit on it, the table is in front of them).
m_chair = mat("chair", srgb("#6b4a33"), 0.55)
box("chair_seat", 4.5, 4.9, 1.05, 1.45, 0.44, 0.48, m_chair, bevel=0.01)
box("chair_back", 4.5, 4.9, 1.42, 1.47, 0.48, 0.95, m_chair, bevel=0.01)
for (lx, ly) in [(4.53, 1.08), (4.87, 1.08), (4.53, 1.43), (4.87, 1.43)]:
    cyl(f"chleg{lx}{ly}", lx, ly, 0, 0.44, 0.018, m_chair)

# --- FRONT layer: a dining table near the open front, which people walk behind ----------------
box("table_top", 4.1, 5.3, 0.25, 0.95, 0.72, 0.76, m_wood, bevel=0.01, coll=col_front)
for (lx, ly) in [(4.15, 0.3), (5.25, 0.3), (4.15, 0.9), (5.25, 0.9)]:
    cyl(f"tleg{lx}{ly}", lx, ly, 0, 0.72, 0.025, m_wood, coll=col_front)
box("plate", 4.4, 4.65, 0.45, 0.7, 0.76, 0.775, m_counter, coll=col_front)

# --- lights: two warm ceiling downlights, the lamp, the TV glow, a cool moonlight fill -------------
def area(name, loc, size, energy, rgb, rot=(0, 0, 0)):
    ld = bpy.data.lights.new(name, "AREA"); ld.size = size; ld.energy = energy; ld.color = rgb
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = rot
    col_back.objects.link(o)
    return o

area("down1", (1.6, 1.6, H - 0.02), 0.5, 220, srgb("#ffd9a8"))
area("down2", (4.6, 1.8, H - 0.02), 0.5, 220, srgb("#ffd9a8"))
pl = bpy.data.lights.new("lamp", "POINT"); pl.energy = 60; pl.color = srgb("#ffc98a"); pl.shadow_soft_size = 0.15
o = bpy.data.objects.new("lamp", pl); o.location = (3.55, 2.75, 1.6); col_back.objects.link(o)
area("tv_glow", (0.45, 1.6, 0.95), 0.6, 25, srgb("#8fb4e6"), rot=(0, math.radians(90), 0))
area("moon", (1.75, D + 0.4, 1.7), 2.0, 40, srgb("#9fb6e8"), rot=(math.radians(90), 0, 0))
sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.01, 0.012, 0.02, 1)

# --- camera: centred one-point perspective looking straight into the room -----------------------
cam_d = bpy.data.cameras.new("cam")
cam = bpy.data.objects.new("cam", cam_d); sc.collection.objects.link(cam)
cam.location = (W / 2, -CAM_DIST, H / 2)
cam.rotation_euler = (math.radians(90), 0, 0)
cam_d.sensor_fit = "HORIZONTAL"; cam_d.sensor_width = 36
# Frame the open front exactly: horizontal field = W at distance CAM_DIST.
cam_d.lens = 36 * CAM_DIST / W
sc.camera = cam
sc.render.resolution_x = int(W * PX_PER_M)
sc.render.resolution_y = int(H * PX_PER_M)
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = SAMPLES
sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.view_settings.view_transform = "AgX"
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
sc.render.threads_mode = "AUTO"

# Two view layers: BACK (front table hidden) and FRONT (only the table; the room is a holdout, so
# it still lights and shadows the table but is transparent in this layer).
vl_back = sc.view_layers[0]; vl_back.name = "BACK"
vl_back.layer_collection.children["FRONT"].exclude = True
vl_front = sc.view_layers.new("FRONT")
vl_front.layer_collection.children["BACK"].holdout = True

stats = {"blender": bpy.app.version_string, "samples": SAMPLES, "px_per_m": PX_PER_M,
         "resolution": [sc.render.resolution_x, sc.render.resolution_y], "threads": sc.render.threads, "layers": {}}
for vl in (vl_back, vl_front):
    for other in sc.view_layers: other.use = (other == vl)
    sc.render.filepath = os.path.join(OUT, f"room_{vl.name.lower()}.png")
    t = time.time()
    bpy.ops.render.render(write_still=True)
    stats["layers"][vl.name] = round(time.time() - t, 1)
# Scale of a person at a given depth (for Godot): px per metre at depth y behind the opening.
stats["scale_at_depth"] = {f"{y:.1f}": round(CAM_DIST / (CAM_DIST + y), 4) for y in (0.0, 0.5, 1.0, 1.5, 2.0, 3.2)}
stats["camera"] = {"distance_m": CAM_DIST, "lens_mm": round(cam_d.lens, 2)}
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "room.blend"))
json.dump(stats, open(os.path.join(OUT, "room_stats.json"), "w"), indent=1)
print("STATS", json.dumps(stats))
