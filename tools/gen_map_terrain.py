#!/usr/bin/env python3
"""Shared helpers for the map generators: bushes (草丛), obstacles and jungle walls.

Used by gen_map_canyon.py and gen_map_classic.py.  Both maps are symmetric under a group of four transforms (see
`GROUPS`); designers only place items in ONE fundamental domain and `mirror()` copies them to the other three, so the
two teams (and the top / bottom lane) get exactly the same terrain.

Output schema (see docs/maps.md):
  bushes:    [{"id","shape":"circle","pos":[x,z],"r"} | {"id","shape":"poly","points":[[x,z]...]}]
  obstacles: [{"id","shape":"circle","pos","r","visual":"rock|ruin|tree|pillar"},
              {"id","shape":"box","pos","size":[w,d],"rot":deg,"visual":"wall|ruin"},
              {"id","shape":"wall","points":[[x,z]...],"r","visual":"cliff"}]   (a thick polyline = chain of capsules)
Run `python3 tools/gen_map_terrain.py` is not needed; the map generators import this module.
"""
import math
import random

SQ2 = math.sqrt(2.0)


def r1(v):
    return round(v, 1)


def rp(p):
    return [r1(p[0]), r1(p[1])]


# ---------------------------------------------------------------- symmetry groups
def canyon_group():
    """(x,z) -> identity, point reflection (team swap), reflection across the main diagonal (top <-> bottom lane), both."""
    return [lambda p: (p[0], p[1]), lambda p: (-p[0], -p[1]), lambda p: (-p[1], -p[0]), lambda p: (p[1], p[0])]


def classic_group():
    return [lambda p: (p[0], p[1]), lambda p: (-p[0], p[1]), lambda p: (p[0], -p[1]), lambda p: (-p[0], -p[1])]


def uv_to_xz(u, v):
    """canyon: u along the mid diagonal (negative = team 0), v across it (negative = top-left)."""
    return ((u + v) / SQ2, (v - u) / SQ2)


# ---------------------------------------------------------------- geometry
def seg_dist(p, a, b):
    abx, abz = b[0] - a[0], b[1] - a[1]
    l2 = max(abx * abx + abz * abz, 1e-9)
    t = max(0.0, min(1.0, ((p[0] - a[0]) * abx + (p[1] - a[1]) * abz) / l2))
    return math.hypot(p[0] - (a[0] + abx * t), p[1] - (a[1] + abz * t))


def seg_closest(p, a, b):
    abx, abz = b[0] - a[0], b[1] - a[1]
    l2 = max(abx * abx + abz * abz, 1e-9)
    t = max(0.0, min(1.0, ((p[0] - a[0]) * abx + (p[1] - a[1]) * abz) / l2))
    return (a[0] + abx * t, a[1] + abz * t)


