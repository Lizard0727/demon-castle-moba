#!/usr/bin/env python3
"""Procedural icons for v0.7 items (assets/art/item_<id>.png, 96x96, same mechanism as the painted ones).

Each new icon is derived from the painted icon of a related item: hue-rotated, re-tinted, with a rune badge (the item's
first Chinese character, drawn with the game's UI font) and a category-coloured frame, so it reads as a sibling of
its components but is clearly distinct. Re-run after adding an entry to ICONS; then import the project
(godot --headless --path . --import) so the .png.import files exist.
Usage: python3 tools/balance/make_item_icons.py
"""
import colorsys
import json
import os

from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ART = os.path.join(ROOT, "assets", "art")
FONT = os.path.join(ROOT, "assets", "fonts", "ui_font.otf")
# new item id -> (painted base icon, hue shift in degrees, saturation mult)
ICONS = {
    "stasis_hourglass": ("hex_wand", 210, 1.2),
    "stardust_robe": ("tide_mantle", 260, 1.2),
    "warden_plate": ("coral_helm", 40, 0.9),
    "thorn_hook": ("needle_shard", 150, 1.1),
    "grief_harpoon": ("deep_one_fang", 200, 1.2),
    "rot_page": ("occult_page", 80, 1.2),
    "blight_codex": ("ritual_tome", 90, 1.3),
    "tomb_saw": ("serrated_edge", 30, 0.8),
    "giant_killer": ("bone_dagger", 300, 1.2),
    "abyssal_orb": ("cracked_orb", 180, 1.3),
    "ward_piercer": ("needle_shard", 260, 1.3),
    "unweaving_staff": ("starfall_staff", 120, 1.2),
    "chainbreak_charm": ("hexbreaker", 200, 1.2),
    "quicksilver_relic": ("salt_amulet", 0, 0.3),
    "shadow_fang": ("bone_dagger", 240, 0.7),
    "undertow_dirk": ("cursed_cutlass", 170, 1.2),
    "tide_repeater": ("black_gloves", 190, 1.4),
    "bloodtide_axe": ("scav_hatchet", 330, 1.5),
    "anchor_flail": ("thorn_mail", 160, 1.1),
    "unsinking_anchor": ("stone_heart", 190, 1.3),
    "lamp_chime": ("whisper_bell", 40, 1.3),
    "keepers_oath": ("lantern_aegis", 150, 1.0),
    "rimetide_scepter": ("hex_wand", 160, 1.1),
    "soulbind_chain": ("hexbreaker", 280, 1.4),
}
CAT_COL = {"attack": (200, 80, 66), "spell": (158, 102, 224), "armor": (194, 153, 87), "resist": (77, 178, 189),
           "lamp": (230, 184, 77), "scavenger": (140, 173, 77), "move": (115, 153, 204)}


def shift(img, deg, sat):
    px = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            hh, ll, ss = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
            hh = (hh + deg / 360.0) % 1.0
            ss = min(1.0, ss * sat)
            r2, g2, b2 = colorsys.hls_to_rgb(hh, ll, ss)
            px[x, y] = (int(r2 * 255), int(g2 * 255), int(b2 * 255), a)
    return img


def main():
    items = {i["id"]: i for i in json.load(open(os.path.join(ROOT, "assets", "data", "item_catalog.json"), encoding="utf-8"))}
    font = ImageFont.truetype(FONT, 26)
    for iid, (base, deg, sat) in ICONS.items():
        it = items[iid]
        img = Image.open(os.path.join(ART, "item_%s.png" % base)).convert("RGBA").resize((96, 96))
        img = shift(img, deg, sat)
        d = ImageDraw.Draw(img)
        col = CAT_COL.get(it["cat"], (200, 200, 200))
        # frame
        d.rectangle((1, 1, 94, 94), outline=col + (255,), width=3)
        # rune badge bottom-right
        badge = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
        bd = ImageDraw.Draw(badge)
        bd.ellipse((60, 60, 93, 93), fill=(12, 8, 20, 225), outline=col + (255,), width=2)
        ch = it["name"][0]
        tw = bd.textlength(ch, font=font)
        bd.text((76.5 - tw / 2, 61), ch, font=font, fill=(245, 232, 200, 255))
        glow = badge.filter(ImageFilter.GaussianBlur(2))
        img = Image.alpha_composite(img, glow)
        img = Image.alpha_composite(img, badge)
        img.save(os.path.join(ART, "item_%s.png" % iid), optimize=True)
        print("item_%s.png <- %s" % (iid, base))


if __name__ == "__main__":
    main()
