#!/usr/bin/env python3
"""Derive every icon size from assets/icon/icon_1024.png (the master).
Usage: python3 tools/make_icons.py"""
import struct, io, os
from PIL import Image, ImageFilter, ImageDraw
D = os.path.join(os.path.dirname(__file__), "..", "assets", "icon")
m = Image.open(os.path.join(D, "icon_1024.png")).convert("RGBA")
def P(n): return os.path.join(D, n)
m.resize((512, 512), Image.LANCZOS).save(P("icon.png"))
m.resize((192, 192), Image.LANCZOS).save(P("android_192.png"))
# Windows ico
m.save(P("icon.ico"), sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
# macOS icns (PNG-compressed entries)
types = {16: b"icp4", 32: b"icp5", 64: b"icp6", 128: b"ic07", 256: b"ic08", 512: b"ic09", 1024: b"ic10"}
body = b""
for s, t in types.items():
    b = io.BytesIO(); m.resize((s, s), Image.LANCZOS).save(b, "PNG"); d = b.getvalue()
    body += t + struct.pack(">I", len(d) + 8) + d
open(P("icon.icns"), "wb").write(b"icns" + struct.pack(">I", len(body) + 8) + body)
# Android adaptive: 432 layers, content inside central 66% (288px)
S = 432
bg = m.resize((S, S), Image.LANCZOS).filter(ImageFilter.GaussianBlur(28))
bg = Image.blend(bg, Image.new("RGBA", (S, S), (14, 8, 28, 255)), 0.6)
bg.convert("RGB").save(P("android_bg_432.png"))
crop = m.crop((90, 90, 934, 934)).resize((300, 300), Image.LANCZOS)
mask = Image.new("L", (300, 300), 0)
ImageDraw.Draw(mask).ellipse((6, 6, 294, 294), fill=255)
mask = mask.filter(ImageFilter.GaussianBlur(14))
fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
fg.paste(crop, ((S - 300) // 2, (S - 300) // 2), mask)
fg.save(P("android_fg_432.png"))
print("ok")
