# Seam-blend review videos: 4 continuous cycles, seams marked on a timeline bar. Created By Shane BlackbuRn
import sys, os, subprocess, shutil
from PIL import Image, ImageDraw, ImageFont
B = "/tmp/claude-0/s/683851239547/scratchpad/blender"; V = f"{B}/loop_vid"; OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
F = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", s)
FB = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", s)
L, CYC = 136, 4; FR = list(range(1, L * CYC + 1, 4)); SEAMS = [c * L + 1 for c in range(1, CYC)]
def fr(k, v, f): return Image.open(f"{V}/{k}/{v}_{f:04d}.png").convert("RGB")
def label(im, title, f, extra=""):
    W, H = im.size; top, bot = 54, 46; o = Image.new("RGB", (W, H + top + bot), (24, 22, 20)); o.paste(im, (0, top)); d = ImageDraw.Draw(o)
    c = (f - 1) // L + 1; i = (f - 1) % L + 1
    d.text((10, 6), title, font=FB(16), fill=(240, 236, 228))
    d.text((10, 30), f"cycle {c}/{CYC}  cycle frame {i}/{L}  (source {120 + i})  t = {(f - 1) / 120:5.2f} s  real time{extra}", font=F(13), fill=(190, 184, 172))
    y = H + top + 8; x0, x1 = 10, W - 10; d.rectangle([x0, y, x1, y + 10], fill=(60, 56, 52))   # timeline with seam ticks
    for s in SEAMS:
        xs = x0 + (x1 - x0) * (s - 1) / (L * CYC); d.rectangle([xs - 1, y - 4, xs + 1, y + 14], fill=(235, 60, 50))
    xp = x0 + (x1 - x0) * (f - 1) / (L * CYC); d.rectangle([x0, y, xp, y + 10], fill=(150, 170, 200))
    near = min(abs(f - s) for s in SEAMS)
    if near <= 6: d.text((W - 190, 30), "<< SEAM (wrap) >>", font=FB(14), fill=(235, 60, 50))
    d.text((10, y + 18), "red ticks = loop seams     Created By Shane BlackbuRn", font=F(12), fill=(170, 164, 152))
    return o
def side(v, f):
    a, b = fr("B", v, f), fr("A", v, f); W, H = a.size; o = Image.new("RGB", (W * 2 + 6, H), (24, 22, 20)); o.paste(a, (0, 0)); o.paste(b, (W + 6, 0)); d = ImageDraw.Draw(o)
    for x, s in ((10, "BEFORE: unblended loop"), (W + 16, "AFTER: 0.2 s seam blend + planted-foot fix")):
        d.rectangle([x - 4, 6, x + 400, 32], fill=(24, 22, 20)); d.text((x, 9), s, font=FB(15), fill=(240, 236, 228))
    return o
def write(seq, name):
    if os.path.exists(f"{OUT}/{name}"): print("exists", name); return
    tmp = f"{B}/ltmp_{name}"; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    for i, im in enumerate(seq): im.save(f"{tmp}/{i:05d}.png")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "30", "-i", f"{tmp}/%05d.png", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                    "-crf", "20", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", f"{OUT}/{name}"], check=True); shutil.rmtree(tmp); print("video", name, len(seq))
ok = lambda k, v: os.path.exists(f"{V}/{k}/{v}_{FR[-1]:04d}.png")
if ok("A", "profile_follow"):
    write([label(fr("A", "profile_follow", f), "Seam-blended loop, 4 continuous cycles (CMU 35_01 stride), profile following camera", f) for f in FR], "10_loop_blended_4_cycles.mp4")
if ok("A", "profile_fixed"):
    write([label(fr("A", "profile_fixed", f), "Seam-blended loop, 4 cycles, FIXED world camera (floor lines every 0.5 m)", f) for f in FR], "11_loop_blended_fixed_world.mp4")
for name, v in (("12_loop_before_after_profile.mp4", "profile_follow"), ("13_loop_before_after_feet.mp4", "feet_close")):
    if ok("A", v) and ok("B", v):
        seq = [label(side(v, f), "Loop seam: before vs after, same frames", f) for f in FR]
        win = [f for f in FR if any(s - 40 <= f <= s + 40 for s in SEAMS[:1])]
        slow = [label(side(v, f), "Loop seam close-up around the first wrap: QUARTER SPEED", f, "  [slowed x0.25]") for f in win for _ in range(4)]
        write(seq + slow, name)
print("DONE")
