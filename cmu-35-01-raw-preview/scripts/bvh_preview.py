# Raw BVH skeleton preview: forward kinematics straight from the file, no smoothing, retiming or edits.
# Frame 0 (Hahne's added reference T-pose) is skipped; every other frame is drawn at native 120 fps.
# Usage: bvh_preview.py BVH OUTDIR. Created By Shane BlackbuRn
import sys, os, math, json
import numpy as np
from PIL import Image, ImageDraw, ImageFont
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bvh_check import parse
BVH, OUT = sys.argv[1], sys.argv[2]; os.makedirs(OUT, exist_ok=True)
UNIT = 0.056444   # CMU units to metres, (1/0.45)*2.54/100 per the CMU FAQ (via James's check); verified plausible below
joints, nf, ft, nc, frames = parse(BVH)
def R(axis, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return {"X": np.array([[1,0,0],[0,c,-s],[0,s,c]]), "Y": np.array([[c,0,s],[0,1,0],[-s,0,c]]), "Z": np.array([[c,-s,0],[s,c,0],[0,0,1]])}[axis]
# channel layout
lay = []; k = 0
for j in joints:
    lay.append((k, j.get("channels", []))); k += len(j.get("channels", []))
def fk(f):
    vals = frames[f]; pos = [None]*len(joints); rot = [None]*len(joints)
    for idx, j in enumerate(joints):
        k0, ch = lay[idx]; off = np.array(j["offset"])
        p = j.get("parent")
        if p is None: base_p, base_r = np.zeros(3), np.eye(3)
        else: base_p, base_r = pos[p], rot[p]
        lp = off.copy(); Rl = np.eye(3)
        for c, name in enumerate(ch):
            v = vals[k0 + c]
            if name.endswith("position"): lp["XYZ".index(name[0])] = v if p is None else lp["XYZ".index(name[0])]
            else: Rl = Rl @ R(name[0], v)
        if p is None: lp = np.array([vals[k0 + ch.index(a + "position")] for a in "XYZ"])
        pos[idx] = base_p + base_r @ lp; rot[idx] = base_r @ Rl
    return np.array(pos) * UNIT
P = np.array([fk(f) for f in range(1, nf)])           # skip frame 0 (reference T-pose)
names = [j["name"] for j in joints]; par = [j.get("parent") for j in joints]
ix = {n: i for i, n in enumerate(names) if n != "End Site"}
floor = P[:, :, 1].min()
P[:, :, 1] -= floor
# metrics from the raw motion (for later comparison with the retargeted character)
fps = 1 / ft; rep = {"fps": round(fps, 2), "frames_drawn": len(P), "duration_s": round(len(P) / fps, 3)}
hip = P[:, ix["Hips"]]
rep["pelvis_height_m"] = [round(hip[:, 1].min(), 3), round(hip[:, 1].max(), 3)]
rep["travel_m"] = round(float(np.linalg.norm(hip[-1, [0, 2]] - hip[0, [0, 2]])), 3)
rep["mean_speed_m_s"] = round(rep["travel_m"] / rep["duration_s"], 3)
head_end = [i for i, n in enumerate(names) if n == "End Site" and par[i] == ix["Head"]]
rep["head_top_height_m_frame1"] = round(float(P[0, head_end[0], 1]), 3) if head_end else None
for S in ("Left", "Right"):
    toe = P[:, ix[S + "ToeBase"]]; ank = P[:, ix[S + "Foot"]]
    v = np.linalg.norm(np.diff(ank[:, [0, 2]], axis=0), axis=1) * fps
    contact = list(ank[1:, 1] < ank[:, 1].min() + 0.03)      # ankle near its lowest height = stance
    for i in range(1, len(contact) - 4):                         # merge gaps of up to 4 frames (detector jitter)
        if contact[i - 1] and not contact[i] and any(contact[i:i + 5]):
            j = i
            while not contact[j]: contact[j] = True; j += 1
    # planted slide: horizontal drift of the ankle during each contact run
    runs = []; start = None
    for i, c in enumerate(contact + [False]):
        if c and start is None: start = i
        if not c and start is not None:
            if i - start >= 6: runs.append((start, i))
            start = None
    rep[S] = {"contacts": len(runs), "contact_frames": [[a + 1, b + 1] for a, b in runs],
              "ankle_drift_during_stance_mm": [round(float(np.linalg.norm(ank[b, [0, 2]] - ank[a, [0, 2]])) * 1000, 1) for a, b in runs],
              "ankle_min_height_mm": round(float(ank[:, 1].min()) * 1000, 1), "toe_min_height_mm": round(float(toe[:, 1].min()) * 1000, 1),
              "toe_max_swing_height_mm": round(float(toe[:, 1].max()) * 1000, 1)}
strikes = sorted([r[0] for S in ("Left", "Right") for r in rep[S]["contact_frames"]])
rep["step_starts"] = strikes
if len(strikes) > 2: rep["cadence_steps_per_min"] = round(60 * fps / float(np.mean(np.diff(strikes))), 1)
# arms-through-hips check: lateral (X) gap between each hand/wrist and the pelvis centre and its hip joint
for S in ("Left", "Right"):
    hand = P[:, ix[S + "Hand"]]; hj = P[:, ix[S + "UpLeg"]]
    side = 1 if S == "Left" else -1
    lat_from_centre = side * (hand[:, 0] - hip[:, 0]); lat_from_hipjoint = side * (hand[:, 0] - hj[:, 0])
    rep[S]["hand_lateral_from_pelvis_centre_m"] = [round(float(lat_from_centre.min()), 3), round(float(lat_from_centre.max()), 3)]
    rep[S]["hand_lateral_outside_hip_joint_m_min"] = round(float(lat_from_hipjoint.min()), 3)
    fwd = hand[:, 2] - hip[:, 2]; rep[S]["hand_swing_fwd_back_m"] = [round(float(fwd.min()), 3), round(float(fwd.max()), 3)]
rep["skeleton_note"] = "Converter layout: thorax segment has zero length (Neck and both shoulders sit at the top of Spine1), so the drawn chest is ~0.115 m short and shoulders low. Joint rotations are intact; retargeting uses rotations, not these lengths."
json.dump(rep, open(os.path.join(OUT, "raw_motion_report.json"), "w"), indent=1); print(json.dumps(rep))
# ---- drawing: profile (side) and three-quarter views side by side, real-time 120 fps
F = lambda n: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", n)
W, H = 1280, 640; scale = 230
def proj(p, view):
    x, y, z = p
    if view == "side": u = z                      # walking direction +Z, seen from the character's left (+X)
    else:
        a = math.radians(35); u = z * math.cos(a) - x * math.sin(a)
    return u, y
zmid = (P[:, ix["Hips"], 2].min() + P[:, ix["Hips"], 2].max()) / 2
LEFT = {i for i, n in enumerate(names) if n.startswith("L")}
def draw(f):
    im = Image.new("RGB", (W, H), (236, 233, 226)); d = ImageDraw.Draw(im)
    for vi, view in enumerate(("side", "3q")):
        ox = 40 + vi * 620; base = H - 90
        d.rectangle((ox, 40, ox + 600, base), outline=(190, 185, 175))
        # floor with 0.5 m ticks (fixed to the world, so travel is visible)
        d.line((ox, base, ox + 600, base), fill=(120, 115, 105), width=2)
        cu, _ = proj(P[f, ix["Hips"]], view)            # camera follows the pelvis sideways only
        for t in np.arange(-6, 6.01, 0.5):               # world-fixed floor ticks scroll past as he walks
            u, _ = proj((0, 0, t), view); X = ox + 300 + (u - cu) * scale
            if ox <= X <= ox + 600: d.line((X, base, X, base + 10), fill=(120, 115, 105), width=2)
        def sc(p):
            u, y = proj(p, view)
            return ox + 300 + (u - cu) * scale, base - y * scale
        for i, p in enumerate(par):
            if p is None or names[i] == "End Site" and par[i] is None: continue
            a, b = sc(P[f, p]), sc(P[f, i])
            col = (40, 90, 200) if (i in LEFT or p in LEFT) else (200, 60, 40)
            d.line((a, b), fill=col, width=4)
        for i in range(len(names)):
            x, y = sc(P[f, i]); d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=(30, 30, 30))
        d.text((ox + 8, 46), "profile (from the left)" if view == "side" else "three-quarter (35°)", fill=(60, 60, 60), font=F(16))
    t = f / fps
    d.text((40, 8), f"CMU 35_01 raw motion (Hahne BVH via meshula/cmu-mocap) · frame {f + 1}/{nf - 1} · {t:5.2f} s · native 120 fps, real time · blue = left, red = right",
           fill=(30, 30, 30), font=F(16))
    d.text((40, H - 60), "Unmodified: no smoothing, retiming or foot fixes; T-pose (file frame 0) excluded; camera follows the pelvis; floor ticks every 0.5 m are fixed to the ground. Short chest = converter skeleton layout (thorax length 0), not the motion.",
           fill=(60, 60, 60), font=F(14))
    d.text((40, H - 36), "Data: mocap.cs.cmu.edu (NSF EIA-0196217); BVH conversion by Bruce Hahne. Created By Shane BlackbuRn", fill=(90, 90, 90), font=F(13))
    return im
if os.environ.get("NO_FRAMES"): sys.exit(0)
fdir = os.path.join(OUT, "frames"); os.makedirs(fdir, exist_ok=True)
for f in range(len(P)): draw(f).save(os.path.join(fdir, f"{f:04d}.png"))
