# ECHO — white & silver light armour with purple data energy, holo visor, three floating geometric rings.
import math, random
from lib import seg, merge, idle_body, walk_legs, crouch, PI2, S, C

H_ = 2.15
W_ = 0.86
s = H_ / 2.2
WW = W_ * s
PURPLE = (0.62, 0.22, 1.0)

EXTRA = {
    "core": ((0, -0.18, 1.55 * s), (0, -0.28, 1.55 * s), "chest"),
    "holo_l": ((0.5 * WW, -0.12, 1.05 * s), (0.5 * WW, -0.12, 1.2 * s), "forearm_l"),
    "holo_r": ((-0.5 * WW, -0.12, 1.05 * s), (-0.5 * WW, -0.12, 1.2 * s), "forearm_r"),
    "ring_1": ((0.0, 0.42, 1.78), (0.0, 0.42, 1.98), "chest"),
    "ring_2": ((0.34, 0.36, 1.38), (0.34, 0.36, 1.58), "chest"),
    "ring_3": ((-0.32, 0.38, 1.28), (-0.32, 0.38, 1.48), "chest"),
    "visor": ((0, -0.1, 1.92), (0, -0.2, 1.92), "head"),
}


def irregular(n, r, jit, seed, rot=0.0):
    rnd = random.Random(seed)
    pts = []
    for i in range(n):
        a = rot + i * math.tau / n + rnd.uniform(-0.18, 0.18)
        rr = r * (1 + rnd.uniform(-jit, jit))
        pts.append((rr * math.cos(a), rr * math.sin(a)))
    return pts


