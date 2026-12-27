# Assemble labelled review videos and stills from rendered frames. Created By Shane BlackbuRn
import sys, os, subprocess, json, shutil, numpy as np
from PIL import Image, ImageDraw, ImageFont
B = "/tmp/claude-0/s/683851239547/scratchpad/blender"; V = f"{B}/cmu_vid"; OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
F = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", s)
FB = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", s)
CREDIT = "Created By Shane BlackbuRn"
FR = list(range(1, 359, 4))
def frame(kind, view, f): return Image.open(f"{V}/{kind}/{view}_{f:04d}.png").convert("RGB")
def label(im, title, sub, seam=False):
    W, H = im.size; bar = 54; o = Image.new("RGB", (W, H + bar + 22), (24, 22, 20)); o.paste(im, (0, bar)); d = ImageDraw.Draw(o)
    d.text((10, 6), title, font=FB(17), fill=(240, 236, 228)); d.text((10, 30), sub, font=F(13), fill=(190, 184, 172))
    d.text((10, H + bar + 3), CREDIT, font=F(12), fill=(170, 164, 152))
    if seam:
        d.rectangle([0, bar, W - 1, H + bar - 1], outline=(235, 60, 50), width=6)
        d.text((W - 230, bar + 12), "LOOP SEAM (wraps here)", font=FB(16), fill=(235, 60, 50))
    return o
def enc(frames_dir, name, fps=30):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(fps), "-i", f"{frames_dir}/%05d.png",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", f"{OUT}/{name}"], check=True)
def write(seq, name, fps=30):
    tmp = f"{B}/cmu_tmp_{name}"; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    for i, im in enumerate(seq): im.save(f"{tmp}/{i:05d}.png")
    enc(tmp, name, fps); shutil.rmtree(tmp); print("video", name, len(seq), "frames")
def sub(f, extra=""): return f"source frame {f}/358   t = {(f - 1) / 120:5.2f} s   played at real time (30 fps = every 4th 120 fps capture frame){extra}"
VIEWS = [("profile_follow", "Profile, following camera (constant-speed, does not bob)"),
         ("tq_follow", "Three-quarter, following camera"),
         ("profile_fixed", "Profile, FIXED world camera: floor lines every 0.5 m expose any drift"),
         ("tq_fixed", "Three-quarter, FIXED world camera"),
         ("front_close", "Front close-up, following: arms, hands and clothing")]
for i, (v, t) in enumerate(VIEWS, 1):
    if not os.path.exists(f"{V}/final/{v}_0357.png"): print("missing", v); continue
    seq = [label(frame("final", v, f), f"CMU 35_01 on the MakeHuman test character (corrected)  |  {t}", sub(f)) for f in FR]
    write(seq + seq, f"{i:02d}_{v}.mp4")                         # played twice; each pass is the full 2.98 s capture, no loop blend
def side(v, f, half=False):
    a, b = frame("raw", v, f), frame("final", v, f)
    W, H = a.size; o = Image.new("RGB", (W * 2 + 6, H), (24, 22, 20)); o.paste(a, (0, 0)); o.paste(b, (W + 6, 0)); d = ImageDraw.Draw(o)
    for x, s in ((10, "RAW transfer (rotations only, calibrated height)"), (W + 16, "CORRECTED (filter + leg IK + contact + arm width)")):
        d.rectangle([x - 4, 6, x + 470, 32], fill=(24, 22, 20)); d.text((x, 9), s, font=FB(15), fill=(240, 236, 228))
    return o
for name, v in (("06_raw_vs_corrected_profile.mp4", "profile_follow"), ("07_raw_vs_corrected_feet.mp4", "feet_close")):
    if not os.path.exists(f"{V}/raw/{v}_0357.png") or not os.path.exists(f"{V}/final/{v}_0357.png"): print("missing", v); continue
    seq = [label(side(v, f), "Raw vs corrected, same frames side by side", sub(f)) for f in FR]
    slow = [label(side(v, f), "Raw vs corrected, HALF SPEED", sub(f, "  [slowed x0.5]")) for f in FR]
    write(seq + seq + [x for x in slow for _ in (0, 1)], name)
# stride loop: source frames 121..253 (34 video frames), wraps 257 -> 121; seam measured separately
LOOP = list(range(121, 257, 4))
if os.path.exists(f"{V}/final/profile_follow_0253.png"):
    seq = []
    for rep in range(4):
        for f in LOOP:
            seq.append(label(frame("final", "profile_follow", f), f"Stride loop {rep + 1}/4: frames 121-256 (1 stride, 1.13 s), NO blending",
                             sub(f, "   [seam: 256 -> 121]"), seam=(f == 121)))
    write(seq, "08_stride_loop_seam.mp4")
# game scale: crop the figure from the profile-follow frames and scale so the figure is 40 / 80 / 120 px tall
if os.path.exists(f"{V}/final/profile_follow_0357.png"):
    probe = np.asarray(frame("final", "profile_follow", 121)).astype(int)
    seq = []; PXM = None
    for f in FR:
        im = frame("final", "profile_follow", f); W, H = im.size
        crop = im.crop((W // 2 - 300, 0, W // 2 + 300, H))         # figure stays near the centre (following camera)
        fig_h = 0.95 * H                                            # ~1.78 m figure at 4.6 m, 50 mm lens: ~290 px/m at 0.75 res = ~0.95 of frame height (approximate)
        panel = Image.new("RGB", (960, 470), (40, 36, 32)); d = ImageDraw.Draw(panel); x = 20
        for px in (40, 80, 120):
            s = px / fig_h; sm = crop.resize((max(1, round(crop.width * s)), max(1, round(H * s))), Image.LANCZOS)
            big = sm.resize((sm.width * 2, sm.height * 2), Image.NEAREST)
            panel.paste(sm, (x, 40)); panel.paste(big, (x, 40 + sm.height + 30))
            d.text((x, 10), f"{px} px tall (1:1 and x2 pixels)", font=F(12), fill=(220, 214, 204)); x += max(big.width, 200) + 40
        seq.append(label(panel, "Game-scale check: same corrected walk at 40 / 80 / 120 px character height", sub(f)))
    write(seq + seq, "09_game_scale.mp4")
    seq[len(seq) // 3].save(f"{OUT}/game_scale_still.png")
print("COMPOSE_DONE")
