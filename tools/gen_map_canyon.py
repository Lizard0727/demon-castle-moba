#!/usr/bin/env python3
"""Generates assets/data/map_canyon.json (the diagonal 5v5 'canyon' map).

The JSON is the contract (see docs/maps.md); this script only exists so the geometry stays symmetric and the
numbers are reproducible.  Run:  python3 tools/gen_map_canyon.py

Coordinates are world (x, z).  The fixed top-down camera shows +x to the right and +z towards the bottom of the
screen, so team 0 sits bottom-left (-x, +z) and team 1 top-right (+x, -z).
Symmetries used: the top lane is symmetric under swap (x,z)->(z,x) (which exchanges the two bases); the bottom lane
is the reflection of the top lane across the main diagonal; jungle camps are point-symmetric (x,z)->(-x,-z).
"""
import json
import math
import os

HALF = 84.0
THRONE0 = (-70.0, 70.0)
SQ2 = math.sqrt(2.0)


def swap(p):
    return (p[1], p[0])


def neg(p):
    return (-p[0], -p[1])


def uv_to_xz(u, v):
    """u: along the mid diagonal (negative = team 0 side); v: across it (negative = top-left side)."""
    return ((u + v) / SQ2, (v - u) / SQ2)


def r1(p):
    return [round(p[0], 1), round(p[1], 1)]


# ---------------------------------------------------------------- lanes (team 0 -> team 1)
top = [(-68, 52), (-72, 26), (-72, -34), (-66, -56), (-56, -66), (-34, -72), (26, -72), (52, -68)]
for i in range(len(top)):  # assert swap symmetry
    a, b = top[i], swap(top[len(top) - 1 - i])
    assert a == b, (a, b)
mid = [(-58, 58), (58, -58)]
bot = [(-p[1], -p[0]) for p in top]  # reflection across the main diagonal, same direction (team 0 first)

lanes = [
    {"name": "上路", "points": [list(map(float, p)) for p in top]},
    {"name": "中路", "points": [list(map(float, p)) for p in mid]},
    {"name": "下路", "points": [list(map(float, p)) for p in bot]},
]


def lane_len(pts):
    return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def sample(pts, s):
    total = lane_len(pts)
    t = max(0.0, min(1.0, s)) * total
    for i in range(len(pts) - 1):
        seg = math.dist(pts[i], pts[i + 1])
        if t <= seg or i == len(pts) - 2:
            k = max(0.0, min(1.0, t / max(seg, 1e-6)))
            return (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * k, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k)
        t -= seg


TOWER_S = [0.28, 0.19]
SEAL_S = 0.105

# ---------------------------------------------------------------- bases
d = (1 / SQ2, -1 / SQ2)   # team 0 -> team 1 along the mid diagonal
n = (1 / SQ2, 1 / SQ2)    # across it


def add(p, a, k):
    return (p[0] + a[0] * k, p[1] + a[1] * k)


structures = {}
spawn_points = {}
fountain = {}
for team in (0, 1):
    thr = THRONE0 if team == 0 else neg(THRONE0)
    sgn = 1.0 if team == 0 else -1.0
    dd = (d[0] * sgn, d[1] * sgn)
    nexus = [add(add(thr, dd, 6.0), n, 5.0), add(add(thr, dd, 6.0), n, -5.0)]
    lane_structs = []
    for li, pts in enumerate([top, mid, bot]):
        def at(s):
            return sample(pts, s if team == 0 else 1.0 - s)
        lane_structs.append({"t1": r1(at(TOWER_S[0])), "t2": r1(at(TOWER_S[1])), "seal": r1(at(SEAL_S))})
    structures[str(team)] = {"throne": r1(thr), "nexus_towers": [r1(p) for p in nexus], "lanes": lane_structs}
    c = add(thr, dd, 3.0)
    spawn_points[str(team)] = [r1(add(c, n, 2.4 * (i - 2))) for i in range(5)]
    fountain[str(team)] = r1(add(thr, dd, -11.0))

# ---------------------------------------------------------------- jungle camps (team 0 side; team 1 = point reflection)
# (u, v) coordinates, u<0 = team 0 half.  v<0 = west wedge (top-lane jungle), v>0 = south wedge (bot-lane jungle).
w_camps = [
    ("buff_light", -50, -30),
    ("small", -64, -20),
    ("small", -30, -34),
    ("small", -16, -50),
]
camps = []
for typ, u, v in w_camps:
    camps.append({"pos": r1(uv_to_xz(u, v)), "type": typ, "side": 0})
for typ, u, v in w_camps:  # south wedge: mirror across the main diagonal; light <-> fury
    t2 = "buff_fury" if typ == "buff_light" else typ
    camps.append({"pos": r1(uv_to_xz(u, -v)), "type": t2, "side": 0})
for c in list(camps):
    t2 = c["type"]
    camps.append({"pos": r1(neg(c["pos"])), "type": t2, "side": 1})

# ---------------------------------------------------------------- river (perpendicular to the mid diagonal) and pits
river_pts = []
v = -128.0
while v <= 128.0 + 0.01:
    u = 4.0 * math.sin(v * 2 * math.pi / 96.0)
    river_pts.append(r1(uv_to_xz(u, v)))
    v += 8.0
boss_pos = r1(uv_to_xz(0, -48))   # north-west pit (top-lane side of the river)
beast_pos = r1(uv_to_xz(0, 48))   # south-east pit (bot-lane side)

out = {
    "id": "canyon",
    "name": "魔王峡谷",
    "desc": "对角线大地图：基地位于左下与右上，三条兵线与河道，深渊巨兽与魔王分居河道两端。",
    "half_size": [HALF, HALF],
    "lane_width": 7.5,
    "pillar_count": 0,
    "camera_height": 14.0,
    "camera_back": 9.0,
    "throne_x": 70.0,
    "spawn_x": 66.0,
    "boss_pos": boss_pos,
    "beast_pos": beast_pos,
    "pit_radius": 8.5,
    "shop_radius": 11.0,
    "light_radius": 12.0,
    "boss_aura": 9.0,
    "lane_dark_margin": 5.5,
    "vision": 15.0,
    "lanes": lanes,
    "tower_s": TOWER_S,
    "seal_s": SEAL_S,
    "minion_s": 0.03,
    "nexus_towers": [[53.0, -5.0], [53.0, 5.0]],
    "structures": structures,
    "spawn_points": spawn_points,
    "fountain": fountain,
    "fountain_radius": 4.4,
    "camps": camps,
    "river": {"width": 11.0, "points": river_pts, "bridge_lanes": [0, 1, 2]},
    "torch_spacing": 15.0,
    "scenery": {
        "seed": 4242,
        "wall_inner": 2.4,
        "wall_outer": 7.8,
        "wall_spacing": 2.7,
        "gap_noise_freq": 0.045,
        "gap_threshold": -0.12,
        "camp_clear": 8.5,
        "pit_clear": 14.0,
        "base_clear": 21.0,
        "corridor_width": 5.0,
        "interior_spacing": 8.5,
        "max_props": 620,
    },
}

path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "data", "map_canyon.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=1)
    f.write("\n")
print("wrote", os.path.normpath(path))
for l in lanes:
    print(l["name"], round(lane_len([tuple(p) for p in l["points"]]), 1))
print("camps", len(camps), "boss", boss_pos, "beast", beast_pos)
