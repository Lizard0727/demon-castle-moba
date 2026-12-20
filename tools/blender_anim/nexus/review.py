# Contact sheet of a hero's frames (every `step`-th frame of each animation) + its stills.
# usage: python review.py OUT_HERO_DIR dest.png [step]
import sys, os, glob
from PIL import Image, ImageDraw, ImageFont

d, dest = sys.argv[1], sys.argv[2]
step = int(sys.argv[3]) if len(sys.argv) > 3 else 3
try:
    F = ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 18)
except Exception:
    F = ImageFont.load_default()
rows = []
for an in ("idle", "walk", "attack", "cast"):
    fs = sorted(glob.glob(os.path.join(d, "frames", an, "*.png")))[::step]
    rows.append((an, [Image.open(f).convert("RGBA") for f in fs]))
w, h = rows[0][1][0].size
sc = 0.6
cw, ch = int(w * sc), int(h * sc)
ncol = max(len(r[1]) for r in rows)
st = os.path.join(d, "stills")
stills = [Image.open(os.path.join(st, n)).convert("RGBA") for n in ("sprite.png", "portrait.png", "concept.png")
          if os.path.exists(os.path.join(st, n))]
W = max(ncol * cw, sum(s.width for s in stills) + 20)
H = len(rows) * (ch + 22) + (max(s.height for s in stills) + 10 if stills else 0)
out = Image.new("RGBA", (W, H), (70, 74, 84, 255))
dr = ImageDraw.Draw(out)
y = 0
for an, ims in rows:
    dr.text((6, y + 2), an, font=F, fill=(230, 230, 230))
    for i, im in enumerate(ims):
        out.alpha_composite(im.resize((cw, ch), Image.LANCZOS), (i * cw, y + 22))
    y += ch + 22
x = 0
for s_ in stills:
    out.alpha_composite(s_, (x, y + 5)); x += s_.width + 10
out.convert("RGB").save(dest)
