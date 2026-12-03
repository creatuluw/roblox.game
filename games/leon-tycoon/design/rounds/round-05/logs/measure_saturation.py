import sys, colorsys
from PIL import Image
from collections import defaultdict

def measure(path):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    # carpet/kerb hue families seen on the board: amber/orange, teal, green, purple, plus kerb slate
    # sample every 2nd pixel for speed
    buckets = defaultdict(list)
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            r, g, b = px[x, y]
            hh, ss, vv = colorsys.rgb_to_hsv(r/255, g/255, b/255)
            if vv < 0.12 or vv > 0.97:
                continue  # skip night-dark and blown-out pixels
            hue = hh * 360
            fam = None
            if 15 <= hue <= 55: fam = "amber"
            elif 165 <= hue <= 210: fam = "teal"
            elif 85 <= hue <= 160: fam = "green"
            elif 250 <= hue <= 300: fam = "purple"
            elif 55 < hue < 85: fam = "olive"
            if fam:
                buckets[fam].append((ss, hh, vv))
    print(f"image {w}x{h} {path}")
    for fam, vals in sorted(buckets.items()):
        if len(vals) < 200:
            continue
        ss = sorted(v[0] for v in vals)
        n = len(ss)
        mean = sum(ss)/n
        p50, p90, p95, p99 = ss[int(n*0.5)], ss[int(n*0.9)], ss[int(n*0.95)], ss[min(n-1,int(n*0.99))]
        above35 = sum(1 for s in ss if s > 0.35)/n
        print(f"  {fam:8s} n={n:7d} meanSat={mean:.3f} p50={p50:.3f} p90={p90:.3f} p95={p95:.3f} p99={p99:.3f} frac>0.35={above35:.4f}")

for p in sys.argv[1:]:
    measure(p)
