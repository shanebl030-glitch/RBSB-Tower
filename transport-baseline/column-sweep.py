# Column feasibility sweep for U4 with the proposed rules (design analysis, not game code).
# Rules: shaft 3 bays wide, inside 0..63; no cell shared with stairs or another shaft;
# >= GAP clear bays edge-to-edge to any shaft on a shared floor. Rooms never block.
W, GAP = 64, 3
FLOORS = range(-3, 30)
def fixture(name):
    shafts = [(0, -3, 29), (57, -3, 29)]          # (bay, bottom, top), 3 wide
    stairs = []                                    # (bay, bottom) flights, 2 wide x 2 floors
    if name == "stacked":                          # one stair column at bays 30-31
        stairs = [(30, f) for f in range(-3, 29, 2)]
    if name == "staggered":                        # each flight moved along the floor
        stairs = [(3 + (k * 17) % 52, f) for k, f in enumerate(range(-3, 29, 2))]
    if name == "staggered-every-floor":            # a flight starting on every floor
        stairs = [(3 + (k * 23) % 52, f) for k, f in enumerate(range(-3, 29))]
    return shafts, stairs
def blocked(b, lo, hi, shafts, stairs):
    reasons = set()
    for (sb, s0, s1) in shafts:
        if s1 >= lo and s0 <= hi and (b < sb + 3 + GAP and sb < b + 3 + GAP):
            reasons.add("spacing")
    for (tb, t0) in stairs:
        if t0 + 1 >= lo and t0 <= hi and (b < tb + 2 and tb < b + 3):
            reasons.add("stairs")
    return reasons
for name in ["dense", "stacked", "staggered", "staggered-every-floor"]:
    shafts, stairs = fixture(name)
    for lo, hi, label in [(-3, 29, "B3-29"), (0, 29, "G-29")]:
        ok = [b for b in range(0, W - 2) if not blocked(b, lo, hi, shafts, stairs)]
        why = {}
        for b in range(0, W - 2):
            for r in blocked(b, lo, hi, shafts, stairs):
                why[r] = why.get(r, 0) + 1
        # how many shafts could be added greedily left to right with the gap rule
        placed = []
        for b in ok:
            if all(abs(b - p) >= 3 + GAP for p in placed):
                placed.append(b)
        print(f"{name:22s} {label}: {len(ok):2d}/62 columns legal; blocked by {why}; "
              f"up to {len(placed)} more full-height shafts, e.g. bays {placed[:6]}")
