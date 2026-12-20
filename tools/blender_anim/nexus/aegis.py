# AEGIS — heavy symmetric quantum-guard armour (dark-blue metal, silver edges, cyan energy).
import math
from lib import seg, merge, idle_body, walk_legs, crouch, PI2, S, C

H_ = 2.4
W_ = 1.22
s = H_ / 2.2
WW = W_ * s
CYAN = (0.12, 0.85, 1.0)

# extra bones (absolute coordinates, character faces -Y, _l on +X)
EXTRA = {
    "core": ((0, -0.26 * s, 1.60 * s), (0, -0.36 * s, 1.60 * s), "chest"),
    "shield": ((0.47 * WW, -0.10, 1.05 * s), (0.47 * WW, -0.10, 1.25 * s), "forearm_l"),
    "mod_1": ((0.56, 0.30, 2.12), (0.56, 0.30, 2.30), "chest"),
    "mod_2": ((-0.56, 0.30, 2.12), (-0.56, 0.30, 2.30), "chest"),
    "mod_3": ((0.66, 0.32, 1.55), (0.66, 0.32, 1.73), "chest"),
    "mod_4": ((-0.66, 0.32, 1.55), (-0.66, 0.32, 1.73), "chest"),
}


def build(L, rig):
    B = rig.bones
    navy = L.metal("AEGIS_armor_navy", (0.022, 0.045, 0.12), 0.6, 0.36)
    navy2 = L.metal("AEGIS_armor_navy_light", (0.04, 0.08, 0.19), 0.55, 0.4)
    silver = L.metal("AEGIS_trim_silver", (0.78, 0.82, 0.88), 0.75, 0.24)
    joint = L.metal("AEGIS_joint_grey", (0.06, 0.065, 0.075), 0.4, 0.5)
    cyan = L.emit("AEGIS_energy_cyan", CYAN, 1.7)
    core = L.emit("AEGIS_core", (0.3, 0.95, 1.0), 2.4)
    shield_holo = L.holo("AEGIS_shield_holo", CYAN, alpha=0.34, strength=0.9)
    grid = L.emit("AEGIS_shield_grid", CYAN, 1.4)
    fxm = L.holo("AEGIS_fx", CYAN, alpha=0.85, strength=1.7)
    o = L.obj
    hz = lambda b: B[b][0]
    tz = lambda b: B[b][1]

    # ---- pelvis / waist
    hp = hz("hips")
    o("AEGIS_pelvis", L.box(0.50 * WW, 0.34, 0.26, top=(1.08, 1.05)), navy, loc=(0, 0.0, hp[2] - 0.03), bone="hips", bevel=0.02)
    o("AEGIS_belt", L.box(0.56 * WW, 0.38, 0.06), silver, loc=(0, 0, hp[2] + 0.1), bone="hips", bevel=0.01)
    o("AEGIS_buckle", L.prism(6, 0.055, 0.04, rot=math.pi / 6), cyan, loc=(0, -0.2, hp[2] + 0.1), rot=(90, 0, 0), bone="hips")
    for k in (1, -1):
        o("AEGIS_tasset_" + ("l" if k > 0 else "r"), L.box(0.2, 0.06, 0.26, top=(1.2, 1)), navy2,
          loc=(0.16 * k * WW, -0.17, hp[2] - 0.12), rot=(-8, 6 * k, 0), bone="hips", bevel=0.012)
        o("AEGIS_hipplate_" + ("l" if k > 0 else "r"), L.box(0.07, 0.28, 0.3), navy,
          loc=(0.30 * k * WW, 0, hp[2] - 0.08), rot=(0, -14 * k, 0), bone="hips", bevel=0.012)
    # ---- abdomen
    sp = hz("spine")
    o("AEGIS_abdomen", L.box(0.40 * WW, 0.30, 0.26, top=(1.25, 1.1)), joint, loc=(0, 0.02, sp[2] + 0.12), bone="spine", bevel=0.02)
    for i in range(3):
        o("AEGIS_abplate_%d" % i, L.box(0.26 * WW - i * 0.01, 0.05, 0.065), navy2, loc=(0, -0.17, sp[2] + 0.05 + i * 0.08),
          rot=(-6, 0, 0), bone="spine", bevel=0.01)
    # ---- chest (V shaped)
    ch = hz("chest")
    o("AEGIS_chest", L.box(0.62 * WW, 0.44, 0.44, top=(1.22, 1.0), shift=(0, 0.02)), navy, loc=(0, 0.02, ch[2] + 0.2),
      bone="chest", bevel=0.03)
    o("AEGIS_chest_plate", L.box(0.50 * WW, 0.06, 0.34, top=(1.25, 1)), navy2, loc=(0, -0.22, ch[2] + 0.22), rot=(-8, 0, 0),
      bone="chest", bevel=0.015)
    for k in (1, -1):
        o("AEGIS_chest_edge_" + ("l" if k > 0 else "r"), L.box(0.05, 0.07, 0.36), silver,
          loc=(0.24 * k * WW, -0.235, ch[2] + 0.22), rot=(-8, -22 * k, 0), bone="chest", bevel=0.01)
    o("AEGIS_collar", L.box(0.40 * WW, 0.30, 0.08, top=(0.8, 0.8)), silver, loc=(0, 0.02, ch[2] + 0.46), bone="chest", bevel=0.015)
    # hex core in a silver frame
    cz = B["core"][0]
    o("AEGIS_core_frame", L.prism(6, 0.13, 0.07, rot=math.pi / 6), silver, loc=(cz[0], cz[1] + 0.04, cz[2]), rot=(90, 0, 0),
      bone="chest", bevel=0.01)
    o("AEGIS_core", L.prism(6, 0.095, 0.08, r2=0.07, rot=math.pi / 6), core, loc=(cz[0], cz[1] + 0.01, cz[2]), rot=(90, 0, 0),
      bone="core")
    # back pack (anchor of the modules)
    o("AEGIS_backpack", L.box(0.44 * WW, 0.22, 0.42, top=(1.1, 0.9)), joint, loc=(0, 0.26, ch[2] + 0.2), bone="chest", bevel=0.02)
    o("AEGIS_backpack_glow", L.box(0.30 * WW, 0.03, 0.05), cyan, loc=(0, 0.375, ch[2] + 0.26), bone="chest")
    # ---- head: half-open helmet, single cyan scanner eye
    hd = hz("head")
    o("AEGIS_neck", L.prism(8, 0.09, 0.12), joint, loc=(0, 0.01, hd[2] + 0.0), bone="head")
    o("AEGIS_helmet", L.box(0.26, 0.30, 0.24, top=(0.86, 0.88), shift=(0, 0.02)), navy, loc=(0, 0.03, hd[2] + 0.17),
      bone="head", bevel=0.03)
    o("AEGIS_face", L.box(0.17, 0.1, 0.13), joint, loc=(0, -0.11, hd[2] + 0.13), bone="head", bevel=0.01)
    o("AEGIS_eye", L.prism(10, 0.04, 0.03), cyan, loc=(0.02, -0.165, hd[2] + 0.165), rot=(90, 0, 0), bone="head")
    o("AEGIS_eye_slit", L.box(0.15, 0.02, 0.022), cyan, loc=(0.0, -0.16, hd[2] + 0.165), bone="head")
    for k in (1, -1):
        o("AEGIS_cheek_" + ("l" if k > 0 else "r"), L.box(0.05, 0.2, 0.16, top=(1, 0.7)), silver,
          loc=(0.13 * k, -0.05, hd[2] + 0.1), rot=(0, 0, -12 * k), bone="head", bevel=0.01)
        o("AEGIS_antenna_" + ("l" if k > 0 else "r"), L.box(0.03, 0.18, 0.05), silver,
          loc=(0.15 * k, 0.08, hd[2] + 0.24), rot=(-20, 0, 0), bone="head", bevel=0.005)
    o("AEGIS_crest", L.box(0.04, 0.28, 0.08, top=(1, 0.7)), silver, loc=(0, 0.02, hd[2] + 0.31), bone="head", bevel=0.008)
    o("AEGIS_visor_brow", L.box(0.24, 0.06, 0.05), silver, loc=(0, -0.13, hd[2] + 0.235), rot=(15, 0, 0), bone="head", bevel=0.01)
    L.scale_bone_parts("head", hz("head"), 1.3)
    # ---- arms
    for sd, k in (("l", 1), ("r", -1)):
        ua = B["upperarm_" + sd]; fa = B["forearm_" + sd]; hn = B["hand_" + sd]
        # pauldron: big layered plate
        sh = ua[0]
        o("AEGIS_pauldron_" + sd, L.box(0.36, 0.42, 0.18, top=(0.75, 0.85)), navy,
          loc=(sh[0] + 0.07 * k, 0.0, sh[2] + 0.1), rot=(0, -24 * k, 0), bone="upperarm_" + sd, bevel=0.03)
        o("AEGIS_pauldron_edge_" + sd, L.box(0.40, 0.46, 0.05), silver,
          loc=(sh[0] + 0.1 * k, 0.0, sh[2] + 0.0), rot=(0, -28 * k, 0), bone="upperarm_" + sd, bevel=0.012)
        o("AEGIS_pauldron_glow_" + sd, L.box(0.03, 0.30, 0.03), cyan,
          loc=(sh[0] + 0.2 * k, 0.0, sh[2] + 0.06), rot=(0, -24 * k, 0), bone="upperarm_" + sd)
        L.along("AEGIS_upperarm_" + sd, L.prism(8, 0.085, 0.36, r2=0.095), joint, ua[0], ua[1], "upperarm_" + sd)
        L.along("AEGIS_bicep_" + sd, L.box(0.17, 0.19, 0.2), navy2, ua[0], ua[1], "upperarm_" + sd, u=0.62, bevel=0.015)
        o("AEGIS_elbow_" + sd, L.ico(0.085, 1), silver, loc=fa[0], bone="forearm_" + sd)
        L.along("AEGIS_forearm_" + sd, L.box(0.19, 0.2, 0.32, top=(1.15, 1.15)), navy, fa[0], fa[1], "forearm_" + sd,
                u=0.52, bevel=0.02)
        L.along("AEGIS_forearm_glow_" + sd, L.box(0.03, 0.21, 0.2), cyan, L.add(fa[0], (0.095 * k, 0, 0)),
                L.add(fa[1], (0.1 * k, 0, 0)), "forearm_" + sd)
        L.along("AEGIS_hand_" + sd, L.box(0.12, 0.13, 0.13), joint, hn[0], hn[1], "hand_" + sd, bevel=0.015)
    # ---- quantum shield (left arm): big hexagon, silver frame + translucent cyan plate + hex grid
    sb = B["shield"][0]
    R = 0.52
    hexo = [(R * math.cos(a), R * math.sin(a)) for a in [math.pi / 2 + i * math.pi / 3 for i in range(6)]]
    hexi = [(0.86 * x, 0.86 * z) for x, z in hexo]
    sx, sy, szz = sb[0] + 0.12, sb[1] - 0.14, sb[2] + 0.08
    rz = -28
    o("AEGIS_shield_frame", L.frame_ring(hexo, hexi, 0.06), silver, loc=(sx, sy, szz), rot=(0, 0, rz), bone="shield", bevel=0.01)
    o("AEGIS_shield_rim_glow", L.frame_ring(hexi, [(0.82 * x, 0.82 * z) for x, z in hexo], 0.065), cyan,
      loc=(sx, sy, szz), rot=(0, 0, rz), bone="shield")
    o("AEGIS_shield_plate", L.plate(hexi, 0.02), shield_holo, loc=(sx, sy, szz), rot=(0, 0, rz), bone="shield")
    g = L.hexgrid_disc(0.42, 0.085, name="g")
    o("AEGIS_shield_grid", g, grid, loc=(sx, sy - 0.014, szz), rot=(90, 0, rz), bone="shield")
    o("AEGIS_shield_boss", L.prism(6, 0.1, 0.07, r2=0.075, rot=math.pi / 6), silver, loc=(sx, sy - 0.04, szz),
      rot=(90, 0, rz), bone="shield", bevel=0.01)
    o("AEGIS_shield_emitter", L.box(0.12, 0.16, 0.22), joint, loc=(sb[0] + 0.03, sb[1] + 0.02, sb[2] + 0.05), bone="shield",
      bevel=0.015)
    # ---- back defence modules (hex-faced pods), each on its own bone
    for i in range(1, 5):
        mb = B["mod_%d" % i][0]
        k = 1 if mb[0] > 0 else -1
        up = mb[2] > 2.0
        o("AEGIS_module_%d" % i, L.box(0.22, 0.16, 0.40 if up else 0.34, top=(0.62, 0.8)), navy2, loc=mb,
          rot=(0, (-30 if up else -12) * k, 0), bone="mod_%d" % i, bevel=0.02)
        o("AEGIS_module_edge_%d" % i, L.box(0.25, 0.1, 0.05), silver, loc=(mb[0], mb[1] - 0.02, mb[2] - 0.17),
          rot=(0, (-30 if up else -12) * k, 0), bone="mod_%d" % i, bevel=0.008)
        o("AEGIS_module_eye_%d" % i, L.prism(6, 0.07, 0.03, rot=math.pi / 6), cyan, loc=(mb[0], mb[1] - 0.09, mb[2] + 0.02),
          rot=(90, 0, 0), bone="mod_%d" % i)
    # ---- legs: heavy, thruster heels
    for sd, k in (("l", 1), ("r", -1)):
        th = B["thigh_" + sd]; sn = B["shin_" + sd]; ft = B["foot_" + sd]
        L.along("AEGIS_thigh_" + sd, L.box(0.22, 0.25, 0.44, top=(0.85, 0.9)), navy, th[1], th[0], "thigh_" + sd, u=0.5,
                bevel=0.02)
        L.along("AEGIS_thigh_side_" + sd, L.box(0.05, 0.22, 0.3), navy2, L.add(th[0], (0.12 * k, 0, -0.06)),
                L.add(th[1], (0.12 * k, 0, 0.06)), "thigh_" + sd, bevel=0.01)
        o("AEGIS_knee_" + sd, L.box(0.18, 0.12, 0.16, top=(0.8, 1)), silver, loc=(sn[0][0], sn[0][1] - 0.13, sn[0][2] + 0.02),
          bone="shin_" + sd, bevel=0.015)
        L.along("AEGIS_shin_" + sd, L.box(0.21, 0.24, 0.44, top=(1.25, 1.15)), navy, sn[1], sn[0], "shin_" + sd, u=0.5,
                bevel=0.02)
        o("AEGIS_shin_glow_" + sd, L.box(0.03, 0.02, 0.24), cyan, loc=(sn[0][0], sn[0][1] - 0.15, sn[0][2] - 0.22),
          bone="shin_" + sd)
        o("AEGIS_thruster_" + sd, L.prism(8, 0.07, 0.14, r2=0.05), joint, loc=(sn[1][0], sn[1][1] + 0.14, sn[1][2] + 0.16),
          rot=(-25, 0, 0), bone="shin_" + sd)
        o("AEGIS_thruster_glow_" + sd, L.prism(8, 0.05, 0.02), cyan, loc=(sn[1][0], sn[1][1] + 0.165, sn[1][2] + 0.09),
          rot=(-25, 0, 0), bone="shin_" + sd)
        o("AEGIS_foot_" + sd, L.box(0.21, 0.36, 0.11, top=(0.9, 0.8), shift=(0, 0.03)), navy2,
          loc=(ft[0][0], ft[0][1] - 0.08, 0.055), bone="foot_" + sd, bevel=0.02)
        o("AEGIS_toe_" + sd, L.box(0.2, 0.06, 0.07), silver, loc=(ft[0][0], ft[0][1] - 0.25, 0.045), bone="foot_" + sd,
          bevel=0.01)
    # ---- fx (sheet-only accents): bash ring, ground hex matrix
    fx = []
    fx.append(o("AEGIS_fx_bash", L.frame_ring([(0.5 * math.cos(a), 0.5 * math.sin(a)) for a in [i * math.pi / 3 + math.pi / 2 for i in range(6)]],
                                             [(0.38 * math.cos(a), 0.38 * math.sin(a)) for a in [i * math.pi / 3 + math.pi / 2 for i in range(6)]],
                                             0.02), fxm, loc=(0.75, -0.75, 1.2), rot=(0, 0, -28), collection="COL_VFX").name)
    fx.append(o("AEGIS_fx_ground", L.hexgrid_disc(0.85, 0.12), fxm, loc=(0, 0, 0.02), collection="COL_VFX").name)
    fx.append(o("AEGIS_fx_dome", L.frame_ring([(0.95 * math.cos(a), 0.95 * math.sin(a)) for a in [i * math.pi / 3 + math.pi / 2 for i in range(6)]],
                                             [(0.89 * math.cos(a), 0.89 * math.sin(a)) for a in [i * math.pi / 3 + math.pi / 2 for i in range(6)]],
                                             0.02), fxm, loc=(0.1, -0.3, 1.3), rot=(0, 0, -20), collection="COL_VFX").name)
    return fx


