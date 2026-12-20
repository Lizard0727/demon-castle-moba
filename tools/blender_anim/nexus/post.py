# Post-processing for NEXUS renders: energy glow halo (Cycles has no bloom), background plates.
import numpy as np
import cv2
from PIL import Image


def glow(im, rgb, k=0.9, radius=3.0, thr=0.72, alpha_k=0.75):
    """add a soft halo around bright, saturated pixels. im: RGBA PIL. rgb: energy colour 0..1."""
    a = np.asarray(im.convert("RGBA")).astype(np.float32) / 255.0
    col, al = a[..., :3], a[..., 3]
    mx = col.max(-1); mn = col.min(-1)
    bright = np.clip((mx - thr) / (1 - thr), 0, 1) * np.clip((mx - mn) * 2.2 - 0.15, 0, 1) * al
    g = cv2.GaussianBlur(bright, (0, 0), radius) * 1.6 + cv2.GaussianBlur(bright, (0, 0), radius * 3) * 0.9
    g = np.clip(g * k, 0, 1)
    c = np.array(rgb, np.float32)[None, None, :]
    # premultiplied composite of glow under/over the image
    out_a = np.clip(al + g * alpha_k * (1 - al), 0, 1)
    pre = col * al[..., None] + c * (g * alpha_k * (1 - al))[..., None]
    pre += c * (g * 0.35 * al)[..., None]          # a little bloom over the lit pixels too
    out = np.where(out_a[..., None] > 1e-4, pre / np.maximum(out_a[..., None], 1e-4), 0)
    res = np.dstack([np.clip(out, 0, 1), out_a])
    return Image.fromarray((res * 255).astype(np.uint8), "RGBA")


def backdrop(w, h, rgb, centre=(0.5, 0.45), dark=(10, 11, 16), k=0.55, floor=None):
    """dark radial-gradient background tinted with the hero's energy colour."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy = centre[0] * w, centre[1] * h
    d = np.sqrt(((x - cx) / w) ** 2 + ((y - cy) / h) ** 2)
    f = np.clip(1 - d / 0.75, 0, 1) ** 2.2 * k
    base = np.array(dark, np.float32)[None, None, :]
    c = np.array(rgb, np.float32)[None, None, :] * 255
    img = base * (1 - f[..., None]) + (base * 0.4 + c * 0.45) * f[..., None]
    if floor is not None:   # elliptical floor glow at (fx, fy)
        fx, fy, fw, fh = floor
        e = np.clip(1 - np.sqrt(((x - fx * w) / (fw * w)) ** 2 + ((y - fy * h) / (fh * h)) ** 2), 0, 1) ** 1.5
        img += c * 0.35 * e[..., None]
    # vignette
    v = np.clip(1 - (np.sqrt(((x - w / 2) / w) ** 2 + ((y - h / 2) / h) ** 2) - 0.35) * 0.9, 0.55, 1)
    img *= v[..., None]
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")


def fit(im, W, H, pad=6, bottom=None):
    """crop RGBA to its alpha bbox and fit into W x H (centred; or feet at `bottom` px from the bottom)."""
    bb = im.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    c = im.crop(bb)
    s = min((W - 2 * pad) / c.width, (H - 2 * pad) / c.height)
    c = c.resize((max(1, int(c.width * s)), max(1, int(c.height * s))), Image.LANCZOS)
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    x = (W - c.width) // 2
    y = (H - c.height) // 2 if bottom is None else H - bottom - c.height
    out.alpha_composite(c, (x, y))
    return out
