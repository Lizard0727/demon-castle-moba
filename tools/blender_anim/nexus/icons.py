# 15 NEXUS skill icons (128x128 RGBA, round like the other skill icons), drawn with PIL + numpy glow.
# usage: python icons.py OUTDIR
import sys, os, math, random
import numpy as np
import cv2
from PIL import Image, ImageDraw

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
N = 512
C0 = N / 2
COL = {"aegis": (40, 215, 255), "rift": (255, 40, 25), "echo": (165, 70, 255)}
BG = {"aegis": (6, 20, 38), "rift": (26, 5, 6), "echo": (16, 8, 32)}


class Icon:
    def __init__(self, hero):
        self.hero = hero
        self.c = COL[hero]
        self.glow = Image.new("L", (N, N), 0)       # energy strokes (glowing, tinted)
        self.core = Image.new("RGBA", (N, N), (0, 0, 0, 0))   # crisp top layer
        self.under = Image.new("RGBA", (N, N), (0, 0, 0, 0))  # dark shapes under the glow
        self.g = ImageDraw.Draw(self.glow)
        self.k = ImageDraw.Draw(self.core)
        self.u = ImageDraw.Draw(self.under)

    def line(self, pts, w=10, core=True, bright=255):
        self.g.line(pts, fill=bright, width=w, joint="curve")
        if core:
            self.k.line(pts, fill=self.hot(), width=max(2, w // 3), joint="curve")

    def poly(self, pts, w=10, fill=None, core=True):
        if fill is not None:
            self.g.polygon(pts, fill=fill)
        self.line(list(pts) + [pts[0]], w, core)

    def hot(self, a=255):
        c = self.c
        return (min(255, c[0] + 150), min(255, c[1] + 150), min(255, c[2] + 150), a)

    def render(self, path):
        bgc = np.array(BG[self.hero], np.float32)
        y, x = np.mgrid[0:N, 0:N].astype(np.float32)
        d = np.sqrt((x - C0) ** 2 + (y - C0) ** 2) / C0
        cc = np.array(self.c, np.float32)
        img = bgc[None, None] * (1.15 - 0.5 * d[..., None]) + cc[None, None] * (0.22 * np.clip(1 - d, 0, 1) ** 1.5)[..., None]
        und = np.asarray(self.under).astype(np.float32) / 255
        img = img * (1 - und[..., 3:]) + und[..., :3] * 255 * und[..., 3:]
        g = np.asarray(self.glow).astype(np.float32) / 255
        halo = cv2.GaussianBlur(g, (0, 0), 14) * 1.3 + cv2.GaussianBlur(g, (0, 0), 5) * 0.9
        img = img + cc[None, None] * np.clip(halo, 0, 1.5)[..., None] * 0.9 + cc[None, None] * g[..., None] * 0.8
        core = np.asarray(self.core).astype(np.float32) / 255
        img = img * (1 - core[..., 3:]) + core[..., :3] * 255 * core[..., 3:]
        img = np.clip(img, 0, 255)
        # round mask + thin silver ring
        a = np.clip((0.985 - d) * 120, 0, 1)
        ring = np.clip(1 - np.abs(d - 0.955) * 55, 0, 1)
        ringc = np.array([200, 208, 220], np.float32) * (0.75 + 0.25 * (1 - (y / N)))[..., None]
        img = img * (1 - ring[..., None]) + ringc * ring[..., None]
        inner = np.clip(1 - np.abs(d - 0.925) * 90, 0, 1) * 0.6
        img = img * (1 - inner[..., None]) + cc[None, None] * inner[..., None]
        out = np.dstack([img, a * 255]).astype(np.uint8)
        Image.fromarray(out, "RGBA").resize((128, 128), Image.LANCZOS).save(path)


def hexpts(cx, cy, r, rot=0.0, sy=1.0):
    return [(cx + r * math.cos(rot + i * math.pi / 3), cy + sy * r * math.sin(rot + i * math.pi / 3)) for i in range(6)]


def hexgrid(ic, cx, cy, R, cell, sy=1.0, w=4, clip=None, bright=200):
    wv = cell * math.sqrt(3)
    rows = int(R / cell) + 2
    for j in range(-rows, rows + 1):
        for i in range(-rows, rows + 1):
            hx = i * wv + (j % 2) * wv / 2; hy = j * cell * 1.5
            if math.hypot(hx, hy) > R:
                continue
            pts = hexpts(cx + hx, cy + hy * sy, cell * 0.92, math.pi / 6, sy)
            if clip and not all(clip(p) for p in pts):
                continue
            ic.g.line(pts + [pts[0]], fill=bright, width=w)


def arc(cx, cy, r, a0, a1, n=40, sy=1.0):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + sy * r * math.sin(math.radians(a0 + (a1 - a0) * i / n)))
            for i in range(n + 1)]


