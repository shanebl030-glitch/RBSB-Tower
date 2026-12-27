# Build an N-cycle looping walk from the approved corrected bake (cmu_final.blend), with an optional seam blend.
# Loop = source frames A..A+L-1. Seam blend: over the last K frames of the cycle, each bone's local rotation is
# slerped (smoothstep weight 0->1) toward the capture's OWN frames just before A (A-K..A-1), root shifted forward by
# exactly one stride, so the cycle end flows into its start using captured motion. K=0 = unblended.
# Usage: cmu_loop.py -- OUTDIR K CYCLES [--save BLEND]. Created By Shane BlackbuRn
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy, numpy as np
from mathutils import Vector, Quaternion
argv = sys.argv[sys.argv.index("--") + 1:]; OUT = argv[0]; K = int(argv[1]); CYC = int(argv[2]); os.makedirs(OUT, exist_ok=True)
A, L = 121, 136                                         # source frames 121..256; frame 257 == next cycle's 121
bpy.ops.wm.open_mainfile(filepath="/tmp/claude-0/s/683851239547/scratchpad/blender/cmu_final.blend")
sc = bpy.context.scene; vl = bpy.context.view_layer
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); PB = rig.pose.bones
R3root = rig.data.bones["root"].matrix_local.to_3x3()
# sample the approved bake (local pose channels) at every source frame needed
need = range(A - K - 1, A + L + 1)
Q = {}; RL = {}
for f in need:
    sc.frame_set(f)
    Q[f] = {p.name: p.rotation_quaternion.copy() for p in PB}; RL[f] = PB["root"].location.copy()
def world_root(loc): return R3root @ loc                   # root bone location -> world offset (rig at origin, no rotation)
d = world_root(RL[A + L]) - world_root(RL[A]); d.z = 0.0  # one stride of travel (horizontal only)
def ss(x): return x * x * (3 - 2 * x)
def pose(i):                                            # loop pose index i in [0, L)
    f = A + i; q = dict(Q[f]); loc = world_root(RL[f])
    if K > 0 and i >= L - K:
        w = ss((i - (L - K) + 1) / K)                   # reaches 1 at the last frame, which then equals source A-1 (+stride)
        g = f - L                                       # the captured frame at the same phase just before A
        for n, qa in q.items():
            qb = Q[g][n]
            if qa.dot(qb) < 0: qb = -qb
            q[n] = qa.slerp(qb, w)
        loc = loc.lerp(world_root(RL[g]) + d, w)
    return q, loc
# bake the cycles into a fresh action
rig.animation_data_clear(); rig.animation_data_create()
act = bpy.data.actions.new("loop"); rig.animation_data.action = act
nf = L * CYC
for c in range(CYC):
    for i in range(L):
        fr = c * L + i + 1; q, loc = pose(i)
        for n, qq in q.items():
            PB[n].rotation_quaternion = qq; PB[n].keyframe_insert("rotation_quaternion", frame=fr)
        PB["root"].location = R3root.inverted() @ (loc + d * c); PB["root"].keyframe_insert("location", frame=fr)
sc.frame_start, sc.frame_end = 1, nf
# ---- planted-foot fix: the foot planted ACROSS the seam has two captured footprints ~2 cm apart. Instead of letting
# the blend slide it, move that foot's landing point during its preceding swing (IK on the ankle), so the planted
# foot stays still through the seam. FOOTFIX=0 disables.
FOOTFIX = os.environ.get("CMU_FOOTFIX", "1") == "1"
fix_info = None
if FOOTFIX and K > 0:
    from mathutils import Matrix
    def head(n): return PB[n].head.copy()
    def rot_about(n, Rm):
        pb = PB[n]; h = pb.head.copy()
        pb.matrix = Matrix.Translation(h) @ Rm.to_4x4() @ Matrix.Translation(-h) @ pb.matrix; vl.update()
    def solve_leg(S, T):                      # analytic two-bone IK (same method as the approved bake)
        thigh, shin, foot = PB[f"upperleg01.{S}"], PB[f"lowerleg01.{S}"], PB[f"foot.{S}"]
        Wfoot = foot.matrix.to_3x3().copy()
        H, Kn, A_ = thigh.head.copy(), shin.head.copy(), foot.head.copy()
        a, b = (Kn - H).length, (A_ - Kn).length; Lmax = a + b; dd = (T - H).length
        da = float(os.environ.get("CMU_LOOP_SOFT", "0.9999")) * Lmax  # targets are already-softened bake outputs: effectively clamp only (do not soften twice)
        if dd > da: dd = da + (Lmax - da) * (1 - math.exp(-(dd - da) / (Lmax - da)))
        nrm = (Kn - H).cross(A_ - H); nrm.normalize(); u = (T - H).normalized()
        al = math.acos(max(-1, min(1, (a * a + dd * dd - b * b) / (2 * a * dd))))
        c1, c2 = Matrix.Rotation(al, 3, nrm) @ u, Matrix.Rotation(-al, 3, nrm) @ u
        kd = c1 if (c1 - (Kn - H).normalized()).length <= (c2 - (Kn - H).normalized()).length else c2
        rot_about(f"upperleg01.{S}", (Kn - H).rotation_difference(kd).to_matrix())
        Kn2, A2 = shin.head.copy(), foot.head.copy()
        rot_about(f"lowerleg01.{S}", (A2 - Kn2).rotation_difference(H + u * dd - Kn2).to_matrix())
        rot_about(f"foot.{S}", Wfoot @ foot.matrix.to_3x3().inverted())
    # unblended ankle path of each foot over source frames A..A+L, from the approved bake's sampled channels
    JF = json.load(open("/tmp/claude-0/s/683851239547/scratchpad/blender/cmu_final/joints.json"))   # world joints per source frame
    ank = {S_: [Vector(JF[f"foot.{S_}"][A + i - 1]) for i in range(L + 1)] for S_ in "LR"}
    sp = {S_: (ank[S_][L - 1] - ank[S_][L - 5]).length * 30 for S_ in "LR"}
    S = min(sp, key=sp.get)                                  # the foot planted at the seam
    delta = (ank[S][0] + d) - ank[S][L]; delta.z = 0         # loop continuation minus the true captured continuation
    spd = [((ank[S][i] - ank[S][i - 1]).length * 120 if i else 0) for i in range(L)]
    st = [v < 0.35 for v in spd]
    s_start = L - 1
    while s_start > 0 and st[s_start - 1]: s_start -= 1     # heel strike of the stance that runs into the seam
    s_end = 0
    while s_end < s_start and st[s_end]: s_end += 1          # its toe-off, early in the next cycle
    span = (L - s_start) + s_end                             # length of that physical stance in frames
    # the planted leg is ~98-99.6% extended through stance, so the 2 cm cannot go into the swing (out of reach):
    # the planted foot creeps forward evenly by delta across the whole stance instead; swing and landing untouched
    def offset(i):
        if i >= s_start: return delta * ((i - s_start) / span)
        if i < s_end: return delta * ((i + L - s_start) / span) - delta
        return None
    fix_info = {"foot": S, "delta_mm": [round(x * 1000, 1) for x in delta[:2]], "method": "even creep across the seam stance",
                "stance_cycle_frames": [s_start + 1, s_end], "creep_mm_per_120fps_frame": round(delta.length / span * 1000, 3)}
    for c in range(CYC):
        for i in range(L):
            o = offset(i)
            if o is None: continue
            fr = c * L + i + 1; sc.frame_set(fr)
            solve_leg(S, ank[S][i] + d * c + o)
            for n in (f"upperleg01.{S}", f"lowerleg01.{S}", f"foot.{S}"): PB[n].keyframe_insert("rotation_quaternion", frame=fr)
