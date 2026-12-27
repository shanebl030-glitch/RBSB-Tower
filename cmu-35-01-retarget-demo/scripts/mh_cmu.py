# Retarget CMU 35_01 (Hahne BVH) onto the refined MakeHuman test character, isolated pilot.
#   * Reference: BVH frame 0 (Hahne's T-pose) <-> MPFB posed in a matching T-pose (legs and arms aimed along
#     the source T-pose directions). Feet: calibrated at each foot's own mid-stance frame <-> MPFB flat shoe.
#   * Per frame, each mapped source joint's world rotation change from its reference is applied to the MPFB
#     bone; unmapped MPFB bones (twist bones, fingers, toes) follow their parent, so the approved relaxed
#     hand pose rides on the captured wrist. Pelvis travel scaled by the leg-length ratio; native 120 fps kept.
#   * No smoothing, retiming or IK at this stage (raw retarget); metrics on the real shoe mesh.
# Usage: mh_cmu.py -- OUT [--save BLEND]. Created By Shane BlackbuRn
import sys, os, math, json, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
sys.path.insert(0, "/tmp/claude-0/s/683851239547/scratchpad/mocap_tools")
import mpfb_boot, bpy
import numpy as np
from mathutils import Vector, Matrix
import bvh_fk, mh_build, mh_neutral
argv = sys.argv[sys.argv.index("--") + 1:]; OUT = argv[0]; os.makedirs(OUT, exist_ok=True)
BVH = "/tmp/claude-0/s/683851239547/scratchpad/mocap_in/35_01.bvh"
t0 = time.time()
# ---- character: approved D-B4 hands
src = open(os.path.join(HERE, "mh_hands.py")).read()
ns = {}; exec(src[src.index("VARIANTS = {"):src.index("V = VARIANTS[VAR]")], ns); HV = ns["VARIANTS"]["after"]
spec = dict(mh_build.SPEC); spec["targets"] = HV["targets"]
rig, bm, used = mh_build.build(spec)
sc = bpy.context.scene; vl = bpy.context.view_layer
PB = rig.pose.bones
for p in PB: p.rotation_mode = "QUATERNION"
REST = {b.name: b.matrix_local.copy() for b in rig.data.bones}; R3 = {n: m.to_3x3() for n, m in REST.items()}
# ---- source
names, par, P, ROT, FPS = bvh_fk.load(BVH)
ix = {n: i for i, n in enumerate(names) if n != "End Site"}
C = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], float)      # BVH (X left, Y up, Z fwd) -> Blender (X left, Z up, -Y fwd)
def cv(v): return Vector((C @ v).tolist())
def cm(Rm): return Matrix((C @ Rm @ C.T).tolist())
NF = P.shape[0]
SIGMA = float(os.environ.get("CMU_FILTER_SIGMA", "0"))      # frames at 120 fps; 0 = raw. 2.5 ~ 6 Hz cut-off
USE_IK = os.environ.get("CMU_IK", "0") == "1"
ARM_ABD = float(os.environ.get("CMU_ARM_ABD", "0"))
def gauss_filter(arr, sigma):                                # zero-phase along axis 0, edges padded by reflection
    if sigma <= 0: return arr
    r = int(math.ceil(3 * sigma)); k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2); k /= k.sum()
    pad = np.concatenate([2 * arr[0] - arr[r:0:-1], arr, 2 * arr[-1] - arr[-2:-r - 2:-1]], axis=0)   # point reflection keeps end velocity
    out = np.zeros_like(arr)
    for i, w in enumerate(k): out += w * pad[i:i + len(arr)]
    return out
def mat_to_quat(m):
    from mathutils import Matrix as M3
    q = M3(m.tolist()).to_quaternion(); return np.array([q.w, q.x, q.y, q.z])
def quat_to_mat(q):
    from mathutils import Quaternion
    return np.array(Quaternion(q.tolist()).normalized().to_matrix())
if SIGMA > 0:
    body = slice(1, NF)                                      # never blend the calibration T-pose into the motion
    for j in range(P.shape[1]):
        P[body, j] = gauss_filter(P[body, j], SIGMA)
        Q = np.array([mat_to_quat(ROT[f, j]) for f in range(1, NF)])
        for i in range(1, len(Q)):                           # hemisphere continuity before averaging
            if np.dot(Q[i], Q[i - 1]) < 0: Q[i] = -Q[i]
        Q = gauss_filter(Q, SIGMA)
        for i, f in enumerate(range(1, NF)): ROT[f, j] = quat_to_mat(Q[i])