def jag(x0, y0, x1, y1, n=6, amp=14, seed=1):
    rnd = random.Random(seed)
    pts = []
    for i in range(n + 1):
        u = i / n
        x = x0 + (x1 - x0) * u; y = y0 + (y1 - y0) * u
        if 0 < i < n:
            nx, ny = -(y1 - y0), (x1 - x0)
            L = math.hypot(nx, ny)
            o = rnd.uniform(-amp, amp)
            x += nx / L * o; y += ny / L * o
        pts.append((x, y))
    return pts


def silhouette(d, cx, cy, s, fill):
    """simple standing figure"""
    d.ellipse((cx - 22 * s, cy - 110 * s, cx + 22 * s, cy - 66 * s), fill=fill)
    d.polygon([(cx - 40 * s, cy - 60 * s), (cx + 40 * s, cy - 60 * s), (cx + 28 * s, cy + 10 * s), (cx - 28 * s, cy + 10 * s)], fill=fill)
    d.polygon([(cx - 26 * s, cy + 8 * s), (cx - 4 * s, cy + 8 * s), (cx - 8 * s, cy + 100 * s), (cx - 30 * s, cy + 100 * s)], fill=fill)
    d.polygon([(cx + 4 * s, cy + 8 * s), (cx + 26 * s, cy + 8 * s), (cx + 30 * s, cy + 100 * s), (cx + 8 * s, cy + 100 * s)], fill=fill)


# ------------------------------------------------------------------ AEGIS
def aegis_P(ic):
    pts = hexpts(C0, C0, 70, math.pi / 6)
    ic.poly(pts, 14, fill=230)
    ic.k.polygon(hexpts(C0, C0, 40, math.pi / 6), fill=ic.hot())
    ic.poly(hexpts(C0, C0, 112, math.pi / 6), 6)
    for r, a0 in ((150, -60), (180, 120)):
        ic.line(arc(C0, C0, r, a0, a0 + 110), 7)
    for i in range(10):     # particles drawn inward
        a = i * 36 + 12
        r0, r1 = 205, 150
        ic.line([(C0 + r0 * math.cos(math.radians(a)), C0 + r0 * math.sin(math.radians(a))),
                 (C0 + r1 * math.cos(math.radians(a)), C0 + r1 * math.sin(math.radians(a)))], 5, core=False)


def aegis_Q(ic):
    pts = hexpts(C0, C0 + 6, 170, math.pi / 2)
    ic.u.polygon(pts, fill=(10, 40, 70, 200))
    hexgrid(ic, C0, C0 + 6, 140, 32, w=4, bright=150)
    ic.poly(pts, 18)
    ic.poly(hexpts(C0, C0 + 6, 145, math.pi / 2), 5, core=False)
    ic.k.polygon(hexpts(C0, C0 + 6, 34, math.pi / 6), fill=(220, 235, 245, 255))
    ic.poly(hexpts(C0, C0 + 6, 34, math.pi / 6), 8)


def aegis_W(ic):
    cy = C0 + 60
    hexgrid(ic, C0, cy, 200, 34, sy=0.42, w=5, bright=210)
    ic.line(arc(C0, cy, 205, 0, 360, 80, 0.42), 9)
    for dx in (-90, 0, 90):    # downward pull chevrons
        for k in range(2):
            y = C0 - 120 + k * 50 + (20 if dx == 0 else 0)
            ic.line([(C0 + dx - 30, y), (C0 + dx, y + 28), (C0 + dx + 30, y)], 10)


