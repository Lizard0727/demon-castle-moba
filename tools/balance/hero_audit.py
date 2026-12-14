#!/usr/bin/env python3
"""Hero kit audit: mechanic signatures, near-duplicates, novelty scores and team-job coverage.

Reads assets/data/hero_roster.json + hero_roster_ext_*.json (the same merge GameData.heroes() does) and prints
markdown tables (docs/hero-audit.md is built from this output) or, with --check, exits 1 when
  * two heroes share an identical skill signature, or
  * a hero has fewer than 3 skills with novelty >= 2, or
  * a hero has no team job.
Usage: python3 tools/balance/hero_audit.py [--md | --check | --scores]   (HERO_AUDIT_DATA=<dir> audits another copy)
"""
import glob
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DMG_KEYS = {"damage", "atk_ratio", "hp_ratio"}
# fx keys that are pure number tweaks of another mechanic (folded into it for the signature)
FOLD = {"atk_ratio": "dmg", "damage": "dmg", "low_sanity_bonus": "vs_cond", "vs_low_hp": "vs_cond", "vs_marked": "vs_cond",
        "vs_minion": "vs_cond", "dmg_type": None, "true": "true"}
NEAR = 0.6   # Jaccard similarity at/above which two skills count as near-duplicates


def load_roster():
    out = []
    data_dir = os.environ.get("HERO_AUDIT_DATA", os.path.join(ROOT, "assets/data"))   # e.g. a dir of `git show` copies
    base = os.path.join(data_dir, "hero_roster.json")
    files = [base] + sorted(glob.glob(os.path.join(data_dir, "hero_roster_ext_*.json")))
    for f in files:
        with open(f, encoding="utf-8") as fh:
            for h in json.load(fh):
                h["_file"] = os.path.basename(f)
                out.append(h)
    return out


def fx_tokens(prefix, fx, out):
    if not isinstance(fx, dict):
        return
    for k, v in fx.items():
        if k in DMG_KEYS:
            out.add(prefix + "dmg")
            if k == "hp_ratio":
                out.add(prefix + "hp_ratio")
            continue
        if k in FOLD:
            if FOLD[k]:
                out.add(prefix + FOLD[k])
            continue
        if k == "next_attack":
            out.add(prefix + "next_attack")
            fx_tokens("N:", v.get("fx", {}), out)
            continue
        if k in ("barrage", "confuse", "ambush") and isinstance(v, dict):   # v4 nested blocks
            out.add(prefix + k)
            for sub in ("fx", "then"):
                if sub in v:
                    fx_tokens(prefix + k + ".", v[sub], out)
            if "summon" in v:
                out.add(prefix + k + ".summon")
            continue
        if k in ("tether", "brand") and isinstance(v, dict):
            out.add(prefix + k)
            for sub in ("snap", "end", "fx"):
                if sub in v:
                    fx_tokens(prefix + k + ".", v[sub], out)
            if "ally_fx" in v:
                fx_tokens("A:" + k + ".", v["ally_fx"], out)
            continue
        out.add(prefix + k)