# ------------------------------------------------------------------ poses
def stance(k=1.0):
    """guard stance: shield arm forward, shield upright beside the body"""
    return {
        "upperarm_l": {"rx": -14 * k, "ry": -10 * k},
        "forearm_l": {"rx": -48 * k, "ry": 6 * k},
        "shield": {"rx": 58 * k, "rz": -6 * k},
        "upperarm_r": {"rx": -6 * k, "ry": 10 * k},
        "forearm_r": {"rx": -24 * k},
        "thigh_l": {"ry": -4 * k}, "thigh_r": {"ry": 4 * k},
        "shin_l": {"ry": 4 * k}, "shin_r": {"ry": -4 * k},
    }


def modules(t, spread=0.0, speed=1.0):
    p = t * PI2 * speed
    out = {}
    for i, (sx, sz) in enumerate(((1, 1), (-1, 1), (1, -1), (-1, -1))):
        ph = p + i * 1.6
        out["mod_%d" % (i + 1)] = {
            "loc": (sx * (0.03 * S(ph * 0.5) ** 2 + 0.26 * spread), 0.08 * spread, 0.035 * S(ph) + sz * 0.22 * spread + 0.08 * spread),
            "ry": -sx * (4 * S(ph + 0.7) + 28 * spread), "rx": 3 * C(ph)}
    return out