def aegis_E(ic):
    # armoured wedge dashing right with a cyan thruster trail
    body = [(C0 + 120, C0), (C0 + 20, C0 - 90), (C0 - 30, C0 - 60), (C0 - 30, C0 + 60), (C0 + 20, C0 + 90)]
    ic.u.polygon(body, fill=(12, 30, 60, 255))
    ic.poly(body, 10)
    ic.k.polygon(hexpts(C0 + 30, C0, 24, math.pi / 6), fill=ic.hot())
    for i, dy in enumerate((-50, -15, 20, 55)):
        ic.line([(C0 - 60, C0 + dy), (C0 - 200 + i * 15, C0 + dy)], 12 - i * 2)
    ic.g.polygon([(C0 - 30, C0 - 40), (C0 - 150, C0), (C0 - 30, C0 + 40)], fill=200)


def aegis_R(ic):
    cy = C0 + 85
    R = 175
    inside = lambda p: (p[0] - C0) ** 2 + (p[1] - cy) ** 2 < (R - 6) ** 2 and p[1] < cy
    hexgrid(ic, C0, cy - 60, 230, 30, w=4, clip=inside, bright=170)
    ic.line(arc(C0, cy, R, 180, 360, 60), 14)
    ic.line(arc(C0, cy, R, 0, 360, 80, 0.25), 8)
    ic.line([(C0 - R - 20, cy), (C0 + R + 20, cy)], 4, core=False)
    silhouette(ic.u, C0, cy - 70, 0.75, (5, 15, 30, 255))


# ------------------------------------------------------------------ RIFT
def rift_rift(ic, cx, cy, ln, ang, seed):
    a = math.radians(ang)
    x0, y0 = cx - math.cos(a) * ln / 2, cy - math.sin(a) * ln / 2
    x1, y1 = cx + math.cos(a) * ln / 2, cy + math.sin(a) * ln / 2
    pts = jag(x0, y0, x1, y1, 6, 12, seed)
    ic.u.line(pts, fill=(0, 0, 0, 255), width=22)
    ic.line(pts, 9)


def rift_P(ic):
    vs = [(C0, C0 - 135), (C0 - 125, C0 + 85), (C0 + 125, C0 + 85)]
    for i in range(3):
        a, b = vs[i], vs[(i + 1) % 3]
        ic.line([a, b], 5, core=False, bright=170)
    for i, (x, y) in enumerate(vs):
        rift_rift(ic, x, y, 95, 70 + i * 40, i + 3)
    ic.k.ellipse((C0 - 12, C0 - 2, C0 + 12, C0 + 22), fill=ic.hot())


def rift_Q(ic):
    outer = arc(C0 - 30, C0 + 10, 180, -125, 80, 60)
    inner = arc(C0 + 45, C0 - 5, 140, 80, -125, 60)
    ic.u.polygon(arc(C0 - 30, C0 + 10, 196, -128, 83, 60) + arc(C0 + 50, C0 - 5, 128, 83, -128, 60), fill=(0, 0, 0, 255))
    ic.g.polygon(outer + inner, fill=255)
    ic.k.polygon(arc(C0 - 30, C0 + 10, 176, -112, 66, 60) + arc(C0 + 10, C0 + 4, 158, 66, -112, 60), fill=ic.hot(235))


def rift_W(ic):
    silhouette(ic.g, C0 - 115, C0 + 10, 0.88, 120)
    silhouette(ic.g, C0 + 115, C0 + 10, 0.88, 120)
    silhouette(ic.u, C0 - 115, C0 + 10, 0.8, (20, 2, 4, 255))
    silhouette(ic.u, C0 + 115, C0 + 10, 0.8, (20, 2, 4, 255))
    ic.line(jag(C0 - 10, C0 - 150, C0 + 10, C0 + 150, 8, 18, 7), 12)
    ic.line(arc(C0, C0 - 10, 120, 200, 335, 30), 8)
    ic.line([(C0 + 95, C0 - 80), (C0 + 112, C0 - 55), (C0 + 78, C0 - 50)], 8)
    ic.line(arc(C0, C0 + 30, 120, 20, 155, 30), 8)
    ic.line([(C0 - 95, C0 + 110), (C0 - 112, C0 + 85), (C0 - 78, C0 + 80)], 8)


