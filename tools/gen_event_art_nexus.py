#!/usr/bin/env python3
"""Procedural art for the 《零界协议》 (PROJECT: NEXUS) event: night coast + lighthouse banner with three falling energy
trails (AEGIS cyan / RIFT red / ECHO violet) and 7 reward icons nx_day1..7 -> assets/ui/events/.
Deterministic (seeded). python3 tools/gen_event_art_nexus.py   (the banner can later be swapped for a trailer still)"""
import math, os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "ui", "events")
os.makedirs(OUT, exist_ok=True)
rng = random.Random(27)
nrng = np.random.default_rng(27)
CY = (70, 210, 240); RD = (240, 70, 60); VI = (176, 110, 255); SILVER = (210, 220, 235)


def noise(w, h, scale, octaves=4):
    out = np.zeros((h, w)); amp, tot = 1.0, 0.0
    for o in range(octaves):
        s = max(2, int(scale / (2 ** o)))
        small = nrng.random((h // s + 2, w // s + 2))
        im = Image.fromarray((small * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
        out += np.asarray(im, dtype=float) / 255.0 * amp; tot += amp; amp *= 0.5
    return out / tot


def banner():
    W, H = 1280, 360
    y = np.linspace(0, 1, H)[:, None]
    top = np.array([6, 8, 20]); mid = np.array([22, 18, 46])
    t = np.clip(y * 1.4, 0, 1)
    sky = np.broadcast_to(top * (1 - t)[..., None] + mid * t[..., None], (H, W, 3)).copy()
    n1 = noise(W, H, 170)[..., None]
    sky += (n1 - 0.48).clip(0) * np.array([60, 30, 110]) * 1.4
    # stars
    yy, xx = np.mgrid[0:H, 0:W]
    for _ in range(170):
        sx, sy = rng.randrange(W), rng.randrange(int(H * 0.62))
        b = rng.uniform(80, 220)
        sky[sy, sx] += b
    # rift in the sky (where the trails come from): violet glow at upper right
    rx, ry = 980, 40
    d = np.sqrt((xx - rx) ** 2 * 0.25 + (yy - ry) ** 2)
    sky += np.exp(-d / 70)[..., None] * np.array([120, 70, 200])
    im = Image.fromarray(sky.clip(0, 255).astype(np.uint8)).convert("RGBA")
    # hexagon grid, faint, upper area
    hexl = Image.new("RGBA", (W, H), (0, 0, 0, 0)); hd = ImageDraw.Draw(hexl)
    r = 26
    for row in range(0, 9):
        for col in range(0, 30):
            cx = 560 + col * r * 1.5; cy = row * r * 1.73 + (col % 2) * r * 0.87
            if cx > W + r:
                continue
            a = int(max(0, 60 - row * 7) * (0.4 + 0.6 * (cx - 560) / 720))
            pts = [(cx + r * math.cos(k * math.pi / 3), cy + r * math.sin(k * math.pi / 3)) for k in range(6)]
            hd.polygon(pts, outline=CY + (a,))
    im = Image.alpha_composite(im, hexl)
    # three falling trails toward the coast
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0)); gd = ImageDraw.Draw(glow)
    for (sx, sy, ex, ey, col) in [(1000, 30, 760, 250, CY), (1010, 36, 880, 262, RD), (990, 34, 1030, 255, VI)]:
        steps = 40
        for i in range(steps):
            f = i / steps
            x0 = sx + (ex - sx) * f; y0 = sy + (ey - sy) * f
            x1 = sx + (ex - sx) * (f + 1 / steps); y1 = sy + (ey - sy) * (f + 1 / steps)
            gd.line([(x0, y0), (x1, y1)], fill=col + (int(60 + 180 * f),), width=int(2 + 6 * f))
        gd.ellipse([ex - 10, ey - 10, ex + 10, ey + 10], fill=col + (255,))
    blur = glow.filter(ImageFilter.GaussianBlur(9))
    im = Image.alpha_composite(im, blur); im = Image.alpha_composite(im, glow)
    # sea + coast silhouette
    land = Image.new("RGBA", (W, H), (0, 0, 0, 0)); ld = ImageDraw.Draw(land)
    sea_y = 262
    for i in range(0, H - sea_y):
        a = 200 + int(55 * i / (H - sea_y))
        ld.line([(0, sea_y + i), (W, sea_y + i)], fill=(6, 10, 22, a))
    # reflections of the three impacts
    for x, col in [(760, CY), (880, RD), (1030, VI)]:
        for k in range(10):
            yk = sea_y + 6 + k * 9
            ld.line([(x - 26 + k * 2, yk), (x + 26 - k * 2, yk)], fill=col + (110 - k * 10,), width=2)
    coast = [(0, 250), (90, 238), (170, 246), (250, 230), (330, 244), (420, 256), (520, 262), (0, 262)]
    ld.polygon(coast + [(520, H), (0, H)], fill=(8, 7, 14, 255))
    # lighthouse (left) with a beam toward the impacts
    ld.polygon([(206, 236), (230, 236), (226, 130), (210, 130)], fill=(14, 12, 22, 255))
    ld.rectangle([204, 120, 232, 132], fill=(14, 12, 22, 255))
    ld.polygon([(208, 120), (228, 120), (218, 104)], fill=(14, 12, 22, 255))
    im = Image.alpha_composite(im, land)
    beam = Image.new("RGBA", (W, H), (0, 0, 0, 0)); bd = ImageDraw.Draw(beam)
    bd.polygon([(220, 124), (820, 190), (820, 236)], fill=(255, 236, 170, 46))
    bd.ellipse([210, 114, 230, 134], fill=(255, 240, 190, 230))
    im = Image.alpha_composite(im, beam.filter(ImageFilter.GaussianBlur(4)))
    # glitch blocks near the violet trail
    gl = ImageDraw.Draw(im)
    for _ in range(26):
        x = rng.randrange(930, 1150); yv = rng.randrange(40, 230); w = rng.randrange(6, 30)
        gl.rectangle([x, yv, x + w, yv + rng.randrange(2, 5)], fill=VI + (rng.randrange(60, 160),))
    im.convert("RGB").save(os.path.join(OUT, "banner_nexus.jpg"), quality=80, optimize=True)


S = 4


def canvas():
    im = Image.new("RGBA", (128 * S, 128 * S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im, "RGBA")


def finish(im, name):
    im.resize((128, 128), Image.LANCZOS).save(os.path.join(OUT, name), optimize=True)


def P(*v):
    return [x * S for x in v]


def hexagon(cx, cy, r, rot=0.0):
    return [((cx + r * math.cos(rot + k * math.pi / 3)) * S, (cy + r * math.sin(rot + k * math.pi / 3)) * S) for k in range(6)]


def plate(dr, col):
    dr.polygon(hexagon(64, 64, 58, math.pi / 6), fill=(10, 12, 24, 238), outline=col + (255,), width=3 * S)
    dr.polygon(hexagon(64, 64, 50, math.pi / 6), outline=col + (100,), width=1 * S)


def cell(dr, cx, cy, h, col):
    """Energy cell (旧印 supply): a capsule with a glowing core."""
    dr.rounded_rectangle(P(cx - 13, cy - h, cx + 13, cy + h), radius=6 * S, fill=(40, 46, 64, 255), outline=SILVER + (255,), width=2 * S)
    dr.rounded_rectangle(P(cx - 7, cy - h + 7, cx + 7, cy + h - 7), radius=3 * S, fill=(240, 188, 80, 255))
    dr.rectangle(P(cx - 7, cy - 2, cx + 7, cy + 2), fill=(255, 236, 170, 255))


def chip(dr, cx, cy, s, col):
    """Data chip (精粹): square with pins."""
    dr.rectangle(P(cx - s, cy - s, cx + s, cy + s), fill=(26, 20, 48, 255), outline=col + (255,), width=2 * S)
    dr.rectangle(P(cx - s * .45, cy - s * .45, cx + s * .45, cy + s * .45), fill=col + (255,))
    for k in (-0.6, 0, 0.6):
        for (dx, dy) in ((k, -1.35), (k, 1.35), (-1.35, k), (1.35, k)):
            dr.rectangle(P(cx + dx * s - 2, cy + dy * s - 2, cx + dx * s + 2, cy + dy * s + 2), fill=col + (220,))


def tablet(dr, cx, cy, w, h, col):
    """Record tablet (经验): holographic sheet with lines."""
    dr.rounded_rectangle(P(cx - w, cy - h, cx + w, cy + h), radius=4 * S, fill=col + (70,), outline=col + (255,), width=2 * S)
    for yy in range(int(cy - h + 10), int(cy + h - 6), 9):
        dr.line(P(cx - w + 8, yy, cx + w - 8 - (yy % 3) * 6, yy), fill=(235, 240, 255, 220), width=2 * S)


def icons():
    GOLD = (240, 188, 80)
    im, dr = canvas(); plate(dr, GOLD); cell(dr, 64, 64, 32, GOLD); finish(im, "nx_day1.png")
    im, dr = canvas(); plate(dr, VI); chip(dr, 64, 64, 22, VI); finish(im, "nx_day2.png")
    im, dr = canvas(); plate(dr, CY); tablet(dr, 64, 64, 28, 32, CY); finish(im, "nx_day3.png")
    im, dr = canvas(); plate(dr, GOLD); cell(dr, 48, 68, 26, GOLD); cell(dr, 80, 60, 26, GOLD); finish(im, "nx_day4.png")
    im, dr = canvas(); plate(dr, CY)
    for (x, y, r) in ((50, 72, 16), (80, 70, 19), (64, 46, 14)):
        dr.polygon(hexagon(x, y, r), fill=CY + (255,), outline=(20, 60, 80, 255))
        dr.polygon(hexagon(x, y, r * 0.5), fill=(200, 250, 255, 255))
    finish(im, "nx_day5.png")
    im, dr = canvas(); plate(dr, RD); tablet(dr, 58, 68, 24, 26, RD); tablet(dr, 72, 56, 24, 26, VI); finish(im, "nx_day6.png")
    # day 7: three cores (cyan / red / violet) on a silver hex = pick one of the three heroes
    im, dr = canvas(); plate(dr, (240, 210, 120))
    dr.polygon(hexagon(64, 64, 40, math.pi / 6), fill=(36, 40, 58, 255), outline=SILVER + (255,), width=2 * S)
    for (x, y, col) in ((64, 42, CY), (45, 76, RD), (83, 76, VI)):
        dr.ellipse(P(x - 13, y - 13, x + 13, y + 13), fill=col + (255,), outline=(255, 255, 255, 200), width=1 * S)
        dr.ellipse(P(x - 5, y - 5, x + 5, y + 5), fill=(255, 255, 255, 230))
    finish(im, "nx_day7.png")


if __name__ == "__main__":
    banner()
    icons()
    for f in sorted(os.listdir(OUT)):
        if f.startswith(("nx_", "banner_nexus")) and not f.endswith(".import"):
            print(f, os.path.getsize(os.path.join(OUT, f)))