# mid-stance calibration frame per foot: planted (low, slow ankle) frame nearest the middle of the clip
calib = {}
for S, Sb in (("L", "Left"), ("R", "Right")):
    a = P[:, ix[Sb + "Foot"]]; h = a[:, 1]; v = np.r_[0, np.linalg.norm(np.diff(a[:, [0, 2]], axis=0), axis=1) * FPS]
    ok = [f for f in range(1, NF) if h[f] < h[1:].min() + 0.02 and v[f] < 0.10]
    calib[S] = min(ok, key=lambda f: abs(f - NF / 2))
# ---- MPFB reference pose (T-pose matching the source, flat feet, approved relaxed fingers)
for p in PB: p.matrix_basis = Matrix()
vl.update()
def head(n): return PB[n].head.copy()
def rot_about(n, Rm):
    pb = PB[n]; h = pb.head.copy()
    pb.matrix = Matrix.Translation(h) @ Rm.to_4x4() @ Matrix.Translation(-h) @ pb.matrix; vl.update()
def aim(first, end_joint, target):
    cur = head(end_joint) - head(first)
    rot_about(first, cur.rotation_difference(Vector(target).normalized()).to_matrix())
def sdir(a, b, f=0): return cv(P[f, ix[b]] - P[f, ix[a]])
for S, Sb, s in (("L", "Left", 1), ("R", "Right", -1)):
    aim(f"upperleg01.{S}", f"lowerleg01.{S}", sdir(Sb + "UpLeg", Sb + "Leg"))
    aim(f"lowerleg01.{S}", f"foot.{S}", sdir(Sb + "Leg", Sb + "Foot"))
    aim(f"foot.{S}", f"toe3-1.{S}", (s * 0.03, -0.9, -0.42))           # MPFB flat shoe (as the approved neutral)
    # body-width compensation: the reference arm is raised by ARM_ABD degrees about the forward axis, so in motion the
    # whole arm sits that much further from the body (the captured subject is narrower at the hips than this character)
    Rab = Matrix.Rotation(math.radians(ARM_ABD), 3, Vector((0, -s, 0)))
    aim(f"upperarm01.{S}", f"lowerarm01.{S}", Rab @ sdir(Sb + "Arm", Sb + "ForeArm"))
    aim(f"lowerarm01.{S}", f"wrist.{S}", Rab @ sdir(Sb + "ForeArm", Sb + "Hand"))
    aim(f"wrist.{S}", f"finger3-1.{S}", Rab @ sdir(Sb + "ForeArm", Sb + "Hand"))
    for fgr, base in HV["bases"]:
        for j, mul in HV["profile"]:
            n = f"finger{fgr}-{j}.{S}"
            rot_about(n, Matrix.Rotation(math.radians(base * mul * HV["curl"]), 3, PB[n].matrix.to_3x3().col[0].normalized()))
    for j in (1, 2, 3):
        n = f"finger1-{j}.{S}"; rot_about(n, Matrix.Rotation(math.radians(HV["thumb"]), 3, PB[n].matrix.to_3x3().col[0].normalized()))
N = {p.name: p.matrix.to_3x3() @ R3[p.name].inverted() for p in PB}
TP_HEAD = {n: PB[n].head.copy() for n in ("spine05", "foot.L", "foot.R", "upperleg01.L", "lowerleg01.L")}
# ---- mapping source joint -> MPFB bone (reference frame index per source joint)
MAP = {"root": "Hips", "spine05": "LowerBack", "spine03": "Spine", "spine02": "Spine1", "spine01": "Neck",
       "neck01": "Neck1", "head": "Head"}
for S, Sb in (("L", "Left"), ("R", "Right")):
    MAP.update({f"clavicle.{S}": Sb + "Shoulder", f"upperarm01.{S}": Sb + "Arm", f"lowerarm01.{S}": Sb + "ForeArm",
                f"wrist.{S}": Sb + "Hand", f"upperleg01.{S}": Sb + "UpLeg", f"lowerleg01.{S}": Sb + "Leg", f"foot.{S}": Sb + "Foot"})
