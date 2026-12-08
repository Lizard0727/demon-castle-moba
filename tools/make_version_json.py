#!/usr/bin/env python3
"""Write version.json for the `downloads` branch from assets/data/version.json + a notes file.

  python3 tools/make_version_json.py --notes notes.txt [--out version.json] [--force]
         [--windows MoWangCheng-windows.zip --macos MoWangCheng-macos.zip
          --linux MoWangCheng-linux.zip --android MoWangCheng-android.apk]

Copy the output to the root of the `downloads` branch next to the zips / apk. File values may be
names (relative to assets/data/update_config.json "download_base") or full URLs.
See docs/updates.md and tools/examples/version.example.json."""
import argparse, json, os, sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ap = argparse.ArgumentParser()
ap.add_argument("--notes", required=True, help="UTF-8 text file with the Chinese changelog")
ap.add_argument("--out", default="version.json")
ap.add_argument("--force", action="store_true", help="make the update mandatory (no 稍后 / 跳过)")
ap.add_argument("--version-file", default=os.path.join(root, "assets", "data", "version.json"))
for k, v in (("windows", "MoWangCheng-windows.zip"), ("macos", "MoWangCheng-macos.zip"),
             ("linux", "MoWangCheng-linux.zip"), ("android", "MoWangCheng-android.apk")):
    ap.add_argument("--" + k, default=v)
a = ap.parse_args()
v = json.load(open(a.version_file, encoding="utf-8"))
if not isinstance(v.get("build"), int):
    sys.exit("assets/data/version.json needs an integer build")
notes = open(a.notes, encoding="utf-8").read().strip()
out = {"version": v["version"], "build": v["build"], "notes": notes, "force": a.force,
       "files": {k: getattr(a, k) for k in ("windows", "macos", "linux", "android")}}
with open(a.out, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
    f.write("\n")
print("wrote", a.out, "version", out["version"], "build", out["build"])
