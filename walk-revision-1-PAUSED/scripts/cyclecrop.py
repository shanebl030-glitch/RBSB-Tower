# Crops consecutive frames around the walker (background = per-pixel median). Created By Shane BlackbuRn
import sys, glob, numpy as np
from PIL import Image
d, out, a, b, step = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
fs = sorted(glob.glob(d + "/f_*.png"))
bg = np.median(np.stack([np.asarray(Image.open(f).convert("RGB"), dtype=np.int16) for f in fs[::6]]), axis=0)
crops = []
for i in range(a, b, step):
    im = np.asarray(Image.open(fs[i]).convert("RGB"), dtype=np.int16)
    m = np.abs(im - bg).sum(axis=2) > 40
    ys, xs = np.nonzero(m)
    cx = int(np.median(xs)); top, bot = ys.min(), ys.max()
    h = bot - top + 20; w = int(h * 0.55)
    x0 = max(0, cx - w // 2); y0 = max(0, top - 10)
    crops.append(Image.fromarray(im.astype(np.uint8)).crop((x0, y0, x0 + w, y0 + h)))
H = max(c.height for c in crops); W = sum(c.width for c in crops)
sheet = Image.new("RGB", (W, H), (240, 240, 240)); x = 0
for c in crops: sheet.paste(c, (x, 0)); x += c.width
sheet.save(out)
