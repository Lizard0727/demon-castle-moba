#!/usr/bin/env python3
"""Compare a directory of new screenshots with the baselines in tests/baselines/ (numpy + Pillow).

    python3 tools/shot_diff.py build/shots                      # compare against tests/baselines
    python3 tools/shot_diff.py build/shots --baselines other/ --out build/shot-diff --max-diff-ratio 0.005

For every baseline *.png the same file name must exist in the new directory. A pixel "differs" when its largest
per-channel difference exceeds `pixel_threshold` (0..255, default 8: ignores anti-aliasing / dithering noise). The image
fails when the fraction of differing pixels exceeds `max_diff_ratio` (default 0.002 = 0.2 %). Masked rectangles
(clocks, random tips, anything legitimately changing) are ignored on both images.

Optional JSON config (default tests/baselines/shot_diff.json, or --config):
    {
      "defaults": {"pixel_threshold": 8, "max_diff_ratio": 0.002},
      "images": {
        "hud_classic.png": {"max_diff_ratio": 0.01, "masks": [[x, y, w, h], [x, y, w, h]]},
        "*": {"masks": []}                      # applied to every image (merged with the per-image masks)
      }
    }

Outputs in --out (default build/shot-diff): <name>.diff.png (baseline | new | difference, differing pixels in red over
a dimmed copy of the new image, masks outlined in blue), report.json, report.md, junit.xml.
Exit code: 0 all within tolerance, 1 at least one image failed or is missing, 2 usage error (no baselines, bad config).
New screenshots without a baseline are listed but do not fail (add them with tools/capture_baselines.sh --update).
"""
import argparse
import json
import os
import sys
import xml.etree.ElementTree as ET

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load_rgb(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.int16)


def mask_array(shape, rects):
    m = np.zeros(shape[:2], dtype=bool)
    for x, y, w, h in rects:
        m[max(0, int(y)):max(0, int(y + h)), max(0, int(x)):max(0, int(x + w))] = True
    return m


def compare(base_path, new_path, pixel_threshold, max_ratio, rects):
    """Return (metrics dict, difference mask or None)."""
    a = load_rgb(base_path)
    b = load_rgb(new_path)
    if a.shape != b.shape:
        return dict(status="FAIL", reason="size differs: baseline %dx%d, new %dx%d" % (a.shape[1], a.shape[0], b.shape[1], b.shape[0]),
                    diff_ratio=1.0, mean_abs_diff=None, max_diff=None, pixels=int(a.shape[0] * a.shape[1])), None
    ignore = mask_array(a.shape, rects)
    d = np.abs(a - b).max(axis=2)
    d[ignore] = 0
    counted = int(a.shape[0] * a.shape[1] - ignore.sum())
    differing = d > pixel_threshold
    ratio = float(differing.sum()) / max(counted, 1)
    m = dict(diff_ratio=ratio, differing_pixels=int(differing.sum()), mean_abs_diff=float(d.sum()) / max(counted, 1),
             max_diff=int(d.max()), pixels=counted, masked_pixels=int(ignore.sum()), max_diff_ratio=max_ratio,
             pixel_threshold=pixel_threshold)
    m["status"] = "FAIL" if ratio > max_ratio else "PASS"
    m["reason"] = "%.4f %% of pixels differ (limit %.4f %%)" % (ratio * 100, max_ratio * 100)
    return m, differing


