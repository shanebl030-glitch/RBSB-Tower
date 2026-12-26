# RBSB-Tower Blender feasibility test: an original rigged character (built by script from simple
# rounded shapes, no downloaded models or motion data), animated by keyframes and rendered as
# sprite-sheet frames inside the test room, with the room masked out (holdout) so the lighting is
# exactly the room's. A shadow-catcher floor keeps the character's own soft shadow in the frames.
# Animations: walk (side), walk (three-quarter front), sit-and-eat at the dining table (front).
# Created By Shane BlackbuRn
import bpy, math, sys, os, time, json
from mathutils import Vector, Matrix, Euler
from bpy_extras.object_utils import world_to_camera_view

OUT = sys.argv[sys.argv.index("--") + 1]
SAMPLES = int(os.environ.get("VP_SAMPLES", "64"))
ONLY = os.environ.get("VP_ONLY", "")
bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, "room.blend"))
sc = bpy.context.scene
sc.cycles.samples = SAMPLES
sc.render.use_persistent_data = True
col = bpy.data.collections.new("CHAR"); sc.collection.children.link(col)


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92) if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def mat(name, hexcol, rough=0.6, sheen=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*srgb(hexcol), 1)
    b.inputs["Roughness"].default_value = rough
    if sheen:
        b.inputs["Sheen Weight"].default_value = sheen
    return m


SKIN = mat("skin", "#c98f6b", 0.5); SKIN.node_tree.nodes["Principled BSDF"].inputs["Subsurface Weight"].default_value = 0.15
SHIRT = mat("shirt", "#3f6f9a", 0.8, 0.3)
TROUSERS = mat("trousers", "#2b2f38", 0.75, 0.2)
SHOES = mat("shoes", "#2a2420", 0.35)
HAIR = mat("hair", "#2b1d16", 0.45, 0.5)
EYE = mat("eye", "#141010", 0.2)


def link(o):
    for c in o.users_collection: c.objects.unlink(o)
    col.objects.link(o)
    return o


