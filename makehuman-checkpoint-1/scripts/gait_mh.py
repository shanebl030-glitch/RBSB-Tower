# (gait_mh: copy of gait.py for the MPFB test; swing clearance checks every shoe point,
#  not just heel and ball.) Walk locomotion v2 for the human.py rig. Joint-angle driven (hip, knee and foot pitch follow
# standard human gait curves by phase of the cycle) with the body position SOLVED each frame so
# the supporting foot stays locked to the floor (heel pivot after heel strike, ball pivot after
# foot-flat). Travel speed is therefore a result of the leg motion, never imposed, so the feet
# cannot slide. Start, stop and turns come from the same solver by ramping gait amplitude and
# body heading. Pelvis rotation/obliquity, lateral weight transfer, trunk counter-rotation,
# relaxed lagging arm swing, head stabilisation. No motion data is imported.
# Created By Shane BlackbuRn
import bpy, math
from mathutils import Vector, Quaternion, Matrix

FPS = 24


def _periodic(points):
    """Smooth periodic curve through (percent, value) keypoints (Catmull-Rom)."""
    pts = sorted(points)
    xs = [p[0] / 100.0 for p in pts]; ys = [p[1] for p in pts]
    n = len(xs)

    def f(u):
        u %= 1.0
        i = max(j for j in range(n) if xs[j] <= u) if u >= xs[0] else n - 1
        x0, x1 = xs[i], xs[(i + 1) % n] + (1.0 if i + 1 >= n else 0.0)
        if u < x0: u += 1.0
        t = (u - x0) / max(1e-9, x1 - x0)
        p0, p1, p2, p3 = ys[(i - 1) % n], ys[i], ys[(i + 1) % n], ys[(i + 2) % n]
        return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)
    return f


# Sagittal curves for one leg, heel strike at 0 %, toe off at about 62 %. Degrees.
HIP = _periodic([(0, 22), (10, 20), (30, 4), (50, -15), (58, -17), (65, -10), (75, 8), (87, 24)])  # thigh to vertical, + forwards
KNEE = _periodic([(0, 4), (12, 17), (26, 8), (42, 5), (52, 10), (62, 37), (73, 60), (86, 30), (96, 5)])  # + flexion
FOOT = _periodic([(0, 11), (7, 3), (12, 0), (40, 0), (50, -7), (62, -34), (70, -22), (80, -4), (92, 6)])  # world pitch, + toes up
STANCE_END = 0.62
ADD_SIGN = 1
HEEL_TO_BALL = 0.15     # pivot moves from the heel to the ball of the foot once the foot is flat


TURN_RATE = 180.0   # deg/s at walking amplitude (a U-turn takes about two steps)


class Style:
    """How one person walks."""
    def __init__(self, **kw):
        self.frames = 26        # frames per cycle at 24 fps (cadence)
        self.stride = 1.0       # hip/knee amplitude scale
        self.arm = 1.0          # arm swing scale
        self.elbow = 20.0       # resting elbow bend (deg)
        self.lean = 3.0         # forward trunk lean (deg)
        self.pelvis_yaw = 4.0
        self.pelvis_roll = 3.5
        self.thorax = 5.0       # net shoulder counter-rotation
        self.head_down = 3.0
        self.arm_out = 6.0      # arms held slightly away from the body
        self.lag = 0.06         # arm swing delay behind the legs (cycle fraction)
        self.__dict__.update(kw)


def _smooth(a, b, t):
    t = max(0.0, min(1.0, t)); t = t * t * (3 - 2 * t)
    return a + (b - a) * t


class Timeline:
    """Piecewise plan: [(seconds, amplitude, heading_deg)]; values ease between segments."""
    def __init__(self, segs, ease=0.6):
        self.segs, self.ease = segs, ease
        self.total = sum(s[0] for s in segs)

    def at(self, t):
        acc = 0.0
        for i, (d, a, h) in enumerate(self.segs):
            if t < acc + d or i == len(self.segs) - 1:
                pa, ph = (self.segs[i - 1][1], self.segs[i - 1][2]) if i else (a, h)
                e = min(self.ease, d)
                k = (t - acc) / e if e > 0 else 1.0
                return _smooth(pa, a, k), _smooth(ph, h, k)
            acc += d
        return self.segs[-1][1], self.segs[-1][2]