def write_diff_image(base_path, new_path, differing, rects, out_path):
    base = Image.open(base_path).convert("RGB")
    new = Image.open(new_path).convert("RGB")
    w, h = base.size
    panel = Image.new("RGB", (w * 3, h))
    panel.paste(base, (0, 0))
    panel.paste(new, (w, 0))
    if differing is not None and new.size == base.size:
        dim = (np.asarray(new, dtype=np.float32) * 0.35).astype(np.uint8)
        dim[differing] = (255, 0, 0)
        dimg = Image.fromarray(dim)
    else:
        dimg = Image.new("RGB", (w, h), (255, 0, 0))
    dr = ImageDraw.Draw(dimg)
    for x, y, rw, rh in rects:
        dr.rectangle([x, y, x + rw, y + rh], outline=(60, 120, 255), width=2)
    panel.paste(dimg, (w * 2, 0))
    panel.save(out_path)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("new_dir", help="directory with the new screenshots (same file names as the baselines)")
    ap.add_argument("--baselines", default=os.path.join(ROOT, "tests", "baselines"))
    ap.add_argument("--config", default=None, help="JSON with per-image tolerance / masks (default <baselines>/shot_diff.json)")
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "shot-diff"))
    ap.add_argument("--pixel-threshold", type=int, default=None, help="per-channel difference (0..255) that counts as different (default 8)")
    ap.add_argument("--max-diff-ratio", type=float, default=None, help="fraction of differing pixels allowed per image (default 0.002)")
    ap.add_argument("--all-diffs", action="store_true", help="write a .diff.png also for passing images")
    a = ap.parse_args()

    if not os.path.isdir(a.baselines):
        print("no baseline directory: %s (create it with tools/capture_baselines.sh --update)" % a.baselines, file=sys.stderr)
        return 2
    names = sorted(f for f in os.listdir(a.baselines) if f.lower().endswith(".png"))
    if not names:
        print("no baseline PNGs in %s" % a.baselines, file=sys.stderr)
        return 2
    cfg = {}
    cfg_path = a.config or os.path.join(a.baselines, "shot_diff.json")
    if os.path.isfile(cfg_path):
        try:
            cfg = json.load(open(cfg_path, encoding="utf-8"))
        except ValueError as e:
            print("bad JSON in %s: %s" % (cfg_path, e), file=sys.stderr)
            return 2
    elif a.config:
        print("config not found: %s" % a.config, file=sys.stderr)
        return 2
    defaults = dict(pixel_threshold=8, max_diff_ratio=0.002)
    defaults.update(cfg.get("defaults", {}))
    if a.pixel_threshold is not None:
        defaults["pixel_threshold"] = a.pixel_threshold
    if a.max_diff_ratio is not None:
        defaults["max_diff_ratio"] = a.max_diff_ratio
    images = cfg.get("images", {})

    os.makedirs(a.out, exist_ok=True)
    results = []
    for n in names:
        per = dict(images.get(n, {}))
        rects = list(images.get("*", {}).get("masks", [])) + list(per.get("masks", []))
        thr = per.get("pixel_threshold", defaults["pixel_threshold"])
        ratio = per.get("max_diff_ratio", defaults["max_diff_ratio"])
        base_p = os.path.join(a.baselines, n)
        new_p = os.path.join(a.new_dir, n)
        if not os.path.isfile(new_p):
            r = dict(status="FAIL", reason="missing in %s" % a.new_dir, diff_ratio=None, mean_abs_diff=None, max_diff=None)
            differing = None
        else:
            r, differing = compare(base_p, new_p, thr, ratio, rects)
            if r["status"] == "FAIL" or a.all_diffs:
                write_diff_image(base_p, new_p, differing, rects, os.path.join(a.out, n[:-4] + ".diff.png"))
                r["diff_image"] = os.path.relpath(os.path.join(a.out, n[:-4] + ".diff.png"), ROOT)
        r["name"] = n
        results.append(r)
    extra = sorted(f for f in os.listdir(a.new_dir) if f.lower().endswith(".png") and f not in names) if os.path.isdir(a.new_dir) else []

    failed = [r for r in results if r["status"] == "FAIL"]
    lines = ["| image | status | differing px | mean abs diff | max diff | note |", "|---|---|---|---|---|---|"]
    for r in results:
        lines.append("| %s | %s | %s | %s | %s | %s |" % (
            r["name"], r["status"], "-" if r.get("diff_ratio") is None else "%.4f %%" % (r["diff_ratio"] * 100),
            "-" if r.get("mean_abs_diff") is None else "%.3f" % r["mean_abs_diff"], r.get("max_diff", "-"), r.get("reason", "")))
    if extra:
        lines.append("\nNew screenshots without a baseline (not compared): " + ", ".join(extra))
    report = "\n".join(lines)
    print(report)
    print("\n%d image(s), %d failed" % (len(results), len(failed)))
    open(os.path.join(a.out, "report.md"), "w", encoding="utf-8").write("# Screenshot diff\n\n" + report + "\n")
    json.dump(dict(results=results, extra=extra, defaults=defaults), open(os.path.join(a.out, "report.json"), "w"), indent=1)

    suite = ET.Element("testsuite", name="screenshot-regression", tests=str(len(results)), failures=str(len(failed)))
    for r in results:
        tc = ET.SubElement(suite, "testcase", classname="screenshots", name=r["name"])
        if r["status"] == "FAIL":
            ET.SubElement(tc, "failure", message=r.get("reason", "")).text = r.get("diff_image", "")
    ET.ElementTree(suite).write(os.path.join(a.out, "junit.xml"), encoding="utf-8", xml_declaration=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