REF = {b: 0 for b in MAP}; REF["foot.L"] = calib["L"]; REF["foot.R"] = calib["R"]
# leg-length scale (MPFB thigh+shin / source thigh+shin)
mp_leg = (REST["lowerleg01.L"].translation - REST["upperleg01.L"].translation).length + (REST["foot.L"].translation - REST["lowerleg01.L"].translation).length
src_leg = float(np.linalg.norm(P[0, ix["LeftLeg"]] - P[0, ix["LeftUpLeg"]]) + np.linalg.norm(P[0, ix["LeftFoot"]] - P[0, ix["LeftLeg"]]))
K = mp_leg / src_leg
# ---- bake every source frame (1..NF-1; frame 0 is the calibration T-pose)
order = [b.name for b in rig.data.bones]; ID = Matrix.Identity(3)
off = REST["spine05"].translation - REST["root"].translation
HIPMID_OFF = (REST["upperleg01.L"].translation + REST["upperleg01.R"].translation) / 2 - REST["root"].translation
sc.render.fps = 120; sc.frame_start, sc.frame_end = 1, NF - 1
hip0 = P[1, ix["Hips"]].copy()
for f in range(1, NF):
    D = {b: cm(ROT[f, ix[s]] @ ROT[REF[b], ix[s]].T) for b, s in MAP.items()}
    DN = {}
    for n in order:
        bb = rig.data.bones[n]
        Db = D[n] if n in D else (DN[bb.parent.name][0] if bb.parent else ID)
        DN[n] = (Db, Db @ N[n])
        Pm = DN[bb.parent.name][1] if bb.parent else ID
        PB[n].rotation_quaternion = (R3[n].inverted() @ Pm.inverted() @ DN[n][1] @ R3[n]).to_quaternion()
        PB[n].keyframe_insert("rotation_quaternion", frame=f)
    # anchor: midpoint of the two hip joints (source LeftUpLeg/RightUpLeg heads <-> MPFB upperleg01 heads)
    hm = (P[f, ix["LeftUpLeg"]] + P[f, ix["RightUpLeg"]]) / 2 - np.array([hip0[0], 0.0, hip0[2]])
    tgt = cv(hm * K)
    Hr = tgt - DN["root"][1] @ HIPMID_OFF
    PB["root"].location = R3["root"].inverted() @ (Hr - REST["root"].translation)
    PB["root"].keyframe_insert("location", frame=f)