def capsule(name, a, b, ra, rb, m):
    """A tapered rounded limb from point a to b (radii ra, rb)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=1, depth=1)
    o = bpy.context.active_object; o.name = name
    for v in o.data.vertices:  # taper: top ring radius rb, bottom ring ra
        r = rb if v.co.z > 0 else ra
        v.co.x *= r; v.co.y *= r
    o.location = (a + b) / 2
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    o.scale = (1, 1, d.length)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(m)
    sub = o.modifiers.new("s", "SUBSURF"); sub.levels = 2; sub.render_levels = 2
    for p in o.data.polygons: p.use_smooth = True
    link(o)
    for end, r in ((a, ra), (b, rb)):  # rounded joints
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=end, segments=16, ring_count=10)
        j = bpy.context.active_object; j.data.materials.append(m)
        for p in j.data.polygons: p.use_smooth = True
        link(j); j.parent = o; j.matrix_parent_inverse = o.matrix_world.inverted()
    return o


def blob(name, loc, scale, m, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=loc, segments=24, ring_count=16)
    o = bpy.context.active_object; o.name = name; o.scale = scale; o.rotation_euler = rot
    o.data.materials.append(m)
    for p in o.data.polygons: p.use_smooth = True
    return link(o)


def rounded_box(name, loc, size, m, bevel=0.04):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.active_object; o.name = name; o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    bv = o.modifiers.new("b", "BEVEL"); bv.width = bevel; bv.segments = 4
    o.data.materials.append(m)
    for p in o.data.polygons: p.use_smooth = True
    return link(o)


# --- armature (character faces -Y, towards the camera; +X is the character's left) ---------------
H = 1.75
J = {  # joint positions in metres
    "hip": (0, 0, 0.95), "chest": (0, 0, 1.30), "neck": (0, 0, 1.47), "head": (0, 0, 1.75),
    "hip.L": (0.1, 0, 0.92), "knee.L": (0.1, 0.0, 0.50), "ankle.L": (0.1, 0.02, 0.08), "toe.L": (0.1, -0.12, 0.03),
    "shoulder.L": (0.2, 0, 1.40), "elbow.L": (0.24, 0.02, 1.12), "wrist.L": (0.26, 0.0, 0.87),
}
for k in list(J):
    if k.endswith(".L"):
        x, y, z = J[k]; J[k[:-2] + ".R"] = (-x, y, z)

arm_d = bpy.data.armatures.new("rig"); rig = bpy.data.objects.new("rig", arm_d); col.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = arm_d.edit_bones


def bone(name, head, tail, parent=None):
    b = eb.new(name); b.head = head; b.tail = tail; b.roll = 0
    if parent: b.parent = eb[parent]; b.use_connect = False
    return b

bone("root", (0, 0, 0), (0, 0.3, 0))
bone("hips", J["hip"], (0, 0, 1.05), "root")
bone("spine", (0, 0, 1.05), J["chest"], "hips")
bone("chest", J["chest"], J["neck"], "spine")
bone("head", J["neck"], J["head"], "chest")
for s in "LR":
    bone(f"thigh.{s}", J[f"hip.{s}"], J[f"knee.{s}"], "hips")
    bone(f"shin.{s}", J[f"knee.{s}"], J[f"ankle.{s}"], f"thigh.{s}")
    bone(f"foot.{s}", J[f"ankle.{s}"], J[f"toe.{s}"], f"shin.{s}")
    bone(f"upperarm.{s}", J[f"shoulder.{s}"], J[f"elbow.{s}"], "chest")
    bone(f"forearm.{s}", J[f"elbow.{s}"], J[f"wrist.{s}"], f"upperarm.{s}")
bpy.ops.object.mode_set(mode="OBJECT")

# --- body parts, each rigidly attached to its bone -------------------------------------------
parts = []  # (object, bone)
parts.append((rounded_box("pelvis", (0, 0, 0.95), (0.33, 0.2, 0.18), TROUSERS, 0.07), "hips"))
parts.append((blob("torso", (0, 0, 1.25), (0.2, 0.12, 0.24), SHIRT), "spine"))
parts.append((blob("shoulders", (0, 0, 1.38), (0.22, 0.12, 0.09), SHIRT), "chest"))
parts.append((capsule("neck", (0, 0, 1.44), (0, -0.01, 1.53), 0.05, 0.045, SKIN), "head"))
parts.append((blob("head", (0, -0.01, 1.64), (0.09, 0.105, 0.12), SKIN), "head"))
parts.append((blob("hair", (0, 0.015, 1.68), (0.097, 0.108, 0.105), HAIR), "head"))
parts.append((blob("nose", (0, -0.112, 1.63), (0.016, 0.02, 0.025), SKIN), "head"))
for s, sx in (("L", 1), ("R", -1)):
    parts.append((blob(f"ear.{s}", (sx * 0.088, 0, 1.635), (0.015, 0.025, 0.03), SKIN), "head"))
    parts.append((blob(f"eye.{s}", (sx * 0.035, -0.095, 1.655), (0.012, 0.008, 0.012), EYE), "head"))
    parts.append((capsule(f"thigh.{s}", J[f"hip.{s}"], J[f"knee.{s}"], 0.085, 0.06, TROUSERS), f"thigh.{s}"))
    parts.append((capsule(f"shin.{s}", J[f"knee.{s}"], J[f"ankle.{s}"], 0.058, 0.045, TROUSERS), f"shin.{s}"))
    parts.append((rounded_box(f"shoe.{s}", (sx * 0.1, -0.04, 0.045), (0.1, 0.26, 0.09), SHOES, 0.035), f"foot.{s}"))
    parts.append((capsule(f"upper.{s}", J[f"shoulder.{s}"], J[f"elbow.{s}"], 0.055, 0.045, SHIRT), f"upperarm.{s}"))
    parts.append((capsule(f"fore.{s}", J[f"elbow.{s}"], J[f"wrist.{s}"], 0.042, 0.033, SKIN), f"forearm.{s}"))
    parts.append((blob(f"hand.{s}", (sx * 0.265, -0.005, 0.83), (0.03, 0.045, 0.055), SKIN), f"forearm.{s}"))
bpy.context.view_layer.update()
for o, b in parts:
    mw = o.matrix_world.copy()
    o.parent = rig; o.parent_type = "BONE"; o.parent_bone = b
    bpy.context.view_layer.update()
    o.matrix_world = mw

# A cutlery fork for the eating animation, held in the right hand.
fork = rounded_box("fork", (-0.27, -0.06, 0.8), (0.012, 0.14, 0.008), mat("steel", "#c9ccd0", 0.25), 0.003)
bpy.context.view_layer.update(); mw = fork.matrix_world.copy()
fork.parent = rig; fork.parent_type = "BONE"; fork.parent_bone = "forearm.R"; bpy.context.view_layer.update(); fork.matrix_world = mw

pb = rig.pose.bones
for p in pb: p.rotation_mode = "XYZ"


def key(frame, **rots):
    """rots: bone=(x, y, z) in degrees; 'loc' = root location."""
    for p in pb:
        p.rotation_euler = (0, 0, 0)
    pb["root"].location = (0, 0, 0)
    for name, v in rots.items():
        if name == "loc":
            pb["root"].location = v
        else:
            pb[name].rotation_euler = tuple(math.radians(a) for a in v)
    for p in pb:
        p.keyframe_insert("rotation_euler", frame=frame)
    pb["root"].keyframe_insert("location", frame=frame)


def walk(frames=24):
    """A natural walk in place: legs, arms counter-swing, hip bob and sway, slight torso twist."""
    for f in range(frames + 1):
        p = 2 * math.pi * f / frames
        s, c = math.sin(p), math.cos(p)
        r = {}
        for side, ph in (("L", 0.0), ("R", math.pi)):
            sp, cp = math.sin(p + ph), math.cos(p + ph)
            thigh = 24 * sp                       # + forward
            knee = 8 + 42 * max(0.0, cp) ** 1.6 * (1 if sp > -0.6 else 0.6)  # bends in the swing
            foot = -10 * max(0.0, -cp) + 12 * max(0.0, sp) * max(0.0, cp)
            r[f"thigh.{side}"] = (-thigh, 0, 0)
            r[f"shin.{side}"] = (knee, 0, 0)
            r[f"foot.{side}"] = (foot, 0, 0)
            r[f"forearm.{side}"] = (-(14 + 10 * max(0.0, math.sin(p + ph + math.pi))), 0, 0)
        # Upper arm swing sign: opposite to the leg on the same side.
        for side, ph in (("L", 0.0), ("R", math.pi)):
            r[f"upperarm.{side}"] = (18 * math.sin(p + ph), 0, 0)
        r["hips"] = (0, 0, 4 * s)
        r["spine"] = (3, 0, -6 * s)
        r["chest"] = (0, 0, -2 * s)
        r["head"] = (-2, 0, 4 * s)
        r["loc"] = (0.012 * s, 0, 0.022 * math.cos(2 * p) - 0.01)
        key(f + 1, **r)


def sit_eat(frames=48):
    """Seated at the table facing the viewer: lifting food with the right hand, a sip of breath,
    the left hand resting on the table, a small head nod as they eat."""
    for f in range(frames + 1):
        p = 2 * math.pi * f / frames
        lift = max(0.0, math.sin(p)) ** 1.3       # one bite per cycle
        chew = math.sin(p * 4) * max(0.0, -math.sin(p))
        r = {
            "loc": (0, 0, -0.47 + 0.004 * math.sin(p * 2)),
            "thigh.L": (-88, 0, 4), "thigh.R": (-88, 0, -4),
            "shin.L": (88, 0, 0), "shin.R": (88, 0, 0),
            "spine": (8 - 4 * lift, 0, 0), "chest": (4, 0, 0),
            "head": (6 - 10 * lift + 2 * chew, 0, 0),
            "upperarm.L": (-38, 0, 6), "forearm.L": (-55, 0, 0),
            "upperarm.R": (-35 - 25 * lift, 0, -6 + 10 * lift), "forearm.R": (-60 - 62 * lift, 0, 0),
        }
        key(f + 1, **r)


# --- render setup: the character layer, room as holdout, shadow catcher on the floor -----------
catcher_m = bpy.data.materials.new("catcher")
bpy.ops.mesh.primitive_plane_add(size=1, location=(3.0, 1.6, 0.001)); cat = bpy.context.active_object
cat.scale = (6.0, 3.2, 1); cat.is_shadow_catcher = True; cat.data.materials.append(catcher_m); link(cat)
# The catcher should only keep the character's own shadow, not the room's: the masked room objects
# stop casting shadows in this pass (lights are left untouched).
for o in bpy.data.collections["BACK"].all_objects:
    if o.type == "MESH":
        o.visible_shadow = False
vl = sc.view_layers.new("CHAR")
vl.layer_collection.children["BACK"].holdout = True
vl.layer_collection.children["FRONT"].exclude = True
for other in sc.view_layers: other.use = (other == vl)
for v in sc.view_layers:
    if v.name != "CHAR":
        v.layer_collection.children["CHAR"].exclude = True
cam = sc.camera


def border_for(center, w=1.1, h=2.0):
    pts = [Vector((center[0] + dx, center[1], dz)) for dx in (-w / 2, w / 2) for dz in (-0.05, h)]
    pts += [Vector((center[0] + dx, center[1] + dy, dz)) for dx in (-w / 2, w / 2) for dy in (-0.4, 0.4) for dz in (-0.05, h)]
    vs = [world_to_camera_view(sc, cam, p) for p in pts]
    xs = [v.x for v in vs]; ys = [v.y for v in vs]
    return max(0, min(xs)), min(1, max(xs)), max(0, min(ys)), min(1, max(ys))


def render_anim(name, frames, place, rot_z, builder, center=None):
    rig.animation_data_clear()
    rig.location = place; rig.rotation_euler = (0, 0, math.radians(rot_z))
    builder(frames)
    sc.frame_start, sc.frame_end = 1, frames  # the last key repeats the first: a seamless loop
    bx0, bx1, by0, by1 = border_for(center or place)
    sc.render.use_border = True; sc.render.use_crop_to_border = True
    sc.render.border_min_x, sc.render.border_max_x = bx0, bx1
    sc.render.border_min_y, sc.render.border_max_y = by0, by1
    os.makedirs(os.path.join(OUT, name), exist_ok=True)
    sc.render.filepath = os.path.join(OUT, name, "f_")
    t = time.time()
    bpy.ops.render.render(animation=True)
    took = time.time() - t
    res = (sc.render.resolution_x, sc.render.resolution_y)
    # Where the character's feet land in the full room image (Godot anchor).
    foot = world_to_camera_view(sc, cam, Vector(place))
    return {"frames": frames, "seconds": round(took, 1), "per_frame_s": round(took / frames, 2),
            "crop_px": [round(bx0 * res[0]), round((1 - by1) * res[1]), round((bx1 - bx0) * res[0]), round((by1 - by0) * res[1])],
            "foot_in_room_px": [round(foot.x * res[0], 1), round((1 - foot.y) * res[1], 1)],
            "rot_z": rot_z, "place_m": list(place)}


stats = {"samples": SAMPLES, "anims": {}}
LANE = 0.45  # walking lane depth (m behind the open front)
jobs = [("walk_side", 24, (3.0, LANE, 0), 90, walk),        # faces +X (right)
        ("walk_34", 24, (3.0, LANE, 0), 35, walk),          # three-quarter, towards the viewer and right
        ("sit_eat", 48, (4.7, 1.2, 0), 0, sit_eat)]          # on the dining chair facing the viewer
for name, n, place, rz, fn in jobs:
    if ONLY and name not in ONLY.split(","):
        continue
    stats["anims"][name] = render_anim(name, n, place, rz, fn)
    print("ANIM", name, stats["anims"][name])
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "character.blend"))
json.dump(stats, open(os.path.join(OUT, "char_stats.json"), "w"), indent=1)
