# One-page contact sheet for the three NEXUS heroes (stills, sheet frames, in-game size, icons).
# usage: python contact_sheet.py REPO_ROOT dest.png
import json, sys, os
from PIL import Image, ImageDraw, ImageFont
root, dest = sys.argv[1], sys.argv[2]
A = os.path.join(root, "assets/art")
F = ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 22)
FS = ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 15)
names = {"aegis": "AEGIS", "rift": "RIFT", "echo": "ECHO"}
RH = 420; W = 2060
out = Image.new("RGB", (W, RH * 3 + 40), (36, 39, 46)); d = ImageDraw.Draw(out)
d.text((12, 8), "NEXUS 三位英雄 · 游戏美术联系表（Blender 低多边形 3D 渲染）", font=F, fill=(235, 235, 235))
labels = {"idle": "待机", "walk": "走路", "attack": "普攻", "cast": "施法"}
for r, h in enumerate(["aegis", "rift", "echo"]):
    y0 = 40 + r * RH
    d.text((12, y0 + 4), names[h], font=F, fill=(240, 220, 180))
    sp = Image.open(f"{A}/sprite_{h}.png"); out.paste(sp, (10, y0 + 30), sp)
    out.paste(Image.open(f"{A}/portrait_{h}.png"), (322, y0 + 30))
    out.paste(Image.open(f"{A}/concept_{h}.png").resize((270, 360)), (586, y0 + 30))
    j = json.load(open(f"{A}/anim/{h}_sheet.json")); atlas = Image.open(f"{A}/anim/{h}_sheet.png").convert("RGBA")
    cw, ch = j["cell_px"]; x = 870
    sc = min(215 / ch, (W - 905) / (6 * cw))
    for an, a in j["anims"].items():
        ks = (0, a["count"] // 2) if an in ("idle", "walk") else (int(a["count"] * a.get("impact", 0.5)),)
        for k in ks:
            i = a["start"] + k
            c = atlas.crop(((i % j["cols"]) * cw, (i // j["cols"]) * ch, (i % j["cols"] + 1) * cw, (i // j["cols"] + 1) * ch))
            c = c.resize((int(cw * sc), int(ch * sc)))
            bg = Image.new("RGBA", c.size, (62, 66, 76, 255)); bg.alpha_composite(c)
            out.paste(bg.convert("RGB"), (x, y0 + 30)); d.text((x + 4, y0 + 34), labels[an], font=FS, fill=(220, 220, 220))
            x += c.width + 5
    i0 = Image.open(f"{A}/sprite_{h}.png")
    small = i0.resize((int(i0.width * 85 / i0.height * 1.15), int(85 * 1.15)), Image.LANCZOS)
    out.paste(small, (870, y0 + 280), small); d.text((870 + small.width + 6, y0 + 340), "游戏内大小", font=FS, fill=(200, 200, 200))
    for k, key in enumerate("PQWER"):
        ic = Image.open(f"{A}/skill_{h}_{key}.png"); out.paste(ic, (1060 + k * 138, y0 + 265), ic)
        d.text((1060 + k * 138 + 58, y0 + 395), key, font=FS, fill=(220, 220, 220))
out.save(dest)