# ---- optional leg IK: ankles follow the source's own (scaled) ankle paths; knee stays in its captured plane,
#      foot keeps its captured world orientation. Corrects the source's 15 mm leg-length asymmetry.
ik_info = None
if True:
    shoe0 = next(o for o in bpy.data.objects if o.name.endswith("shoes01"))
    sc.frame_set(1)
    # MPFB ankle height above the sole with the foot flat (neutral reference, mid-stance calibration)
    def ankle_over_sole(S):
        f = calib[S]; sc.frame_set(f); vl.update()
        dg = bpy.context.evaluated_depsgraph_get(); me = shoe0.evaluated_get(dg).to_mesh()
        zs = [(shoe0.matrix_world @ v.co).z for v, sd in zip(me.vertices, shoe0.data.vertices) if (sd.co.x > 0) == (S == "L")]
        shoe0.evaluated_get(dg).to_mesh_clear()
        return (rig.matrix_world @ PB[f"foot.{S}"].head).z - min(zs)
    h_mp = {S: ankle_over_sole(S) for S in "LR"}
    srcmin = {S: float(P[1:, ix[Sb + "Foot"], 1].min()) for S, Sb in (("L", "Left"), ("R", "Right"))}
    dzP = sum(h_mp[S] - K * srcmin[S] for S in "LR") / 2 - float(os.environ.get("CMU_DROP_MM", "0")) / 1000   # calibrated shift (optional drop)
    ik_info = {"mpfb_ankle_over_sole_mm": {S: round(h_mp[S] * 1000, 1) for S in "LR"}, "soft_frames": {"L": 0, "R": 0},
               "pelvis_shift_mm": round(dzP * 1000, 1)}
    for f in range(1, NF):                                    # calibrated height: flat mid-stance shoe on the floor
        sc.frame_set(f)
        PB["root"].location = PB["root"].location + R3["root"].inverted() @ Vector((0, 0, dzP))
        PB["root"].keyframe_insert("location", frame=f)
    if USE_IK:   # leg IK and the contact pass run only when asked (raw reference = rotations + calibrated height)
        LEGB = [f"{n}.{S}" for S in "LR" for n in ("upperleg01", "lowerleg01", "foot")]
        FKQ = {}
        for f in range(1, NF):                                     # remember the FK leg pose (IK always starts from it)
            sc.frame_set(f); FKQ[f] = {n: PB[n].rotation_quaternion.copy() for n in LEGB}
        def ankle_target(f, S, Sb):
            src = P[f, ix[Sb + "Foot"]] - np.array([hip0[0], 0.0, hip0[2]])
            T = cv(src * K); T.z = K * (P[f, ix[Sb + "Foot"], 1] - srcmin[S]) + h_mp[S]; return T
        def solve_leg(S, T):
            thigh, shin, foot = PB[f"upperleg01.{S}"], PB[f"lowerleg01.{S}"], PB[f"foot.{S}"]
            Wfoot = (rig.matrix_world.to_3x3() @ foot.matrix.to_3x3()).copy()
            H, Kn, A = thigh.head.copy(), shin.head.copy(), foot.head.copy()
            a, b = (Kn - H).length, (A - Kn).length; Lmax = a + b
            Tl = rig.matrix_world.inverted() @ T; d = (Tl - H).length
            da = float(os.environ.get("CMU_SOFT", "0.985")) * Lmax   # soft IK: ease into full extension (no snap)
            if d > da:
                d = da + (Lmax - da) * (1 - math.exp(-(d - da) / (Lmax - da))); ik_info["soft_frames"][S] += 1
            nrm = (Kn - H).cross(A - H)
            if nrm.length < 1e-6: nrm = Vector((1, 0, 0))
            nrm.normalize(); u = (Tl - H).normalized()
            alpha = math.acos(max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d))))
            c1, c2 = Matrix.Rotation(alpha, 3, nrm) @ u, Matrix.Rotation(-alpha, 3, nrm) @ u
            kd = c1 if (c1 - (Kn - H).normalized()).length <= (c2 - (Kn - H).normalized()).length else c2
            rot_about(f"upperleg01.{S}", (Kn - H).rotation_difference(kd).to_matrix())
            Kn2, A2 = shin.head.copy(), foot.head.copy()
            rot_about(f"lowerleg01.{S}", (A2 - Kn2).rotation_difference(H + u * d - Kn2).to_matrix())
            Wnow = rig.matrix_world.to_3x3() @ foot.matrix.to_3x3()
            rot_about(f"foot.{S}", rig.matrix_world.to_3x3().inverted() @ (Wfoot @ Wnow.inverted()) @ rig.matrix_world.to_3x3())
        sideL0 = np.array([v.co.x > 0 for v in shoe0.data.vertices])
        def run_ik(offsets, measure):
            ik_info["soft_frames"] = {"L": 0, "R": 0}; M = {S: [] for S in "LR"}
            for f in range(1, NF):
                sc.frame_set(f)
                for n in LEGB: PB[n].rotation_quaternion = FKQ[f][n]
                vl.update()
                for S, Sb in (("L", "Left"), ("R", "Right")):
                    solve_leg(S, ankle_target(f, S, Sb) + offsets[S][f])
                for n in LEGB: PB[n].keyframe_insert("rotation_quaternion", frame=f)
                if measure:
                    vl.update(); dg = bpy.context.evaluated_depsgraph_get(); me = shoe0.evaluated_get(dg).to_mesh()
                    V = np.array([tuple(shoe0.matrix_world @ v.co) for v in me.vertices]); shoe0.evaluated_get(dg).to_mesh_clear()
                    for S in "LR":
                        vs = V[sideL0 if S == "L" else ~sideL0]
                        M[S].append((vs[:, 2].min(), vs[:, 0].mean(), vs[:, 1].mean()))   # lowest sole point, whole-shoe centroid
            return M
        zero = {S: {f: Vector((0, 0, 0)) for f in range(1, NF)} for S in "LR"}
        M = run_ik(zero, True)                                     # pass A: ankles follow the source paths
        GROUND = os.environ.get("CMU_GROUND", "1") == "1"
        offs = {S: {f: Vector((0, 0, 0)) for f in range(1, NF)} for S in "LR"}
        if GROUND:   # pass B (vertical only): close the measured stance gap so the planted shoe meets the floor;
                     # horizontal motion stays exactly as captured
            RAMP = 14; ik_info["stances"] = {}; ik_info["closed_gap_mm"] = {}
            for S in "LR":
                m = np.array(M[S]); lo = m[:, 0]
                spd = np.r_[0, np.linalg.norm(np.diff(m[:, 1:3], axis=0), axis=1)] * FPS
                st = (lo < 0.030) & (spd < 0.45)
                runs = []; s0 = None
                for i, c in enumerate(list(st) + [False]):
                    if c and s0 is None: s0 = i
                    if not c and s0 is not None:
                        if i - s0 >= 10: runs.append((s0, i))
                        s0 = None
                ik_info["stances"][S] = [[a_ + 1, b_] for a_, b_ in runs]
                gaps = []
                for a_, b_ in runs:              # one constant gap per stance: median clearance while the shoe is flat and still
                    flat = [lo[i] for i in range(a_, b_) if spd[i] < 0.15]
                    gap = float(np.median(flat)) if flat else 0.0; gaps.append(round(gap * 1000, 1))
                    for i in range(a_, b_):      # smooth ramp in/out; never push the sole below the floor
                        w = min(1.0, (i - a_ + 1) / RAMP, (b_ - i) / RAMP); w = 0.5 - 0.5 * math.cos(math.pi * w)
                        offs[S][i + 1] = Vector((0, 0, -w * min(gap, max(lo[i], 0.0))))
                ik_info["closed_gap_mm"][S] = gaps
            run_ik(offs, False)
        ik_info["ground_pass"] = GROUND
    rep_ik = ik_info