def rift_E(ic):
    for i in range(3):   # afterimages
        x = C0 - 120 + i * 70
        ic.u.polygon([(x, C0 + 90), (x + 40, C0 - 40), (x + 70, C0 - 30), (x + 30, C0 + 95)], fill=(40 + 30 * i, 5, 5, 120 + 50 * i))
    ic.g.polygon([(C0 - 200, C0 + 70), (C0 + 170, C0 - 60), (C0 + 185, C0 - 30), (C0 - 190, C0 + 100)], fill=255)
    ic.k.line([(C0 - 190, C0 + 86), (C0 + 178, C0 - 44)], fill=ic.hot(), width=8)
    for dy in (-90, 120):
        ic.line([(C0 - 150, C0 + dy + 30), (C0 + 40, C0 + dy - 40)], 4, core=False, bright=150)


def rift_R(ic):
    for i in range(14):
        a = i * 360 / 14 + 8
        r0, r1 = 215, 115
        ic.line([(C0 + r0 * math.cos(math.radians(a)), C0 + r0 * math.sin(math.radians(a))),
                 (C0 + r1 * math.cos(math.radians(a + 18)), C0 + r1 * math.sin(math.radians(a + 18)))], 6, core=False, bright=190)
    ic.line(arc(C0, C0, 112, 0, 360, 80, 0.45), 14)
    ic.u.ellipse((C0 - 82, C0 - 82, C0 + 82, C0 + 82), fill=(0, 0, 0, 255))
    ic.g.ellipse((C0 - 88, C0 - 88, C0 + 88, C0 + 88), outline=255, width=10)
    ic.k.line(arc(C0, C0, 112, 0, 180, 40, 0.45), fill=ic.hot(), width=6)


# ------------------------------------------------------------------ ECHO
def chip(ic, cx, cy, s, rot):
    a = math.radians(rot)
    def P(x, y):
        return (cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a))
    sq = [P(-s, -s), P(s, -s), P(s, s), P(-s, s)]
    ic.u.polygon(sq, fill=(30, 12, 60, 255))
    ic.poly(sq, 7)
    for k in (-0.5, 0, 0.5):
        for side in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            if side[0] == 0:
                p0 = P(k * s, side[1] * s); p1 = P(k * s, side[1] * s * 1.35)
            else:
                p0 = P(side[0] * s, k * s); p1 = P(side[0] * s * 1.35, k * s)
            ic.line([p0, p1], 5, core=False)
    ic.k.polygon([P(-s * 0.4, -s * 0.4), P(s * 0.4, -s * 0.4), P(s * 0.4, s * 0.4), P(-s * 0.4, s * 0.4)], fill=ic.hot())


def echo_P(ic):
    chip(ic, C0, C0, 62, 12)
    chip(ic, C0 - 130, C0 - 95, 32, -20)
    chip(ic, C0 + 135, C0 + 90, 30, 30)
    chip(ic, C0 + 120, C0 - 110, 22, 5)
    for x, y in ((C0 - 150, C0 + 110), (C0 + 175, C0 + 5), (C0 - 30, C0 + 170), (C0 + 40, C0 - 170)):
        ic.k.rectangle((x - 9, y - 9, x + 9, y + 9), fill=ic.hot(220))
        ic.g.rectangle((x - 12, y - 12, x + 12, y + 12), fill=200)


