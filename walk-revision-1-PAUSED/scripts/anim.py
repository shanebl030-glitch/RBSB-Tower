# Animation rig and actions for the human.py characters: leg IK with planted feet, arm IK for
# hand-to-object contact, FK arm swing for walking. Keyframed procedurally; no motion data is
# imported. Created By Shane BlackbuRn
import bpy, math
from mathutils import Vector, Quaternion, Matrix

FPS = 24


def _empty(name, loc, coll, parent=None):
    e = bpy.data.objects.new(name, None); e.empty_display_size = 0.05; e.location = loc
    coll.objects.link(e)
    if parent: e.parent = parent
    return e


class Rig:
    def __init__(self, rig, coll, k):
        self.rig, self.k = rig, k
        self.pb = rig.pose.bones
        for p in self.pb: p.rotation_mode = "QUATERNION"
        bones = rig.data.bones
        self.rest = {b.name: (b.head_local.copy(), b.tail_local.copy(), b.matrix_local.to_3x3().copy()) for b in bones}
        self.ctrl = {}
        for S, s in (("L", 1), ("R", -1)):
            ank = self.rest[f"foot.{S}"][0]
            self.ctrl[f"foot.{S}"] = _empty(f"{rig.name}_foot.{S}", ank, coll, rig)
            self.ctrl[f"knee.{S}"] = _empty(f"{rig.name}_kneepole.{S}", ank + Vector((0, -0.6, 0.45 * k)), coll, rig)
            wr = self.rest[f"hand.{S}"][0]
            self.ctrl[f"hand.{S}"] = _empty(f"{rig.name}_hand.{S}", wr, coll, rig)
            self.ctrl[f"elbow.{S}"] = _empty(f"{rig.name}_elbowpole.{S}", wr + Vector((s * 0.1, 0.5, 0.25)), coll, rig)
            c = self.pb[f"shin.{S}"].constraints.new("IK"); c.target = self.ctrl[f"foot.{S}"]
            c.pole_target = self.ctrl[f"knee.{S}"]; c.chain_count = 2
            self.leg_ik = c
            cr = self.pb[f"foot.{S}"].constraints.new("COPY_ROTATION"); cr.target = self.ctrl[f"foot.{S}"]
            ca = self.pb[f"forearm.{S}"].constraints.new("IK"); ca.target = self.ctrl[f"hand.{S}"]
            ca.pole_target = self.ctrl[f"elbow.{S}"]; ca.chain_count = 2; ca.influence = 0.0
        # The foot controllers carry the foot bone's rest orientation so Copy Rotation keeps it.
        for S in "LR":
            self.ctrl[f"foot.{S}"].rotation_mode = "QUATERNION"
            self.ctrl[f"foot.{S}"].rotation_quaternion = self.rest[f"foot.{S}"][2].to_quaternion()
        self._calibrate_poles()

    def _calibrate_poles(self):
        """Pick the pole angle that keeps each limb closest to its rest direction while bent."""
        vl = bpy.context.view_layer
        for limb, ctl, joint, bend in (("shin", "foot", "shin", Vector((0, 0, 0.05))),
                                       ("forearm", "hand", "forearm", Vector((0, -0.05, 0.08)))):
            for S in "LR":
                c = self.pb[f"{limb}.{S}"].constraints["IK"]; c.influence = 1.0
                t = self.ctrl[f"{ctl}.{S}"]; t.location = self.rest[f"{limb}.{S}"][1] + bend
                rest_joint = self.rest[f"{joint}.{S}"][0]
                best = None
                for a in range(-180, 180, 15):
                    c.pole_angle = math.radians(a); vl.update()
                    j = (self.rig.matrix_world.inverted() @ (self.rig.matrix_world @ self.pb[f"{joint}.{S}"].head))
                    d = (j - rest_joint).length
                    if best is None or d < best[0]: best = (d, a)
                c.pole_angle = math.radians(best[1])
                t.location = self.rest[f"{limb}.{S}"][1]
                if limb == "forearm": c.influence = 0.0
        vl.update()

    # --- posing helpers -----------------------------------------------------------------------
    def turn(self, bone, axis, deg):
        """Rotates a bone about an armature-space axis (relative to its parent's rest frame)."""
        m = self.rest[bone][2]
        q = Quaternion(Vector(axis), math.radians(deg))
        self.pb[bone].rotation_quaternion = (m.inverted() @ q.to_matrix() @ m).to_quaternion()

    def turns(self, bone, *rots):
        m = self.rest[bone][2]; q = Quaternion()
        for axis, deg in rots: q = Quaternion(Vector(axis), math.radians(deg)) @ q
        self.pb[bone].rotation_quaternion = (m.inverted() @ q.to_matrix() @ m).to_quaternion()
        if bone.startswith("upperarm."):
            # The shoulder (clavicle) takes a share of large arm movements, as a real one does.
            sb = "shoulder." + bone[-1]; ms = self.rest[sb][2]
            qs = Quaternion().slerp(q, 0.15)
            self.pb[sb].rotation_quaternion = (ms.inverted() @ qs.to_matrix() @ ms).to_quaternion()

    def foot(self, S, loc, pitch=0.0):
        e = self.ctrl[f"foot.{S}"]; e.location = loc
        e.rotation_quaternion = Quaternion((1, 0, 0), math.radians(pitch)) @ self.rest[f"foot.{S}"][2].to_quaternion()

    def hand(self, S, loc, influence=1.0):
        self.ctrl[f"hand.{S}"].location = loc
        self.pb[f"forearm.{S}"].constraints["IK"].influence = influence

    def key(self, f):
        for p in self.pb:
            p.keyframe_insert("rotation_quaternion", frame=f)
        self.pb["hips"].keyframe_insert("location", frame=f)
        for name, e in self.ctrl.items():
            e.keyframe_insert("location", frame=f)
            if name.startswith("foot"): e.keyframe_insert("rotation_quaternion", frame=f)
        for S in "LR":
            self.pb[f"forearm.{S}"].constraints["IK"].keyframe_insert("influence", frame=f)

    def reset(self):
        for p in self.pb:
            p.rotation_quaternion = (1, 0, 0, 0); p.location = (0, 0, 0)
        for S in "LR":
            self.foot(S, self.rest[f"foot.{S}"][0]); self.hand(S, self.rest[f"hand.{S}"][0], 0.0)

    def clear(self):
        for o in [self.rig] + list(self.ctrl.values()):
            o.animation_data_clear()
        for S in "LR":
            self.pb[f"forearm.{S}"].constraints["IK"].influence = 0.0

    def hips_offset(self, v):
        """Moves the hips by an armature-space offset (hips bone location is in its own frame)."""
        m = self.rest["hips"][2]
        self.pb["hips"].location = m.inverted() @ Vector(v)


