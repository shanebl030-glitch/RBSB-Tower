# Character checkpoint clip: rendered frame sequences composited at the game's close-up and
# normal zoom scales (studio renders, not in-engine). Walkers travel at exactly one stride per
# cycle so the planted feet don't slide; every person runs on their own phase.
# Usage: compose.py CP_DIR OUT_DIR. Created By Shane BlackbuRn
import sys, os, glob, math
from PIL import Image, ImageDraw, ImageFont

CP, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
RPXM = 256.0          # render px per metre
FOOT = (256, 499)     # floor point under the character origin in a 512x512 frame
W, H, FPS, SECS = 1600, 900, 24, 10
try:
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 17)
    small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14)
except OSError:
    font = small = ImageFont.load_default()
cache = {}


def seq(d, scale):
    key = (d, scale)
    if key not in cache:
        fs = sorted(glob.glob(os.path.join(CP, d, "f_*.png")))
        ims = []
        for f in fs:
            im = Image.open(f).convert("RGBA")
            r_, g_, b_, a_ = im.split(); im = Image.merge("RGBA", (r_, g_, b_, a_.point(lambda v: 0 if v < 14 else v)))  # drop shadow-catcher noise haze
            ims.append(im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS))
        cache[key] = ims
    return cache[key]


def put(canvas, d, scale, f, foot_xy, flip=False):
    ims = seq(d, scale)
    im = ims[f % len(ims)]
    if flip: im = im.transpose(Image.FLIP_LEFT_RIGHT)
    fx = (im.width - FOOT[0] * scale) if flip else FOOT[0] * scale
    canvas.alpha_composite(im, (round(foot_xy[0] - fx), round(foot_xy[1] - FOOT[1] * scale)))


# (folder, height factor k) for stride speed
K = {"chen": 1.72 / 1.75, "ava": 1.66 / 1.75, "dora": 1.62 / 1.75, "ben": 1.80 / 1.75}
CLOSE = 154 / RPXM    # ≈ game zoom 2.4 on a HiDPI screen (1.2x of the 128 px/m room render)
NORMAL = 64 / RPXM    # ≈ game zoom 1.0 on a HiDPI screen

frames = FPS * SECS
for i in range(frames):
    t = i / FPS
    c = Image.new("RGBA", (W, H), (222, 220, 215, 255)); d = ImageDraw.Draw(c)
    d.text((16, 10), "CHARACTER CHECKPOINT 1 · Blender 5.3.1 renders (Cycles, CPU) composited at game scales · studio lighting · NOT in-engine, NOT the game",
           fill=(60, 50, 30), font=font)
    d.text((16, 34), "Original characters made by script: continuous skinned mesh, clothing, faces, hair; IK planted feet and hand contact. Created By Shane BlackbuRn",
           fill=(70, 70, 75), font=small)
    # --- close-up row: floor at y=430
    fy = 440
    d.line((0, fy + 2, W, fy + 2), fill=(200, 197, 190), width=2)
    d.text((16, 64), "close-up (≈ game zoom 2.4, HiDPI)", fill=(30, 30, 30), font=small)
    # Chen walks right to left across the left half, side view, turning at the ends (flip).
    sp = 1.37 * K["chen"] * RPXM * CLOSE            # px per second
    span = 560.0; u = (t * sp) % (2 * span)
    x = 600 - (u if u < span else 2 * span - u)
    put(c, "chen_-90/walk", CLOSE, int(t * FPS), (x, fy), flip=u >= span)
    put(c, "chen_-90/sit_eat", CLOSE, int(t * FPS) + 5, (900, fy))
    put(c, "chen_-35/sit_type", CLOSE, int(t * FPS) + 17, (1240, fy))
    put(c, "chen_-90/idle", CLOSE, int(t * FPS) + 9, (1500, fy))
    # --- normal row: floor at y=820, four people, different builds, phases and directions
    fy2 = 830
    d.line((0, fy2 + 1, W, fy2 + 1), fill=(200, 197, 190), width=1)
    d.text((16, 560), "normal (≈ game zoom 1.0, HiDPI) · four different people, own phase and pace", fill=(30, 30, 30), font=small)
    for who, view, x0, ph, flip in (("ava", "-90", 1500, 0.0, False), ("chen", "-90", 200, 0.43, True),
                                     ("dora", "-35", 1400, 0.71, False), ("ben", "-35", 900, 0.2, False)):
        sp = 1.37 * K[who] * RPXM * NORMAL * (1.0 if view == "-90" else math.sin(math.radians(35)))
        x = x0 + (sp * t if flip else -sp * t)
        x = (x - 60) % (W + 120) - 0 + 0
        f = int(t * FPS + ph * 24)
        put(c, f"{who}_{view}/walk", NORMAL, f, (x, fy2 - (0 if view == "-90" else 14)), flip=flip)
    put(c, "chen_-90/sit_eat", NORMAL, int(t * FPS) + 30, (560, fy2))
    put(c, "ben_-35/sit_type", NORMAL, int(t * FPS) + 3, (700, fy2))
    c.convert("RGB").save(os.path.join(OUT, f"c_{i:04d}.png"))
print("frames", frames)