def idle(t):
    p = t * PI2
    return merge(idle_body(t, 1.25), stance(), modules(t),
                 {"shield": {"loc": (0, 0, 0.01 * S(p + 1))}, "core": {"s": 1.0 + 0.06 * S(p)},
                  "_em": {"AEGIS_core": 0.8 + 0.35 * (0.5 + 0.5 * S(p)), "AEGIS_shield_grid": 0.8 + 0.25 * S(p + 1.2),
                          "AEGIS_energy_cyan": 0.9 + 0.15 * S(p)}})


def walk(t):
    p = t * PI2
    w = walk_legs(p, amp=22, knee=40, bob=0.05, arms=0)
    w["upperarm_l"] = {}; w["forearm_l"] = {}
    return merge(w, stance(), modules(t * 2),
                 {"upperarm_r": {"rx": -14 * S(p)}, "shield": {"loc": (0, 0, 0.015 * C(2 * p))},
                  "chest": {"rx": 4}, "core": {"s": 1.0 + 0.04 * S(2 * p)},
                  "_em": {"AEGIS_core": 1.0 + 0.2 * S(2 * p)}})


def attack(t):
    # 0..0.34 wind back, 0.34..0.46 bash forward, hold, recover
    wind = seg(t, [(0, 0), (0.32, 1.0), (0.42, -0.2), (1, 0)])
    hit = seg(t, [(0, 0), (0.32, 0), (0.44, 1.0), (0.66, 0.9), (1, 0)])
    pose = merge(stance(1.0 - 0.6 * hit), idle_body(t * 0.3, 0.6), modules(t * 0.5, spread=0.15 * hit),
                 {"hips": {"loc": (0.02 * hit, -0.1 * hit + 0.04 * wind, -0.03 * (hit + wind)), "rz": -10 * wind + 16 * hit},
                  "chest": {"rz": -16 * wind + 22 * hit, "rx": 3 * wind + 6 * hit},
                  "upperarm_l": {"rx": 14 * wind - 62 * hit, "ry": -6 * hit},
                  "forearm_l": {"rx": -10 * wind + 14 * hit},
                  "shield": {"rx": -12 * wind + 8 * hit, "loc": (0.04 * hit, -0.08 * hit, 0.03 * hit)},
                  "upperarm_r": {"rx": 20 * hit - 8 * wind, "ry": 8 * hit},
                  "thigh_l": {"rx": -24 * hit}, "shin_l": {"rx": 18 * hit}, "thigh_r": {"rx": 14 * hit},
                  "_em": {"AEGIS_shield_grid": 1.0 + 1.6 * hit, "AEGIS_shield_holo": 1.0 + 1.0 * hit,
                          "AEGIS_core": 1.0 + 0.6 * hit}})
    b = seg(t, [(0, 0), (0.4, 0), (0.46, 0.6), (0.6, 1.25), (0.72, 1.5)])
    if 0.4 < t < 0.72:
        pose["_fx"] = {"AEGIS_fx_bash": {"s": b, "loc": (0.8, -0.86, 1.5)}}
        pose["_em"]["AEGIS_fx"] = max(0.0, 1.2 - (t - 0.46) * 4.0)
    return pose


