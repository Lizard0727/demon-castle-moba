#!/usr/bin/env python3
"""Write version.json for the `downloads` branch from assets/data/version.json + a notes file.

  python3 tools/make_version_json.py --notes notes.txt [--out version.json] [--force]
         [--windows MoWangCheng-windows.zip --macos MoWangCheng-macos.zip
          --linux MoWangCheng-linux.zip --android MoWangCheng-android.apk]
         [--mails mails.json] [--history history.json] [--dist DIR]

--mails: optional JSON file with a "mails" array (or a bare array) that is copied into the manifest; the game merges
it into the player's 信箱 at launch (docs/mailbox.md; tools/examples/mails.example.json). The mails are validated here
with the same rules the game enforces (reward whitelist and caps of assets/data/mail_config.json "remote").

--history: optional JSON file, an array (or {"history": [...]}) of {"version", "build", "notes"} of older releases, newest first
(max 8 kept); shown in the game's 更新 screen. --dist: folder that holds the built zips / apk; when a file of --windows etc.
exists there its "sizes" (bytes) and "sha256" are written so the game verifies the download. Both are optional.

Copy the output to the root of the `downloads` branch next to the zips / apk. File values may be
names (relative to assets/data/update_config.json "download_base") or full URLs.
See docs/updates.md and tools/examples/version.example.json."""
import argparse, json, os, re, sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ap = argparse.ArgumentParser()
ap.add_argument("--notes", required=True, help="UTF-8 text file with the Chinese changelog")
ap.add_argument("--out", default="version.json")
ap.add_argument("--force", action="store_true", help="make the update mandatory (no 稍后 / 跳过)")
ap.add_argument("--mails", help="JSON file with the remote mails (array, or {\"mails\": [...]}), see docs/mailbox.md")
ap.add_argument("--history", help="JSON file with older versions' notes (array or {\"history\": [...]})")
ap.add_argument("--dist", help="folder with the built files, to write sizes + sha256")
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
if a.history:
    hist = json.load(open(a.history, encoding="utf-8"))
    if isinstance(hist, dict):
        hist = hist.get("history")
    if not isinstance(hist, list):
        sys.exit("--history: expected an array of {version, build, notes}")
    clean = []
    for i, e in enumerate(hist):
        if not isinstance(e, dict) or not str(e.get("version", "")).strip():
            sys.exit("--history: entry #%d needs a version" % i)
        clean.append({"version": str(e["version"]), "build": int(e.get("build", 0)), "notes": str(e.get("notes", "")).strip()})
    out["history"] = clean[:8]
if a.dist:
    import hashlib
    sizes, hashes = {}, {}
    for k in ("windows", "macos", "linux", "android"):
        fp = os.path.join(a.dist, os.path.basename(getattr(a, k)))
        if os.path.isfile(fp):
            sizes[k] = os.path.getsize(fp)
            hashes[k] = hashlib.sha256(open(fp, "rb").read()).hexdigest()
    if sizes:
        out["sizes"], out["sha256"] = sizes, hashes
if a.mails:
    mails = json.load(open(a.mails, encoding="utf-8"))
    if isinstance(mails, dict):
        mails = mails.get("mails")
    if not isinstance(mails, list):
        sys.exit("--mails: expected an array of mails")
    cfg = json.load(open(os.path.join(root, "assets", "data", "mail_config.json"), encoding="utf-8")).get("remote", {})
    allowed = cfg.get("allowed_rewards", {})
    seen = set()
    for i, m in enumerate(mails):
        if not isinstance(m, dict):
            sys.exit("--mails: mail #%d is not an object" % i)
        mid = str(m.get("id", ""))
        if not re.fullmatch(r"[A-Za-z0-9_.:\-]{1,64}", mid):
            sys.exit("--mails: mail #%d has a bad id %r (letters, digits, _ . : - ; max 64)" % (i, mid))
        if mid in seen:
            sys.exit("--mails: duplicate id " + mid)
        seen.add(mid)
        if not str(m.get("title", "")).strip():
            sys.exit("--mails: %s has no title" % mid)
        rw = m.get("rewards", [])
        if not isinstance(rw, list):
            sys.exit("--mails: %s rewards must be an array" % mid)
        if len(rw) > int(cfg.get("max_attachments", 3)):
            print("warning: %s has %d attachments, the game keeps the first %d" % (mid, len(rw), int(cfg.get("max_attachments", 3))))
        for r in rw:
            rule = allowed.get(r.get("type", "") if isinstance(r, dict) else "", {})
            if not rule.get("enabled", False):
                sys.exit("--mails: %s uses reward type %r which is not allowed for remote mails (mail_config.json remote.allowed_rewards)" % (mid, r.get("type") if isinstance(r, dict) else r))
    out["mails"] = mails
with open(a.out, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
    f.write("\n")
print("wrote", a.out, "version", out["version"], "build", out["build"], ("+ %d mails" % len(out["mails"])) if "mails" in out else "")
