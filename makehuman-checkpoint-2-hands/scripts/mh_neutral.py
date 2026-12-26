# Neutral stance for the MPFB "default" rig: arms relaxed at the sides (A-pose), legs
# straight under the hips, feet forward, fingers gently curled. Created By Shane BlackbuRn
import bpy, math
from mathutils import Vector, Matrix

ARM_OUT = 0.16      # upper-arm lateral lean (tan): ~9 deg from vertical
ELBOW = (0.06, -0.06)
WRIST_OUT = 0.03    # hand lean away from the thigh (tan)
CURL = 1.0          # finger curl multiplier (relaxed hand)
THUMB = 10.0        # thumb curl, degrees per joint
BASES = ((2, 14), (3, 18), (4, 22), (5, 26))   # base curl per finger, degrees
CURL_PROFILE = ((1, 1.0), (2, 1.3), (3, 1.0))

def apply(rig):
    PB = rig.pose.bones; vl = bpy.context.view_layer
    R3 = {b.name: b.matrix_local.to_3x3() for b in rig.data.bones}
    for p in PB: p.rotation_mode = "QUATERNION"; p.matrix_basis = Matrix()
    vl.update()
    def head(n): return PB[n].head.copy()
    def rot_about(n, R):
        pb = PB[n]; h = pb.head.copy()
        pb.matrix = Matrix.Translation(h) @ R.to_4x4() @ Matrix.Translation(-h) @ pb.matrix
        vl.update()
    def aim(first, end_joint, target):
        cur = head(end_joint) - head(first)
        rot_about(first, cur.rotation_difference(Vector(target).normalized()).to_matrix())
    for S, s in (("L", 1), ("R", -1)):
        aim(f"upperleg01.{S}", f"lowerleg01.{S}", (s * 0.035, 0.0, -1))
        aim(f"lowerleg01.{S}", f"foot.{S}", (0.0, 0.01, -1))
        aim(f"foot.{S}", f"toe3-1.{S}", (s * 0.03, -0.9, -0.42))
        aim(f"upperarm01.{S}", f"lowerarm01.{S}", (s * ARM_OUT, 0.04, -1))
        aim(f"lowerarm01.{S}", f"wrist.{S}", (s * ELBOW[0], ELBOW[1], -1))
        aim(f"wrist.{S}", f"finger3-1.{S}", (s * WRIST_OUT, -0.02, -1))
        for f, base in BASES:
            for j, mul in CURL_PROFILE:
                n = f"finger{f}-{j}.{S}"
                rot_about(n, Matrix.Rotation(math.radians(base * mul * CURL), 3, PB[n].matrix.to_3x3().col[0].normalized()))
        for j in (1, 2, 3):
            n = f"finger1-{j}.{S}"
            rot_about(n, Matrix.Rotation(math.radians(THUMB), 3, PB[n].matrix.to_3x3().col[0].normalized()))
    N = {p.name: p.matrix.to_3x3() @ R3[p.name].inverted() for p in PB}
    J = {p.name: (p.head.copy(), p.tail.copy()) for p in PB}
    return N, J
