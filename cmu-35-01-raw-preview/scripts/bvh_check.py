# Plain-text BVH validator (no code from the file is executed). Created By Shane BlackbuRn
import sys, math, json
def parse(path):
    toks = open(path, encoding="ascii").read().split()
    i = 0; joints = []; stack = []; chans_total = 0
    assert toks[i] == "HIERARCHY"; i += 1
    while toks[i] != "MOTION":
        t = toks[i]
        if t in ("ROOT", "JOINT"):
            j = {"name": toks[i+1], "parent": stack[-1] if stack else None, "offset": None, "channels": [], "end": None}
            joints.append(j); i += 2
        elif t == "End":
            assert toks[i+1] == "Site"; i += 2; j = {"name": "End Site", "_end": True, "parent": stack[-1] if stack else None, "offset": None, "channels": []}; joints.append(j)
        elif t == "{":
            stack.append(len(joints) - 1); i += 1
        elif t == "}":
            stack.pop(); i += 1
        elif t == "OFFSET":
            joints[-1]["offset"] = [float(x) for x in toks[i+1:i+4]]; i += 4
        elif t == "CHANNELS":
            n = int(toks[i+1]); joints[-1]["channels"] = toks[i+2:i+2+n]; chans_total += n; i += 2 + n
        else: raise ValueError("unexpected token " + t)
    i += 1; assert toks[i] == "Frames:"; nf = int(toks[i+1]); i += 2
    assert toks[i] == "Frame" and toks[i+1] == "Time:"; ft = float(toks[i+2]); i += 3
    vals = [float(x) for x in toks[i:]]
    assert len(vals) == nf * chans_total, (len(vals), nf, chans_total)
    frames = [vals[k*chans_total:(k+1)*chans_total] for k in range(nf)]
    return joints, nf, ft, chans_total, frames
if __name__ == "__main__":
    joints, nf, ft, nc, frames = parse(sys.argv[1])
    real = [j for j in joints if not j.get("_end")]
    names = [j["name"] for j in real]
    L = lambda n: math.dist((0, 0, 0), next(j for j in real if j["name"] == n)["offset"])
    rep = {"joints": len(real), "end_sites": len(joints) - len(real), "channels": nc, "frames": nf, "frame_time": ft,
           "fps": round(1 / ft, 3), "duration_s_excl_tpose": round((nf - 1) * ft, 3),
           "root": names[0], "root_channels": real[0]["channels"], "names": names}
    for n in ("LeftUpLeg", "LeftLeg", "LeftFoot", "LeftArm", "LeftForeArm", "Spine", "Neck", "Head"):
        if n in names: rep[f"len_{n}"] = round(L(n), 3)
    rp = [f[0:3] for f in frames]
    rep["root_pos_frame0_tpose"] = [round(x, 2) for x in rp[0]]
    rep["root_pos_frame1"] = [round(x, 2) for x in rp[1]]
    rep["root_pos_last"] = [round(x, 2) for x in rp[-1]]
    d = [b - a for a, b in zip(rp[1], rp[-1])]
    rep["root_travel_xyz_excl_tpose"] = [round(x, 2) for x in d]
    rep["root_height_range"] = [round(min(p[1] for p in rp[1:]), 2), round(max(p[1] for p in rp[1:]), 2)]
    jumps = [math.dist(rp[k], rp[k+1]) for k in range(1, nf - 1)]
    rep["root_step_max_units_per_frame"] = round(max(jumps), 3); rep["root_step_mean"] = round(sum(jumps) / len(jumps), 3)
    rep["frame0_to_1_root_jump"] = round(math.dist(rp[0], rp[1]), 2)
    rep["nan_or_inf"] = any(not math.isfinite(v) for f in frames for v in f)
    print(json.dumps(rep, indent=1))
