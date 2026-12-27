# Encode PoC recordings with a caption footer. Created By Shane BlackbuRn
import sys, os, glob, subprocess, shutil
from PIL import Image, ImageDraw, ImageFont
P, OUT = sys.argv[1], sys.argv[2]; os.makedirs(OUT, exist_ok=True)
F = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15); FB = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
JOBS = [("demo_sprite", "20_godot_sprite_closeup.mp4", "Godot PoC - SPRITE method, close-up (260 px tall): one walking each way"),
        ("demo_mesh3d", "21_godot_3d_closeup.mp4", "Godot PoC - REAL-TIME 3D method, close-up (260 px tall): one walking each way"),
        ("tower_sprite80", "22_godot_sprite_250_people_80px.mp4", "Godot PoC - SPRITE method, 250 people at 80 px (medium zoom)"),
        ("tower_sprite40", "23_godot_sprite_500_people_40px.mp4", "Godot PoC - SPRITE method, 500 people at 40 px (far zoom)"),
        ("tower_mesh80", "24_godot_3d_50_people_80px.mp4", "Godot PoC - REAL-TIME 3D method, 50 people at 80 px (medium zoom)")]
for src, name, title in JOBS:
    fr = sorted(glob.glob(f"{P}/mov_{src}/f*.png"))[5:]
    if not fr: continue
    tmp = f"{P}/vtmp"; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    for i, f in enumerate(fr):
        im = Image.open(f).convert("RGB"); W, H = im.size; o = Image.new("RGB", (W, H + 64), (24, 22, 20)); o.paste(im, (0, 0)); d = ImageDraw.Draw(o)
        d.text((12, H + 8), title, font=FB, fill=(240, 236, 228))
        d.text((12, H + 36), "Recorded frame-by-frame at a fixed 30 fps = real-time playback (the fps counter shows recording speed, not performance). "
               "Isolated test, not the game.   Created By Shane BlackbuRn", font=F, fill=(185, 180, 170))
        o.save(f"{tmp}/{i:05d}.png")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "30", "-i", f"{tmp}/%05d.png", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "21",
                    f"{OUT}/{name}"], check=True); shutil.rmtree(tmp); print("video", name, len(fr))
