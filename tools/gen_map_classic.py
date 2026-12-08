#!/usr/bin/env python3
"""Generates assets/data/map_classic.json: the terrain layer (bushes, obstacles) of the classic horizontal map.

The classic geometry itself (lanes, camps, structures) stays in match_balance.json -> map; MapData merges this file over
it.  The layout is symmetric under (x,z) -> (+-x, +-z): only the quadrant x<0, z<0 (team 0, top lane side) is written
here, GT.Terrain mirrors it.  Run:  python3 tools/gen_map_classic.py   (PREVIEW=out.png renders a debug picture)
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_map_terrain as GT  # noqa: E402

bal = json.load(open(os.path.join(HERE, "..", "assets", "data", "match_balance.json"), encoding="utf-8"))["map"]
lanes = [[tuple(p) for p in l["points"]] for l in bal["lanes"]]
HALF = bal["half_size"]
T = GT.Terrain({"lanes": lanes, "lane_w": bal["lane_width"], "half": HALF}, GT.classic_group())

# obstacles (collide): cover and chokes between the mid lane, the camps and the objective pit
T.box((-29.0, -6.8), (9.0, 1.6), 0.0, "wall")          # screens the camps from the mid lane, open at both ends
T.box((-14.5, -15.5), (1.8, 7.0), 0.0, "ruin")         # west of the pit: forces the approach to bend around it
T.rock((-12.0, -22.0), 1.8, "rock")
T.rock((-8.5, -10.0), 1.6, "rock")
T.rock((-20.0, -23.5), 1.6, "rock")
T.rock((-40.0, -18.5), 1.6, "pillar")
T.rock((-36.0, -21.5), 1.8, "tree")
T.rock((-22.0, -5.5), 1.2, "pillar")

# bushes: top-lane edge strip, lane inner side, mid-lane flank, camp pockets, river banks
for x, z in ((-9.0, -36.0), (-19.0, -35.2), (-29.5, -36.0), (-40.0, -35.0)):
    T.bush((x, z), 2.7, "l")
T.bush((-12.0, -23.8), 2.3, "l")
T.bush((-28.0, -23.5), 2.3, "l")
T.bush((-18.0, -6.2), 2.2, "m")
T.bush((-42.0, -6.2), 2.4, "m")
T.bush((-8.5, -23.0), 2.4, "r")
T.bush((-8.0, -6.0), 2.2, "r")
T.bush((-9.5, -19.5), 2.2, "r")
T.bush((-9.5, -12.5), 2.2, "r")
T.bush_poly(-30.0, -18.5, 3.2, 1.7, 0.0, 21, "j")
T.bush_poly(-43.5, -16.5, 2.2, 1.7, 70.0, 22, "j")
T.bush_poly(-23.0, -10.0, 2.8, 1.6, 15.0, 23, "j")
T.bush_poly(-37.0, -11.5, 2.4, 1.6, -10.0, 24, "j")

tj = T.to_json()
out = {
    "id": "classic",
    "pillar_count": 0,    # the random decorative pillars are replaced by the collidable obstacles below
    "bushes": tj["bushes"],
    "obstacles": tj["obstacles"],
    "terrain": {"reveal_range": 3.5, "reveal_time": 1.5, "unit_margin": 0.45, "nav_cell": 1.5},
}
path = os.path.join(HERE, "..", "assets", "data", "map_classic.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=1)
    f.write("\n")
print("wrote", os.path.normpath(path), len(tj["bushes"]), "bushes", len(tj["obstacles"]), "obstacles")
if os.environ.get("PREVIEW"):
    camps = [tuple(c["pos"]) for c in bal["camps"]]
    GT.preview({"lanes": lanes, "lane_w": bal["lane_width"], "half": HALF, "river": [(0, -45), (0, 45)], "river_w": 8.0, "camps": camps,
                "pits": [tuple(bal["boss_pos"]), tuple(bal["beast_pos"])], "structs": []}, tj, os.environ["PREVIEW"], 10.0)