def skill_tokens(s):
    t = set()
    act = s.get("action", "burst")
    at = s.get("at", "self")
    t.add("D:%s@%s" % (act, at))
    if "cone" in s:
        t.add("M:cone")
    if s.get("delay", 0) > 0:
        t.add("M:delay")
    if "echo" in s:
        t.add("M:echo")
    if s.get("ally_minions"):
        t.add("M:ally_minions")
    pr = s.get("proj", {})
    for k in ("boomerang", "pierce", "homing", "hit_allies", "pull_to_caster", "shove"):
        if pr.get(k):
            t.add("M:proj_" + k)
    if int(pr.get("count", 1)) > 1:
        t.add("M:multi")
    if pr.get("explode", 0) or pr.get("explode_end", 0):
        t.add("M:explode")
        fx_tokens("E:", pr.get("explode_fx", {}), t)
    if "end_zone" in pr:
        t.add("M:end_zone")
        fx_tokens("Z:", pr["end_zone"].get("fx", {}), t)
        fx_tokens("ZA:", pr["end_zone"].get("ally_fx", {}), t)
    z = s.get("zone")
    if z:
        for k in ("trap", "follow", "barrier", "movable", "prism"):
            if z.get(k):
                t.add("M:zone_" + k + ("_" + str(z[k]) if k == "barrier" else ""))
        if z.get("pull", 0):
            t.add("M:zone_suction")
        if float(z.get("tick", 0.5)) >= float(z.get("duration", 3.0)) and not z.get("trap"):   # applies once on landing, then lingers
            t.add("M:zone_once")
        if z.get("ally_all"):
            t.add("M:ally_minions")
        for k in ("gravity", "domain", "ink_sea"):   # batch E zone primitives (SkillExtE)
            if k in z:
                t.add("M:zone_" + k)
        if "collapse" in z:
            t.add("M:zone_collapse")
            fx_tokens("C:", z["collapse"].get("fx", {}), t)
        fx_tokens("Z:", z.get("fx", {}), t)
        fx_tokens("ZA:", z.get("ally_fx", {}), t)
    d = s.get("dash")
    if d:
        if d.get("untargetable"):
            t.add("M:untargetable")
        if float(d.get("dist", 0)) < 0:
            t.add("M:backdash")
        if "land" in d:
            t.add("M:land")
            fx_tokens("L:", d["land"].get("fx", {}), t)
        if "phase" in d:   # v4 smart wall phasing
            t.add("M:wall_phase")
        if "leave" in d:   # v4 puppet left at the dash start
            t.add("M:leave_summon")
            t.add("S:%s/%s" % (d["leave"].get("style"), d["leave"].get("ai")))
    if act == "blink":
        t.add("M:blink_" + s.get("to", "point"))
    for k in ("target_status", "target_kind", "prey_sense", "lockon"):   # v4 targeting flags
        if k in s:
            t.add("M:" + k + ("_" + str(s[k]) if isinstance(s[k], str) else ""))
    if "twin" in s:   # v4 burst replayed by puppets; both-hit bonus
        t.add("M:twin")
        fx_tokens("E:twin.", s["twin"].get("both_fx", {}), t)
    sm = s.get("summon")
    if sm:
        t.add("S:%s/%s" % (sm.get("style"), sm.get("ai")))
        if int(sm.get("count", 1)) > 1:
            t.add("M:multi")
        if float(sm.get("atk", 0)) <= 0:
            t.add("M:ward")
        if "taunt" in sm:
            t.add("M:summon_taunt")
        for k in ("wall", "cleave", "share", "cc_immune", "threat"):   # batch E summon primitives
            if k in sm:
                t.add("M:summon_" + k)
        if "zone" in sm:
            t.add("M:summon_zone")
            fx_tokens("Z:", sm["zone"].get("fx", {}), t)
            fx_tokens("ZA:", sm["zone"].get("ally_fx", {}), t)
    fx_tokens("E:", s.get("fx", {}), t)
    fx_tokens("A:", s.get("ally_fx", {}), t)
    fx_tokens("S:", s.get("self_fx", {}), t)
    if "recast" in s:
        t.add("M:recast")
        t |= {"2" + x for x in skill_tokens(s["recast"]["skill"])}
    if "unlock" in s:   # batch E fusion: castable only for a while after its `after` keys
        t.add("M:fusion_unlock")
    if "evolve" in s:   # batch E souls-gated variant
        t.add("M:evolve")
        t |= {"3" + x for x in skill_tokens(s["evolve"]["skill"])}
    return t


def jaccard(a, b):
    if not a and not b:
        return 1.0
    return len(a & b) / float(len(a | b))


def mech_tokens(tokens):
    """Tokens that describe a mechanic (used for 'unique mechanic in this game')."""
    return {x for x in tokens if not x.startswith("2D:")}


# --------------------------------------------------------------------------- team jobs

JOBS = ["frontline", "engage", "peel", "burst", "dps", "poke", "pick", "zone", "sustain", "vision", "siege", "objective",
        "anti_tank", "anti_squish", "anti_heal"]