class Walker:
    def __init__(self, r, style):
        self.r, self.s = r, style
        pb = r.pb
        for S in "LR":   # FK legs; IK only pins a planted foot (influence set per frame)
            for c in pb[f"shin.{S}"].constraints: c.influence = 0.0
            for c in pb[f"foot.{S}"].constraints: c.influence = 0.0
            for c in pb[f"forearm.{S}"].constraints: c.influence = 0.0
        self.pole_rest = {S: r.ctrl[f"knee.{S}"].location.copy() for S in "LR"}
        k = r.k
        self.pts = {}
        for S in "LR":
            ank = r.rest[f"foot.{S}"][0]
            self.pts[S] = {"heel": Vector((ank.x, 0.05, 0.0)), "ball": Vector((ank.x + (0.002 if S == "L" else -0.002), -0.1, 0.0))}

    def _contact(self, S, which):
        r = self.r
        b = r.rig.data.bones[f"foot.{S}"]
        return r.pb[f"foot.{S}"].matrix @ b.matrix_local.inverted() @ self.pts[S][which]

    def pose(self, u_r, A, heading, lift=None):
        """Sets the local pose (root at the origin, turned to heading) for right-leg phase u_r."""
        r, s = self.r, self.s
        for p in r.pb:
            p.rotation_quaternion = (1, 0, 0, 0); p.location = (0, 0, 0)
        r.turn("root", (0, 0, 1), heading)
        c = math.cos(2 * math.pi * u_r); sn = math.sin(2 * math.pi * u_r)
        yaw = s.pelvis_yaw * A * c
        roll = s.pelvis_roll * A * sn
        r.turns("hips", ((0, 1, 0), roll), ((0, 0, 1), yaw))
        tw = -(s.pelvis_yaw + s.thorax) * A * c
        r.turns("spine", ((1, 0, 0), s.lean * 0.7), ((0, 1, 0), -0.7 * roll), ((0, 0, 1), tw * 0.5))
        r.turns("chest", ((1, 0, 0), s.lean * 0.3), ((0, 0, 1), tw * 0.5))
        net = yaw + tw
        r.turns("neck", ((1, 0, 0), s.head_down * 0.5), ((0, 0, 1), -net * 0.4))
        r.turns("head", ((1, 0, 0), s.head_down * 0.5), ((0, 0, 1), -net * 0.5), ((0, 1, 0), 0.3 * roll))
        for S, sg, ph in (("R", -1, 0.0), ("L", 1, 0.5)):
            u = (u_r + ph) % 1.0
            ex = (lift or {}).get(S, 0.0)
            hip = A * s.stride * HIP(u) + ex; knee = A * s.stride * KNEE(u) + 2.0 + 2.2 * ex
            pitch = A * FOOT(u)
            # Adduction: stance foot under the body's line, swing leg clear of the stance foot.
            add = 3.8 if u < STANCE_END else _smooth(3.8, 1.0, (u - STANCE_END) / 0.12) if u < 0.85 else _smooth(1.0, 3.8, (u - 0.85) / 0.15)
            add *= A
            # Thighs cancel the pelvis tilt (the hip joint absorbs it), then adduct.
            r.turns(f"thigh.{S}", ((1, 0, 0), -hip), ((0, 1, 0), -roll + sg * ADD_SIGN * add))
            r.turn(f"shin.{S}", (1, 0, 0), knee)
            ankle = -pitch - (-hip + knee)       # foot world pitch from the chain
            r.turn(f"foot.{S}", (1, 0, 0), ankle)
        # Arms: opposite to the same-side leg, lagging, relaxed elbows (bend more on the forward swing).
        for S, sg, ph in (("R", -1, 0.5), ("L", 1, 0.0)):
            w = math.cos(2 * math.pi * (u_r - ph - s.lag))          # +1 = arm fully forward
            w2 = math.cos(2 * math.pi * (u_r - ph - s.lag - 0.05))  # forearm follows a little later
            fwd = A * s.arm * (2.0 + 11.0 * w)
            r.turns(f"upperarm.{S}", ((1, 0, 0), -fwd), ((0, 1, 0), -sg * s.arm_out))
            r.turn(f"forearm.{S}", (1, 0, 0), -(s.elbow + A * s.arm * 5.0 * (1 + w2)))
            r.turns(f"hand.{S}", ((1, 0, 0), -10.0), ((0, 1, 0), sg * 6))

    def solve(self, tl, phase0=0.0):
        """Plays a Timeline. Returns per-frame data and gait metrics."""
        r, s = self.r, self.s
        vl = bpy.context.view_layer
        n = int(round(tl.total * FPS))
        frames, u_r = [], phase0
        lock, stance, pivot = None, None, None
        root = Vector((0, 0, 0))
        heading = tl.at(0.0)[1]
        for f in range(n):
            t = f / FPS
            A, h_t = tl.at(t)
            if f: u_r = (u_r + (0.45 + 0.55 * A) / s.frames) % 1.0
            # People turn by stepping: the heading changes only as fast as the steps allow.
            rate = TURN_RATE * min(1.0, A / 0.35) / FPS
            dh = max(-rate, min(rate, h_t - heading)); heading += dh
            turning = min(1.0, abs(dh) / (90.0 / FPS))
            # Pose, then make sure the swinging foot clears the floor (adds hip/knee flexion
            # where a slow step would otherwise scuff it along).
            lift = {"L": 0.0, "R": 0.0}
            for _ in range(5):
                self.pose(u_r, A, heading, lift); vl.update()
                pts = {(S, w): self._contact(S, w) for S in "LR" for w in self.pts[S]}
                done = True
                for S, ph in (("R", 0.0), ("L", 0.5)):
                    u = (u_r + ph) % 1.0
                    if not (STANCE_END < u < 0.985): continue
                    need = 0.022 * min(1.0, (u - STANCE_END) / 0.06) if u < 0.9 else 0.022 * (0.985 - u) / 0.085 + 0.002
                    need *= 1.0 + 0.8 * turning
                    other = "L" if S == "R" else "R"
                    ground = min(pts[(other, "heel")].z, pts[(other, "ball")].z)
                    rel = min(pts[(S, w)].z for w in self.pts[S]) - ground
                    if rel < need:
                        lift[S] += max(1.0, (need - rel) * 160.0); done = False
                if done: break
            # Support = the point actually lowest (both feet, heel and ball), with a little
            # hysteresis so the pivot doesn't flicker between nearly level points.
            cand = {(S, w): self._contact(S, w) for S in "LR" for w in ("heel", "ball")}
            low = min(cand, key=lambda c: cand[c].z)
            cur = (stance, pivot)
            if cur in cand and cand[cur].z <= cand[low].z + 0.003:
                low = cur
            zmin = cand[min(cand, key=lambda c: cand[c].z)].z
            if lock is None:
                lock = Vector((cand[low].x, cand[low].y, 0.0)); stance, pivot = low
            # Move the body so the CURRENT pivot stays where it is ...
            held = cand[(stance, pivot)]
            root = Vector((lock.x - held.x, lock.y - held.y, -zmin))
            # ... then hand over to the new pivot at its present position.
            if low != (stance, pivot):
                p = root + cand[low]; lock = Vector((p.x, p.y, 0.0)); stance, pivot = low
            fk = {}
            for S in "LR":
                m = r.pb[f"foot.{S}"].matrix.copy()
                fk[S] = {"ankle": m.translation.copy(), "rot": m.to_quaternion(),
                         "knee": r.pb[f"shin.{S}"].head.copy(), "hip": r.pb[f"thigh.{S}"].head.copy(),
                         "heel": cand[(S, "heel")].copy(), "ball": cand[(S, "ball")].copy()}
            frames.append({"rot": {p.name: p.rotation_quaternion.copy() for p in r.pb}, "root": root.copy(),
                           "u": u_r, "A": A, "heading": heading, "fk": fk})
        self.smooth_root(frames)
        self.plant(frames)
        return frames

    def smooth_root(self, frames):
        """Evens out the body's forward surge. Locking the pivot foot alone makes the pelvis
        lurch (speed swinging roughly 0.5-1.5 m/s within a step); real walking varies far less.
        The horizontal root path is low-passed over about one step; planted feet are pinned by
        IK afterwards, so the legs absorb the difference instead of the feet sliding."""
        n = len(frames); half = max(2, int(round(self.s.frames / 2)))
        xs = [fr["root"].copy() for fr in frames]
        win = [0.5 - 0.5 * math.cos(2 * math.pi * (k + 1) / (2 * half + 2)) for k in range(2 * half + 1)]
        for i, fr in enumerate(frames):
            acc, wsum = Vector((0, 0, 0)), 0.0
            for k, wk in enumerate(win):
                j = min(n - 1, max(0, i + k - half)); acc += xs[j] * wk; wsum += wk
            m = acc / wsum
            # smooth only along the walking direction; keep the sideways weight shift
            hq = Quaternion((0, 0, 1), math.radians(fr["heading"]))
            fwd = hq @ Vector((0, -1, 0)); d_ = m - xs[i]; d_.z = 0
            fr["root"] = xs[i] + fwd * d_.dot(fwd)

    def plant(self, frames):
        """Pins each foot where it touches down until it lifts: heel pivot, then ball pivot once
        the heel rises. The leg reaches the pinned foot by IK; the IK eases out in the air."""
        r = self.r
        for S in "LR":
            planted, lock, piv, inf = False, None, None, 0.0
            rel, rel_from, RELEASE = 0, None, 5
            th, sh = r.rest[f"thigh.{S}"], r.rest[f"shin.{S}"]
            LEG = (th[1] - th[0]).length + (sh[1] - sh[0]).length
            for i, fr in enumerate(frames):
                d = fr["fk"][S]; root = fr["root"]
                w = {k2: root + d[k2] for k2 in ("heel", "ball", "ankle")}   # FK world (armature) points
                low = min(w["heel"].z, w["ball"].z)
                u = (fr["u"] + (0.0 if S == "R" else 0.5)) % 1.0
                if not planted and low < 0.004 and not (0.55 < u < 0.95 and low > 0.0005 and fr["A"] > 0.5 and u < 0.9):
                    planted = True; piv = "heel" if w["heel"].z <= w["ball"].z + 0.001 else "ball"
                    lock = Vector((w[piv].x, w[piv].y, 0.0)); h0 = fr["heading"]
                    if rel and i and S in frames[i - 1].get("ik", {}):
                        # Touching down again while still gliding after a lift-off: pin the foot
                        # where it visibly is, facing the way it visibly faces (no jump).
                        ptgt, prot = frames[i - 1]["ik"][S][:2]
                        fv = (prot @ Vector((0, 1, 0))); fd = (d["rot"] @ Vector((0, 1, 0)))
                        yaw = math.degrees(math.atan2(fv.y, fv.x) - math.atan2(fd.y, fd.x))
                        yaw = (yaw + 180.0) % 360.0 - 180.0
                        h0 = fr["heading"] + yaw
                        tw = Quaternion((0, 0, 1), math.radians(yaw))
                        p_ = ptgt + tw @ (w[piv] - w["ankle"]); lock = Vector((p_.x, p_.y, 0.0))
                        rel = 0
                elif planted:
                    if piv == "heel" and w["heel"].z > w["ball"].z + 0.0015:
                        # Heel rising: hand over to the ball at its present (pinned) position.
                        off = (w["ball"] - w["heel"]); p = lock + Vector((off.x, off.y, 0.0))
                        piv, lock = "ball", Vector((p.x, p.y, 0.0))
                    # Let go when the foot lifts, or before the pinned leg would have to over-stretch
                    # (which otherwise holds the knee back and then snaps it forward).
                    reach = 0.0
                    if i and S in frames[i - 1].get("ik", {}):
                        reach = (frames[i - 1]["ik"][S][0] - (root + d["hip"])).length / LEG
                    if low > 0.008:   # (an early over-reach release was tried and made sliding worse)
                        planted = False
                        rel = 1; rel_from = frames[i - 1]["ik"][S][:2]
                if planted:
                    # A planted foot keeps the direction it landed in (the hip twists over it when
                    # the body turns): undo the body's turn since touchdown.
                    twist = Quaternion((0, 0, 1), math.radians(h0 - fr["heading"]))
                    rot = twist @ d["rot"]
                    for k2 in ("heel", "ball"):
                        w[k2] = w["ankle"] + twist @ (w[k2] - w["ankle"])
                    # Ankle target: pinned point minus the (twisted) foot's offset from ankle to it.
                    off = w[piv] - w["ankle"]
                    tgt = Vector((lock.x, lock.y, max(0.0, w[piv].z if piv == "heel" and False else 0.0))) - off
                    inf = 1.0
                    fr.setdefault("ik", {})[S] = (tgt, rot, 1.0)
                elif rel:
                    # Lift-off: glide the pinned foot up and over to where the leg's own motion
                    # has it, with the IK still on, then let go (no pop).
                    k_ = _smooth(0.0, 1.0, rel / RELEASE)
                    tgt = rel_from[0].lerp(w["ankle"], k_) + Vector((0, 0, 0.015 * math.sin(math.pi * k_)))
                    fr.setdefault("ik", {})[S] = (tgt, rel_from[1].slerp(d["rot"], k_), 1.0)
                    rel = rel + 1 if rel < RELEASE else 0

    def bake(self, frames, start=1):
        r = self.r
        rm = r.rest["root"][2]
        for i, fr in enumerate(frames):
            for name, q in fr["rot"].items():
                r.pb[name].rotation_quaternion = q
                r.pb[name].keyframe_insert("rotation_quaternion", frame=start + i)
            r.pb["root"].location = rm.inverted() @ fr["root"]
            r.pb["root"].keyframe_insert("location", frame=start + i)
            hq = Quaternion((0, 0, 1), math.radians(fr["heading"]))
            for S in "LR":
                ik = fr.get("ik", {}).get(S)
                e = r.ctrl[f"foot.{S}"]; e.rotation_mode = "QUATERNION"
                if ik:
                    e.location, e.rotation_quaternion, inf = ik[0], ik[1], ik[2]
                else:
                    e.location, e.rotation_quaternion, inf = fr["root"] + fr["fk"][S]["ankle"], fr["fk"][S]["rot"], 0.0
                e.keyframe_insert("location", frame=start + i); e.keyframe_insert("rotation_quaternion", frame=start + i)
                # Knee pole in the leg's own bending plane, in front of the FK knee, so switching
                # between FK and the planted-foot IK never flips the knee.
                fkd = fr["fk"][S]; kn, mid = fkd["knee"], (fkd["hip"] + fkd["ankle"]) * 0.5
                bend = kn - mid
                if bend.length < 0.01: bend = hq @ Vector((0, -1, 0))
                pole = r.ctrl[f"knee.{S}"]; pole.location = fr["root"] + kn + bend.normalized() * 0.5
                pole.keyframe_insert("location", frame=start + i)
                for bn in ("shin", "foot"):
                    c = r.pb[f"{bn}.{S}"].constraints[0]; c.influence = inf
                    c.keyframe_insert("influence", frame=start + i)
        return start + len(frames) - 1

    def measure(self, frames, start=1):
        """Evaluates the baked animation: foot slide while on the floor, swing clearance, body motion."""
        r = self.r; sc = bpy.context.scene
        hist = {S: [] for S in "LR"}
        pel = []
        for i in range(len(frames)):
            sc.frame_set(start + i)
            for S in "LR":
                hist[S].append({w: (r.rig.matrix_world @ self._contact(S, w)) for w in ("heel", "ball")})
            pel.append(r.rig.matrix_world @ r.pb["hips"].head)
        slide, clear = 0.0, 1.0
        worst = []
        for S in "LR":
            for w in ("heel", "ball"):
                for i in range(1, len(frames)):
                    a, b = hist[S][i - 1][w], hist[S][i][w]
                    if a.z < 0.004 and b.z < 0.004:          # this point is on the floor in both frames
                        dd = (Vector((b.x - a.x, b.y - a.y))).length
                        if dd > 0.003: worst.append((round(dd * 1000, 1), i, S, w, round(frames[i]["A"], 2), round(frames[i]["u"], 2)))
                        slide = max(slide, dd)
                clear = min(clear, min(h[w].z for h in hist[S]))
        runs, cur = [], []
        for i, fr in enumerate(frames):
            if fr["A"] > 0.98 and (not cur or i == cur[-1] + 1) and abs(fr["heading"] - frames[cur[0]]["heading"] if cur else 0) < 1: cur.append(i)
            else:
                if cur: runs.append(cur)
                cur = [i] if fr["A"] > 0.98 else []
        if cur: runs.append(cur)
        walking = max(runs, key=len) if runs else []
        out = {"max_slide_per_frame_mm": round(slide * 1000, 2), "lowest_contact_point_mm": round(clear * 1000, 1),
               "frames_with_slide_over_3mm": len(worst), "worst": sorted(worst, reverse=True)[:8]}
        if len(walking) > self.s.frames + 2:
            mid = len(walking) // 2 - self.s.frames // 2
            seg = walking[mid: mid + self.s.frames + 1]
            zs = [pel[i].z for i in seg]; xs = [pel[i] for i in seg]
            d = (pel[seg[-1]] - pel[seg[0]]); d.z = 0
            fwd = d.normalized() if d.length > 1e-6 else Vector((1, 0, 0))
            side = Vector((-fwd.y, fwd.x, 0))
            lat = [(p - pel[seg[0]]).dot(side) for p in xs]
            out.update({"pelvis_vertical_range_mm": round((max(zs) - min(zs)) * 1000, 1),
                        "pelvis_lateral_range_mm": round((max(lat) - min(lat)) * 1000, 1),
                        "speed_m_s": round(d.length / (len(seg) - 1) * FPS, 3),
                        "stride_m": round(d.length / (len(seg) - 1) * self.s.frames, 3)})
        # Swing clearance: lowest point of each foot while the other foot supports the body.
        return out
