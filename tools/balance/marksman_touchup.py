#!/usr/bin/env python3
"""v0.9.2 marksman touch-up: in-place +5% skill damage / atk_ratio, attack unchanged (not re-runnable; edit once)."""
import json, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
IDS = {"harold", "jasper", "lucan", "tindalos"}
DM, RM, ATK = 1.05, 1.05, 1.0
def walk(o, log):
    if isinstance(o, dict):
        for k, v in list(o.items()):
            if k == "damage" and isinstance(v, (int, float)) and not isinstance(v, bool):
                nv = round(v * DM) if v * DM >= 10 else round(v * DM, 1); log.append(("dmg", v, nv)); o[k] = nv
            elif k == "atk_ratio" and isinstance(v, (int, float)):
                nv = round(v * RM, 2); log.append(("ratio", v, nv)); o[k] = nv
            else: walk(v, log)
    elif isinstance(o, list):
        for v in o: walk(v, log)
for f in sys.argv[1:]:
    p = os.path.join(ROOT, "assets/data", f); d = json.load(open(p)); ch = False
    for h in d:
        if h["id"] in IDS:
            ch = True; h["atk"] = round(h["atk"] * ATK)
            for s in h["skills"]:
                log = []; walk(s, log)
                for kind, old, new in log:
                    if old == new: continue
                    a, b = (("%d点" % old, "%d点" % new) if kind == "dmg" else ("%d%%攻击力" % round(old*100), "%d%%攻击力" % round(new*100)))
                    s["desc"] = s["desc"].replace(a, b, 1)
    if ch: open(p, "w").write(json.dumps(d, indent=1, ensure_ascii=False))