JOB_CN = {"frontline": "前排", "engage": "开团", "peel": "保护", "burst": "爆发", "dps": "持续输出", "poke": "消耗", "pick": "抓单",
          "zone": "区域控制", "sustain": "治疗/护盾", "vision": "视野/侦察", "siege": "推进/拆塔", "objective": "野区/资源",
          "anti_tank": "反坦", "anti_squish": "切后排", "anti_heal": "反治疗"}
HARD_CC = {"stun", "root", "fear", "silence", "taunt", "pull", "knock", "tether", "banish"}


def has_any(tokens, keys, prefixes=("E:", "Z:", "L:", "E2", "N:", "2E:", "2Z:", "2L:")):
    for t in tokens:
        for p in prefixes:
            if t.startswith(p):
                k = t[len(p):]
                for key in keys:
                    if k == key or k.startswith(key + ".") or k.endswith("." + key):
                        return True
    return False


def skill_jobs(s, hero):
    t = skill_tokens(s)
    act = s.get("action")
    at = s.get("at", "self")
    jobs = set()
    rng = float(s.get("range", s.get("radius", 0)) or 0)
    dmg = any(x.endswith(":dmg") for x in t)
    cc = has_any(t, HARD_CC)
    if act in ("dash", "blink") and cc:
        jobs.add("engage")
    if at == "target" and act == "dash":
        jobs.add("engage")
    if "M:proj_pull_to_caster" in t or (act == "projectile" and has_any(t, {"pull", "tether"})) or "M:blink_swap" in t:
        jobs.add("pick")
    if has_any(t, {"stun", "root", "tether"}) and act in ("projectile", "line"):
        jobs.add("pick")
    if has_any(t, {"banish", "tether", "cull"}) or "M:blink_swap" in t:
        jobs.update({"pick", "anti_squish"})
    if has_any(t, {"vulnerable", "soul_link", "brand"}):
        jobs.add("burst")
    if "M:zone_trap" in t:
        jobs.update({"pick", "vision"})
    if (at == "self" and has_any(t, {"knock", "fear", "stun", "root", "pull", "taunt", "slow"})) or any(x.startswith("A:") and x[2:] in ("shield", "reduce", "cleanse", "invuln", "guard", "pull_to") for x in t):
        jobs.add("peel")
    if any(x.startswith(("A:", "ZA:")) and x.split(":")[1] in ("heal", "heal_pct", "shield", "sanity") for x in t):
        jobs.add("sustain")
    if any(x.startswith(("S:",)) and x[2:] in ("reduce", "shield", "shield_burst") for x in t) and hero.get("hp", 0) >= 750:
        jobs.add("frontline")
    if "S:taunt" in t or has_any(t, {"taunt"}) or "M:summon_taunt" in t:
        jobs.update({"frontline", "peel"})
    if dmg and has_any(t, {"execute", "vs_cond", "mark", "cull"}):
        jobs.add("burst")
    if has_any(t, {"execute", "cull"}) or (has_any(t, {"mark"}) and dmg):
        jobs.add("anti_squish")
    if has_any(t, {"hp_ratio", "shred", "vulnerable", "true"}):
        jobs.add("anti_tank")
    if has_any(t, {"wound"}):
        jobs.add("anti_heal")
    # v4 primitives
    if "M:target_status_prey" in t or "M:prey_sense" in t:
        jobs.update({"pick", "anti_squish"})
    if any(x.endswith("barrage") for x in t):
        jobs.update({"dps", "zone"})
    if has_any(t, {"confuse"}):
        jobs.update({"peel", "zone"})
    if has_any(t, {"curse", "missing_hp"}) or any(x.startswith("S:ambush") for x in t):
        jobs.update({"burst", "anti_squish"})
    if "M:twin" in t:
        jobs.update({"pick", "burst"})
    if "M:wall_phase" in t:
        jobs.add("engage")
    if any(x.startswith("S:decoys") for x in t):
        jobs.add("vision")
    if any(x.startswith("S:") and x[2:] in ("atk_speed", "next_attack", "lifesteal", "dmg") for x in t) or has_any(t, {"bleed", "brand"}):
        jobs.add("dps")
    if act in ("projectile", "line") and rng >= 9 and dmg:
        jobs.add("poke")
    if "M:echo" in t:
        jobs.add("poke")
    if act in ("zone", "channel") or "M:end_zone" in t or "M:summon_zone" in t:
        if any(x.startswith("Z:") for x in t):
            jobs.add("zone")
    if any(x.startswith("M:zone_barrier") for x in t):
        jobs.update({"zone", "peel"})
    if has_any(t, {"reveal"}) or "M:ward" in t or any(x.endswith("reveal") for x in t):
        jobs.add("vision")
    if "M:ally_minions" in t or has_any(t, {"vs_structure"}) or any(x.endswith("siege") for x in t):
        jobs.add("siege")
    if act == "summon" and float(s["summon"].get("atk", 0)) > 0:
        jobs.add("siege")
    if has_any(t, {"vs_monster"}) or any(x.endswith("objective") for x in t):
        jobs.add("objective")
    # batch E primitives (SkillExtE)
    if has_any(t, {"wall_stun"}):
        jobs.add("pick")
    if "M:zone_gravity" in t or "M:zone_domain" in t:
        jobs.update({"zone", "engage"})
    if "M:fusion_unlock" in t or has_any(t, {"mix"}):
        jobs.update({"burst", "anti_squish"})
    if "M:summon_wall" in t:
        jobs.update({"peel", "zone"})
    if any(x.startswith("S:dive") for x in t):
        jobs.update({"engage", "anti_squish"})
    if "M:evolve" in t and "3M:summon_cleave" in t:
        jobs.update({"frontline", "engage"})
    return jobs


