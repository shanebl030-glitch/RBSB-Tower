# Packs rendered frames into sprite sheets + JSON metadata for Godot. Created By Shane BlackbuRn
import json, glob, os, sys
from PIL import Image
out = sys.argv[1]; st = json.load(open(f"{out}/char_stats.json")); meta = {"px_per_m": 128, "fps": 24, "anims": {}}
for name, a in st["anims"].items():
    fs = sorted(glob.glob(f"{out}/{name}/f_*.png")); ims = [Image.open(f).convert("RGBA") for f in fs]
    w, h = ims[0].size; cols = 8; rows = (len(ims) + cols - 1) // cols
    sheet = Image.new("RGBA", (w * cols, h * rows), (0, 0, 0, 0))
    for i, im in enumerate(ims): sheet.paste(im, ((i % cols) * w, (i // cols) * h))
    sheet.save(f"{out}/sheet_{name}.png", optimize=True)
    cx, cy, cw, ch = a["crop_px"]; fx, fy = a["foot_in_room_px"]
    meta["anims"][name] = {"sheet": f"sheet_{name}.png", "frame": [w, h], "cols": cols, "count": len(ims),
        "crop_origin_in_room": [cx, cy], "foot_in_frame": [round(fx - cx, 1), round(fy - cy, 1)],
        "place_m": a["place_m"], "loop": True, "bytes": os.path.getsize(f"{out}/sheet_{name}.png")}
json.dump(meta, open(f"{out}/sprites.json", "w"), indent=1)
for n, m in meta["anims"].items(): print(n, m["frame"], m["count"], "frames", round(m["bytes"]/1024), "KB")
for f in ["room_back.png", "room_front.png"]: print(f, round(os.path.getsize(f"{out}/{f}")/1024), "KB")