def build(L, rig):
    B = rig.bones
    white = L.metal("ECHO_armor_white", (0.86, 0.87, 0.9), 0.25, 0.32)
    silver = L.metal("ECHO_trim_silver", (0.58, 0.6, 0.66), 0.85, 0.22)
    body = L.metal("ECHO_bodysuit", (0.08, 0.075, 0.1), 0.3, 0.5)
    skin = L.metal("ECHO_skin", (1.0, 0.8, 0.72), 0.0, 0.5)
    purple = L.emit("ECHO_energy_purple", PURPLE, 1.6)
    core = L.emit("ECHO_core", (0.78, 0.45, 1.0), 2.2)
    visor = L.holo("ECHO_visor", (0.7, 0.35, 1.0), alpha=0.6, strength=1.3)
    panel = L.holo("ECHO_holo_panel", (0.7, 0.4, 1.0), alpha=0.3, strength=0.9)
    pline = L.emit("ECHO_holo_lines", (0.75, 0.45, 1.0), 1.4)
    ringm = L.holo("ECHO_ring", (0.58, 0.2, 1.0), alpha=0.5, strength=1.1)
    ringe = L.emit("ECHO_ring_edge", (0.68, 0.32, 1.0), 1.6)
    fxm = L.holo("ECHO_fx", PURPLE, alpha=0.85, strength=1.6)
    o = L.obj
    hz = lambda b: B[b][0]

    hp = hz("hips")
    o("ECHO_pelvis", L.box(0.38 * WW, 0.25, 0.2, top=(0.85, 0.95)), body, loc=(0, 0, hp[2] - 0.03), bone="hips", bevel=0.02)
    o("ECHO_belt", L.box(0.36 * WW, 0.26, 0.045), silver, loc=(0, 0, hp[2] + 0.08), bone="hips", bevel=0.008)
    for k in (1, -1):   # light waist armour: side plates, short back skirt
        o("ECHO_hip_" + ("l" if k > 0 else "r"), L.box(0.05, 0.24, 0.28, top=(1, 0.8)), white,
          loc=(0.19 * k * WW, 0.01, hp[2] - 0.1), rot=(0, -16 * k, 0), bone="hips", bevel=0.015)
    o("ECHO_skirt_back", L.box(0.34 * WW, 0.05, 0.3, top=(0.85, 1)), white, loc=(0, 0.13, hp[2] - 0.12), rot=(14, 0, 0),
      bone="hips", bevel=0.015)
    for k in (1, -1):   # flared front skirt plates
        o("ECHO_skirt_" + ("l" if k > 0 else "r"), L.box(0.15, 0.04, 0.3, top=(0.7, 1)), white,
          loc=(0.1 * k, -0.12, hp[2] - 0.14), rot=(18, -14 * k, -8 * k), bone="hips", bevel=0.012)
        o("ECHO_skirt_line_" + ("l" if k > 0 else "r"), L.box(0.012, 0.042, 0.24), purple,
          loc=(0.13 * k, -0.125, hp[2] - 0.15), rot=(18, -14 * k, -8 * k), bone="hips")
    o("ECHO_belt_gem", L.prism(4, 0.035, 0.03), purple, loc=(0, -0.135, hp[2] + 0.08), rot=(90, 45, 0), bone="hips")
    sp = hz("spine")
    o("ECHO_waist", L.box(0.22 * WW, 0.18, 0.24, top=(1.35, 1.2)), body, loc=(0, 0.01, sp[2] + 0.1), bone="spine", bevel=0.02)
    ch = hz("chest")
    o("ECHO_chest", L.box(0.3 * WW, 0.22, 0.3, top=(1.2, 0.95)), body, loc=(0, 0.01, ch[2] + 0.15), bone="chest",
      bevel=0.03)
    o("ECHO_bust", L.uvs(0.1, 14, 8), white, loc=(0, -0.05, ch[2] + 0.13), scale=(1.55, 0.95, 0.95), bone="chest", smooth=True)
    o("ECHO_shoulderline", L.box(0.34 * WW, 0.2, 0.08, top=(0.7, 0.9)), white, loc=(0, 0.0, ch[2] + 0.27), bone="chest", bevel=0.03)
    o("ECHO_chest_trim", L.box(0.30 * WW, 0.05, 0.04), silver, loc=(0, -0.13, ch[2] + 0.02), bone="chest", bevel=0.008)
    o("ECHO_collar", L.box(0.24 * WW, 0.18, 0.06, top=(0.7, 0.8)), silver, loc=(0, 0.01, ch[2] + 0.31), bone="chest",
      bevel=0.012)
    cz = B["core"][0]
    o("ECHO_core_frame", L.prism(4, 0.085, 0.05), silver, loc=(cz[0], cz[1] + 0.03, cz[2]), rot=(90, 45, 0), bone="chest",
      bevel=0.006)
    o("ECHO_core", L.prism(4, 0.06, 0.07, r2=0.03), core, loc=(cz[0], cz[1] - 0.005, cz[2]), rot=(90, 45, 0), bone="core")
    o("ECHO_back", L.box(0.24, 0.07, 0.26), silver, loc=(0, 0.15, ch[2] + 0.17), bone="chest", bevel=0.01)
    # head: white helmet with swept silver fins (reads as hair), translucent purple visor
    hd = hz("head")
    o("ECHO_neck", L.prism(8, 0.05, 0.1), body, loc=(0, 0.01, hd[2]), bone="head")
    o("ECHO_helmet", L.uvs(0.11, 12, 8), white, loc=(0, 0.07, hd[2] + 0.18), scale=(0.98, 1.0, 1.02), bone="head", smooth=True)
    o("ECHO_face", L.uvs(0.085, 12, 8), skin, loc=(0, -0.045, hd[2] + 0.12), scale=(0.9, 0.9, 1.0), bone="head", smooth=True)
    vb = B["visor"][0]
    o("ECHO_visor", L.box(0.2, 0.06, 0.07, top=(0.9, 1), shift=(0, 0.01)), visor, loc=(0, -0.105, hd[2] + 0.15), rot=(6, 0, 0),
      bone="visor", bevel=0.02)
    o("ECHO_visor_line", L.box(0.17, 0.012, 0.01), purple, loc=(0, -0.135, hd[2] + 0.15), bone="visor")
    for k in (1, -1):
        o("ECHO_fin_" + ("l" if k > 0 else "r"), L.box(0.025, 0.26, 0.07, top=(1, 0.3), shift=(0, 0.1)), silver,
          loc=(0.095 * k, 0.08, hd[2] + 0.2), rot=(-30, 0, -14 * k), bone="head", bevel=0.006)
        o("ECHO_fin2_" + ("l" if k > 0 else "r"), L.box(0.02, 0.22, 0.05, top=(1, 0.3), shift=(0, 0.1)), white,
          loc=(0.085 * k, 0.09, hd[2] + 0.12), rot=(-10, 0, -10 * k), bone="head", bevel=0.005)
        o("ECHO_ear_" + ("l" if k > 0 else "r"), L.prism(6, 0.035, 0.03), purple, loc=(0.103 * k, -0.005, hd[2] + 0.14),
          rot=(0, 90, 0), bone="head")
    o("ECHO_crest", L.box(0.03, 0.22, 0.05, top=(1, 0.4), shift=(0, 0.06)), silver, loc=(0, 0.05, hd[2] + 0.27),
      rot=(-15, 0, 0), bone="head", bevel=0.006)
    L.along("ECHO_ponytail", L.box(0.05, 0.035, 0.6, top=(2.4, 1.6)), silver, (0, 0.27, hd[2] - 0.42),
            (0, 0.13, hd[2] + 0.17), "head", bevel=0.01)
    L.along("ECHO_ponytail_light", L.box(0.012, 0.04, 0.4), purple, (0, 0.265, hd[2] - 0.3), (0, 0.16, hd[2] + 0.1), "head")
    L.scale_bone_parts("head", hd, 1.3)
    L.scale_bone_parts("visor", hd, 1.3)
    # arms: slim, holo interface panels
    for sd, k in (("l", 1), ("r", -1)):
        ua = B["upperarm_" + sd]; fa = B["forearm_" + sd]; hn = B["hand_" + sd]
        sh = ua[0]
        o("ECHO_pauldron_" + sd, L.uvs(0.085, 10, 6), white, loc=(sh[0] + 0.03 * k, 0, sh[2] + 0.02), scale=(1.2, 1.1, 0.75),
          bone="upperarm_" + sd, smooth=True)
        o("ECHO_pauldron_trim_" + sd, L.box(0.14, 0.17, 0.02), silver, loc=(sh[0] + 0.05 * k, 0, sh[2] - 0.04),
          rot=(0, -20 * k, 0), bone="upperarm_" + sd, bevel=0.005)
        L.along("ECHO_upperarm_" + sd, L.prism(8, 0.04, 0.34, r2=0.046), body, ua[0], ua[1], "upperarm_" + sd, smooth=True)
        o("ECHO_elbow_" + sd, L.ico(0.045, 1), silver, loc=fa[0], bone="forearm_" + sd)
        L.along("ECHO_forearm_" + sd, L.prism(8, 0.05, 0.3, r2=0.072), white, fa[0], fa[1], "forearm_" + sd, bevel=0.0, smooth=True)
        L.along("ECHO_cuff_light_" + sd, L.prism(8, 0.075, 0.02), purple, fa[0], fa[1], "forearm_" + sd, u=0.85)
        L.along("ECHO_hand_" + sd, L.box(0.065, 0.08, 0.1, top=(0.8, 0.8)), silver, hn[0], hn[1], "hand_" + sd, bevel=0.01)
        hb = B["holo_" + sd][0]
        o("ECHO_holo_" + sd, L.box(0.02, 0.24, 0.17), panel, loc=(hb[0] + 0.03 * k, hb[1], hb[2] + 0.05), rot=(0, 0, 20 * k),
          bone="holo_" + sd)
        for i in range(3):
            o("ECHO_holo_line_%s%d" % (sd, i), L.box(0.022, 0.18 - i * 0.04, 0.012), pline,
              loc=(hb[0] + 0.03 * k, hb[1] - 0.01, hb[2] + 0.1 - i * 0.045), rot=(0, 0, 20 * k), bone="holo_" + sd)
    # three irregular floating geometric rings (each its own bone)
    specs = [("ring_1", 7, 0.4, 0.29, 3, 0.0, (6, 0, 0)), ("ring_2", 5, 0.27, 0.18, 11, 0.4, (4, 0, -28)),
             ("ring_3", 9, 0.3, 0.21, 23, 0.2, (8, 0, 32))]
    for bn, n, r0, r1, sd_, rot, er in specs:
        bp = B[bn][0]
        outer = irregular(n, r0, 0.12, sd_, rot)
        inner = [(x * r1 / r0, z * r1 / r0) for x, z in outer]  # wide band
        o("ECHO_" + bn, L.frame_ring(outer, inner, 0.03), ringm, loc=bp, rot=er, bone=bn)
        edge_o = outer
        edge_i = [(x * 0.94, z * 0.94) for x, z in outer]
        o("ECHO_" + bn + "_edge", L.frame_ring(edge_o, edge_i, 0.036), ringe, loc=bp, rot=er, bone=bn)
        for j, (x, z) in enumerate(outer[::2]):
            o("ECHO_%s_node%d" % (bn, j), L.prism(4, 0.025, 0.05), ringe, loc=(bp[0] + x, bp[1], bp[2] + z), rot=(90, 45, 0),
              bone=bn)
    # legs: streamlined, pointed feet
    for sd, k in (("l", 1), ("r", -1)):
        th = B["thigh_" + sd]; sn = B["shin_" + sd]; ft = B["foot_" + sd]
        L.along("ECHO_thigh_" + sd, L.prism(8, 0.07, 0.42, r2=0.1), body, th[1], th[0], "thigh_" + sd, smooth=True)
        L.along("ECHO_thigh_plate_" + sd, L.box(0.1, 0.05, 0.28, top=(1.2, 1)), white, L.add(th[0], (0.02 * k, -0.07, -0.05)),
                L.add(th[1], (0.0, -0.07, 0.08)), "thigh_" + sd, bevel=0.012)
        o("ECHO_knee_" + sd, L.prism(4, 0.05, 0.04), silver, loc=(sn[0][0], sn[0][1] - 0.07, sn[0][2]), rot=(90, 45, 0),
          bone="shin_" + sd)
        L.along("ECHO_shin_" + sd, L.prism(8, 0.05, 0.46, r2=0.082), white, sn[1], sn[0], "shin_" + sd, smooth=True)
        L.along("ECHO_shin_light_" + sd, L.box(0.012, 0.012, 0.24), purple, L.add(sn[0], (0, -0.075, -0.1)),
                L.add(sn[1], (0, -0.045, 0.14)), "shin_" + sd)
        o("ECHO_foot_" + sd, L.box(0.08, 0.26, 0.07, top=(0.6, 0.5), shift=(0, -0.04)), silver,
          loc=(ft[0][0], ft[0][1] - 0.07, 0.035), bone="foot_" + sd, bevel=0.01)
    # fx: data bolt, cast grid, data shards
    fx = []
    fx.append(o("ECHO_fx_bolt", L.prism(4, 0.08, 0.16, r2=0.0), fxm, loc=(0.5, -0.6, 1.3), rot=(0, 90, 0), collection="COL_VFX").name)
    fx.append(o("ECHO_fx_trail", L.box(0.5, 0.01, 0.03, top=(0.1, 1)), fxm, loc=(0.3, -0.6, 1.3), collection="COL_VFX").name)
    fx.append(o("ECHO_fx_grid", L.hexgrid_disc(0.78, 0.11), fxm, loc=(0, 0, 0.02), collection="COL_VFX").name)
    for i in range(6):
        a = i * math.tau / 6
        fx.append(o("ECHO_fx_shard_%d" % i, L.box(0.06, 0.06, 0.06), fxm,
                    loc=(0.55 * math.cos(a), 0.35 * math.sin(a), 1.7 + 0.25 * math.sin(a * 2)), rot=(30 * i, 45, 15 * i),
                    collection="COL_VFX").name)
    return fx


