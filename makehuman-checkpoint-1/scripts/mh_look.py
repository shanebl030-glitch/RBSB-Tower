# Studio turnaround of the MPFB test character. Created By Shane BlackbuRn
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy
from mathutils import Matrix, Vector
OUT = sys.argv[sys.argv.index("--") + 1]; os.makedirs(OUT, exist_ok=True)
import mh_build
rig, bm, used = mh_build.build()
sc = bpy.context.scene

def turn(pb_name, axis, deg):
    """Rotate a pose bone about a world-space axis (rest-relative, applied after current pose)."""
    pb = rig.pose.bones[pb_name]; bpy.context.view_layer.update()
    m = rig.matrix_world.to_3x3() @ pb.matrix.to_3x3()
    R = Matrix.Rotation(math.radians(deg), 3, axis)
    pb.rotation_mode = "QUATERNION"
    loc = m.inverted() @ R @ m
    pb.rotation_quaternion = pb.rotation_quaternion @ loc.to_quaternion()

def relax():
    for s, sg in (("L", 1), ("R", -1)):
        turn(f"upperarm01.{s}", Vector((0, 1, 0)), sg * 72)
        turn(f"upperarm01.{s}", Vector((1, 0, 0)), -6)
        turn(f"lowerarm01.{s}", Vector((1, 0, 0)), -14)
        for f in range(1, 6):
            for j in (1, 2, 3):
                n = f"finger{f}-{j}.{s}"
                if n in rig.pose.bones and f > 1: turn(n, Vector((1, 0, 0)) if False else Vector((0, 1, 0)), 0)
relax()

# scene
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = int(os.environ.get("VP_SAMPLES", 32))
sc.cycles.use_denoising = True; sc.view_settings.view_transform = "AgX"
sc.render.resolution_x, sc.render.resolution_y = 720, 960
sc.render.film_transparent = False
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.82, 0.8, 0.77, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.35
bpy.ops.mesh.primitive_plane_add(size=20); fl = bpy.context.active_object
m = bpy.data.materials.new("fl"); m.use_nodes = True; m.node_tree.nodes["Principled BSDF"].inputs[0].default_value = (0.55, 0.52, 0.48, 1); fl.data.materials.append(m)
def light(n, loc, rot, e, s, col):
    d = bpy.data.lights.new(n, "AREA"); d.energy = e; d.size = s; d.color = col
    o = bpy.data.objects.new(n, d); o.location = loc; o.rotation_euler = [math.radians(a) for a in rot]; sc.collection.objects.link(o)
light("key", (-2.2, -2.8, 3.2), (50, 0, -38), 650, 2.5, (1, 0.95, 0.88))
light("fill", (2.8, -2.2, 1.8), (70, 0, 52), 220, 3, (0.88, 0.92, 1))
light("rim", (0.5, 3, 2.6), (-55, 0, 170), 380, 2, (1, 1, 1))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.lens = float(os.environ.get("VP_LENS", 70))
target = Vector((0, 0, float(os.environ.get("VP_TZ", 0.92)))); dist = float(os.environ.get("VP_DIST", 4.6))
for i, a in enumerate([0, 35, 90, 180]):
    r = math.radians(a)
    cam.location = target + Vector((math.sin(r) * dist, -math.cos(r) * dist, 0.15))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(OUT, f"view_{a:03d}.png"); bpy.ops.render.render(write_still=True)
print("DONE")
