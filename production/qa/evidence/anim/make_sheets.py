"""Tile frames written by capture_anim.gd into one contact sheet per unit.
usage: python3 -I make_sheets.py <frames_dir> <out_dir> [scale]"""
import sys, os, glob, collections
from PIL import Image, ImageDraw
src, dst = sys.argv[1], sys.argv[2]
scale = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
os.makedirs(dst, exist_ok=True)
units = collections.OrderedDict()
for f in sorted(glob.glob(os.path.join(src, "*.png"))):
    uid, row, idx = os.path.basename(f)[:-4].split("__")
    units.setdefault(uid, collections.OrderedDict()).setdefault(row, []).append(f)
ORDER = ['sweep_atk','sweep_arm','sweep_hit','sweep_raise','sweep_thrust','sweep_crouch','sweep_stun','sweep_fall','sweep_melt','sweep_dis','walk_r','walk_l','attack','cast_q','cast_w','cast_e','cast_r','hit','stun','recall','death','respawn']
for uid, rows in units.items():
    rows = collections.OrderedDict(sorted(rows.items(), key=lambda kv: ORDER.index(kv[0]) if kv[0] in ORDER else 99))
    first = Image.open(next(iter(rows.values()))[0])
    w, h = int(first.width * scale), int(first.height * scale)
    cols = max(len(v) for v in rows.values())
    sheet = Image.new("RGB", (cols * w + 70, len(rows) * h), (20, 20, 24))
    d = ImageDraw.Draw(sheet)
    for r, (row, files) in enumerate(rows.items()):
        d.text((4, r * h + h // 2), row, fill=(255, 220, 120))
        for c, f in enumerate(files):
            im = Image.open(f).convert("RGB").resize((w, h), Image.LANCZOS)
            sheet.paste(im, (70 + c * w, r * h))
    p = os.path.join(dst, "sheet_%s.jpg" % uid)
    sheet.save(p, quality=78)
    print(p, sheet.size)