def cast(t):
    # raise shield overhead, modules spread wide, ground hex matrix at impact
    up = seg(t, [(0, 0), (0.22, 0.3), (0.5, 1.0), (0.8, 1.0), (1, 0)])
    spread = seg(t, [(0, 0), (0.3, 0.2), (0.56, 1.0), (0.82, 1.0), (1, 0)])
    ck = seg(t, [(0, 0), (0.25, 0.35), (0.45, 0), (1, 0)])
    pose = merge(stance(1 - up), crouch(ck * 0.8 + up * 0.15), modules(t * 2, spread=spread),
                 {"chest": {"rx": -6 * up, "rz": 6 * up}, "head": {"rx": -10 * up},
                  "upperarm_l": {"rx": -150 * up, "ry": -18 * up},
                  "forearm_l": {"rx": -20 * up},
                  "shield": {"rx": 70 * up, "rz": 10 * up},
                  "upperarm_r": {"rx": -40 * up, "ry": 30 * up}, "forearm_r": {"rx": -40 * up},
                  "core": {"s": 1.0 + 0.35 * spread},
                  "_em": {"AEGIS_core": 1.0 + 1.6 * spread, "AEGIS_energy_cyan": 1.0 + 0.6 * spread,
                          "AEGIS_shield_grid": 1.0 + 1.2 * up, "AEGIS_shield_holo": 1.0 + 0.8 * up}})
    g = seg(t, [(0, 0), (0.5, 0.0), (0.6, 0.9), (0.82, 1.05), (1, 1.1)])
    if t > 0.5:
        pose["_fx"] = {"AEGIS_fx_ground": {"s": g}, "AEGIS_fx_dome": {"s": 0.6 + 0.4 * g}}
        pose["_em"]["AEGIS_fx"] = max(0.0, 1.2 - max(0.0, t - 0.72) * 4.5)
    return pose


CFG = {
    "id": "aegis", "name": "AEGIS", "height": H_, "width": W_, "extra_bones": EXTRA, "yaw_body": 16.0,
    "energy": CYAN, "rim": (0.35, 0.85, 1.0), "rim_k": 4.5, "key": 3.4,
    "view": {"frame_w": 4.6, "frame_h": 4.6, "cx": 0.15, "cz": 1.55, "yaw": 18.0, "pitch": 14.0, "res": 408},
    "concept_cam": {"loc": (1.5, -4.9, 1.1), "target": (0.15, 0, 1.22), "lens": 50},
    "portrait_cam": {"loc": (0.5, -1.75, 2.32), "target": (0.06, 0, 2.17), "lens": 55},
    "anims": {
        "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
        "walk": {"fn": walk, "frames": 24, "loop": True},
        "attack": {"fn": attack, "frames": 16, "impact": 0.44},
        "cast": {"fn": cast, "frames": 22, "impact": 0.58},
    },
}
