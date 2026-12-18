"""Bakes the hand-made-looking effect textures used by src/gameplay/fx_kit.gd.

Everything here is generated from seeded noise (no third-party art), so the
output is ours to ship. Run:  python3 tools/fx-kit/make_textures.py
Writes assets/vfx/kit/*.png. Atlases are 2x2 frames unless noted.
"""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "vfx", "kit")
rng = np.random.default_rng(1806)


# ----------------------------------------------------------------- noise
def vnoise(n, cells, seed):
    """Tileable value noise, n x n, `cells` lattice cells across."""
    r = np.random.default_rng(seed).random((cells, cells))
    x = np.arange(n) * cells / n
    i0 = np.floor(x).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = x - np.floor(x)
    f = f * f * (3 - 2 * f)
    a = r[i0][:, i0]; b = r[i0][:, i1]; c = r[i1][:, i0]; d = r[i1][:, i1]
    fx = f[None, :]; fy = f[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(n, base=4, octaves=5, seed=0, gain=0.5):
    out = np.zeros((n, n)); amp = 1.0; tot = 0.0
    for o in range(octaves):
        out += amp * vnoise(n, base * 2 ** o, seed * 31 + o)
        tot += amp; amp *= gain
    return out / tot


def warp_sample(img, dx, dy):
    n = img.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    sx = (xx + dx).astype(int) % n
    sy = (yy + dy).astype(int) % n
    return img[sy, sx]


def grid(n):
    y, x = np.mgrid[0:n, 0:n]
    u = (x + 0.5) / n * 2 - 1
    v = (y + 0.5) / n * 2 - 1
    return u, v


def sm(e0, e1, x):
    d = e1 - e0
    d = np.where(np.abs(d) < 1e-6, 1e-6, d)
    t = np.clip((x - e0) / d, 0, 1)
    return t * t * (3 - 2 * t)


def to_img(rgb, a):
    rgb = np.clip(rgb, 0, 1); a = np.clip(a, 0, 1)
    if rgb.ndim == 2:
        rgb = np.stack([rgb] * 3, -1)
    arr = np.concatenate([rgb, a[..., None]], -1)
    return Image.fromarray((arr * 255 + 0.5).astype(np.uint8), "RGBA")


def atlas(frames, cols=2):
    w, h = frames[0].size
    rows = math.ceil(len(frames) / cols)
    im = Image.new("RGBA", (w * cols, h * rows), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        im.paste(f, ((i % cols) * w, (i // cols) * h))
    return im


def save(name, im):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name + ".png"), optimize=True)
    print("wrote", name, im.size)


# ----------------------------------------------------------------- shapes
N = 128


def smoke(seed):
    u, v = grid(N)
    r = np.sqrt(u * u + v * v)
    n1 = fbm(N, 3, 5, seed)
    n2 = fbm(N, 3, 5, seed + 7)
    w = fbm(N, 2, 4, seed + 13)
    lumps = warp_sample(n1, (n2 - 0.5) * 40, (w - 0.5) * 40)
    edge = 0.62 + (lumps - 0.5) * 0.55
    a = sm(edge, edge - 0.35, r) * sm(0.25, 0.65, lumps + 0.25)
    shade = 0.62 + 0.5 * (lumps - 0.5) + 0.22 * (-u - v) * 0.5
    return to_img(shade, a)


def wisp(seed):
    u, v = grid(N)
    n = fbm(N, 2, 5, seed)
    m = fbm(N, 4, 4, seed + 5)
    curl = warp_sample(n, (m - 0.5) * 60, 0)
    band = np.exp(-((v + (curl - 0.5) * 1.1) ** 2) / 0.05)
    a = band * sm(1.0, 0.55, np.abs(u)) * sm(0.2, 0.6, m + 0.2)
    return to_img(0.8 + 0.2 * m, a)


def flame(seed):
    u, v = grid(N)
    n = fbm(N, 3, 5, seed)
    m = fbm(N, 5, 4, seed + 3)
    vv = (v + 1) / 2            # 0 top .. 1 bottom
    sway = (n - 0.5) * 0.55 * (1 - vv) ** 1.5
    width = 0.08 + 0.42 * np.sqrt(np.clip(vv, 0, 1)) * sm(1.02, 0.7, vv)
    d = np.abs(u - sway) / np.maximum(width, 1e-3)
    body = sm(1.0, 0.55, d) * sm(0.98, 0.86, vv)
    body *= sm(0.18, 0.5, m * 0.9 + vv * 0.55 + 0.05)
    core = sm(0.7, 0.0, d) * sm(0.35, 0.8, vv)
    lum = 0.5 + 0.5 * core
    return to_img(lum, np.clip(body * 1.15, 0, 1))


def orb(seed):
    u, v = grid(N)
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    n = fbm(N, 4, 4, seed)
    corona = np.exp(-((r - 0.42 - (n - 0.5) * 0.3) ** 2) / 0.02) * 0.6
    core = sm(0.45, 0.0, r)
    rays = (0.5 + 0.5 * np.cos(ang * (5 + seed % 3) + n * 6)) ** 6 * sm(0.95, 0.2, r) * 0.5
    a = np.clip(core + corona + rays, 0, 1)
    return to_img(0.75 + 0.25 * core, a)


def glint():
    n = 128
    u, v = grid(n)
    r = np.sqrt(u * u + v * v)
    star = np.exp(-np.abs(u) * 28) * sm(1, 0, np.abs(v)) + np.exp(-np.abs(v) * 28) * sm(1, 0, np.abs(u))
    d = np.exp(-np.abs(u + v) * 40) * sm(0.6, 0, r) + np.exp(-np.abs(u - v) * 40) * sm(0.6, 0, r)
    a = np.clip(star + 0.4 * d + np.exp(-r * r / 0.02), 0, 1)
    return to_img(np.ones_like(a), a)


def spark():
    w, h = 32, 128
    y, x = np.mgrid[0:h, 0:w]
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h       # 0 head .. 1 tail
    a = np.exp(-(u / (0.18 + 0.25 * (1 - v))) ** 2 * 2) * (sm(0, 0.12, v) * (1 - v) ** 1.3)
    a = np.clip(a * 1.6, 0, 1)
    return to_img(0.85 + 0.15 * (1 - v), a)


def shard(seed):
    r = np.random.default_rng(seed)
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    k = r.integers(4, 7)
    ang = np.sort(r.random(k) * 2 * np.pi)
    long = r.uniform(0.75, 0.95)
    pts = []
    for a in ang:
        rr = N * 0.45 * (long if abs(math.sin(a)) > 0.7 else r.uniform(0.25, 0.5))
        pts.append((N / 2 + math.cos(a) * rr * 0.55, N / 2 + math.sin(a) * rr))
    c = (N / 2 + r.uniform(-6, 6), N / 2 + r.uniform(-10, 10))
    for i in range(k):
        p0, p1 = pts[i], pts[(i + 1) % k]
        g = int(150 + 105 * (0.5 + 0.5 * math.cos(ang[i] * 2 + seed)))
        d.polygon([c, p0, p1], fill=(g, g, g, 255))
    d.line(pts + [pts[0]], fill=(255, 255, 255, 255), width=2)
    return im.filter(ImageFilter.GaussianBlur(0.6))


def droplet(seed):
    u, v = grid(N)
    r = np.random.default_rng(seed)
    a = np.zeros((N, N)); lum = np.zeros((N, N))
    blobs = [(0, 0.1, 0.42)] + [(r.uniform(-0.7, 0.7), r.uniform(-0.7, 0.7), r.uniform(0.05, 0.14)) for _ in range(r.integers(3, 7))]
    for (bx, by, br) in blobs:
        dy = (v - by) * (1.0 if br < 0.3 else 0.85)
        dd = np.sqrt((u - bx) ** 2 + dy ** 2 + np.maximum(0, -(v - by)) * 0.0)
        m = sm(br, br * 0.8, dd)
        hl = sm(br * 0.45, 0.0, np.sqrt((u - bx + br * 0.35) ** 2 + (v - by + br * 0.35) ** 2))
        a = np.maximum(a, m)
        lum = np.maximum(lum, m * (0.55 + 0.25 * (1 - dd / br)) + hl * 0.6)
    return to_img(np.clip(lum + 0.2, 0, 1), a * 0.95)


def ink(seed):
    u, v = grid(N)
    r = np.random.default_rng(seed)
    n = fbm(N, 4, 5, seed)
    rr = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    arms = 0.18 * np.maximum(0, np.cos(ang * r.integers(3, 6) + seed)) ** 3
    base = sm(0.5 + arms + (n - 0.5) * 0.5, 0.42 + arms + (n - 0.5) * 0.5, rr)
    dots = np.zeros_like(base)
    for _ in range(14):
        a0 = r.uniform(0, 2 * np.pi); d0 = r.uniform(0.55, 0.9); s0 = r.uniform(0.02, 0.06)
        dots = np.maximum(dots, sm(s0, s0 * 0.6, np.sqrt((u - math.cos(a0) * d0) ** 2 + (v - math.sin(a0) * d0) ** 2)))
    a = np.maximum(base, dots)
    lum = 0.35 + 0.3 * n
    return to_img(lum, a)


def feather(seed):
    w = N
    u, v = grid(w)
    r = np.random.default_rng(seed)
    curve = 0.15 * (v ** 2) * (1 if seed % 2 else -1)
    x = u - curve
    length = sm(1.0, 0.85, np.abs(v))
    width = 0.32 * np.sqrt(np.clip(1 - ((v + 0.15) / 1.0) ** 2, 0, 1))
    vane = sm(width, width * 0.8, np.abs(x)) * length * (width > 0.01)
    barbs = 0.6 + 0.4 * np.sin((v * 50 + np.abs(x) * 30) + fbm(w, 8, 2, seed) * 3)
    gaps = sm(0.35, 0.5, fbm(w, 6, 3, seed + 2) + 0.15 * np.abs(x) / 0.3)
    shaft = np.exp(-(x / 0.02) ** 2) * sm(1.0, 0.9, np.abs(v))
    a = np.clip(vane * gaps + shaft, 0, 1)
    lum = 0.45 + 0.35 * barbs * (1 - np.abs(x) / 0.4) + shaft * 0.4
    return to_img(lum, a)


def leaf(seed):
    u, v = grid(N)
    x = u * (1.0 + 0.2 * v)
    width = 0.42 * np.sqrt(np.clip(1 - v * v, 0, 1)) * (1 - 0.3 * v)
    body = sm(width, width - 0.04, np.abs(x)) * sm(0.97, 0.9, np.abs(v)) * (width > 0.05)
    vein = np.exp(-(x / 0.02) ** 2) + 0.5 * np.exp(-((np.abs(x) - (v + 1) * 0.15) % 0.18 / 0.02) ** 2) * sm(width, 0, np.abs(x))
    n = fbm(N, 5, 3, seed)
    lum = 0.55 + 0.25 * n + 0.2 * vein
    return to_img(lum, body)


def ring():
    n = 256
    u, v = grid(n)
    r = np.sqrt(u * u + v * v)
    ang = (np.arctan2(v, u) / (2 * np.pi) + 0.5)
    ns = fbm(n, 8, 4, 77)
    streak = vnoise(n, 32, 5)
    streak = np.array(Image.fromarray((streak * 255).astype(np.uint8)).resize((n, n)))
    t = np.clip((r - 0.55) / 0.42, 0, 1)
    prof = np.where(r < 0.97, t ** 2.2 * sm(0.97, 0.88, r), 0)
    a = prof * (0.45 + 0.75 * ns)
    a = np.clip(a * (0.7 + 0.6 * np.cos(ang * np.pi * 34 + ns * 9) ** 2), 0, 1)
    return to_img(0.8 + 0.2 * t, a)


def crack():
    n = 256
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(42)
    def branch(x, y, a, length, w, depth):
        for _ in range(int(length)):
            nx = x + math.cos(a) * 4; ny = y + math.sin(a) * 4
            d.line([(x, y), (nx, ny)], fill=255, width=max(1, int(w)))
            x, y = nx, ny; a += r.normal(0, 0.28); w *= 0.965
            if depth < 3 and r.random() < 0.07:
                branch(x, y, a + r.choice([-1, 1]) * r.uniform(0.5, 1.0), length * 0.45, w * 0.8, depth + 1)
    for i in range(9):
        a = i / 9 * 2 * math.pi + r.uniform(-0.2, 0.2)
        branch(n / 2, n / 2, a, r.uniform(20, 30), 5, 0)
    lines = np.asarray(im, dtype=float) / 255
    glow = np.asarray(im.filter(ImageFilter.GaussianBlur(4)), dtype=float) / 255
    u, v = grid(n)
    rr = np.sqrt(u * u + v * v)
    scorch = sm(0.9, 0.0, rr + (fbm(n, 4, 4, 9) - 0.5) * 0.5) * 0.55
    a = np.clip(np.maximum(lines, glow * 0.8) * sm(1.0, 0.6, rr) + scorch, 0, 1)
    lum = np.clip(lines + glow * 0.5, 0, 1)   # bright = glowing crack, dark = scorch
    return to_img(lum, a)


def ripple():
    n = 256
    u, v = grid(n)
    r = np.sqrt(u * u + v * v)
    ns = fbm(n, 6, 4, 5)
    w = r + (ns - 0.5) * 0.06
    rings = (0.5 + 0.5 * np.cos(w * 38)) ** 5 * sm(0.98, 0.5, r) * sm(0.05, 0.3, r)
    foam = sm(0.6, 0.75, ns) * sm(1.0, 0.7, r) * 0.6
    a = np.clip(rings * 0.9 + foam * sm(0.8, 0.95, r) * 0.0 + rings * foam, 0, 1)
    return to_img(np.ones_like(a), a)


def circle():
    n = 512
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    c = n / 2
    r = np.random.default_rng(3)
    for rad, wd in [(0.47, 4), (0.43, 2), (0.30, 3), (0.27, 1), (0.12, 2)]:
        R = rad * n
        d.ellipse([c - R, c - R, c + R, c + R], outline=255, width=wd)
    for i in range(24):   # glyph-like marks between the two outer rings
        a0 = i / 24 * 2 * math.pi
        for k in range(r.integers(2, 4)):
            a1 = a0 + r.uniform(0.02, 0.2)
            r0 = r.uniform(0.435, 0.455) * n; r1 = r.uniform(0.44, 0.465) * n
            d.line([(c + math.cos(a0) * r0, c + math.sin(a0) * r0), (c + math.cos(a1) * r1, c + math.sin(a1) * r1)], fill=255, width=2)
    pts = [(c + math.cos(a) * 0.30 * n, c + math.sin(a) * 0.30 * n) for a in np.linspace(-math.pi / 2, 1.5 * math.pi, 6)[:-1]]
    order = [0, 2, 4, 1, 3, 0]
    d.line([pts[i] for i in order], fill=255, width=2)
    for i in range(12):
        a = i / 12 * 2 * math.pi
        d.line([(c + math.cos(a) * 0.12 * n, c + math.sin(a) * 0.12 * n), (c + math.cos(a) * 0.27 * n, c + math.sin(a) * 0.27 * n)], fill=170, width=1)
    lines = np.asarray(im, dtype=float) / 255
    glow = np.asarray(im.filter(ImageFilter.GaussianBlur(5)), dtype=float) / 255
    wob = fbm(n, 8, 3, 2)
    a = np.clip((lines + glow * 0.9) * (0.65 + 0.5 * wob), 0, 1)
    return to_img(np.ones_like(a), a).resize((256, 256), Image.LANCZOS)


def clock():
    n = 512
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    c = n / 2
    for rad, wd in [(0.47, 5), (0.40, 2)]:
        R = rad * n
        d.ellipse([c - R, c - R, c + R, c + R], outline=255, width=wd)
    for i in range(60):
        a = i / 60 * 2 * math.pi
        r0 = 0.40 if i % 5 else 0.34
        d.line([(c + math.cos(a) * r0 * n, c + math.sin(a) * r0 * n), (c + math.cos(a) * 0.46 * n, c + math.sin(a) * 0.46 * n)], fill=255, width=4 if i % 5 == 0 else 1)
    d.line([(c, c), (c + 0.28 * n * math.cos(-1.1), c + 0.28 * n * math.sin(-1.1))], fill=255, width=7)
    d.line([(c, c), (c + 0.18 * n * math.cos(0.9), c + 0.18 * n * math.sin(0.9))], fill=255, width=10)
    lines = np.asarray(im, dtype=float) / 255
    glow = np.asarray(im.filter(ImageFilter.GaussianBlur(6)), dtype=float) / 255
    a = np.clip(lines + glow * 0.8, 0, 1)
    return to_img(np.ones_like(a), a).resize((256, 256), Image.LANCZOS)


def slash():
    w, h = 256, 64
    y, x = np.mgrid[0:h, 0:w]
    s = (x + 0.5) / w            # 0 tail .. 1 head
    t = (y + 0.5) / h            # 0 outer edge .. 1 inner
    streak = np.array(Image.fromarray((vnoise(256, 64, 11) * 255).astype(np.uint8)).resize((w, h)), dtype=float) / 255
    streak = streak[:, :] if streak.shape == (h, w) else np.resize(streak, (h, w))
    ns = fbm(256, 8, 4, 12)[:h, :w]
    edge = np.exp(-((t - 0.12) / 0.07) ** 2)
    body = sm(0.0, 0.15, t) * sm(1.0, 0.25, t) * (0.35 + 0.65 * streak)
    a = np.clip((edge * 1.2 + body * 0.75) * s ** 1.4 * sm(1.0, 0.94, s) * (0.6 + 0.6 * ns), 0, 1)
    lum = 0.6 + 0.4 * edge
    return to_img(lum, a)


def beam():
    w, h = 256, 64
    y, x = np.mgrid[0:h, 0:w]
    t = (y + 0.5) / h * 2 - 1
    ns = fbm(256, 8, 4, 21)
    st = np.array(Image.fromarray((ns * 255).astype(np.uint8)).resize((w, h)), dtype=float) / 255
    core = np.exp(-(t / 0.12) ** 2)
    halo = np.exp(-(t / 0.5) ** 2) * (0.4 + 0.6 * st)
    a = np.clip(core + halo * 0.7, 0, 1)
    return to_img(0.75 + 0.25 * core, a)


def noise_tex():
    n = fbm(128, 4, 5, 99)
    n = (n - n.min()) / (n.max() - n.min())
    return to_img(n, np.ones_like(n))


# ---------------------------------------------------------- hero themed
def coin(kind):
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    if kind == 0:     # coin
        d.ellipse([12, 12, n - 12, n - 12], fill=(210, 210, 210, 255), outline=(255, 255, 255, 255), width=5)
        d.ellipse([30, 30, n - 30, n - 30], outline=(150, 150, 150, 255), width=3)
        d.polygon([(c, 40), (c + 14, c), (c, n - 40), (c - 14, c)], fill=(255, 255, 255, 255))
    elif kind == 1:   # poker chip
        d.ellipse([12, 12, n - 12, n - 12], fill=(200, 200, 200, 255))
        for i in range(8):
            a = i / 8 * 2 * math.pi
            d.pieslice([12, 12, n - 12, n - 12], math.degrees(a) - 8, math.degrees(a) + 8, fill=(255, 255, 255, 255))
        d.ellipse([34, 34, n - 34, n - 34], fill=(170, 170, 170, 255), outline=(255, 255, 255, 255), width=3)
    else:             # playing card (2: back, 3: face)
        d.rounded_rectangle([28, 10, n - 28, n - 10], radius=9, fill=(235, 235, 235, 255), outline=(120, 120, 120, 255), width=3)
        if kind == 2:
            for i in range(-6, 7):
                d.line([(28 + i * 12, 10), (28 + i * 12 + 108, n - 10)], fill=(150, 150, 150, 255), width=3)
            d.rounded_rectangle([28, 10, n - 28, n - 10], radius=9, outline=(255, 255, 255, 255), width=5)
        else:
            d.polygon([(c, 38), (c + 22, c), (c, n - 38), (c - 22, c)], fill=(60, 60, 60, 255))
    return im


def gear(seed):
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    teeth = 8 + seed * 2
    R, r0 = 54, 44
    pts = []
    for i in range(teeth * 4):
        a = i / (teeth * 4) * 2 * math.pi
        rr = R if (i % 4) in (1, 2) else r0
        pts.append((c + math.cos(a) * rr, c + math.sin(a) * rr))
    g = 190 + seed * 20
    d.polygon(pts, fill=(g, g, g, 255), outline=(255, 255, 255, 255))
    d.ellipse([c - 30, c - 30, c + 30, c + 30], outline=(140, 140, 140, 255), width=5)
    d.ellipse([c - 11, c - 11, c + 11, c + 11], fill=(0, 0, 0, 0))
    for i in range(4 + seed):
        a = i / (4 + seed) * 2 * math.pi
        d.ellipse([c + math.cos(a) * 20 - 5, c + math.sin(a) * 20 - 5, c + math.cos(a) * 20 + 5, c + math.sin(a) * 20 + 5], fill=(0, 0, 0, 0))
    return im


def chain_link():
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([34, 8, n - 34, n - 8], radius=28, outline=(220, 220, 220, 255), width=14)
    d.rounded_rectangle([40, 14, n - 40, n - 14], radius=24, outline=(255, 255, 255, 255), width=3)
    return im


def chain_row():
    w, h = 256, 64
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for i in range(4):   # alternating flat / edge-on links, tiles along x
        x0 = i * 64
        if i % 2 == 0:
            d.rounded_rectangle([x0 - 6, 14, x0 + 70, h - 14], radius=18, outline=(215, 215, 215, 255), width=9)
            d.rounded_rectangle([x0 - 2, 18, x0 + 66, h - 18], radius=14, outline=(255, 255, 255, 255), width=2)
        else:
            d.rounded_rectangle([x0 - 6, h / 2 - 6, x0 + 70, h / 2 + 6], radius=6, fill=(190, 190, 190, 255), outline=(255, 255, 255, 255), width=2)
    return im.filter(ImageFilter.GaussianBlur(0.6))


def needle(seed):
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    d.polygon([(c, 4), (c + 4, 30), (c + 3, n - 18), (c - 3, n - 18), (c - 4, 30)], fill=(230, 230, 230, 255))
    d.ellipse([c - 7, n - 26, c + 7, n - 6], outline=(255, 255, 255, 255), width=3)
    d.line([(c - 1, 8), (c - 1, n - 24)], fill=(255, 255, 255, 255), width=1)
    if seed:   # thread tail
        pts = [(c, n - 10 + 0)] + [(c + math.sin(i * 0.6) * 12, n - 10 + i * 0) for i in range(1)]
    return im


def bone(seed):
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(seed)
    if seed % 2 == 0:
        d.rounded_rectangle([n / 2 - 9, 26, n / 2 + 9, n - 26], radius=8, fill=(225, 220, 205, 255))
        for y in (24, n - 24):
            d.ellipse([n / 2 - 22, y - 12, n / 2 - 2, y + 10], fill=(235, 230, 215, 255))
            d.ellipse([n / 2 + 2, y - 12, n / 2 + 22, y + 10], fill=(235, 230, 215, 255))
    else:   # skull-ish fragment
        d.ellipse([24, 18, n - 24, n - 34], fill=(225, 220, 205, 255))
        d.rounded_rectangle([38, n - 54, n - 38, n - 22], radius=8, fill=(225, 220, 205, 255))
        d.ellipse([38, 48, 58, 70], fill=(40, 30, 30, 255))
        d.ellipse([n - 58, 48, n - 38, 70], fill=(40, 30, 30, 255))
    return im.filter(ImageFilter.GaussianBlur(0.7))


def bubble():
    u, v = grid(N)
    r = np.sqrt(u * u + v * v)
    rim = sm(0.6, 0.9, r) * sm(0.97, 0.9, r)
    hl = sm(0.25, 0.0, np.sqrt((u + 0.35) ** 2 + (v + 0.35) ** 2))
    a = np.clip(rim * 0.9 + hl + 0.12 * sm(0.9, 0.0, r), 0, 1)
    return to_img(np.ones_like(a), a)


def cross():
    u, v = grid(N)
    bar = (np.abs(u) < 0.14) & (np.abs(v) < 0.8) | (np.abs(v + 0.25) < 0.14) & (np.abs(u) < 0.55)
    m = np.array(Image.fromarray((bar * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)), dtype=float) / 255
    glow = np.array(Image.fromarray((bar * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(9)), dtype=float) / 255
    return to_img(np.ones_like(m), np.clip(m + glow * 0.8, 0, 1))


# ------------------------------------------------- full-roster additions (12-18)
def ribbon(seed):
    """A torn cloth strip with folds (哈斯塔 yellow cloth, curtains)."""
    u, v = grid(N)
    r = np.random.default_rng(seed)
    ph = r.random() * 6
    x = u - 0.16 * np.sin(v * 2.6 + ph)
    w = 0.34 + 0.06 * np.sin(v * 5 + ph)
    body = sm(w, w - 0.05, np.abs(x)) * sm(0.98, 0.8, np.abs(v))
    tear = sm(0.3, 0.55, fbm(N, 6, 4, seed) + 0.5 * sm(0.5, 1.0, np.abs(v)))
    fold = 0.55 + 0.45 * np.sin(x / w * 2.2 + v * 3 + ph)
    a = body * (1 - tear * sm(0.4, 1.0, np.abs(v)))
    return to_img(np.clip(0.45 + 0.55 * fold, 0, 1), a)


def paper(seed):
    """Torn paper scrap with a few ink lines (玛拉)."""
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(seed)
    pts = []
    k = 9
    for i in range(k):
        a = i / k * 2 * math.pi + r.random() * 0.3
        rr = 38 + r.random() * 20
        pts.append((n / 2 + math.cos(a) * rr, n / 2 + math.sin(a) * rr * 0.8))
    d.polygon(pts, fill=(238, 232, 220, 255))
    for j in range(3):
        y = 46 + j * 16 + r.random() * 4
        d.line([(34 + r.random() * 6, y), (n - 34 - r.random() * 14, y + r.random() * 3)], fill=(70, 70, 80, 255), width=3)
    return im.filter(ImageFilter.GaussianBlur(0.5))


def web():
    """Spider web seen from above (莫薇恩)."""
    n = 256
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    spokes = 12
    r = np.random.default_rng(77)
    ang = [i / spokes * 2 * math.pi + r.random() * 0.15 for i in range(spokes)]
    for a in ang:
        d.line([(c, c), (c + math.cos(a) * 124, c + math.sin(a) * 124)], fill=(255, 255, 255, 230), width=2)
    for ring_i in range(1, 9):
        rr = ring_i * 14
        pts = []
        for a in ang + [ang[0]]:
            sag = 0.92 + r.random() * 0.08
            pts.append((c + math.cos(a) * rr * sag, c + math.sin(a) * rr * sag))
        d.line(pts, fill=(255, 255, 255, 200 - ring_i * 12), width=2)
    return im.filter(ImageFilter.GaussianBlur(0.7))


def thread():
    """Two twisted silk strands, tiles along x (beams of thread)."""
    w, h = 256, 64
    x = np.arange(w)[None, :] / w * 2 * math.pi * 2
    y = (np.arange(h)[:, None] + 0.5) / h * 2 - 1
    a = np.zeros((h, w))
    for ph in (0, math.pi):
        cy = 0.35 * np.sin(x + ph)
        a = np.maximum(a, np.exp(-((y - cy) / 0.07) ** 2))
    glow = np.exp(-(y / 0.5) ** 2) * 0.25
    return to_img(np.ones_like(a), np.clip(a + glow, 0, 1))


def cage():
    """Top view of cage bars: an outer ring and bar stubs (塔姆辛)."""
    n = 256
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    d.ellipse([10, 10, n - 10, n - 10], outline=(230, 230, 235, 255), width=7)
    d.ellipse([26, 26, n - 26, n - 26], outline=(160, 160, 170, 255), width=3)
    for i in range(16):
        a = i / 16 * 2 * math.pi
        x, y = c + math.cos(a) * (c - 18), c + math.sin(a) * (c - 18)
        d.ellipse([x - 7, y - 7, x + 7, y + 7], fill=(255, 255, 255, 255))
    return im.filter(ImageFilter.GaussianBlur(0.8))


def star(seed):
    """Small 4- or 5-point stars with a soft halo (司空曜, 哈罗德 dust glints)."""
    u, v = grid(N)
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    k = 4 if seed % 2 == 0 else 5
    rot = seed * 0.4
    shape = 0.28 + 0.62 * np.abs(np.cos((ang + rot) * k / 2)) ** 6
    core = sm(shape, shape * 0.55, r)
    halo = np.exp(-(r / 0.35) ** 2) * 0.5
    return to_img(np.ones_like(r), np.clip(core + halo, 0, 1))


def fly(seed):
    """Tiny fly silhouettes (霍利斯)."""
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = n / 2
    d.ellipse([c - 10, c - 18, c + 10, c + 22], fill=(40, 40, 30, 255))
    d.ellipse([c - 9, c - 30, c + 9, c - 14], fill=(30, 30, 25, 255))
    tilt = (seed - 1.5) * 8
    d.ellipse([c - 44, c - 22 + tilt, c - 6, c + 2 + tilt], fill=(200, 210, 200, 150))
    d.ellipse([c + 6, c - 22 - tilt, c + 44, c + 2 - tilt], fill=(200, 210, 200, 150))
    return im.filter(ImageFilter.GaussianBlur(0.8))


def mask(seed):
    """Broken theatre / 傩 mask pieces with an eye hole (哈斯塔, 烬)."""
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(seed + 40)
    c = n / 2
    pts = []
    for i in range(7):
        a = i / 7 * 2 * math.pi + r.random() * 0.4
        rr = 30 + r.random() * 28
        pts.append((c + math.cos(a) * rr, c + math.sin(a) * rr))
    d.polygon(pts, fill=(235, 228, 210, 255), outline=(255, 255, 255, 255))
    ex = c + (r.random() - 0.5) * 20
    d.ellipse([ex - 12, c - 14, ex + 12, c + 4], fill=(0, 0, 0, 0))
    d.line([(ex - 16, c - 18), (ex + 14, c - 22)], fill=(90, 40, 30, 255), width=4)
    return im.filter(ImageFilter.GaussianBlur(0.6))


def grain(seed):
    """A cluster of sand grains (伊莎贝拉)."""
    n = N
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(seed + 90)
    for i in range(14):
        x, y = r.normal(n / 2, 18, 2)
        s = 3 + r.random() * 6
        g = 200 + int(r.random() * 55)
        d.ellipse([x - s, y - s * 0.8, x + s, y + s * 0.8], fill=(g, g, g, 255))
    return im.filter(ImageFilter.GaussianBlur(0.6))


def tentacle():
    """Shadow of curling tentacles seen from above (妮可丝)."""
    u, v = grid(256)
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    a = np.zeros_like(r)
    for i in range(6):
        base = i / 6 * 2 * math.pi
        curl = base + r * 2.2
        dd = np.abs(np.angle(np.exp(1j * (ang - curl))))
        width = 0.22 * (1 - r) + 0.02
        a = np.maximum(a, sm(width, width * 0.4, dd * r + 0.001) * sm(0.98, 0.7, r) * sm(0.05, 0.2, r))
    n = fbm(256, 6, 3, 5)
    return to_img(np.ones_like(r) * 0.8, np.clip(a * (0.7 + 0.3 * n), 0, 1))


def zigzag():
    """A sharp folded line, tiles along x (廷达罗斯's angles)."""
    w, h = 256, 64
    x = np.arange(w)[None, :] / w
    y = (np.arange(h)[:, None] + 0.5) / h * 2 - 1
    tri = 2 * np.abs((x * 3) % 1 - 0.5) * 2 - 1
    cy = tri * 0.6
    a = np.exp(-((y - cy) / 0.06) ** 2) + np.exp(-((y - cy) / 0.25) ** 2) * 0.3
    return to_img(np.ones_like(a), np.clip(a, 0, 1))


def main():
    save("smoke", atlas([smoke(s) for s in (1, 2, 3, 4)]))
    save("wisp", atlas([wisp(s) for s in (5, 6, 7, 8)]))
    save("flame", atlas([flame(s) for s in (9, 10, 11, 12)]))
    save("orb", atlas([orb(s) for s in (13, 14, 15, 16)]))
    save("shard", atlas([shard(s) for s in (17, 18, 19, 20)]))
    save("droplet", atlas([droplet(s) for s in (21, 22, 23, 24)]))
    save("ink", atlas([ink(s) for s in (25, 26, 27, 28)]))
    save("feather", atlas([feather(1), feather(2), leaf(3), leaf(4)]))
    save("cards", atlas([coin(k) for k in range(4)]))
    save("gear", atlas([gear(s) for s in (0, 1, 2, 0)]))
    save("bone", atlas([bone(s) for s in (0, 1, 2, 3)]))
    save("glint", glint())
    save("spark", spark())
    save("ring", ring())
    save("crack", crack())
    save("ripple", ripple())
    save("circle", circle())
    save("clock", clock())
    save("slash", slash())
    save("beam", beam())
    save("noise", noise_tex())
    save("chain", chain_link())
    save("needle", needle(0))
    save("chainrow", chain_row())
    save("bubble", bubble())
    save("cross", cross())
    save("ribbon", atlas([ribbon(s) for s in (1, 2, 3, 4)]))
    save("paper", atlas([paper(s) for s in (1, 2, 3, 4)]))
    save("star", atlas([star(s) for s in (0, 1, 2, 3)]))
    save("fly", atlas([fly(s) for s in (0, 1, 2, 3)]))
    save("mask", atlas([mask(s) for s in (0, 1, 2, 3)]))
    save("grain", atlas([grain(s) for s in (0, 1, 2, 3)]))
    save("web", web())
    save("thread", thread())
    save("cage", cage())
    save("tentacle", tentacle())
    save("zigzag", zigzag())


if __name__ == "__main__":
    main()
