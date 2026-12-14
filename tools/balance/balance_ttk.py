#!/usr/bin/env python3
"""Static TTK / burst calculator (v0.8.2 class pass). Mirrors Skills.power_of / Unit.recalc_stats / take_damage on the
JSON data (no engine). For every hero at levels 6/11/15 with the first N core_items (2/4/5):
  b3   = damage of the best 3 s combo (each skill once, zone ticks capped at 3 s, autos fill ~70 % of the rest)
  one  = biggest single-skill cast
  both as % of the target's max hp; targets are class-average dummies with their own core items at the same level.
  ttk  = seconds of sustained combo (skills on cooldown + autos) until the dummy dies.
Ignores item passives, summons, CC downtime and misses. Usage: balance_ttk.py [--md] [--hero id]"""
import json, glob, sys, os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
D = os.path.join(ROOT, "assets", "data")
heroes = []
for f in sorted(glob.glob(D + "/hero_roster*.json")):
    heroes += json.load(open(f))
items = {i["id"]: i for i in json.load(open(D + "/item_catalog.json"))}
bal = json.load(open(D + "/match_balance.json"))["hero"]
SPL, ULTPL = bal["skill_per_level"], bal["ult_per_level"]
PER = bal["stat_per_level"]
NITEMS = {6: 2, 11: 4, 15: 5}
SKLV = {6: (2, 2, 1, 1), 11: (3, 3, 3, 2), 15: (4, 4, 4, 3)}  # q,w,e average level, ult level


def cls_of(h):
    return h["role"].split("/")[0]


def klass(h):
    r = cls_of(h)
    return {"法师": "mage", "刺客": "assassin", "射手": "marksman", "远程射手": "marksman", "战士": "fighter", "坦克": "tank",
            "控制": "control", "治疗": "support", "守灯": "support"}.get(r, r)


def bonus(h, n):
    b = {}
    for iid in h.get("core_items", [])[:n]:
        for k, v in items[iid].items():
            if isinstance(v, (int, float)) and k not in ("cost", "tier"):
                b[k] = b.get(k, 0) + v
    return b


def stats(h, lv):
    b = bonus(h, NITEMS[lv])
    m = 1 + PER * (lv - 1)
    return dict(hp=h["hp"] * m + b.get("hp", 0), atk=h["atk"] * m + b.get("atk", 0), armor=h["armor"] + lv * 1.5 + b.get("armor", 0),
                mr=h.get("mr", 12) + lv * 1.2 + b.get("mr", 0), b=b, m=m)


def power(h, s, dt, slv):
    gear = 1 + s["b"].get("skill_dmg", 0)
    if dt == "phys":
        gear = 1 + 0.5 * s["b"].get("atk", 0) / max(h["atk"], 30.0)
    return s["m"] * gear * (1 + (slv - 1) * 0)  # per-level scale applied by caller


def fx_dmg(fx, s, tgt_maxhp):
    """raw (pre-power) damage of one fx block, recursing into nested fx (brand / banish / next_attack / land)."""
    if not isinstance(fx, dict):
        return (0.0, 0.0)
    d = fx.get("damage", 0.0) + fx.get("hp_ratio", 0.0) * min(tgt_maxhp, 2000)
    r = fx.get("atk_ratio", 0.0) * s["atk"]   # v0.8.2: only the skill-level scale applies to this part
    if "vs_marked" in fx:
        d *= fx["vs_marked"]
        r *= fx["vs_marked"]
    for k in ("brand", "banish", "next_attack"):
        if k in fx and isinstance(fx[k], dict):
            sub = fx[k]
            ch = sub.get("charges", 1) if k == "brand" else sub.get("n", 1)
            a, b = fx_dmg(sub.get("fx", {}), s, tgt_maxhp)
            d += ch * a
            r += ch * b
    return (d, r)


def add(t, v, m=1.0):
    return (t[0] + v[0] * m, t[1] + v[1] * m)


def skill_raw(sk, s, tgt_maxhp, win=3.0):
    tot = (0.0, 0.0)
    fx = sk.get("fx")
    cnt = 1
    pr = sk.get("proj", {})
    if isinstance(pr, dict):
        cnt = pr.get("count", 1)
    if fx:
        tot = add(tot, fx_dmg(fx, s, tgt_maxhp), cnt)
    sf = sk.get("self_fx", {})
    if isinstance(sf, dict) and "next_attack" in sf:
        tot = add(tot, fx_dmg(sf["next_attack"].get("fx", {}), s, tgt_maxhp))
    z = sk.get("zone")
    if z and "fx" in z:
        ticks = min(z.get("duration", 1), win) / max(z.get("tick", 0.5), 0.05)
        tot = add(tot, fx_dmg(z["fx"], s, tgt_maxhp), ticks * (0.5 if z.get("trap") else 0.8))
    dsh = sk.get("dash", {})
    if isinstance(dsh, dict) and "land" in dsh:
        tot = add(tot, fx_dmg(dsh["land"].get("fx", {}), s, tgt_maxhp))
    return tot


