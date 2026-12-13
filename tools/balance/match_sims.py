#!/usr/bin/env python3
"""Run / aggregate full AI 5v5 matches (tools/balance/match_sim.gd) for balance work (docs/balance-v0.7.md).

Run N matches sequentially and append one JSON line per match to build/sims/<tag>.jsonl:
    python3 tools/balance/match_sims.py run --tag after --map classic --seeds 1-8 [--level normal]
Summarise one or more tags (length distribution, towers/min, item timeline, per-class stats):
    python3 tools/balance/match_sims.py report before after [--md]
"""
import json
import os
import statistics as st
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "build", "sims")
SIM_ROOT = os.environ.get("SIM_ROOT", ROOT)   # project copy to simulate (e.g. a pre-change snapshot)
GODOT = os.environ.get("GODOT", "/tmp/godot-bin/Godot_v4.7.2-stable_linux.x86_64")

# hero class from the roster `role` (first part before "/")
CLASS_MAP = {"坦克": "tank", "战士": "fighter", "刺客": "assassin", "法师": "mage", "远程射手": "marksman", "射手": "marksman",
             "治疗": "support", "守灯": "support", "控制": "control"}


def hero_class(role):
    return CLASS_MAP.get(role.split("/")[0], role)


def seeds_of(spec):
    out = []
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-")
            out += list(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return out


def run(args):
    tag = args[args.index("--tag") + 1]
    maps = args[args.index("--map") + 1].split(",")
    seeds = seeds_of(args[args.index("--seeds") + 1])
    level = args[args.index("--level") + 1] if "--level" in args else "normal"
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, tag + ".jsonl")
    for m in maps:
        for s in seeds:
            t0 = time.time()
            cmd = ["timeout", "1500", GODOT, "--headless", "--path", SIM_ROOT, "--script", "res://tools/balance/match_sim.gd",
                   "--", "--map=" + m, "--seed=%d" % s, "--level=" + level]
            p = subprocess.run(cmd, capture_output=True, text=True)
            line = next((l for l in p.stdout.splitlines() if l.startswith("SIM ")), None)
            errs = sum(1 for l in (p.stdout + p.stderr).splitlines() if "SCRIPT ERROR" in l)
            if line is None:
                print("%s seed %d: no result (rc %d, %d script errors)" % (m, s, p.returncode, errs), flush=True)
                continue
            d = json.loads(line[4:])
            d["script_errors"] = errs
            with open(path, "a") as f:
                f.write(json.dumps(d, ensure_ascii=False) + "\n")
            print("%s seed %d: %.1f min winner %d towers %s kills %s (%.0fs real, %d script errors)" % (
                m, s, d["dur"] / 60.0, d["winner"], d["towers"], d["kills"], time.time() - t0, errs), flush=True)


def load(tag):
    path = os.path.join(OUT, tag + ".jsonl")
    return [json.loads(l) for l in open(path) if l.strip()]


def q(xs, p):
    xs = sorted(xs)
    if not xs:
        return float("nan")
    k = (len(xs) - 1) * p
    lo = int(k)
    hi = min(lo + 1, len(xs) - 1)
    return xs[lo] + (xs[hi] - xs[lo]) * (k - lo)


def report(tags, md):
    for tag in tags:
        rows = load(tag)
        print("\n## %s (%d matches)" % (tag, len(rows)))
        for m in sorted(set(r["map"] for r in rows)) + ["all"]:
            rs = [r for r in rows if m == "all" or r["map"] == m]
            durs = [r["dur"] / 60.0 for r in rs]
            towers = [sum(r["towers"]) / (r["dur"] / 60.0) for r in rs]
            kills = [sum(r["kills"]) / (r["dur"] / 60.0) for r in rs]
            first_t = [min(t[0] for t in r["tower_log"]) / 60.0 for r in rs if r["tower_log"]]
            unfinished = sum(1 for r in rs if r["winner"] < 0)
            print("%-8s n=%d  length min %.1f / p25 %.1f / median %.1f / p75 %.1f / max %.1f  | <12min: %d  >35min/unfinished: %d"
                  "  | towers/min %.2f  kills/min %.2f  first tower %.1f min" % (
                      m, len(rs), min(durs), q(durs, .25), st.median(durs), q(durs, .75), max(durs),
                      sum(1 for d in durs if d < 12), sum(1 for d in durs if d > 35) + unfinished,
                      st.mean(towers), st.mean(kills), st.mean(first_t) if first_t else float("nan")))
            print("         lengths: %s" % " ".join("%.1f" % d for d in sorted(durs)))
        # items
        full, t3, g6 = [], [], []
        for r in rows:
            for h in r["heroes"]:
                it = h.get("it", {})
                if it.get("full", -1) >= 0:
                    full.append(it["full"] / 60.0)
                if it.get("first_t3", -1) >= 0:
                    t3.append(it["first_t3"] / 60.0)
                if "6000" in it.get("value", {}):
                    g6.append(it["value"]["6000"] / 60.0)
        n_h = sum(len(r["heroes"]) for r in rows)
        print("items: first T3 median %.1f min (%d/%d heroes), 6000g of items median %.1f min, full build median %.1f min (%d/%d heroes reached)" % (
            st.median(t3) if t3 else float("nan"), len(t3), n_h, st.median(g6) if g6 else float("nan"),
            st.median(full) if full else float("nan"), len(full), n_h))
        # per class
        cls = {}
        for r in rows:
            for h in r["heroes"]:
                c = hero_class(h["role"])
                e = cls.setdefault(c, {"n": 0, "win": 0, "k": 0, "d": 0, "a": 0, "dmg": 0, "gold": 0, "min": 0.0})
                e["n"] += 1
                e["win"] += 1 if h["team"] == r["winner"] else 0
                e["k"] += h["k"]
                e["d"] += h["d"]
                e["a"] += h["a"]
                e["dmg"] += h["dmg"]
                e["gold"] += h["gold"]
                e["min"] += r["dur"] / 60.0
        print("%-9s %4s %6s %6s %6s %6s %9s %9s" % ("class", "n", "win%", "K/g", "D/g", "A/g", "dmg/min", "gold/min"))
        for c, e in sorted(cls.items()):
            print("%-9s %4d %5.0f%% %6.1f %6.1f %6.1f %9.0f %9.0f" % (c, e["n"], 100.0 * e["win"] / e["n"], e["k"] / e["n"], e["d"] / e["n"],
                                                                 e["a"] / e["n"], e["dmg"] / e["min"], e["gold"] / e["min"]))
        errs = sum(r.get("script_errors", 0) for r in rows)
        print("script errors: %d" % errs)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    if sys.argv[1] == "run":
        run(sys.argv[2:])
    elif sys.argv[1] == "report":
        report([a for a in sys.argv[2:] if not a.startswith("--")], "--md" in sys.argv)