# --- actions ----------------------------------------------------------------------------------
def walk(r, seed=0.0, frames=24, stride=None):
    """One walk cycle on the spot, facing -Y: the stance foot moves backwards at walking speed
    (so it stays planted once the sprite moves at stride per cycle), the swing foot lifts, rolls
    heel to toe; hips bob twice per cycle and sway; arms swing against the legs."""
    k = r.k; r.clear(); r.reset()
    stride = stride or 1.37 * k      # taller people take longer strides at the same cadence
    half = stride * 0.6 / 2          # stance travel either side of the hips
    for f in range(frames + 1):
        t = f / frames
        for S, ph in (("L", 0.0), ("R", 0.5)):
            u = (t + ph) % 1.0
            rest = r.rest[f"foot.{S}"][0]
            if u < 0.6:                                  # stance: heel strike at u=0, toe off at 0.6
                y = -half + (u / 0.6) * 2 * half
                roll = 0.0
                if u < 0.08: roll = 14 * (1 - u / 0.08)  # toes still up just after heel strike
                if u > 0.42: roll = -32 * ((u - 0.42) / 0.18) ** 1.5   # heel rising onto the toes
                z = rest.z + (0.11 * k * math.sin(math.radians(-roll)) if roll < 0 else 0.0)
            else:                                        # swing: forwards with a lift
                w = (u - 0.6) / 0.4
                e = 0.5 - 0.5 * math.cos(math.pi * w)
                y = half - e * 2 * half
                z = rest.z + 0.085 * k * math.sin(math.pi * w) ** 1.2 + 0.04 * k * (1 - w) ** 3
                roll = -32 * (1 - w) ** 2 + 14 * w ** 3
            r.foot(S, Vector((rest.x, y, z)), roll)
        bob = -0.022 * k * math.cos(4 * math.pi * t) - 0.012 * k
        sway = 0.018 * math.sin(2 * math.pi * t)
        r.hips_offset((sway, 0.0, bob))
        r.turn("hips", (0, 0, 1), 5 * math.sin(2 * math.pi * t))
        r.turns("chest", ((0, 0, 1), -8 * math.sin(2 * math.pi * t)), ((1, 0, 0), 3))
        r.turn("spine", (1, 0, 0), 3)
        r.turns("head", ((0, 0, 1), 3 * math.sin(2 * math.pi * t)), ((1, 0, 0), 2))
        for S, sgn in (("L", 1), ("R", -1)):
            swing = 22 * math.sin(2 * math.pi * t) * sgn
            r.turns(f"upperarm.{S}", ((1, 0, 0), -swing), ((0, 1, 0), sgn * 5))
            r.turn(f"forearm.{S}", (1, 0, 0), 14 + max(0.0, swing) * 0.9)
            r.turn(f"hand.{S}", (1, 0, 0), 6)
        r.key(f + 1)
    return frames


