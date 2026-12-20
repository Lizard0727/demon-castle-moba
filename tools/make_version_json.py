#!/usr/bin/env python3
"""Write version.json for the `downloads` branch from assets/data/version.json + a notes file.

  python3 tools/make_version_json.py --notes notes.txt [--out version.json] [--force]
         [--platforms windows,linux] [--release-base URL]
         [--windows MoWangCheng-windows.zip --macos MoWangCheng-macos.zip
          --linux MoWangCheng-linux.zip --android MoWangCheng-android.apk]
         [--windows-url URL --macos-url URL --linux-url URL --android-url URL]
         [--mails mails.json] [--events events.json] [--history history.json] [--dist DIR]

--platforms: the platforms that were really packaged for this release (comma separated: windows, macos, linux, android).
Only these go into "files"; the game does not offer an update on a platform that is missing (its 更新 screen says
「此平台暂未提供新版」), so players there are not sent an old package. Default: the platforms whose file is in --dist; without
--dist all four (with a warning).

--release-base: URL prefix of a GitHub Release's attachments, e.g.
https://github.com/Lizard0727/demon-castle-moba/releases/download/v0.12.3/ . Every listed platform's file is then written
as a full URL (prefix + file name), so the packages can live in the Release (2 GiB per file) instead of the downloads
branch (100 MiB per file). --windows-url etc. give one platform's full URL instead. A full URL in "files" is used as it
is by every game build since the updater was added; names without http(s) are still joined to download_base.

--mails: optional JSON file with a "mails" array (or a bare array) that is copied into the manifest; the game merges
it into the player's 信箱 at launch (docs/mailbox.md; tools/examples/mails.example.json). The mails are validated here
with the same rules the game enforces (reward whitelist and caps of assets/data/mail_config.json "remote").

--events: optional JSON file with an "events" array (or a bare array) copied into the manifest; the game stores the valid ones
and shows them in the 活动 hub (docs/events.md, tools/examples/events.example.json). Validated here with the caps of
assets/data/events.json "caps" (currency rewards only: gold / essence / xp / one hero_coupon).

--history: optional JSON file JSON file, an array (or {"history": [...]}) of {"version", "build", "notes"} of older releases, newest first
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
ap.add_argument("--events", help="JSON file with remote events (array, or {\"events\": [...]}), see docs/events.md")
ap.add_argument("--history", help="JSON file with older versions' notes (array or {\"history\": [...]})")
ap.add_argument("--dist", help="folder with the built files, to write sizes + sha256")
ap.add_argument("--version-file", default=os.path.join(root, "assets", "data", "version.json"))
PLATFORMS = ("windows", "macos", "linux", "android")
for k, v in (("windows", "MoWangCheng-windows.zip"), ("macos", "MoWangCheng-macos.zip"),
             ("linux", "MoWangCheng-linux.zip"), ("android", "MoWangCheng-android.apk")):
    ap.add_argument("--" + k, default=v)
    ap.add_argument("--" + k + "-url", dest=k + "_url", help="full download URL of the %s package (e.g. a Release attachment)" % k)
ap.add_argument("--platforms", help="comma separated platforms packaged in this release (windows,macos,linux,android)")
ap.add_argument("--release-base", help="URL prefix of the GitHub Release attachments; files become full URLs")
a = ap.parse_args()


def _is_url(x):
    return str(x).startswith("http://") or str(x).startswith("https://")


if a.platforms is not None:
    plats = [p.strip().lower() for p in a.platforms.split(",") if p.strip()]
    bad = [p for p in plats if p not in PLATFORMS]
    if bad:
        sys.exit("--platforms: unknown platform(s) %s (use %s)" % (", ".join(bad), ", ".join(PLATFORMS)))
    if not plats:
        sys.exit("--platforms: list at least one platform")
elif a.dist:
    plats = [k for k in PLATFORMS if os.path.isfile(os.path.join(a.dist, os.path.basename(getattr(a, k))))]
    if not plats:
        sys.exit("--dist %s holds none of the package files; pass --platforms" % a.dist)
    print("platforms (found in --dist): " + ", ".join(plats))
else:
    plats = list(PLATFORMS)
    print("warning: no --platforms and no --dist: listing all four platforms. Pass --platforms with only the ones you packaged.")
if a.release_base and not _is_url(a.release_base):
    sys.exit("--release-base must be a full http(s) URL")
files = {}
for k in PLATFORMS:
    if k not in plats:
        continue
    url = getattr(a, k + "_url")
    if url:
        if not _is_url(url):
            sys.exit("--%s-url must be a full http(s) URL" % k)
        files[k] = url
    elif a.release_base and not _is_url(getattr(a, k)):
        files[k] = a.release_base.rstrip("/") + "/" + os.path.basename(getattr(a, k))
    else:
        files[k] = getattr(a, k)
    if a.dist and not os.path.isfile(os.path.join(a.dist, os.path.basename(files[k].split("?")[0]))):
        sys.exit("--platforms lists %s but %s is not in --dist %s" % (k, os.path.basename(files[k]), a.dist))
v = json.load(open(a.version_file, encoding="utf-8"))
if not isinstance(v.get("build"), int):
    sys.exit("assets/data/version.json needs an integer build")
notes = open(a.notes, encoding="utf-8").read().strip()
out = {"version": v["version"], "build": v["build"], "notes": notes, "force": a.force, "files": files}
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
    for k in files:
        fp = os.path.join(a.dist, os.path.basename(files[k].split("?")[0]))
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
if a.events:
    evs = json.load(open(a.events, encoding="utf-8"))
    if isinstance(evs, dict):
        evs = evs.get("events")
    if not isinstance(evs, list):
        sys.exit("--events: expected an array of events")
    caps = json.load(open(os.path.join(root, "assets", "data", "events.json"), encoding="utf-8")).get("caps", {})
    if len(evs) > int(caps.get("max_events", 4)):
        print("warning: %d events, the game keeps the first %d" % (len(evs), int(caps.get("max_events", 4))))
    seen = set()
    for i, e in enumerate(evs):
        if not isinstance(e, dict):
            sys.exit("--events: event #%d is not an object" % i)
        eid = str(e.get("id", ""))
        if not re.fullmatch(r"[A-Za-z0-9_.:\-]{1,48}", eid):
            sys.exit("--events: event #%d has a bad id %r" % (i, eid))
        if eid in seen:
            sys.exit("--events: duplicate id " + eid)
        seen.add(eid)
        if e.get("enabled", True) is False:
            continue
        if not str(e.get("title", "")).strip():
            sys.exit("--events: %s has no title" % eid)
        if not (int(e.get("relative_days", 0)) > 0 or (e.get("start") and e.get("end"))):
            sys.exit("--events: %s needs start + end (UTC) or relative_days" % eid)
        rw = e.get("rewards")
        if not isinstance(rw, list) or not rw or len(rw) > int(caps.get("max_days", 14)):
            sys.exit("--events: %s needs 1..%d rewards (one per day)" % (eid, int(caps.get("max_days", 14))))
        total, coupons = 0, 0
        for d, day in enumerate(rw, 1):
            items = day.get("items") if isinstance(day, dict) else None
            if not isinstance(items, list) or not items:
                sys.exit("--events: %s day %d needs items" % (eid, d))
            for it in items:
                ty = it.get("type") if isinstance(it, dict) else None
                if ty == "hero_coupon":
                    coupons += 1
                    if coupons > 1 or int(it.get("pct", 0)) <= 0:
                        sys.exit("--events: %s: at most one hero_coupon with pct > 0" % eid)
                    if int(it["pct"]) > int(caps.get("coupon_pct", 0)):
                        print("warning: %s coupon %d%% is capped to %d%%" % (eid, int(it["pct"]), int(caps.get("coupon_pct", 0))))
                elif ty in ("gold", "essence", "xp"):
                    amt = int(it.get("amount", 0))
                    if amt <= 0:
                        sys.exit("--events: %s day %d bad amount" % (eid, d))
                    if amt > int(caps.get(ty, 0)):
                        print("warning: %s day %d %s %d is capped to %d" % (eid, d, ty, amt, int(caps.get(ty, 0))))
                    if ty == "gold":
                        total += min(amt, int(caps.get("gold", 0)))
                else:
                    sys.exit("--events: %s day %d uses reward type %r (only gold / essence / xp / hero_coupon)" % (eid, d, ty))
        if total > int(caps.get("max_total_gold", 0)):
            sys.exit("--events: %s grants %d gold in total, cap is %d" % (eid, total, int(caps.get("max_total_gold", 0))))
    out["events"] = evs
with open(a.out, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
    f.write("\n")
print("wrote", a.out, "version", out["version"], "build", out["build"], "platforms", ",".join(files), ("+ %d mails" % len(out["mails"])) if "mails" in out else "", ("+ %d events" % len(out["events"])) if "events" in out else "")
