# Key-pose sheet: N evenly spaced frames per sequence, cropped to the figure. Created By Shane BlackbuRn
import sys, os, glob
from PIL import Image, ImageDraw, ImageFont
out, n = sys.argv[1], int(sys.argv[2]); rows = []
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
for spec in sys.argv[3:]:
    d, label = spec.split("=")
    fs = sorted(glob.glob(os.path.join(d, "f_*.png"))); pick = [fs[round(i * len(fs) / n)] for i in range(n)]
    ims = [Image.open(f).convert("RGBA").crop((56, 40, 456, 512)) for f in pick]
    w, h = ims[0].size; row = Image.new("RGBA", (w * n, h + 24), (226, 224, 220, 255))
    for i, im in enumerate(ims): row.alpha_composite(im, (i * w, 24))
    ImageDraw.Draw(row).text((8, 4), label, fill=(40, 40, 40, 255), font=font); rows.append(row)
W = max(r.width for r in rows); H = sum(r.height for r in rows) + 30
sheet = Image.new("RGBA", (W, H), (226, 224, 220, 255)); y = 0
for r in rows: sheet.alpha_composite(r, (0, y)); y += r.height
ImageDraw.Draw(sheet).text((8, H - 24), "Studio renders, Blender 5.3.1 Cycles CPU, 256 px/m · original script-made characters · Created By Shane BlackbuRn", fill=(60, 60, 60, 255), font=font)
sheet.convert("RGB").save(out)