def one_hit(h, s, sk, idx, lv, tgt):
    dt = sk.get("dmg_type", h.get("dmg_type", "magic"))
    for part in [sk.get("fx", {})]:
        if isinstance(part, dict) and part.get("dmg_type"):
            dt = part["dmg_type"]
    q, w, e, u = SKLV[lv]
    slv = u if idx == 3 else (q, w, e)[idx]
    per = float(sk.get("scale", {}).get("per_level", ULTPL if idx == 3 else SPL))
    sc = 1 + per * (slv - 1)
    pw = s["m"] * (1 + 0.5 * s["b"].get("atk", 0) / max(h["atk"], 30.0) if dt == "phys" else 1 + s["b"].get("skill_dmg", 0)) * sc
    fl, ra = skill_raw(sk, s, tgt["hp"])
    raw = fl * pw + ra * sc
    pen = s["b"].get("armor_pen", 0) if dt == "phys" else s["b"].get("magic_pen", 0)
    res = (tgt["armor"] if dt == "phys" else tgt["mr"]) * (1 - min(pen, 0.8))
    return raw * 100.0 / (100.0 + res)


def auto(h, s, tgt):
    dt = h.get("dmg_type", "magic")
    pen = s["b"].get("armor_pen", 0) if dt == "phys" else s["b"].get("magic_pen", 0)
    res = (tgt["armor"] if dt == "phys" else tgt["mr"]) * (1 - pen)
    rate = (1 + s["b"].get("atk_speed", 0)) / h["atk_cd"]
    return s["atk"] * 100 / (100 + res) * rate


def cdmul(s):
    return 1 - min(s["b"].get("cdr", 0), bal["cdr_cap"])


def evaluate(h, lv, tgt):
    s = stats(h, lv)
    hits = [one_hit(h, s, sk, i, lv, tgt) for i, sk in enumerate(h["skills"])]
    b3 = sum(hits) + auto(h, s, tgt) * 3.0 * 0.5
    one = max(hits)

    def dmg_at(T):
        t = 0.0
        for i, sk in enumerate(h["skills"]):
            cd = sk["cd"] * cdmul(s)
            t += hits[i] * (1 + int(T / cd))
        return t + auto(h, s, tgt) * T * 0.7
    ttk = 99.0
    T = 0.25
    while T < 40:
        if dmg_at(T) >= tgt["hp"]:
            ttk = T
            break
        T += 0.25
    return b3, one, ttk, dmg_at(10.0) / 10.0


def build_targets(lv):
    out = {}
    groups = {"squishy": ("mage", "marksman", "support", "control"), "fighter": ("fighter", "assassin"), "tank": ("tank",)}
    for name, cl in groups.items():
        hs = [h for h in heroes if klass(h) in cl]
        ss = [stats(h, lv) for h in hs]
        out[name] = {k: sum(x[k] for x in ss) / len(ss) for k in ("hp", "armor", "mr")}
    return out


def main():
    only = sys.argv[sys.argv.index("--hero") + 1] if "--hero" in sys.argv else None
    order = ["assassin", "mage", "marksman", "fighter", "tank", "control", "support"]
    agg = {}
    for lv in (6, 11, 15):
        T = build_targets(lv)
        print("\n== level %d (%d items)  dummies: %s" % (lv, NITEMS[lv], {k: "%d hp/%d ar/%d mr" % (v["hp"], v["armor"], v["mr"]) for k, v in T.items()}))
        print("%-9s %-8s | burst3 %%hp squishy/fighter/tank | one-skill%%sq | ttk s sq/fi/tk | hp" % ("class", "hero"))
        for c in order:
            for h in [x for x in heroes if klass(x) == c]:
                if only and h["id"] != only:
                    continue
                r = {n: evaluate(h, lv, T[n]) for n in T}
                s = stats(h, lv)
                print("%-9s %-8s | %4.0f%% %4.0f%% %4.0f%%        | %4.0f%%        | %4.1f %4.1f %4.1f | %d" % (
                    c, h["id"], 100 * r["squishy"][0] / T["squishy"]["hp"], 100 * r["fighter"][0] / T["fighter"]["hp"],
                    100 * r["tank"][0] / T["tank"]["hp"], 100 * r["squishy"][1] / T["squishy"]["hp"], r["squishy"][2], r["fighter"][2], r["tank"][2], s["hp"]))
                a = agg.setdefault((c, lv), [])
                a.append((100 * r["squishy"][0] / T["squishy"]["hp"], 100 * r["squishy"][1] / T["squishy"]["hp"], r["squishy"][2], r["tank"][2], 100 * r["tank"][0] / T["tank"]["hp"], r["tank"][3], r["fighter"][3]))
    print("\n== class means: burst3%sq, max-one-skill%sq, ttk-squishy s, ttk-tank s, burst3%tank, dps/10s vs tank, dps vs fighter")
    for lv in (6, 11, 15):
        for c in order:
            a = agg.get((c, lv))
            if a:
                n = len(a)
                print("L%-2d %-9s %5.0f%% %5.0f%% %5.1f %5.1f %5.0f%% %6.0f %6.0f" % (lv, c, *[sum(x[i] for x in a) / n for i in range(7)]))


main()