# ------------------------------------------------------------------ poses
def stance(k=1.0):
    return {
        "upperarm_l": {"rx": -8 * k, "ry": -12 * k}, "forearm_l": {"rx": -36 * k, "ry": 6 * k},
        "upperarm_r": {"rx": -4 * k, "ry": 14 * k}, "forearm_r": {"rx": -22 * k},
        "hips": {"ry": 3 * k}, "chest": {"ry": -2 * k}, "head": {"ry": 4 * k, "rx": -3 * k},
        "thigh_l": {"rx": -6 * k, "ry": -2 * k}, "thigh_r": {"rx": 4 * k, "ry": 4 * k},
        "shin_l": {"rx": 8 * k},
    }


def rings(t, spread=0.0, speed=1.0):
    p = t * PI2 * speed
    out = {}
    dirs = [(0.0, 1.0), (1.0, -0.3), (-1.0, -0.5)]
    for i, (dx, dz) in enumerate(dirs):
        out["ring_%d" % (i + 1)] = {
            "loc": (dx * 0.3 * spread, 0.1 * spread, 0.04 * S(p + i * 2.1) + dz * 0.35 * spread),
            "ry": (40 + 15 * i) * t * speed * (1 if i % 2 == 0 else -1) * 3 + 25 * spread * (i - 1),
            "s": 1.0 + 0.45 * spread}
    return out


