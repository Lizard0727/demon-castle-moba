#!/usr/bin/env python3
"""v0.8.2 class pass: rescales hero hp/armor/mr/atk and skill damage / atk_ratio from the git baseline (the commit before the
pass, BASE) so the script is re-runnable while tuning. Usage: python3 tools/balance/apply_class_pass.py"""
import json, os, re, subprocess, copy
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASE = "a62c0aa"
FILES = ["hero_roster.json", "hero_roster_ext_a.json", "hero_roster_ext_b.json", "hero_roster_ext_c.json", "hero_roster_ext_d.json"]
# id: dict(dmg=x, ratio=x, hp=abs or xN, armor=+n, mr=+n, atk=xN, exec=mult-of-bonus, cull=x, cd=xN)
P = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "class_pass.json")))


def scale_walk(o, dm, rm, ex, cullto, log):
    if isinstance(o, dict):
        for k, v in list(o.items()):
            if k == "damage" and isinstance(v, (int, float)) and not isinstance(v, bool):
                nv = round(v * dm) if v * dm >= 10 else round(v * dm, 1)
                log.append(("dmg", v, nv))
                o[k] = nv
            elif k == "atk_ratio" and isinstance(v, (int, float)):
                nv = round(v * rm, 2)
                log.append(("ratio", v, nv))
                o[k] = nv
            elif k == "execute" and isinstance(v, dict) and "mult" in v:
                v["mult"] = round(1 + (v["mult"] - 1) * ex, 2)
            elif k == "cull" and cullto is not None:
                o[k] = cullto
            else:
                scale_walk(v, dm, rm, ex, cullto, log)
    elif isinstance(o, list):
        for v in o:
            scale_walk(v, dm, rm, ex, cullto, log)


def patch_desc(desc, log):
    for kind, old, new in log:
        if old == new:
            continue
        if kind == "dmg":
            a, b = ("%d点" % old, "%d点" % new)
        else:
            a, b = ("%d%%攻击力" % round(old * 100), "%d%%攻击力" % round(new * 100))
        desc = desc.replace(a, b, 1)
    return desc


for f in FILES:
    path = os.path.join(ROOT, "assets/data", f)
    base = json.loads(subprocess.check_output(["git", "show", "%s:assets/data/%s" % (BASE, f)], cwd=ROOT))
    cur = {x["id"]: x for x in json.load(open(path))}
    for h in base:
        h["passive"] = cur[h["id"]]["passive"]   # passives (and their hud blocks) belong to other workers; keep the current ones
        c = P.get(h["id"])
        if not c:
            continue
        h["hp"] = round(h["hp"] * c.get("hp", 1.0))
        h["armor"] = h["armor"] + c.get("armor", 0)
        if "mr" in h or c.get("mr"):
            h["mr"] = h.get("mr", 12) + c.get("mr", 0)
        h["atk"] = round(h["atk"] * c.get("atk", 1.0))
        if "atkcd" in c:
            h["atk_cd"] = round(h["atk_cd"] * c["atkcd"], 2)
        if "core" in c:
            h["core_items"] = c["core"]
        for s in h["skills"]:
            log = []
            scale_walk(s, c.get("dmg", 1.0), c.get("ratio", c.get("dmg", 1.0)), c.get("exec", 1.0), c.get("cull"), log)
            s["desc"] = patch_desc(s["desc"], log)
            if "cd" in c:
                s["cd"] = round(s["cd"] * c["cd"], 1)
    open(path, "w").write(json.dumps(base, indent=1, ensure_ascii=False))
