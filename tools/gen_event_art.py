#!/usr/bin/env python3
"""Procedural art for the 《太古异闻录》 event: ink-wash / starry-sky banner + 7 reward icons -> assets/ui/events/.
Deterministic (seeded). python3 tools/gen_event_art.py"""
import math, os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "ui", "events")
os.makedirs(OUT, exist_ok=True)
rng = random.Random(7)
nrng = np.random.default_rng(7)


def noise(w, h, scale, octaves=4):
    out = np.zeros((h, w))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        s = max(2, int(scale / (2 ** o)))
        small = nrng.random((h // s + 2, w // s + 2))
        im = Image.fromarray((small * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
        out += np.asarray(im, dtype=float) / 255.0 * amp
        tot += amp
        amp *= 0.5
    return out / tot


def banner():
    W, H = 1280, 360
    y = np.linspace(0, 1, H)[:, None]
    top = np.array([10, 12, 38]); mid = np.array([36, 24, 72]); low = np.array([14, 10, 28])
    t = np.clip(y * 1.6, 0, 1)
    sky = top * (1 - t)[..., None] + mid * t[..., None]
    sky = np.broadcast_to(sky, (H, W, 3)).copy()
    # nebula (violet / teal)
    n1 = noise(W, H, 160)[..., None]; n2 = noise(W, H, 90)[..., None]
    sky += (n1 - 0.45).clip(0) * np.array([90, 40, 120]) * 1.3
    sky += (n2 - 0.5).clip(0) * np.array([20, 90, 110]) * 1.2
    # moon glow
    mx, my = 930, 110
    yy, xx = np.mgrid[0:H, 0:W]
    d = np.hypot(xx - mx, yy - my)
    sky += (np.exp(-(d / 120) ** 2)[..., None]) * np.array([120, 110, 80])
    img = Image.fromarray(sky.clip(0, 255).astype(np.uint8))
    dr = ImageDraw.Draw(img, "RGBA")
    dr.ellipse([mx - 46, my - 46, mx + 46, my + 46], fill=(240, 228, 190, 255))
    dr.ellipse([mx - 28, my - 40, mx + 62, my + 50], fill=(30, 22, 60, 120))  # crescent bite
    # stars
    for _ in range(260):
        x, yv = rng.randrange(W), rng.randrange(int(H * 0.75))
        r = rng.choice([0.6, 0.8, 1.0, 1.4])
        a = rng.randrange(110, 255)
        dr.ellipse([x - r, yv - r, x + r, yv + r], fill=(255, 245, 210, a))
    # constellation: 天衍星轨
    pts = [(120, 70), (210, 112), (300, 84), (392, 140), (470, 100), (560, 160)]
    for a, b in zip(pts, pts[1:]):
        dr.line([a, b], fill=(240, 200, 120, 150), width=1)
    for p in pts:
        dr.ellipse([p[0] - 3.5, p[1] - 3.5, p[0] + 3.5, p[1] + 3.5], fill=(255, 226, 150, 255))
        dr.ellipse([p[0] - 9, p[1] - 9, p[0] + 9, p[1] + 9], outline=(255, 226, 150, 70))
    # ink-wash mountains (3 layers), soft edges
    base = np.asarray(img, dtype=float)
    for i, (hgt, col, sc) in enumerate([(200, (44, 34, 84), 220), (250, (24, 18, 52), 160), (305, (8, 6, 18), 110)]):
        prof = noise(W, 1, sc, 5)[0]
        ridge = hgt - (prof - 0.4) * (130 - 20 * i)
        mask = (np.arange(H)[:, None] > ridge[None, :]).astype(float)
        m = Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2 + i))
        m = np.asarray(m, dtype=float)[..., None] / 255.0
        fade = np.clip((np.arange(H)[:, None] - ridge[None, :]) / 90.0, 0, 1)[..., None]
        layer = np.array(col, dtype=float) * (0.7 + 0.5 * fade)
        base = base * (1 - m * 0.92) + layer * m * 0.92
        # mist between layers
        mist = (noise(W, H, 120)[..., None] - 0.45).clip(0) * 60 * (np.arange(H)[:, None, None] / H)
        base += mist * np.array([0.8, 0.8, 1.0]) * 0.6
    img = Image.fromarray(base.clip(0, 255).astype(np.uint8))
    # gold ink splashes / brush dots
    dr = ImageDraw.Draw(img, "RGBA")
    for _ in range(26):
        x, yv = rng.randrange(W), rng.randrange(60, H - 20)
        r = rng.choice([1.5, 2, 3])
        dr.ellipse([x - r, yv - r, x + r, yv + r], fill=(230, 190, 100, rng.randrange(50, 140)))
    # lone pagoda silhouette
    px, py = 240, 232
    for k in range(4):
        w = 46 - k * 8; yv = py - k * 26
        dr.polygon([(px - w, yv), (px + w, yv), (px + w - 10, yv - 8), (px - w + 10, yv - 8)], fill=(6, 4, 14, 255))
        dr.rectangle([px - w + 12, yv, px + w - 12, yv + 18], fill=(8, 6, 18, 255))
    dr.line([(px, py - 100), (px, py - 124)], fill=(6, 4, 14, 255), width=2)
    # left-to-right darken for text legibility on the left
    dark = np.linspace(0.55, 0.0, W)[None, :, None]
    arr = np.asarray(img, dtype=float) * (1 - dark * 0.55)
    # vignette bottom
    arr *= (1 - (np.linspace(0, 1, H)[:, None, None] ** 4) * 0.5)
    Image.fromarray(arr.clip(0, 255).astype(np.uint8)).save(os.path.join(OUT, "banner_ancient.jpg"), quality=82, optimize=True)


S = 4  # supersample


def canvas():
    im = Image.new("RGBA", (128 * S, 128 * S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im, "RGBA")


def finish(im, name):
    im = im.resize((128, 128), Image.LANCZOS)
    im.save(os.path.join(OUT, name), optimize=True)


def plate(dr, col):
    c = 64 * S
    dr.ellipse([6 * S, 6 * S, 122 * S, 122 * S], fill=(14, 10, 28, 235), outline=col + (255,), width=3 * S)
    dr.ellipse([13 * S, 13 * S, 115 * S, 115 * S], outline=col + (110,), width=1 * S)


def P(*v):
    return [x * S for x in v]


def coin(dr, cx, cy, r):
    dr.ellipse(P(cx - r, cy - r, cx + r, cy + r), fill=(120, 80, 28, 255))
    dr.ellipse(P(cx - r + 3, cy - r + 3, cx + r - 3, cy + r - 3), fill=(240, 188, 80, 255))
    dr.rectangle(P(cx - r * .3, cy - r * .3, cx + r * .3, cy + r * .3), fill=(120, 80, 28, 255))
    dr.rectangle(P(cx - r * .17, cy - r * .17, cx + r * .17, cy + r * .17), fill=(240, 188, 80, 255))


def crystal(dr, cx, cy, h, w):
    pts = [(cx, cy - h), (cx + w, cy), (cx, cy + h), (cx - w, cy)]
    dr.polygon([(x * S, y * S) for x, y in pts], fill=(90, 190, 218, 255), outline=(30, 80, 110, 255))
    dr.polygon([(x * S, y * S) for x, y in [(cx, cy - h), (cx + w, cy), (cx, cy)]], fill=(190, 245, 255, 255))
    dr.polygon([(x * S, y * S) for x, y in [(cx, cy - h), (cx - w, cy), (cx, cy)]], fill=(130, 215, 235, 255))


def scroll(dr, cx, cy, wv, hv):
    dr.rounded_rectangle(P(cx - wv, cy - hv, cx + wv, cy + hv), radius=3 * S, fill=(232, 214, 168, 255), outline=(120, 84, 40, 255), width=2 * S)
    for yy in range(int(cy - hv + 9), int(cy + hv - 4), 9):
        dr.line(P(cx - wv + 7, yy, cx + wv - 7, yy), fill=(120, 84, 40, 200), width=2 * S)
    for sx in (-wv, wv):
        dr.rounded_rectangle(P(cx + sx - 4, cy - hv - 6, cx + sx + 4, cy + hv + 6), radius=3 * S, fill=(150, 60, 50, 255), outline=(70, 24, 20, 255), width=1 * S)


def star(dr, cx, cy, r, fill):
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.42
        pts.append(((cx + math.cos(a) * rr) * S, (cy + math.sin(a) * rr) * S))
    dr.polygon(pts, fill=fill)


def icons():
    GOLD = (222, 170, 78); CY = (96, 190, 220); VI = (160, 120, 230)
    # day1 gold pouch-ish: coin stack
    im, dr = canvas(); plate(dr, GOLD)
    for i, y in enumerate((88, 74, 60)):
        coin(dr, 64, y, 26)
    finish(im, "day1.png")
    # day2 essence
    im, dr = canvas(); plate(dr, CY)
    crystal(dr, 64, 64, 38, 26)
    finish(im, "day2.png")
    # day3 xp scroll
    im, dr = canvas(); plate(dr, VI)
    scroll(dr, 64, 64, 30, 28)
    star(dr, 64, 64, 12, (200, 60, 50, 255))
    finish(im, "day3.png")
    # day4 gold, two coins + sparkle
    im, dr = canvas(); plate(dr, GOLD)
    coin(dr, 50, 70, 24); coin(dr, 78, 58, 24)
    star(dr, 92, 36, 9, (255, 236, 170, 255))
    finish(im, "day4.png")
    # day5 essence cluster
    im, dr = canvas(); plate(dr, CY)
    crystal(dr, 46, 72, 26, 17); crystal(dr, 82, 70, 30, 20); crystal(dr, 64, 54, 22, 14)
    finish(im, "day5.png")
    # day6 xp scroll + stars
    im, dr = canvas(); plate(dr, VI)
    scroll(dr, 60, 68, 26, 24)
    star(dr, 90, 36, 12, (255, 226, 150, 255)); star(dr, 34, 40, 7, (255, 226, 150, 255))
    finish(im, "day6.png")
    # day7 grand: chest + coupon star
    im, dr = canvas(); plate(dr, (240, 200, 90))
    dr.rounded_rectangle(P(30, 62, 98, 98), radius=5 * S, fill=(96, 54, 40, 255), outline=(40, 20, 16, 255), width=2 * S)
    dr.pieslice(P(30, 36, 98, 88), 180, 360, fill=(120, 70, 48, 255), outline=(40, 20, 16, 255), width=2 * S)
    dr.rectangle(P(56, 58, 72, 98), fill=(240, 188, 80, 255))
    dr.rounded_rectangle(P(58, 70, 70, 84), radius=2 * S, fill=(40, 20, 16, 255))
    coin(dr, 64, 40, 13)
    star(dr, 98, 30, 12, (255, 236, 170, 255)); star(dr, 28, 34, 8, (255, 236, 170, 255))
    finish(im, "day7.png")
    # hero coupon
    im, dr = canvas(); plate(dr, (230, 90, 100))
    dr.rounded_rectangle(P(22, 44, 106, 84), radius=6 * S, fill=(214, 70, 82, 255), outline=(255, 214, 160, 255), width=2 * S)
    for x in (22, 106):
        dr.ellipse(P(x - 6, 58, x + 6, 70), fill=(14, 10, 28, 255))
    dr.line(P(50, 48, 50, 80), fill=(255, 214, 160, 200), width=1 * S)
    star(dr, 36, 64, 7, (255, 236, 170, 255))
    dr.text((64 * S, 60 * S), "-30%", fill=(255, 244, 220, 255), anchor="mm", font=None)
    finish(im, "coupon.png")


if __name__ == "__main__":
    banner(); icons()
    for f in sorted(os.listdir(OUT)):
        print(f, os.path.getsize(os.path.join(OUT, f)))