def holo(k):
    return {"holo_l": {"s": max(k, 0.001)}, "holo_r": {"s": max(k, 0.001)}}


def idle(t):
    p = t * PI2
    return merge(idle_body(t, 1.0), stance(), rings(t), holo(0.9 + 0.1 * S(p * 2)),
                 {"root": {"loc": (0, 0, 0.012 * S(p))}, "core": {"s": 1.0 + 0.08 * S(p)},
                  "_em": {"ECHO_core": 0.8 + 0.35 * (0.5 + 0.5 * S(p)), "ECHO_holo_lines": 0.7 + 0.3 * abs(S(p * 3)),
                          "ECHO_ring_edge": 0.85 + 0.15 * S(p + 1)}})


def walk(t):
    p = t * PI2
    return merge(walk_legs(p, amp=24, knee=42, bob=0.03, arms=12), stance(0.6), rings(t, speed=1.0), holo(0.8),
                 {"hips": {"rz": 4 * S(p)}, "core": {"s": 1.0 + 0.05 * S(2 * p)}})


def attack(t):
    # left hand thrusts forward, holo panel flares, a data bolt flies out
    reach = seg(t, [(0, 0), (0.3, 0.55), (0.46, 1.0), (0.72, 0.9), (1, 0)])
    pose = merge(stance(1 - reach), idle_body(t * 0.3, 0.5), rings(t * 0.5), holo(0.9 + 0.5 * reach), {
        "chest": {"rz": 16 * reach}, "spine": {"rz": 8 * reach},
        "upperarm_l": {"rx": -78 * reach, "ry": -6 * reach}, "forearm_l": {"rx": -8 * reach},
        "hand_l": {"rx": 30 * reach},
        "upperarm_r": {"rx": 16 * reach, "ry": 10 * reach}, "forearm_r": {"rx": -30 * reach},
        "thigh_l": {"rx": -12 * reach}, "thigh_r": {"rx": 10 * reach},
        "_em": {"ECHO_holo_panel": 1.0 + 1.2 * reach, "ECHO_holo_lines": 1.0 + 1.0 * reach, "ECHO_core": 1.0 + 0.4 * reach}})
    if 0.4 < t < 0.85:
        u = (t - 0.4) / 0.45
        x = 0.62 + 0.55 * u
        pose["_fx"] = {"ECHO_fx_bolt": {"s": 1.0 + 0.3 * u, "loc": (x, -0.62 - 0.3 * u, 1.36)},
                       "ECHO_fx_trail": {"s": (0.8 + 0.4 * u, 1, 1), "loc": (x - 0.26 - 0.1 * u, -0.62 - 0.3 * u, 1.36)}}
    return pose