def passive_tokens(p):
    t = {"P:" + p.get("type", "?")}
    for k in p:
        if k in ("name", "desc", "type", "text", "pfx"):
            continue
        if k in ("fx", "self_fx"):
            fx_tokens("P%s:" % k, p[k], t)
        else:
            t.add("P:" + k)
    return t


# --------------------------------------------------------------------------- analysis

def analyse(roster):
    rows = []
    for h in roster:
        for i, s in enumerate(h["skills"]):
            rows.append({"hero": h["id"], "key": "QWER"[i], "name": s["name"], "s": s, "tok": skill_tokens(s), "h": h})
    # token -> heroes using it
    users = {}
    for r in rows:
        for x in mech_tokens(r["tok"]):
            users.setdefault(x, set()).add(r["hero"])
    for r in rows:
        best = 0.0
        twin = None
        for o in rows:
            if o["hero"] == r["hero"]:
                continue
            j = jaccard(r["tok"], o["tok"])
            if j > best:
                best = j
                twin = o
        r["sim"] = best
        r["twin"] = twin
        uniq = sorted(x for x in mech_tokens(r["tok"]) if users[x] == {r["hero"]} and not x.startswith("D:"))
        r["unique"] = uniq
        if best >= 0.999:
            r["nov"] = 0
        elif best >= NEAR:
            r["nov"] = 1
        elif uniq:
            r["nov"] = 3
        else:
            r["nov"] = 2
        r["jobs"] = skill_jobs(r["s"], r["h"])
    return rows


def hero_jobs(h, rows):
    count = {}
    for r in rows:
        if r["hero"] != h["id"]:
            continue
        for j in r["jobs"]:
            count[j] = count.get(j, 0) + (2 if r["key"] == "R" else 1)
    if h.get("hp", 0) >= 850:
        count["frontline"] = count.get("frontline", 0) + 1
    return sorted(count.items(), key=lambda kv: -kv[1])


def sig(r):
    return " ".join(sorted(r["tok"]))


def describe(r):
    s = r["s"]
    t = r["tok"]
    deliv = [x[2:] for x in t if x.startswith("D:")][0]
    mods = sorted(x[2:] for x in t if x.startswith("M:"))
    eff = sorted(x for x in t if not x.startswith(("D:", "M:", "2")))
    cd = float(s.get("cd", 0))
    tier = "ult" if r["key"] == "R" else ("short" if cd <= 7 else ("mid" if cd <= 11 else "long"))
    rng = s.get("range", s.get("radius", ""))
    return deliv, mods, eff, tier, rng