# ---- shoe-mesh analysis
shoe = next(o for o in bpy.data.objects if o.name.endswith("shoes01"))
side = ["L" if v.co.x > 0 else "R" for v in shoe.data.vertices]
def shoe_pts():
    dg = bpy.context.evaluated_depsgraph_get(); me = shoe.evaluated_get(dg).to_mesh()
    out = np.array([tuple(shoe.matrix_world @ v.co) for v in me.vertices]); shoe.evaluated_get(dg).to_mesh_clear(); return out
JOINTS = ["foot.L", "foot.R", "lowerleg01.L", "lowerleg01.R", "upperleg01.L", "upperleg01.R", "wrist.L", "wrist.R",
          "lowerarm01.L", "lowerarm01.R", "upperarm01.L", "upperarm01.R", "head", "spine05"]
SH = []; JP = {n: [] for n in JOINTS}
for f in range(1, NF):
    sc.frame_set(f); SH.append(shoe_pts())
    for n in JOINTS: JP[n].append(tuple(rig.matrix_world @ PB[n].head))
SH = np.array(SH); sideL = np.array([s == "L" for s in side])
sole = {S: SH[:, (sideL if S == "L" else ~sideL), :] for S in "LR"}
rep = {"arm_abd_deg": ARM_ABD, "filter_sigma_frames": SIGMA, "leg_ik": USE_IK, "ik": ik_info, "source": {"file": "35_01.bvh", "fps": FPS, "frames_used": NF - 1, "calib_frames_feet": calib},
       "leg_scale_K": round(K, 4), "mpfb_leg_m": round(mp_leg, 3), "src_leg_m": round(src_leg, 3)}
lowest = {S: sole[S][:, :, 2].min(axis=1) for S in "LR"}            # per-frame lowest sole point
rep["raw_lowest_sole_m"] = {S: [round(float(lowest[S].min()), 4), round(float(lowest[S].max()), 4)] for S in "LR"}
np.save(os.path.join(OUT, "sole_lowest.npy"), np.stack([lowest["L"], lowest["R"]]))
json.dump(rep, open(os.path.join(OUT, "cmu_raw_report.json"), "w"), indent=1); print("RAW", json.dumps(rep))
np.save(os.path.join(OUT, "shoe_pts.npy"), SH); np.save(os.path.join(OUT, "shoe_side.npy"), sideL)
json.dump({n: v for n, v in JP.items()}, open(os.path.join(OUT, "joints.json"), "w"))
if "--save" in argv: bpy.ops.wm.save_as_mainfile(filepath=argv[argv.index("--save") + 1])
print("TIME", round(time.time() - t0, 1))
