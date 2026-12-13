#!/usr/bin/env python3
"""Gold-efficiency check for assets/data/item_catalog.json (v0.7, docs/balance-v0.7.md).

efficiency = (sum of stat * gold value per stat + passive "value") / cost.
Item stats are flat since v0.7 (not multiplied by hero level), so one stat point is worth less gold than before.
Band per tier: T1 92%-106%, T2 98%-110%, T3 105%-120% - a finished item is slightly better value than the raw sum of
its parts (and never worse than its components' average). Scavenger items additionally report "lane" efficiency
(jungle stats excluded) which must stay low (40%-80%) so jungle gear is weak for laning. Recipe checks: components
exist, are of lower tier, recipe fee (cost - component costs) > 0. Also: unique ids and names, passives carry a
`value`, a `type` the engine knows and a `unique` tooltip text.

Usage: python3 tools/balance/item_efficiency.py [catalog.json] [--md]
Exit code 1 if any outlier is flagged.
"""
import json
import os
import sys

# gold value of one unit of each stat (fractions are per 1.0, i.e. 0.01 = 1%)
VALUE = {
    "hp": 1.0, "atk": 15, "armor": 15, "mr": 15,
    "skill_dmg": 3000, "atk_speed": 1700, "cdr": 4000, "lifesteal": 4500, "spell_vamp": 3600,
    "hp_regen": 45, "sanity_regen": 200, "sanity_max": 8, "speed": 600,
    "armor_pen": 3000, "magic_pen": 3000, "heal_power": 1100, "tenacity": 1000, "thorns": 800,
    "jungle_dmg": 600, "camp_gold": 800,
}
PASSIVE_TYPES = ("on_hit", "on_spell", "low_hp", "on_cc", "on_takedown", "aura", "shield_break", "giant_slayer", "cc_ward")
JUNGLE_KEYS = ("jungle_dmg", "camp_gold")
BAND = {1: (0.92, 1.06), 2: (0.98, 1.10), 3: (1.05, 1.20)}
LANE_BAND = (0.40, 0.80)
MIN_COST, MAX_COST = 300, 3000
CATS = ["attack", "spell", "armor", "resist", "lamp", "scavenger", "move"]


def stat_value(item, skip=()):
    v = sum(VALUE[k] * float(v) for k, v in item.items() if k in VALUE and k not in skip)
    return v + float(item.get("passive", {}).get("value", 0.0))


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(here, "..", "..", "assets", "data", "item_catalog.json")
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if args:
        path = args[0]
    md = "--md" in sys.argv
    items = json.load(open(path, encoding="utf-8"))
    by_id = {i["id"]: i for i in items}
    flags = []
    rows = []
    names = [i["name"] for i in items]
    for n in set(names):
        if names.count(n) > 1:
            flags.append((n, ["duplicate name"]))
    if len(by_id) != len(items):
        flags.append(("ids", ["duplicate id"]))
    for it in sorted(items, key=lambda i: (CATS.index(i["cat"]) if i["cat"] in CATS else 99, i["tier"], i["cost"])):
        cost = float(it["cost"])
        eff = stat_value(it) / cost
        lane = stat_value(it, JUNGLE_KEYS) / cost
        comps = it.get("build_from", [])
        comp_cost = sum(by_id[c]["cost"] for c in comps if c in by_id)
        fee = it["cost"] - comp_cost if comps else 0
        note = []
        unknown = [k for k in it if k not in VALUE and k not in ("id", "name", "cat", "cost", "tier", "desc", "build_from", "unique", "passive", "classes")]
        if unknown:
            note.append("unknown keys %s" % unknown)
        band = BAND[it["tier"]]
        if not (band[0] <= eff <= band[1]):
            note.append("eff out of band")
        p = it.get("passive")
        if p is not None:
            if p.get("type") not in PASSIVE_TYPES or "id" not in p or float(p.get("value", 0)) <= 0 or not it.get("unique"):
                note.append("passive needs id / known type / value / unique text")
        if comps and all(c in by_id for c in comps):
            comp_eff = sum(stat_value(by_id[c]) for c in comps) / max(1.0, comp_cost)
            if eff + 0.005 < comp_eff:
                note.append("worse value than its components (%.0f%% < %.0f%%)" % (eff * 100, comp_eff * 100))
        if it["cat"] == "scavenger" and not (LANE_BAND[0] <= lane <= LANE_BAND[1]):
            note.append("lane eff out of band")
        if not (MIN_COST <= it["cost"] <= MAX_COST):
            note.append("cost out of range")
        if comps:
            if fee <= 0:
                note.append("recipe fee <= 0")
            for c in comps:
                if c not in by_id:
                    note.append("missing component " + c)
                elif by_id[c]["tier"] >= it["tier"]:
                    note.append("component %s not lower tier" % c)
        rows.append((it, eff, lane, fee, note))
        if note:
            flags.append((it["id"], note))
    if md:
        print("| 类别 | 道具 | 阶 | 价格 | 主要属性 | 特效 | 效率 | 配方差价 |\n|---|---|---|---|---|---|---|---|")
        for it, eff, lane, fee, note in rows:
            extra = " (野外%.0f%% / 对线%.0f%%)" % (eff * 100, lane * 100) if it["cat"] == "scavenger" else ""
            stats = " ".join("%s %s" % (k, ("%d%%" % round(float(v) * 100)) if isinstance(v, float) and v < 1.0 and k not in ("speed", "hp_regen", "sanity_regen") else v)
                             for k, v in it.items() if k in VALUE)
            pas = it.get("passive", {}).get("type", "") if it.get("passive") else ""
            print("| %s | %s %s | %d | %d | %s | %s | %.0f%%%s | %s |" % (it["cat"], it["name"], it["id"], it["tier"], it["cost"], stats, pas, eff * 100, extra, fee if fee else "-"))
    else:
        print("%-10s %-20s %-4s %-6s %-6s %-6s %-6s" % ("cat", "id", "tier", "cost", "eff%", "lane%", "fee"))
        for it, eff, lane, fee, note in rows:
            print("%-10s %-20s %-4d %-6d %-6.0f %-6.0f %-6s %s" % (it["cat"], it["id"], it["tier"], it["cost"], eff * 100, lane * 100, fee if fee else "-", "; ".join(note)))
    print()
    print("per category (avg eff / avg cost / count):")
    for c in CATS:
        rs = [r for r in rows if r[0]["cat"] == c]
        if rs:
            print("  %-10s eff %.0f%%  cost %.0f  n=%d  (T1 %d / T2 %d / T3 %d)" % (
                c, 100 * sum(r[1] for r in rs) / len(rs), sum(r[0]["cost"] for r in rs) / len(rs), len(rs),
                *[sum(1 for r in rs if r[0]["tier"] == t) for t in (1, 2, 3)]))
    t3 = sorted(r[0]["cost"] for r in rows if r[0]["tier"] == 3)
    top5 = sum(t3[-5:]) if len(t3) >= 5 else sum(t3)
    mid5 = sum(t3[len(t3) // 2 - 2:len(t3) // 2 + 3])
    print("tier-3 cost min %d / median %d / max %d; 5 median T3 = %d, 5 priciest T3 = %d" % (t3[0], t3[len(t3) // 2], t3[-1], mid5, top5))
    print("total items: %d" % len(items))
    if flags:
        print("\nFLAGGED (%d):" % len(flags))
        for i, n in flags:
            print("  %s: %s" % (i, "; ".join(n)))
        return 1
    print("\nall items within band")
    return 0


if __name__ == "__main__":
    sys.exit(main())