# linear interpolation is irrelevant (every frame keyed); measure on the shoe mesh and joints
shoe = next(o for o in bpy.data.objects if o.name.endswith("shoes01"))
JOINTS = ["foot.L", "foot.R", "lowerleg01.L", "lowerleg01.R", "upperleg01.L", "upperleg01.R", "wrist.L", "wrist.R",
          "lowerarm01.L", "lowerarm01.R", "upperarm01.L", "upperarm01.R", "head", "spine05"]
SH = []; JP = {n: [] for n in JOINTS}
for f in range(1, nf + 1):
    sc.frame_set(f); dg = bpy.context.evaluated_depsgraph_get(); me = shoe.evaluated_get(dg).to_mesh()
    SH.append([tuple(shoe.matrix_world @ v.co) for v in me.vertices]); shoe.evaluated_get(dg).to_mesh_clear()
    for n in JOINTS: JP[n].append(tuple(rig.matrix_world @ PB[n].head))
np.save(f"{OUT}/shoe_pts.npy", np.array(SH)); np.save(f"{OUT}/shoe_side.npy", np.array([v.co.x > 0 for v in shoe.data.vertices]))
json.dump(JP, open(f"{OUT}/joints.json", "w"))
# seam continuity: pelvis-relative joint acceleration (120 fps) at the wraps vs everywhere else
P = {n: np.array(v) for n, v in JP.items()}; pel = P["spine05"]
seams = [c * L for c in range(1, CYC)]                  # 0-based index of the first frame of each new cycle
rep = {"foot_fix": fix_info, "K_frames": K, "K_seconds": round(K / 120, 3), "cycles": CYC, "loop_source_frames": [A, A + L - 1],
       "stride_m": round(d.length, 4), "cycle_s": round(L / 120, 4)}
acc_seam, acc_other, vjump = {}, {}, {}
for n in JOINTS:
    x = P[n] - (pel if n != "spine05" else 0)
    a = np.linalg.norm(x[2:] - 2 * x[1:-1] + x[:-2], axis=1) * 120 * 120          # index k -> frame k+1 (0-based centre)
    win = set(); [win.update(range(s - 3, s + 3)) for s in seams]
    sa = [a[k - 1] for k in sorted(win) if 1 <= k < len(a) + 1]
    oth = [a[k - 1] for k in range(1, len(a) + 1) if k not in win]
    acc_seam[n] = round(float(max(sa)), 1); acc_other[n] = round(float(max(oth)), 1)
    v = np.diff(x, axis=0) * 120
    vjump[n] = round(float(max(np.linalg.norm((v[s] - v[s - 1]) - (v[s - 1] - v[s - 2]), axis=0) for s in seams)), 3)
rep["seam_accel_max_m_s2"] = acc_seam; rep["non_seam_accel_max_m_s2"] = acc_other; rep["seam_velocity_change_excess_m_s"] = vjump
json.dump(rep, open(f"{OUT}/loop_report.json", "w"), indent=1); print("LOOP", json.dumps(rep))
if "--save" in argv: bpy.ops.wm.save_as_mainfile(filepath=argv[argv.index("--save") + 1])