def cast(t):
    # arms raised, rings spread out, the ground grid lights up
    up = seg(t, [(0, 0), (0.3, 0.6), (0.52, 1.0), (0.82, 1.0), (1, 0)])
    spread = seg(t, [(0, 0), (0.25, 0.2), (0.56, 1.0), (0.84, 1.0), (1, 0)])
    pose = merge(stance(1 - up), rings(t * 1.5, spread=spread, speed=1.4), holo(1.0 + 0.5 * up), {
        "root": {"loc": (0, 0, 0.1 * spread)},
        "chest": {"rx": -8 * up}, "head": {"rx": -12 * up},
        "upperarm_l": {"ry": -115 * up, "rx": -20 * up}, "forearm_l": {"ry": -20 * up},
        "upperarm_r": {"ry": 115 * up, "rx": -20 * up}, "forearm_r": {"ry": 20 * up},
        "thigh_l": {"ry": -6 * up}, "thigh_r": {"ry": 6 * up}, "shin_l": {"rx": 14 * up}, "foot_l": {"rx": 20 * up},
        "core": {"s": 1.0 + 0.4 * spread},
        "_em": {"ECHO_core": 1.0 + 1.4 * spread, "ECHO_ring_edge": 1.0 + 0.8 * spread, "ECHO_ring": 1.0 + 0.6 * spread,
                "ECHO_holo_panel": 1.0 + 0.8 * up}})
    g = seg(t, [(0, 0), (0.5, 0.0), (0.62, 0.9), (0.85, 1.05), (1, 1.1)])
    fx = {}
    if t > 0.5:
        fx["ECHO_fx_grid"] = {"s": g}
        pose["_em"]["ECHO_fx"] = max(0.0, 1.2 - max(0.0, t - 0.74) * 4.0)
    if 0.3 < t < 0.9:
        k = seg(t, [(0.3, 0.0), (0.5, 1.0), (0.78, 1.0), (0.9, 0.0)])
        for i in range(6):
            fx["ECHO_fx_shard_%d" % i] = {"s": k}
    pose["_fx"] = fx
    return pose


CFG = {
    "id": "echo", "name": "ECHO", "height": H_, "width": W_, "extra_bones": EXTRA, "yaw_body": 16.0,
    "energy": PURPLE, "rim": (0.7, 0.45, 1.0), "rim_k": 2.4, "key": 2.5, "glow": 0.8,
    "view": {"frame_w": 4.2, "frame_h": 4.2, "cx": 0.1, "cz": 1.45, "yaw": 18.0, "pitch": 14.0, "res": 374},
    "concept_cam": {"loc": (1.5, -4.6, 1.0), "target": (0.1, 0, 1.12), "lens": 50},
    "portrait_cam": {"loc": (0.45, -1.45, 1.98), "target": (0.02, 0, 1.89), "lens": 55},
    "anims": {
        "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
        "walk": {"fn": walk, "frames": 24, "loop": True},
        "attack": {"fn": attack, "frames": 16, "impact": 0.5},
        "cast": {"fn": cast, "frames": 22, "impact": 0.6},
    },
}