def idle(r, frames=48):
    """Standing, breathing, a small weight shift and a glance."""
    k = r.k; r.clear(); r.reset()
    for f in range(frames + 1):
        t = f / frames; w = math.sin(2 * math.pi * t)
        r.hips_offset((0.012 * w, 0, -0.018 * k - 0.004 * k * abs(w)))   # soft knees, never locked back
        r.turn("hips", (0, 1, 0), -1.5 * w)
        r.turns("chest", ((1, 0, 0), -1.5 * math.sin(4 * math.pi * t)), ((0, 1, 0), 1.5 * w))
        r.turns("head", ((0, 0, 1), 10 * math.sin(2 * math.pi * t + 1) ** 3), ((1, 0, 0), 4))
        for S, s in (("L", 1), ("R", -1)):
            r.foot(S, r.rest[f"foot.{S}"][0] + Vector((s * 0.02, 0, 0)), 0)
            r.turns(f"upperarm.{S}", ((0, 1, 0), s * 5), ((1, 0, 0), -3))
            r.turn(f"forearm.{S}", (1, 0, 0), 10)
        r.key(f + 1)
    return frames


SEAT_H = 0.46     # chair seat height (m)
TABLE_H = 0.74


def _seat(r, lean=6, frames=1):
    """Common seated pose: hips onto the seat, feet planted in front, back slightly forward."""
    k = r.k
    hip = r.rest["hips"][0]
    r.hips_offset((0, 0.04, SEAT_H + 0.095 - hip.z))
    for S, s in (("L", 1), ("R", -1)):
        rest = r.rest[f"foot.{S}"][0]
        r.foot(S, Vector((rest.x + s * 0.035, -0.36, rest.z)), 0)
    r.turn("hips", (1, 0, 0), 0)
    r.turn("spine", (1, 0, 0), lean)


def _head_point(r, fwd, up):
    """A point in front of the face, from the evaluated head bone (armature space)."""
    m = r.pb["head"].matrix
    return m.translation + (m.to_3x3() @ (r.rest["head"][2].inverted() @ Vector((0, -fwd, up))))


def _key_hands(r, f):
    for S in "LR":
        r.ctrl[f"hand.{S}"].keyframe_insert("location", frame=f)
        r.pb[f"forearm.{S}"].constraints["IK"].keyframe_insert("influence", frame=f)


def _eat_curve(t):
    """0 at the plate, 1 at the mouth: wait, lift, bite, return, chew."""
    if t < 0.15: return 0.0
    if t < 0.4: return 0.5 - 0.5 * math.cos(math.pi * (t - 0.15) / 0.25)
    if t < 0.55: return 1.0
    if t < 0.8: return 0.5 + 0.5 * math.cos(math.pi * (t - 0.55) / 0.25)
    return 0.0


def sit_eat(r, frames=48, plate=None):
    """Seated at a table: left hand rests by the plate, right hand lifts a forkful to the mouth
    (contact at both ends), head dips to meet it, chews. Body first, then hands placed on the
    evaluated pose of each frame."""
    plate = plate or Vector((0.06, -0.27, TABLE_H + 0.02))
    k = r.k; r.clear(); r.reset(); sc = bpy.context.scene
    for f in range(frames + 1):
        t = f / frames; e = _eat_curve(t)
        _seat(r, lean=8)
        chew = 2.5 * math.sin(8 * math.pi * t) if t > 0.55 else 0.0
        r.turns("head", ((1, 0, 0), 12 - 4 * e + chew))
        r.turn("chest", (1, 0, 0), 4 + 3 * (1 - e))
        r.turns("hand.R", ((0, 1, 0), -30 * e), ((1, 0, 0), -20 * e))
        r.key(f + 1)
    for f in range(frames + 1):
        t = f / frames; e = _eat_curve(t)
        sc.frame_set(f + 1)
        mouth = _head_point(r, 0.1, 0.06 * k)
        at_plate = plate + Vector((-0.05, 0.03, 0.05))
        at_mouth = mouth + Vector((-0.04, -0.09, -0.12))
        r.hand("R", at_plate.lerp(at_mouth, e) + Vector((0, 0, 0.05 * math.sin(math.pi * e))))
        r.hand("L", plate + Vector((0.2, 0.05, 0.03)))
        _key_hands(r, f + 1)
    return frames


def sit_type(r, frames=48, keys=Vector((0.0, -0.29, TABLE_H + 0.03))):
    """Seated at a desk, both hands on the keyboard with small independent finger-key motions,
    a glance down to the keys and back to the screen."""
    k = r.k; r.clear(); r.reset()
    for f in range(frames + 1):
        t = f / frames
        _seat(r, lean=5)
        for S, s, ph in (("L", 1, 0.0), ("R", -1, 0.37)):
            jig = Vector((0.006 * math.sin(2 * math.pi * (5 * t + ph)), 0.004 * math.sin(2 * math.pi * (3 * t + ph)),
                          0.008 * max(0.0, math.sin(2 * math.pi * (7 * t + ph)))))
            r.hand(S, keys + Vector((s * 0.1, 0.05, 0.03)) + jig)
            r.turn(f"hand.{S}", (1, 0, 0), -10)
        look = 1.0 if 0.55 < t < 0.75 else 0.0
        r.turns("head", ((1, 0, 0), 6 + 12 * look), ((0, 0, 1), 2 * math.sin(2 * math.pi * t)))
        r.turn("chest", (1, 0, 0), 4)
        r.key(f + 1)
    return frames
