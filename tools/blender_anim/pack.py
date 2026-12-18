# Pack rendered frames into one atlas + json for the game.
# usage: python pack.py OUTDIR DEST_PNG DEST_JSON [scale]
import sys, os, json, glob, math
import numpy as np
from PIL import Image

out, dpng, djson = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
scale = float(sys.argv[4]) if len(sys.argv) > 4 else 0.8
meta = json.load(open(os.path.join(out, "meta.json")))
ORDER = ["idle", "walk", "attack", "cast"]
frames = []
info = {}
for an in ORDER:
    fs = sorted(glob.glob(os.path.join(out, "frames", an, "*.png")))
    if not fs:
        continue
    info[an] = {"start": len(frames), "count": len(fs)}
    for k in ("loop", "impact", "fps"):
        if k in meta["anims"].get(an, {}):
            info[an][k] = meta["anims"][an][k]
    frames += [Image.open(f).convert("RGBA") for f in fs]
W, H = frames[0].size
# union bbox
x0, y0, x1, y1 = W, H, 0, 0
for im in frames:
    bb = im.getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox()
    if bb:
        x0, y0 = min(x0, bb[0]), min(y0, bb[1]); x1, y1 = max(x1, bb[2]), max(y1, bb[3])
pad = 4
feet_px = (meta["feet_uv"][0] * W, (1 - meta["feet_uv"][1]) * H)
top_px = (meta["top_uv"][0] * W, (1 - meta["top_uv"][1]) * H)
# keep the feet inside the cell
y1 = max(y1, int(feet_px[1]) + 6)
x0, y0, x1, y1 = max(x0 - pad, 0), max(y0 - pad, 0), min(x1 + pad, W), min(y1 + pad, H)
cw, ch = x1 - x0, y1 - y0
cws, chs = int(round(cw * scale)), int(round(ch * scale))
n = len(frames)
cols = min(8, n)
while cols * cws > 4096:
    cols -= 1
rows = math.ceil(n / cols)
atlas = Image.new("RGBA", (cols * cws, rows * chs), (0, 0, 0, 0))
for i, im in enumerate(frames):
    c = im.crop((x0, y0, x1, y1)).resize((cws, chs), Image.LANCZOS)
    atlas.paste(c, ((i % cols) * cws, (i // cols) * chs))
# alpha-bleed colour into transparent pixels so linear filtering has no dark fringe
a = np.array(atlas).astype(np.float32)
rgb, al = a[..., :3], a[..., 3:] / 255.0
import cv2
mask = (al[..., 0] < 0.02).astype(np.uint8)
blur = cv2.GaussianBlur(rgb * al, (0, 0), 2.0)
wb = cv2.GaussianBlur(al[..., 0], (0, 0), 2.0)[..., None]
fill = np.where(wb > 1e-3, blur / np.maximum(wb, 1e-3), 0)
rgb = np.where(mask[..., None] > 0, fill, rgb)
a[..., :3] = np.clip(rgb, 0, 255)
# fewer alpha levels: the game imports sheets as lossy WebP, whose alpha plane is stored losslessly;
# 32 levels look the same on screen and cut the file by about a quarter
step = 255.0 / 31.0
qa = np.round(a[..., 3] / step) * step
qa[a[..., 3] < 10] = 0
a[..., 3] = np.clip(qa, 0, 255)
os.makedirs(os.path.dirname(dpng), exist_ok=True)
Image.fromarray(a.astype(np.uint8)).save(dpng, optimize=True)
feet_u = (feet_px[0] - x0) / cw
feet_v = (y1 - feet_px[1]) / ch           # from the bottom of the cell
char_frac = (feet_px[1] - top_px[1]) / ch  # character height / cell height
js = {"texture": "res://" + dpng.split("demon-castle-moba/")[-1], "cols": cols, "rows": rows,
      "cell_px": [cws, chs], "atlas_px": [atlas.width, atlas.height],
      "cell_uv": [cws / atlas.width, chs / atlas.height],
      "feet": [round(feet_u, 4), round(feet_v, 4)], "char_frac": round(char_frac, 4),
      "anims": info}
os.makedirs(os.path.dirname(djson), exist_ok=True)
if os.path.exists(djson):
    try:
        js["anim"] = json.load(open(djson)).get("anim") or {}
    except Exception:
        pass
if not js.get("anim"):
    js["anim"] = {"archetype": "sheet_rig"}
js["anim"].setdefault("archetype", "sheet_rig")
json.dump(js, open(djson, "w"), indent=1)
# lossy (WebP) import keeps the package small: a lossless sheet is ~1.6 MB, lossy ~0.3 MB
imp = dpng + ".import"
if not os.path.exists(imp):
    open(imp, "w").write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
                         'compress/mode=1\ncompress/lossy_quality=0.7\nmipmaps/generate=false\n'
                         'process/fix_alpha_border=true\ndetect_3d/compress_to=0\n')
print(json.dumps(js))
