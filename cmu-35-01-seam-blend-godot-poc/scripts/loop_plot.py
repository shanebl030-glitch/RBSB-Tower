# Seam continuity plots: before (unblended) vs after (blended). Created By Shane BlackbuRn
import sys, json, numpy as np, matplotlib
matplotlib.use("Agg"); import matplotlib.pyplot as plt
A, Bd, OUT = sys.argv[1:4]; C_B, C_A, INK, INK2 = "#257de0", "#f47230", "#191919", "#666666"
L = 136
def load(d):
    J = {k: np.array(v) for k, v in json.load(open(f"{d}/joints.json")).items()}; pel = J["spine05"]
    acc = np.max([np.linalg.norm(np.diff(J[n] - pel, 2, axis=0), axis=1) * 14400 for n in J if n != "spine05"], axis=0)
    SH = np.load(f"{d}/shoe_pts.npy"); s = np.load(f"{d}/shoe_side.npy"); V = SH[:, ~s]
    c = V[:, :, :2].mean(1); spd = np.r_[np.nan, np.linalg.norm(np.diff(c, axis=0), axis=1) * 120]
    return acc, V[:, :, 2].min(1) * 1000, spd
a, b = load(A), load(Bd); n = len(a[0]) + 2; t = np.arange(n) / 120
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "axes.edgecolor": "#bbbbbb", "axes.labelcolor": INK2, "xtick.color": INK2,
                     "ytick.color": INK2, "axes.spines.top": False, "axes.spines.right": False})
fig, ax = plt.subplots(3, 1, figsize=(12, 10), sharex=True)
def seams(x):
    for c in range(1, 4): x.axvline(c * L / 120, color="#ec4647", lw=1, ls=":")
ax[0].plot(t[1:-1], b[0], color=C_B, lw=2, label="before (unblended)"); ax[0].plot(t[1:-1], a[0], color=C_A, lw=2, label="after (seam blend)")
ax[0].set_yscale("log"); ax[0].set_ylabel("m/s² (log)"); ax[0].set_title("Largest joint acceleration relative to the pelvis, every 120 fps frame (spikes = discontinuity)", loc="left", color=INK, fontsize=11)
ax[1].plot(t[:len(b[1])], b[1], color=C_B, lw=2, label="before"); ax[1].plot(t[:len(a[1])], a[1], color=C_A, lw=2, label="after")
ax[1].axhline(0, color=INK2, lw=1, ls="--"); ax[1].set_ylim(-5, 80); ax[1].set_ylabel("mm"); ax[1].set_title("Right shoe: lowest sole point above the floor", loc="left", color=INK, fontsize=11)
ax[2].plot(t[:len(b[2])], b[2], color=C_B, lw=2, label="before"); ax[2].plot(t[:len(a[2])], a[2], color=C_A, lw=2, label="after")
ax[2].set_ylim(0, 0.6); ax[2].set_ylabel("m/s"); ax[2].set_title("Right shoe horizontal speed (planted ≈ 0; the before line jumps at each seam)", loc="left", color=INK, fontsize=11)
ax[2].set_xlabel("time (s), 4 continuous cycles; red dotted lines = seams")
for x in ax: seams(x); x.legend(loc="upper right", frameon=False, fontsize=9); x.grid(axis="y", color="#eeeeee", lw=0.8)
fig.suptitle("Loop seam: before vs after the 0.2 s seam blend (CMU 35_01 stride on the MakeHuman test character)", x=0.06, ha="left", fontsize=13, color=INK)
fig.text(0.06, 0.005, "Created By Shane BlackbuRn", fontsize=9, color=INK2)
fig.tight_layout(rect=(0, 0.015, 1, 0.97)); fig.savefig(OUT, dpi=110); print("saved")
