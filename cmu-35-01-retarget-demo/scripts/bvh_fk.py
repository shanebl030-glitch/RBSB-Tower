# BVH forward kinematics (positions in metres and world rotation matrices, BVH axes). Created By Shane BlackbuRn
import math, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bvh_check import parse
UNIT = 0.056444
def _R(axis, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return {"X": np.array([[1,0,0],[0,c,-s],[0,s,c]]), "Y": np.array([[c,0,s],[0,1,0],[-s,0,c]]), "Z": np.array([[c,-s,0],[s,c,0],[0,0,1]])}[axis]
def load(path):
    joints, nf, ft, nc, frames = parse(path)
    lay = []; k = 0
    for j in joints: lay.append(k); k += len(j.get("channels", []))
    names = [j["name"] for j in joints]; par = [j.get("parent") for j in joints]
    POS = np.zeros((nf, len(joints), 3)); ROT = np.zeros((nf, len(joints), 3, 3))
    for f in range(nf):
        v = frames[f]
        for i, j in enumerate(joints):
            ch = j.get("channels", []); k0 = lay[i]; p = par[i]
            Rl = np.eye(3); lp = np.array(j["offset"], float)
            for c, name in enumerate(ch):
                if name.endswith("rotation"): Rl = Rl @ _R(name[0], v[k0 + c])
            if p is None:
                lp = np.array([v[k0 + ch.index(a + "position")] for a in "XYZ"]); POS[f, i] = lp; ROT[f, i] = Rl
            else:
                POS[f, i] = POS[f, p] + ROT[f, p] @ lp; ROT[f, i] = ROT[f, p] @ Rl
    return names, par, POS * UNIT, ROT, 1.0 / ft