def echo_Q(ic):
    for r in (60, 105, 150):
        ic.line(arc(C0 - 70, C0, r, -50, 50, 30), 6, core=False, bright=150 + r // 2)
    bolt = [(C0 + 170, C0), (C0 + 30, C0 - 62), (C0 - 30, C0), (C0 + 30, C0 + 62)]
    ic.u.polygon(bolt, fill=(40, 14, 80, 255))
    ic.poly(bolt, 12, fill=150)
    ic.line([(C0 + 30, C0 - 62), (C0 + 55, C0), (C0 + 30, C0 + 62)], 5)
    ic.line([(C0 - 30, C0), (C0 + 170, C0)], 4)
    for i in range(5):
        x = C0 - 110 - i * 22
        ic.k.rectangle((x - 6, C0 - 6 + (i % 2) * 16 - 8, x + 6, C0 + 6 + (i % 2) * 16 - 8), fill=ic.hot(200 - i * 30))


def echo_W(ic):
    # three rule symbols: bent arrow (vector), bracketed area, return loop
    ic.line([(C0 - 165, C0 + 40), (C0 - 105, C0 - 40), (C0 - 50, C0 - 40)], 12)
    ic.line([(C0 - 75, C0 - 65), (C0 - 45, C0 - 40), (C0 - 75, C0 - 15)], 12)
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, y = C0 + 10 + sx * 48, C0 + 10 + sy * 48
        ic.line([(x, y - sy * 30), (x, y), (x - sx * 30, y)], 9)
    ic.k.rectangle((C0 - 2, C0 - 2, C0 + 22, C0 + 22), fill=ic.hot())
    ic.line(arc(C0 + 140, C0 - 5, 48, -60, 230, 40), 11)
    ic.line([(C0 + 82, C0 + 15), (C0 + 106, C0 + 32), (C0 + 120, C0 + 4)], 11)
    ic.line([(C0 - 160, C0 + 125), (C0 + 160, C0 + 125)], 4, core=False, bright=140)
    ic.line([(C0 - 160, C0 - 125), (C0 + 160, C0 - 125)], 4, core=False, bright=140)


def echo_E(ic):
    rnd = random.Random(5)
    silhouette(ic.u, C0 - 50, C0 + 10, 1.1, (230, 225, 245, 255))
    # pixel dissolve to the right
    for i in range(160):
        x = C0 - 20 + rnd.uniform(0, 210) ** 1.0
        y = C0 + rnd.uniform(-115, 120)
        s = rnd.choice((8, 12, 16))
        if rnd.random() < 0.55:
            ic.g.rectangle((x, y, x + s, y + s), fill=255)
        else:
            ic.k.rectangle((x, y, x + s, y + s), fill=ic.hot(200))
    for dy, off in ((-60, 14), (5, -10), (70, 18)):   # glitch scan bands
        ic.u.rectangle((C0 - 115 + off, C0 + dy, C0 + 20 + off, C0 + dy + 14), fill=(120, 50, 200, 220))
    ic.line([(C0 - 200, C0 + 140), (C0 + 190, C0 + 140)], 4, core=False, bright=130)


def echo_R(ic):
    cy = C0 + 70
    for i in range(-5, 6):    # anomaly grid in perspective
        ic.line([(C0 + i * 22, cy - 20), (C0 + i * 70, cy + 140)], 3, core=False, bright=150)
    for j in range(5):
        y = cy - 20 + j * j * 9 + j * 12
        w = 120 + j * 55
        ic.line([(C0 - w, y), (C0 + w, y)], 3, core=False, bright=150)
    rnd = random.Random(3)
    for (cx, cyy, r, n) in ((C0, C0 - 70, 92, 7), (C0 - 120, C0 + 5, 58, 5), (C0 + 120, C0 + 15, 64, 9)):
        pts = []
        for k in range(n):
            a = k * math.tau / n + rnd.uniform(-0.2, 0.2)
            rr = r * (1 + rnd.uniform(-0.15, 0.15))
            pts.append((cx + rr * math.cos(a), cyy + rr * math.sin(a)))
        ic.poly(pts, 11)
        for p in pts[::2]:
            ic.k.rectangle((p[0] - 7, p[1] - 7, p[0] + 7, p[1] + 7), fill=ic.hot())


ICONS = {"aegis": [aegis_P, aegis_Q, aegis_W, aegis_E, aegis_R], "rift": [rift_P, rift_Q, rift_W, rift_E, rift_R],
         "echo": [echo_P, echo_Q, echo_W, echo_E, echo_R]}
for hero, fns in ICONS.items():
    for key, fn in zip("PQWER", fns):
        ic = Icon(hero)
        fn(ic)
        ic.render(os.path.join(OUT, f"skill_{hero}_{key}.png"))
print("icons ok")
