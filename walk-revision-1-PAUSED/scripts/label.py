# Adds a header/footer to crowd frames. Created By Shane BlackbuRn
import sys, os, glob
from PIL import Image, ImageDraw, ImageFont
d, out, title = sys.argv[1], sys.argv[2], sys.argv[3]; os.makedirs(out, exist_ok=True)
f1 = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 18); f2 = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14)
for i, f in enumerate(sorted(glob.glob(d + "/f_*.png"))):
    im = Image.open(f).convert("RGB"); w, h = im.size
    c = Image.new("RGB", (w, h + 63), (24, 24, 28)); c.paste(im, (0, 34)); dr = ImageDraw.Draw(c)
    dr.text((10, 7), title, fill=(255, 214, 120), font=f1)
    dr.text((10, h + 40), "Blender 5.3.1 Cycles renders, real time 24 fps, NOT in-engine · original characters · Created By Shane BlackbuRn", fill=(170, 175, 185), font=f2)
    c.save(os.path.join(out, f"c_{i:04d}.png"))
