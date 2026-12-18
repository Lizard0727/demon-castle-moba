# Keeps tiny detached bits of a sprite (sparks, puppet strings, dangling charms) from being dropped by
# prep.py's island filter (< 150 px per layer): writes a copy of the sprite where each small island is
# joined to its nearest neighbour by a 1 px line at alpha 12 (about 5 %, invisible in the render).
# usage in a hero module:  "sprite_path": bridged("sprite_x.png", "x")
import os
import numpy as np

ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "assets", "art")
MIN_AREA = 150
MAX_GAP = 28


def _components(a):
    import cv2
    n, lab, st, _ = cv2.connectedComponentsWithStats((a > 10).astype(np.uint8), 8)
    return n, lab, st


def _region_map(polys, shape):
    from PIL import Image, ImageDraw
    reg = -np.ones(shape, np.int16)
    for k, poly in enumerate(polys or []):
        m = Image.new("L", (shape[1], shape[0]), 0); ImageDraw.Draw(m).polygon(poly, fill=255)
        m = np.array(m) > 127
        reg[m & (reg < 0)] = k
    return reg


def bridge(src, dst, polys=None):
    """polys: the hero's layer polygons in layer order (None for the torso); an island is only joined to
    pixels that end up in the same layer, so the join survives the per-layer island filter."""
    import cv2
    from PIL import Image
    im = np.array(Image.open(src).convert("RGBA"))
    a = im[..., 3]
    reg = _region_map([q for q in (polys or []) if q], a.shape)
    for _ in range(300):
        n, lab, st = _components(a)
        small = [i for i in range(1, n) if st[i, cv2.CC_STAT_AREA] < MIN_AREA]
        done = False
        for i in small:
            ys, xs = np.where(lab == i)
            x0, y0 = max(xs.min() - MAX_GAP, 0), max(ys.min() - MAX_GAP, 0)
            x1, y1 = min(xs.max() + MAX_GAP + 1, a.shape[1]), min(ys.max() + MAX_GAP + 1, a.shape[0])
            win = lab[y0:y1, x0:x1]
            r0 = np.bincount(reg[ys, xs] + 1).argmax() - 1
            oy, ox = np.where((win > 0) & (win != i) & (reg[y0:y1, x0:x1] == r0))
            if len(oy) == 0:
                continue
            oy = oy + y0; ox = ox + x0
            # closest pair (island pixel, other pixel)
            P = np.stack([xs, ys], 1).astype(float); Q = np.stack([ox, oy], 1).astype(float)
            if len(P) * len(Q) > 4e6:
                Q = Q[:: max(1, int(len(P) * len(Q) / 4e6))]
            d = ((P[:, None, :] - Q[None, :, :]) ** 2).sum(-1)
            k = np.unravel_index(np.argmin(d), d.shape)
            if d[k] > MAX_GAP ** 2:
                continue
            (px, py), (qx, qy) = P[k[0]].astype(int), Q[k[1]].astype(int)
            col = ((im[py, px, :3].astype(int) + im[qy, qx, :3].astype(int)) // 2)
            m = np.zeros(a.shape, np.uint8)
            cv2.line(m, (int(px), int(py)), (int(qx), int(qy)), 255, 1, cv2.LINE_8)
            put = (m > 0) & (a <= 10) & (reg == r0)
            if not put.any():
                continue
            im[put, :3] = col
            a[put] = 12
            done = True
            break           # recompute components after every join
        if not done:
            break
    im[..., 3] = a
    tmp = dst + ".tmp.png"
    Image.fromarray(im).save(tmp)
    os.replace(tmp, dst)


def bridged(sprite, hid, polys=None):
    out = os.environ.get("OUT", "/home/user/anim/out")
    dst = os.path.join(out, hid, "src", sprite)
    src = os.path.join(ART, sprite)
    key = repr(polys)
    stamp = dst + ".key"
    old = open(stamp).read() if os.path.exists(stamp) else None
    if not os.path.exists(dst) or os.path.getmtime(dst) < os.path.getmtime(src) or old != key:
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        bridge(src, dst, polys)
        with open(stamp + ".tmp", "w") as fh:
            fh.write(key)
        os.replace(stamp + ".tmp", stamp)
    return dst
