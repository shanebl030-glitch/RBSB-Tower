# Shoe-mesh and joint metrics for a baked walk (arrays saved by mh_cmu.py). Created By Shane BlackbuRn
import sys, json, numpy as np
def analyse(SH, sideL, JP, fps, dz=0.0, contact_mm=5.0):
    SH = SH.copy(); SH[:, :, 2] += dz
    out = {"vertical_offset_mm": round(dz * 1000, 1)}
    per = {}
    for S in "LR":
        V = SH[:, sideL if S == "L" else ~sideL, :]                       # frames x verts x 3
        low = V[:, :, 2].min(axis=1)
        on = V[:, :, 2] < contact_mm / 1000
        step = np.linalg.norm(np.diff(V[:, :, :2], axis=0), axis=2)     # per-vertex horizontal motion per frame
        # stance runs: frames with any vertex in contact
        spd = np.r_[0, np.linalg.norm(np.diff(V[np.arange(len(V)), V[:, :, 2].argmin(axis=1), :2], axis=0), axis=1)] * fps
        lowv = V[:, :, 2].min(axis=1)
        anyon = (lowv < 0.015) & (spd < 0.25)                            # stance: sole near the floor and barely moving
        on = V[:, :, 2] < lowv[:, None] + contact_mm / 1000              # contact patch: vertices within 5 mm of the lowest point
        runs = []; s0 = None
        for i, c in enumerate(list(anyon) + [False]):
            if c and s0 is None: s0 = i
            if not c and s0 is not None:
                if i - s0 >= 12: runs.append((s0, i))
                s0 = None
        st = np.zeros(len(V), bool)
        for a, b in runs: st[a:b] = True
        both = on[1:] & on[:-1] & (st[1:] & st[:-1])[:, None]
        slide = np.where(both, step, 0).max(axis=1) if len(step) else np.zeros(1)   # worst contact-patch slide per frame in stance
        drift = []
        for a, b in runs:                                                  # sustained drift of the vertices in contact at mid-stance
            m = (a + b) // 2; vs = np.where(on[m])[0]
            if len(vs) == 0: continue
            ok = on[a:b][:, vs]                                            # keep only frames each vertex stays in contact
            d = np.linalg.norm(V[a:b, vs, :2] - V[m, vs, :2], axis=2)
            drift.append(round(float(np.where(ok, d, 0).max()) * 1000, 1))
        moving = np.linalg.norm(np.diff(V[:, :, :2].mean(axis=1), axis=0), axis=1) * fps   # whole-shoe horizontal speed
        swing_low = [(round(float(low[i + 1]) * 1000, 1), i + 2) for i in range(len(moving)) if moving[i] > 0.6]
        per[S] = {"lowest_sole_mm": [round(float(low.min()) * 1000, 1), round(float(low.max()) * 1000, 1)],
                  "penetration_frames_below_minus2mm": int((low < -0.002).sum()), "deepest_mm": round(float(low.min()) * 1000, 1),
                  "stances": [[a + 1, b] for a, b in runs], "stance_gap_mm_median": [round(float(np.median(low[a:b])) * 1000, 1) for a, b in runs], "stance_gap_mm_max": [round(float(low[a:b].max()) * 1000, 1) for a, b in runs],
                  "contact_slide_max_mm_per_frame": round(float(slide.max()) * 1000, 2),
                  "contact_slide_max_mm_s": round(float(slide.max()) * fps * 1000, 1),
                  "sustained_drift_per_stance_mm": drift,
                  "swing_min_clearance_mm": min(swing_low)[0] if swing_low else None}
    out["feet"] = per
    pops = {}
    for n, ps in JP.items():
        ps = np.array(ps); acc = np.linalg.norm(ps[2:] - 2 * ps[1:-1] + ps[:-2], axis=1) * fps * fps   # m/s^2
        pops[n] = {"max_m_s2": round(float(acc.max()), 1), "frames_over_11_5_m_s2": int((acc > 11.5).sum()),
                   "worst_frame": int(acc.argmax()) + 2}
    out["joint_accel_120fps"] = pops
    pops30 = {}
    for n, ps in JP.items():                                   # what the 30 fps video shows: every 4th frame
        ps = np.array(ps)[::4]; acc = np.linalg.norm(ps[2:] - 2 * ps[1:-1] + ps[:-2], axis=1) * 30 * 30
        pops30[n] = {"top3": [(int(i) * 4 + 1 + 4, round(float(acc[i]), 1)) for i in np.argsort(acc)[-3:][::-1]], "max_m_s2": round(float(acc.max()), 1), "frames_over_11_5_m_s2": int((acc > 11.5).sum()), "worst_video_frame": int(acc.argmax()) + 2}
    out["joint_accel_30fps_video"] = pops30
    pel = np.array(JP["spine05"]); v = np.linalg.norm(np.diff(pel[:, :2], axis=0), axis=1) * fps
    out["pelvis_speed_m_s"] = {"min": round(float(v.min()), 3), "max": round(float(v.max()), 3), "mean": round(float(v.mean()), 3)}
    out["travel_m"] = round(float(np.linalg.norm(pel[-1, :2] - pel[0, :2])), 3)
    return out
if __name__ == "__main__":
    d = sys.argv[1]; dz = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
    SH = np.load(f"{d}/shoe_pts.npy"); sideL = np.load(f"{d}/shoe_side.npy"); JP = json.load(open(f"{d}/joints.json"))
    if dz == 999: dz = -float(SH[:, :, 2].min())
    print(json.dumps(analyse(SH, sideL, JP, 120.0, dz), indent=1))
