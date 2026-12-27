# Measurement plots: raw retarget vs corrected (static PNG). Created By Shane BlackbuRn
import sys, json, numpy as np, matplotlib
matplotlib.use("Agg"); import matplotlib.pyplot as plt
RAW, FIN, OUT = sys.argv[1:4]
C_RAW, C_FIN, INK, INK2 = "#257de0", "#f47230", "#191919", "#666666"
def load(d):
    SH = np.load(f"{d}/shoe_pts.npy"); L = np.load(f"{d}/shoe_side.npy"); J = json.load(open(f"{d}/joints.json")); H = json.load(open(f"{d}/hands.json"))
    low = {"L": SH[:, L, 2].min(1) * 1000, "R": SH[:, ~L, 2].min(1) * 1000}
    pel = np.array(J["spine05"]); sp = np.r_[np.nan, np.linalg.norm(np.diff(pel[:, :2], axis=0), axis=1) * 120]
    hc = {S: np.array([r[1] if r[1] < 1000 else np.nan for r in H[S]["per_frame"]]) for S in "LR"}
    return low, sp, hc
r, f = load(RAW), load(FIN); t = np.arange(1, len(r[1]) + 1) / 120.0
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "axes.edgecolor": "#bbbbbb", "axes.labelcolor": INK2,
                     "xtick.color": INK2, "ytick.color": INK2, "axes.spines.top": False, "axes.spines.right": False})
fig, ax = plt.subplots(5, 1, figsize=(12, 15), sharex=True)
def panel(a, yr, yf, title, ylab, zero_label=None, ylim=None):
    a.plot(t, yr, color=C_RAW, lw=2, label="raw transfer"); a.plot(t, yf, color=C_FIN, lw=2, label="corrected")
    a.axhline(0, color=INK2, lw=1, ls="--")
    if zero_label: a.text(t[-1], 0, zero_label, color=INK2, fontsize=8, ha="right", va="bottom")
    a.set_title(title, loc="left", color=INK, fontsize=11); a.set_ylabel(ylab); a.grid(axis="y", color="#eeeeee", lw=0.8)
    if ylim: a.set_ylim(*ylim)
    a.legend(loc="upper right", frameon=False, fontsize=9)
panel(ax[0], r[0]["L"], f[0]["L"], "Left shoe: lowest sole point above the floor (shoe mesh)", "mm", "floor", (-10, 120))
panel(ax[1], r[0]["R"], f[0]["R"], "Right shoe: lowest sole point above the floor (shoe mesh)", "mm", "floor", (-10, 120))
panel(ax[2], r[2]["L"], f[2]["L"], "Left hand: nearest finger to the jeans (below 0 = fingers inside the clothes)", "mm", "clothes surface", (-45, 160))
panel(ax[3], r[2]["R"], f[2]["R"], "Right hand: nearest finger to the jeans (below 0 = fingers inside the clothes)", "mm", "clothes surface", (-45, 160))
panel(ax[4], r[1], f[1], "Pelvis horizontal speed (raw: capture jitter plus glitches near source frames 12 and 97)", "m/s", None, (0, 2.8))
ax[4].set_xlabel("time in the capture (s), 120 fps source, real time")
fig.suptitle("CMU 35_01 on the MakeHuman test character: raw transfer vs corrected", x=0.06, ha="left", fontsize=14, color=INK)
fig.text(0.06, 0.005, "Created By Shane BlackbuRn", fontsize=9, color=INK2)
fig.tight_layout(rect=(0, 0.015, 1, 0.98)); fig.savefig(OUT, dpi=110)
print("saved", OUT)
