#!/usr/bin/env python3
"""Exports and packs PixelFX effects (MIT, https://github.com/patch-gg/pixelfx) for Godot.

Usage: PIXELFX_DIR=/path/to/pixelfx python3 tools/asset-pipeline/pack_pixelfx.py [effect_key ...]
Reads tools/asset-pipeline/pixelfx_manifest.json, renders each effect to a transparent sprite sheet with
`node tools/render.mjs <id> --sheet` (optionally recoloured with a hero palette), keeps at most
`max_frames` evenly spaced frames, crops every frame to the shared bounding box and writes
assets/vfx/fx_<key>.png plus assets/data/vfx_pixel.json (sheet layout, pivot, fps, world width).
"""
import json, math, os, subprocess, sys, tempfile
from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
PFX = os.environ.get("PIXELFX_DIR", "/tmp/pixelfx")
FPS = 30


def main():
    man = json.load(open(os.path.join(ROOT, "tools/asset-pipeline/pixelfx_manifest.json")))
    only = set(sys.argv[1:])
    meta_path = os.path.join(ROOT, "assets/data/vfx_pixel.json")
    meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    os.makedirs(os.path.join(ROOT, "assets/vfx"), exist_ok=True)
    tmp = tempfile.mkdtemp()
    for key, e in man["effects"].items():
        if only and key not in only:
            continue
        args = ["node", "tools/render.mjs", e["id"], "--sheet", "--out", tmp]
        if e.get("palette"):
            args += ["--opts", json.dumps({"palette": man["palettes"][e["palette"]]})]
        r = subprocess.run(args, cwd=PFX, capture_output=True, text=True)
        name = e["id"].split("/")[1]
        pj = os.path.join(tmp, e["id"], name + ".json")
        if r.returncode != 0 or not os.path.exists(pj):
            print("FAILED", key, r.stderr[-300:])
            continue
        j = json.load(open(pj))
        img = Image.open(os.path.join(tmp, e["id"], name + ".png")).convert("RGBA")
        frames = j["frames"]
        n = len(frames)
        keep = list(range(n))
        if n > e["max_frames"]:
            m = e["max_frames"]
            keep = [round(i * (n - 1) / (m - 1)) for i in range(m)]
        crops = []
        for i in keep:
            f = frames[i]["frame"]
            crops.append(img.crop((f["x"], f["y"], f["x"] + f["w"], f["y"] + f["h"])))
        fw, fh = crops[0].size
        l, t, rr, b = fw, fh, 0, 0
        for c in crops:
            bb = c.getbbox()
            if bb:
                l, t, rr, b = min(l, bb[0]), min(t, bb[1]), max(rr, bb[2]), max(b, bb[3])
        crops = [c.crop((l, t, rr, b)) for c in crops]
        w, h = rr - l, b - t
        cols = math.ceil(math.sqrt(len(crops) * h / w)) if w and h else 1
        cols = max(1, min(cols, len(crops)))
        rows = math.ceil(len(crops) / cols)
        sheet = Image.new("RGBA", (cols * w, rows * h), (0, 0, 0, 0))
        for i, c in enumerate(crops):
            sheet.paste(c, ((i % cols) * w, (i // cols) * h))
        sheet.save(os.path.join(ROOT, "assets/vfx", f"fx_{key}.png"), optimize=True)
        pv = j["meta"]["pixelfx"]["pivot"]
        looped = j["meta"]["pixelfx"].get("loop", False)
        meta[key] = {"frames": len(crops), "cols": cols, "w": w, "h": h, "pivot": [pv[0] - l, pv[1] - t], "fps": FPS, "world_width": e["world_width"], "loop": looped}
        print("ok", key, len(crops), "frames", w, "x", h)
    json.dump(meta, open(meta_path, "w"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