def main():
    roster = load_roster()
    rows = analyse(roster)
    mode = sys.argv[1] if len(sys.argv) > 1 else "--scores"
    by_hero = {}
    for r in rows:
        by_hero.setdefault(r["hero"], []).append(r)
    problems = []
    # identical signatures across heroes
    seen = {}
    for r in rows:
        seen.setdefault(sig(r), []).append(r)
    for k, lst in seen.items():
        hs = {x["hero"] for x in lst}
        if len(hs) > 1:
            problems.append("identical signature: " + ", ".join("%s.%s" % (x["hero"], x["key"]) for x in lst))
    for h in roster:
        good = sum(1 for r in by_hero[h["id"]] if r["nov"] >= 2)
        if good < 3:
            problems.append("%s: only %d skills with novelty>=2" % (h["id"], good))
        if not hero_jobs(h, rows):
            problems.append("%s: no team job" % h["id"])
    if mode == "--check":
        for p in problems:
            print("AUDIT:", p)
        print("AUDIT: heroes=%d skills=%d problems=%d" % (len(roster), len(rows), len(problems)))
        sys.exit(1 if problems else 0)
    if mode == "--scores":
        for h in roster:
            print("%-9s %s" % (h["id"], " ".join("%s%d(%.2f %s)" % (r["key"], r["nov"], r["sim"], (r["twin"]["hero"] + "." + r["twin"]["key"]) if r["twin"] else "-") for r in by_hero[h["id"]])),
                  "| jobs:", ",".join("%s%d" % kv for kv in hero_jobs(h, rows)[:4]))
        hist = [0, 0, 0, 0]
        for r in rows:
            hist[r["nov"]] += 1
        print("novelty histogram 0..3:", hist, "problems:", len(problems))
        for p in problems:
            print("  ", p)
        return
    # --md: full matrix
    print("| 英雄 | 键 | 技能 | 投放 | 修饰 | 效果签名 | 冷却档 | 射程 | 新颖度 | 最相似 (Jaccard) | 独有机制 | 团队职能 |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|")
    for h in roster:
        for r in by_hero[h["id"]]:
            deliv, mods, eff, tier, rng = describe(r)
            tw = "%s.%s %.2f" % (r["twin"]["hero"], r["twin"]["key"], r["sim"]) if r["twin"] else "-"
            print("| %s | %s | %s | %s | %s | %s | %s | %s | %d | %s | %s | %s |" % (
                h["id"], r["key"], r["name"], deliv, " ".join(mods), " ".join(eff), tier, rng, r["nov"], tw,
                " ".join(r["unique"]) or "-", " ".join(JOB_CN[j] for j in sorted(r["jobs"]))))
    print("")
    print("| 英雄 | 被动 | 被动签名 |")
    print("|---|---|---|")
    for h in roster:
        p = h.get("passive", {})
        print("| %s | %s | %s |" % (h["id"], p.get("name", ""), " ".join(sorted(passive_tokens(p)))))
    print("")
    print("| 英雄 | 路线 | 新颖度≥2 技能数 | 主要团队职能 (权重) |")
    print("|---|---|---|---|")
    for h in roster:
        good = sum(1 for r in by_hero[h["id"]] if r["nov"] >= 2)
        print("| %s %s | %s | %d | %s |" % (h["id"], h["name"], h["lane"], good, ", ".join("%s %d" % (JOB_CN[j], c) for j, c in hero_jobs(h, rows)[:5])))
    print("")
    lanes = ["top", "jungle", "mid", "bot", "support"]
    print("| 职能 | " + " | ".join(lanes) + " | 合计 |")
    print("|---|" + "---|" * (len(lanes) + 1))
    for j in JOBS:
        cells = []
        tot = 0
        for ln in lanes:
            n = sum(1 for h in roster if h["lane"] == ln and any(jj == j and c >= 2 for jj, c in hero_jobs(h, rows)))
            tot += n
            cells.append(str(n))
        print("| %s | %s | %d |" % (JOB_CN[j], " | ".join(cells), tot))
    hist = [0, 0, 0, 0]
    for r in rows:
        hist[r["nov"]] += 1
    print("")
    print("新颖度分布 (0/1/2/3): %s；问题数：%d" % (hist, len(problems)))
    for p in problems:
        print("* " + p)


if __name__ == "__main__":
    main()