def poly_dist(p, pts):
    return min(seg_dist(p, pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def poly_len(pts):
    return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def poly_sample(pts, s):
    """Point and unit tangent at fraction s of a polyline."""
    total = poly_len(pts)
    t = max(0.0, min(1.0, s)) * total
    for i in range(len(pts) - 1):
        seg = math.dist(pts[i], pts[i + 1])
        if t <= seg or i == len(pts) - 2:
            k = max(0.0, min(1.0, t / max(seg, 1e-9)))
            p = (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * k, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k)
            tg = ((pts[i + 1][0] - pts[i][0]) / max(seg, 1e-9), (pts[i + 1][1] - pts[i][1]) / max(seg, 1e-9))
            return p, tg
        t -= seg


def lane_point(lane, s, off=0.0):
    """Point at lane fraction s, `off` units to the left of the walking direction (x right, z down: normal = (-tz... ))."""
    p, tg = poly_sample(lane, s)
    return (p[0] - tg[1] * off, p[1] + tg[0] * off)


def blob(cx, cz, rx, rz, rot_deg, seed, n=9, jitter=0.18):
    """Irregular closed polygon around (cx, cz): an ellipse with seeded radial noise (counter-clockwise)."""
    rng = random.Random(seed)
    rot = math.radians(rot_deg)
    pts = []
    for k in range(n):
        a = math.tau * k / n
        k_r = 1.0 + rng.uniform(-jitter, jitter)
        x, z = math.cos(a) * rx * k_r, math.sin(a) * rz * k_r
        pts.append(rp((cx + x * math.cos(rot) - z * math.sin(rot), cz + x * math.sin(rot) + z * math.cos(rot))))
    return pts


# ---------------------------------------------------------------- the generator
class Terrain:
    def __init__(self, spec, group):
        self.spec = spec
        self.group = group
        self.bushes = []
        self.obstacles = []
        self.gaps = []        # (x, z, r) wall gaps, already mirrored
        self._seen = set()

    # -- placement helpers: everything below takes DOMAIN coordinates and writes all four images
    def _images(self, p):
        out = []
        for g in self.group:
            q = g(p)
            key = (round(q[0], 1), round(q[1], 1))
            if key in {k for k, _ in out}:
                continue
            out.append((key, q))
        return [q for _, q in out]

    def bush(self, pos, r, tag="b"):
        for q in self._images(pos):
            self.bushes.append({"id": "%s%d" % (tag, len(self.bushes)), "shape": "circle", "pos": rp(q), "r": r1(r)})

    def bush_poly(self, cx, cz, rx, rz, rot, seed, tag="p", n=9):
        base = blob(cx, cz, rx, rz, rot, seed, n)
        for gi, g in enumerate(self.group):
            q0 = g((cx, cz))
            if any(math.dist(q0, (b.get("pos") or b["points"][0])) < 0.15 for b in self.bushes if "pos" in b):
                pass
            pts = [rp(g(tuple(p))) for p in base]
            key = rp(g((cx, cz)))
            if any(b.get("key") == key for b in self.bushes):
                continue
            self.bushes.append({"id": "%s%d" % (tag, len(self.bushes)), "shape": "poly", "points": pts, "key": key})

    def rock(self, pos, r, visual="rock"):
        for q in self._images(pos):
            self.obstacles.append({"id": "o%d" % len(self.obstacles), "shape": "circle", "pos": rp(q), "r": r1(r), "visual": visual})

    def box(self, pos, size, rot, visual="wall"):
        """`rot` in degrees in the DOMAIN frame; images transform the direction vector too."""
        rad = math.radians(rot)
        d = (math.cos(rad), math.sin(rad))
        seen = set()
        for g in self.group:
            q = g(pos)
            key = (round(q[0], 1), round(q[1], 1))
            if key in seen:
                continue
            seen.add(key)
            q2 = g((pos[0] + d[0], pos[1] + d[1]))
            ang = math.degrees(math.atan2(q2[1] - q[1], q2[0] - q[0]))
            self.obstacles.append({"id": "o%d" % len(self.obstacles), "shape": "box", "pos": rp(q), "size": [r1(size[0]), r1(size[1])],
                                   "rot": r1(((ang + 90.0) % 180.0) - 90.0), "visual": visual})

    def gap(self, pos, r):
        for q in self._images(pos):
            self.gaps.append((q[0], q[1], r))

    # -- walls along the lanes
    def walls(self, wall_r, step, inner_gap, domain_ok, clear_fn, outer_margin, name="cliff"):
        """Thick walls (chains of capsules) on both sides of every lane, `inner_gap` from the lane edge.
        Samples only the fundamental domain (`domain_ok(lane_idx, s, side)`) and mirrors the chains."""
        sp = self.spec
        lane_w = sp["lane_w"]
        off = lane_w * 0.5 + inner_gap + wall_r
        half = sp["half"]
        chains_dom = []
        for li, lane in enumerate(sp["lanes"]):
            total = poly_len(lane)
            n = max(2, int(round(total / step)))
            for side in (1.0, -1.0):
                cur = []
                for k in range(n + 1):
                    s = k / n
                    if not domain_ok(li, s, side):
                        if len(cur) >= 2:
                            chains_dom.append(cur)
                        cur = []
                        continue
                    p = lane_point(lane, s, off * side)
                    ok = abs(p[0]) < half[0] - outer_margin and abs(p[1]) < half[1] - outer_margin
                    # keep the lane footprint of every other lane free of wall
                    if ok:
                        for lj, other in enumerate(sp["lanes"]):
                            lim = lane_w * 0.5 + inner_gap + wall_r * 0.2 if lj != li else off - 0.6
                            if poly_dist(p, other) < lim:
                                ok = False
                                break
                    if ok and clear_fn(p, wall_r):
                        ok = not self._in_gap(p, wall_r)
                    elif ok:
                        ok = False
                    if ok:
                        cur.append(p)
                    else:
                        if len(cur) >= 2:
                            chains_dom.append(cur)
                        cur = []
                if len(cur) >= 2:
                    chains_dom.append(cur)
        # mirror
        seen = set()
        for ch in chains_dom:
            for g in self.group:
                pts = [g(p) for p in ch]
                key = tuple(sorted((round(p[0], 1), round(p[1], 1)) for p in (pts[0], pts[-1])))
                key2 = (key, len(pts))
                if key2 in seen:
                    continue
                seen.add(key2)
                self.obstacles.append({"id": "w%d" % len(self.obstacles), "shape": "wall", "points": [rp(p) for p in pts], "r": r1(wall_r), "visual": name})

    def _in_gap(self, p, r):
        for gx, gz, gr in self.gaps:
            if math.hypot(p[0] - gx, p[1] - gz) < gr + r * 0.5:
                return True
        return False

    def to_json(self):
        bushes = []
        for b in self.bushes:
            b = dict(b)
            b.pop("key", None)
            bushes.append(b)
        return {"bushes": bushes, "obstacles": self.obstacles}


# ---------------------------------------------------------------- preview (PIL), used to eyeball the layout
def preview(spec, terrain_json, path, scale=5.0):
    from PIL import Image, ImageDraw
    hx, hz = spec["half"]
    W, H = int(hx * 2 * scale), int(hz * 2 * scale)
    im = Image.new("RGB", (W, H), (22, 26, 34))
    d = ImageDraw.Draw(im, "RGBA")

    def to(p):
        return ((p[0] + hx) * scale, (p[1] + hz) * scale)

    if spec.get("river"):
        d.line([to(p) for p in spec["river"]], fill=(30, 60, 90, 255), width=int(spec["river_w"] * scale))
    for lane in spec["lanes"]:
        d.line([to(p) for p in lane], fill=(80, 76, 92, 255), width=int(spec["lane_w"] * scale))
    for b in terrain_json["bushes"]:
        if b["shape"] == "circle":
            x, y = to(b["pos"])
            r = b["r"] * scale
            d.ellipse([x - r, y - r, x + r, y + r], fill=(40, 170, 90, 150))
        else:
            d.polygon([to(p) for p in b["points"]], fill=(40, 170, 90, 150))
    for o in terrain_json["obstacles"]:
        col = (190, 150, 90, 255)
        if o["shape"] == "circle":
            x, y = to(o["pos"])
            r = o["r"] * scale
            d.ellipse([x - r, y - r, x + r, y + r], fill=col)
        elif o["shape"] == "box":
            a = math.radians(o["rot"])
            ux, uz = math.cos(a) * o["size"][0] / 2, math.sin(a) * o["size"][0] / 2
            vx, vz = -math.sin(a) * o["size"][1] / 2, math.cos(a) * o["size"][1] / 2
            c = o["pos"]
            d.polygon([to((c[0] + ux + vx, c[1] + uz + vz)), to((c[0] - ux + vx, c[1] - uz + vz)), to((c[0] - ux - vx, c[1] - uz - vz)), to((c[0] + ux - vx, c[1] + uz - vz))], fill=(230, 120, 80, 255))
        else:
            pts = [to(p) for p in o["points"]]
            d.line(pts, fill=(150, 120, 80, 255), width=int(o["r"] * 2 * scale))
    for k, c in enumerate(spec.get("camps", [])):
        x, y = to(c)
        d.ellipse([x - 5, y - 5, x + 5, y + 5], outline=(255, 80, 200, 255), width=2)
    for p in spec.get("pits", []):
        x, y = to(p)
        d.ellipse([x - 8.5 * scale, y - 8.5 * scale, x + 8.5 * scale, y + 8.5 * scale], outline=(200, 80, 255, 255), width=2)
    for p in spec.get("structs", []):
        x, y = to(p)
        d.rectangle([x - 4, y - 4, x + 4, y + 4], fill=(240, 220, 80, 255))
    im.save(path)
