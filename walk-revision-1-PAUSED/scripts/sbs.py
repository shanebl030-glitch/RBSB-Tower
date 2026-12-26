# Before/after side-by-side at real time (24 fps): profile row and three-quarter row.
# Usage: sbs.py WR_DIR OUT_DIR. Created By Shane BlackbuRn
import sys, os, glob
from PIL import Image, ImageDraw, ImageFont
WR, OUT = sys.argv[1], sys.argv[2]; os.makedirs(OUT, exist_ok=True)
F = lambda n: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", n)
fb, fs_ = F(20), F(15)
seq = {k: sorted(glob.glob(os.path.join(WR, k, "f_*.png"))) for k in ("before_0", "after_0", "before_35", "after_35")}
w, h = Image.open(seq["after_0"][0]).size
n = len(seq["after_0"])
for i in range(n):
    c = Image.new("RGB", (2 * w + 12, 2 * h + 118), (24, 24, 28)); d = ImageDraw.Draw(c)
    d.text((14, 8), "WALK REVISION 1 · before / after · real time 24 fps · Blender 5.3.1 Cycles renders on a tiled floor · NOT in-engine", fill=(255, 214, 120), font=fb)
    d.text((14, 36), "LEFT: checkpoint-1 walk (loops)          RIGHT: revision 1 — start, walk, stop, turn, walk back, stop (same body)", fill=(225, 228, 235), font=fs_)
    for row, v in enumerate(("0", "35")):
        y = 64 + row * (h + 6)
        b = seq["before_" + v]; a = seq["after_" + v]
        c.paste(Image.open(b[i % len(b)]).convert("RGB"), (0, y)); c.paste(Image.open(a[min(i, len(a) - 1)]).convert("RGB"), (w + 12, y))
        d.text((10, y + 6), ("profile" if v == "0" else "three-quarter") + " · BEFORE", fill=(30, 30, 30), font=fs_)
        d.text((w + 22, y + 6), ("profile" if v == "0" else "three-quarter") + " · AFTER", fill=(30, 30, 30), font=fs_)
    d.text((14, 2 * h + 92), "Original script-made character; joint-angle gait with feet pinned on the floor (measured slide < 3 mm/frame). Created By Shane BlackbuRn", fill=(170, 175, 185), font=fs_)
    c.save(os.path.join(OUT, f"s_{i:04d}.png"))
print("frames", n)
