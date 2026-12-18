# Cut a sprite into rig layers (RGBA, full-size), inpaint hidden body pixels behind front layers.
import sys, os, json, numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(__file__))
from heroes import HEROES
ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "art") + os.sep

def poly_mask(poly, size):
    m = Image.new("L", size, 0); ImageDraw.Draw(m).polygon(poly, fill=255); return np.array(m) > 127

import cv2
def diffuse_fill(rgb, known, hole, iters=400):
    img = rgb.astype(np.uint8).copy()
    img[~known] = 0
    mask = (~known).astype(np.uint8) * 255
    res = cv2.inpaint(img, mask, 9, cv2.INPAINT_TELEA).astype(np.float32)
    rng = np.random.default_rng(3)
    n = cv2.GaussianBlur(rng.normal(0, 10, res.shape[:2]).astype(np.float32), (0, 0), 1.2)[..., None]
    res = np.where(hole[..., None], np.clip(res * 0.82 + n, 0, 255), res)
    return res

def _old_fill(rgb, known, hole, iters=400):
    out = rgb.astype(np.float32).copy(); k = known.astype(np.float32)
    acc = out * k[..., None]
    w = k.copy()
    for _ in range(iters):
        # blur known values outward
        a = np.zeros_like(acc); ww = np.zeros_like(w)
        for dy, dx in ((0,1),(0,-1),(1,0),(-1,0),(1,1),(-1,-1),(1,-1),(-1,1)):
            a += np.roll(np.roll(acc, dy, 0), dx, 1); ww += np.roll(np.roll(w, dy, 0), dx, 1)
        nw = np.clip(ww, 0, None)
        upd = hole & (w < 0.5) & (nw > 0)
        acc[upd] = a[upd] / nw[upd, None]; w[upd] = 1.0
        if not (hole & (w < 0.5)).any(): break
    res = acc.copy()
    # add painterly noise so fill isn't flat
    rng = np.random.default_rng(3)
    n = rng.normal(0, 6, res.shape[:2])[..., None]
    res[hole] = np.clip(res[hole] * 0.85 + n[hole], 0, 255)
    return res

def run(hid, outdir):
    cfg = HEROES[hid]
    im = np.array(Image.open(cfg.get("sprite_path") or (ART + cfg["sprite"])).convert("RGBA")).astype(np.float32)
    H, W = im.shape[:2]
    alpha = im[..., 3] / 255.0
    my = cfg.get("mist_y")
    if my:
        lum = im[..., :3].mean(-1)
        mist = (lum > 78) & (np.arange(H)[:, None] >= my)
        im[..., 3][mist] = 0; alpha = im[..., 3] / 255.0
    taken = np.zeros((H, W), bool)
    os.makedirs(outdir, exist_ok=True)
    body = poly_mask(cfg["body_poly"], (W, H))
    masks = {}
    for L in cfg["layers"]:
        if L["poly"] is None: continue
        m = poly_mask(L["poly"], (W, H)) & ~taken & (alpha > 0.02)
        masks[L["name"]] = m; taken |= m
    for L in cfg["layers"]:
        n = L["name"]
        if L["poly"] is None:
            m = (alpha > 0.02) & ~taken
            if cfg.get("mist_y"):
                m &= np.arange(H)[:, None] < cfg["mist_y"] + 5
            # inpaint inside body where front layers with inpaint flag were cut out
            hole = np.zeros_like(m)
            for L2 in cfg["layers"]:
                if L2.get("inpaint") and L2["name"] in masks:
                    hole |= masks[L2["name"]] & body
            # don't overwrite legs region (legs are behind) - holes only where torso would be
            for L2 in cfg["layers"]:
                if L2["name"].startswith("leg") and L2["name"] in masks:
                    hole &= ~masks[L2["name"]]
            rgb = im[..., :3]
            filled = diffuse_fill(rgb, m, hole)
            out = np.zeros_like(im)
            out[..., :3] = np.where((m | hole)[..., None], filled, rgb)
            a = np.where(m, im[..., 3], 0.0)
            a = np.where(hole, 255.0, a)
            out[..., 3] = a
        else:
            out = np.zeros_like(im); out[..., :3] = im[..., :3]
            out[..., 3] = np.where(masks[n], im[..., 3], 0)
            # legs: extend upward under the coat so lifted legs show no gap (hidden behind the coat)
            if L.get("extend"):
                m = masks[n] & (alpha > 0.5)
                ext = poly_mask(L["extend"], (W, H)) & ~m
                filled = diffuse_fill(im[..., :3], m, ext)
                out[..., :3] = np.where(ext[..., None], filled * 0.7, out[..., :3])
                out[..., 3] = np.where(ext, 255, out[..., 3])
        # drop tiny islands (stray pixels left after cutting)
        a8 = (out[..., 3] > 10).astype(np.uint8)
        nlab, lab, stats, _ = cv2.connectedComponentsWithStats(a8, 8)
        for li in range(1, nlab):
            if stats[li, cv2.CC_STAT_AREA] < 150:
                out[..., 3][lab == li] = 0
        Image.fromarray(out.astype(np.uint8)).save(f"{outdir}/{n}.png")
    # preview: layers coloured
    prev = np.zeros((H, W, 3), np.uint8)
    cols = [(255,80,80),(80,255,80),(80,80,255),(255,255,80),(255,80,255),(80,255,255),(200,140,60)]
    for i, L in enumerate(cfg["layers"]):
        a = np.array(Image.open(f"{outdir}/{L['name']}.png"))[..., 3] > 20
        prev[a] = cols[i % len(cols)]
    Image.fromarray(prev).save(f"{outdir}/_layers.png")
    print("ok", hid)

if __name__ == "__main__":
    run(sys.argv[1], sys.argv[2])
