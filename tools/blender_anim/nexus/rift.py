# RIFT — light asymmetric assault armour (black metal, deep-red / orange-red energy, dual plasma blades).
import math
from lib import seg, merge, idle_body, walk_legs, crouch, PI2, S, C

H_ = 2.2
W_ = 0.95
s = H_ / 2.2
WW = W_ * s
RED = (1.0, 0.1, 0.06)
ORANGE = (1.0, 0.38, 0.06)

EXTRA = {
    "core": ((0, -0.2, 1.56), (0, -0.3, 1.56), "chest"),
    "blade_l": ((0.42 * WW, -0.08, 0.88), (0.42 * WW, -0.4, 0.70), "hand_l"),
    "blade_r": ((-0.42 * WW, -0.08, 0.88), (-0.42 * WW, -0.4, 0.70), "hand_r"),
    "thruster_l": ((0.17, 0.22, 1.68), (0.42, 0.36, 1.46), "chest"),
    "thruster_r": ((-0.17, 0.22, 1.68), (-0.42, 0.36, 1.46), "chest"),
}


def blade_mesh(L, length=0.95, w=0.075):
    # long curved plasma edge along -Z (pointing down from the hilt), slightly curved forward
    pts = []
    n = 7
    for i in range(n + 1):
        u = i / n
        z = -0.06 - length * u
        x = w * (1 - u ** 1.6) + 0.02 * math.sin(u * math.pi)
        pts.append((x, z))
    back = []
    for i in range(n, -1, -1):
        u = i / n
        z = -0.06 - length * u * 0.96
        x = -w * 0.55 * (1 - u ** 1.2)
        back.append((x, z))
    return L.plate(pts + back[1:], 0.025, name="blade")


def build(L, rig):
    B = rig.bones
    black = L.metal("RIFT_armor_black", (0.025, 0.025, 0.03), 0.65, 0.3)
    black2 = L.metal("RIFT_armor_graphite", (0.06, 0.058, 0.062), 0.6, 0.34)
    joint = L.metal("RIFT_joint_grey", (0.09, 0.09, 0.1), 0.35, 0.55)
    red = L.emit("RIFT_energy_red", RED, 1.6)
    org = L.emit("RIFT_energy_orange", ORANGE, 1.5)
    core = L.emit("RIFT_core", (1.0, 0.3, 0.1), 2.6)
    plasma = L.emit("RIFT_plasma", (1.0, 0.1, 0.05), 1.6)
    plasma_core = L.emit("RIFT_plasma_core", (1.0, 0.5, 0.35), 1.7)
    flame = L.holo("RIFT_thrust", ORANGE, alpha=0.8, strength=1.8)
    fxm = L.holo("RIFT_fx", RED, alpha=0.9, strength=1.8)
    fxd = L.metal("RIFT_fx_void", (0.0, 0.0, 0.0), 0.0, 0.9)
    o = L.obj
    hz = lambda b: B[b][0]

    hp = hz("hips")
    o("RIFT_pelvis", L.box(0.36 * WW, 0.26, 0.22, top=(1.1, 1.05)), black, loc=(0, 0, hp[2] - 0.03), bone="hips", bevel=0.015)
    o("RIFT_belt", L.box(0.40 * WW, 0.29, 0.05), joint, loc=(0, 0, hp[2] + 0.09), bone="hips", bevel=0.008)
    o("RIFT_belt_light", L.box(0.1, 0.02, 0.03), red, loc=(0.06, -0.15, hp[2] + 0.09), bone="hips")
    # asymmetric hip cloth-plate on the right only
    o("RIFT_hip_flap", L.box(0.16, 0.05, 0.34, top=(1.2, 1)), black2, loc=(-0.2 * WW, -0.06, hp[2] - 0.12),
      rot=(-6, 10, 8), bone="hips", bevel=0.01)
    sp = hz("spine")
    o("RIFT_waist", L.box(0.26 * WW, 0.22, 0.26, top=(1.35, 1.15)), joint, loc=(0, 0.01, sp[2] + 0.11), bone="spine", bevel=0.015)
    o("RIFT_abs", L.box(0.18 * WW, 0.05, 0.2, top=(1.3, 1)), black2, loc=(0, -0.12, sp[2] + 0.11), bone="spine", bevel=0.01)
    ch = hz("chest")
    o("RIFT_chest", L.box(0.44 * WW, 0.32, 0.34, top=(1.25, 1.0)), black, loc=(0, 0.01, ch[2] + 0.16), bone="chest", bevel=0.025)
    # angled chest plates (asymmetric: heavier on the left)
    o("RIFT_chestplate_l", L.box(0.2, 0.05, 0.26, top=(1.1, 1)), black2, loc=(0.11, -0.17, ch[2] + 0.18), rot=(-10, -8, -12),
      bone="chest", bevel=0.01)
    o("RIFT_chestplate_r", L.box(0.15, 0.04, 0.18), black2, loc=(-0.12, -0.165, ch[2] + 0.22), rot=(-10, 8, 14),
      bone="chest", bevel=0.01)
    cz = B["core"][0]
    o("RIFT_core_frame", L.prism(4, 0.1, 0.06), joint, loc=(cz[0], cz[1] + 0.03, cz[2]), rot=(90, 45, 0), bone="chest", bevel=0.008)
    o("RIFT_core", L.ico(0.06, 1), core, loc=(cz[0], cz[1] - 0.01, cz[2]), bone="core")
    for i, (dx, dz, a) in enumerate(((0.1, 0.06, 30), (-0.09, -0.05, -150), (0.06, -0.09, -60))):
        o("RIFT_crack_%d" % i, L.box(0.09, 0.012, 0.012), org, loc=(cz[0] + dx * 0.9, cz[1] - 0.005, cz[2] + dz * 0.9),
          rot=(0, -a, 0), bone="core")
    o("RIFT_collar", L.box(0.26 * WW, 0.22, 0.06, top=(0.8, 0.8)), joint, loc=(0, 0.02, ch[2] + 0.34), bone="chest", bevel=0.01)
    # head: sleek helmet with a red mono-eye visor and back fins
    hd = hz("head")
    o("RIFT_neck", L.prism(8, 0.06, 0.1), joint, loc=(0, 0.01, hd[2]), bone="head")
    o("RIFT_helmet", L.box(0.2, 0.26, 0.22, top=(0.8, 0.85), shift=(0, 0.03)), black, loc=(0, 0.02, hd[2] + 0.15),
      bone="head", bevel=0.03)
    o("RIFT_visor", L.box(0.18, 0.06, 0.07, top=(0.85, 1)), black2, loc=(0, -0.11, hd[2] + 0.15), rot=(8, 0, 0), bone="head",
      bevel=0.012)
    o("RIFT_visor_slit", L.box(0.16, 0.02, 0.018), red, loc=(0, -0.145, hd[2] + 0.155), bone="head")
    o("RIFT_eye", L.prism(10, 0.03, 0.025), red, loc=(-0.035, -0.15, hd[2] + 0.155), rot=(90, 0, 0), bone="head")
    o("RIFT_fin_l", L.box(0.025, 0.24, 0.06, top=(1, 0.4), shift=(0, 0.08)), black2, loc=(0.1, 0.1, hd[2] + 0.24),
      rot=(-25, 0, -10), bone="head", bevel=0.006)
    o("RIFT_fin_light", L.box(0.012, 0.18, 0.012), red, loc=(0.108, 0.08, hd[2] + 0.255), rot=(-25, 0, -10), bone="head")
    o("RIFT_jaw", L.box(0.16, 0.12, 0.06, top=(0.7, 0.8)), black2, loc=(0, -0.07, hd[2] + 0.06), bone="head", bevel=0.01)
    L.scale_bone_parts("head", hd, 1.28)
    # arms (asymmetric shoulders: big angular plate on the left, small on the right)
    for sd, k in (("l", 1), ("r", -1)):
        ua = B["upperarm_" + sd]; fa = B["forearm_" + sd]; hn = B["hand_" + sd]
        sh = ua[0]
        if k > 0:
            o("RIFT_pauldron_l", L.box(0.26, 0.3, 0.13, top=(0.55, 0.8), shift=(0.03, 0)), black,
              loc=(sh[0] + 0.06, 0.0, sh[2] + 0.07), rot=(0, -30, 0), bone="upperarm_l", bevel=0.02)
            o("RIFT_pauldron_spike", L.box(0.05, 0.22, 0.2, top=(0.3, 0.3), shift=(0.05, 0)), black2,
              loc=(sh[0] + 0.12, 0.0, sh[2] + 0.16), rot=(0, -40, 0), bone="upperarm_l", bevel=0.006)
            o("RIFT_pauldron_light", L.box(0.18, 0.02, 0.02), red, loc=(sh[0] + 0.08, -0.155, sh[2] + 0.06),
              rot=(0, -30, 0), bone="upperarm_l")
        else:
            o("RIFT_pauldron_r", L.box(0.15, 0.2, 0.09, top=(0.7, 0.8)), black2, loc=(sh[0] - 0.03, 0, sh[2] + 0.05),
              rot=(0, 22, 0), bone="upperarm_r", bevel=0.012)
        L.along("RIFT_upperarm_" + sd, L.prism(6, 0.06, 0.34, r2=0.068), joint, ua[0], ua[1], "upperarm_" + sd)
        L.along("RIFT_bicep_" + sd, L.box(0.11, 0.13, 0.18), black, ua[0], ua[1], "upperarm_" + sd, u=0.6, bevel=0.012)
        o("RIFT_elbow_" + sd, L.ico(0.058, 1), black2, loc=fa[0], bone="forearm_" + sd)
        L.along("RIFT_forearm_" + sd, L.box(0.12, 0.14, 0.3, top=(1.25, 1.2)), black, fa[0], fa[1], "forearm_" + sd,
                bevel=0.014)
        L.along("RIFT_forearm_light_" + sd, L.box(0.018, 0.15, 0.2), red, L.add(fa[0], (0.065 * k, 0, 0)),
                L.add(fa[1], (0.07 * k, 0, 0)), "forearm_" + sd)
        L.along("RIFT_hand_" + sd, L.box(0.085, 0.1, 0.1), joint, hn[0], hn[1], "hand_" + sd, bevel=0.01)
    # dual plasma blades, each on its own bone
    for sd, k in (("l", 1), ("r", -1)):
        bb = B["blade_" + sd][0]
        o("RIFT_hilt_" + sd, L.prism(6, 0.025, 0.2), joint, loc=(bb[0], bb[1] - 0.01, bb[2] + 0.02), rot=(-30, -40 * k, 0),
          bone="blade_" + sd)
        o("RIFT_guard_" + sd, L.box(0.14, 0.05, 0.035), black2, loc=(bb[0], bb[1] - 0.04, bb[2] - 0.03), rot=(-30, -40 * k, 0),
          bone="blade_" + sd, bevel=0.006)
        o("RIFT_blade_" + sd, blade_mesh(L, 1.0, 0.12 * k), plasma, loc=(bb[0], bb[1] - 0.04, bb[2] - 0.03),
          rot=(-30, -40 * k, 0), bone="blade_" + sd)
        o("RIFT_blade_core_" + sd, blade_mesh(L, 0.88, 0.045 * k), plasma_core, loc=(bb[0], bb[1] - 0.055, bb[2] - 0.04),
          rot=(-30, -40 * k, 0), scale=(1, 1.4, 1), bone="blade_" + sd)
    # back spatial thrusters
    for sd, k in (("l", 1), ("r", -1)):
        tb = B["thruster_" + sd]
        L.along("RIFT_thruster_" + sd, L.prism(6, 0.055, 0.32, r2=0.075), black2, tb[0], tb[1], "thruster_" + sd, bevel=0.006)
        L.along("RIFT_thruster_fin_" + sd, L.box(0.02, 0.16, 0.24, top=(1, 0.4)), black, L.add(tb[0], (0.06 * k, 0.03, 0)),
                L.add(tb[1], (0.07 * k, 0.03, 0)), "thruster_" + sd, bevel=0.005)
        o("RIFT_nozzle_" + sd, L.prism(6, 0.06, 0.03), org, loc=L.lerp(tb[0], tb[1], 1.05), bone="thruster_" + sd,
          rot=(-28, 18 * k, 0))
    o("RIFT_backplate", L.box(0.3, 0.1, 0.3, top=(0.8, 1)), black2, loc=(0, 0.18, 1.58), bone="chest", bevel=0.012)
    # legs: light, slim, red knee lights
    for sd, k in (("l", 1), ("r", -1)):
        th = B["thigh_" + sd]; sn = B["shin_" + sd]; ft = B["foot_" + sd]
        L.along("RIFT_thigh_" + sd, L.box(0.15, 0.17, 0.42, top=(0.8, 0.85)), black, th[1], th[0], "thigh_" + sd, bevel=0.015)
        o("RIFT_knee_" + sd, L.box(0.12, 0.08, 0.13, top=(0.6, 1)), black2, loc=(sn[0][0], sn[0][1] - 0.09, sn[0][2] + 0.01),
          bone="shin_" + sd, bevel=0.01)
        o("RIFT_knee_light_" + sd, L.box(0.05, 0.02, 0.025), red, loc=(sn[0][0], sn[0][1] - 0.13, sn[0][2] + 0.01),
          bone="shin_" + sd)
        L.along("RIFT_shin_" + sd, L.box(0.13, 0.16, 0.44, top=(1.3, 1.2)), black, sn[1], sn[0], "shin_" + sd, bevel=0.014)
        L.along("RIFT_calf_" + sd, L.box(0.06, 0.08, 0.26), black2, L.add(sn[0], (0, 0.09, -0.06)), L.add(sn[1], (0, 0.06, 0.14)),
                "shin_" + sd, bevel=0.008)
        o("RIFT_foot_" + sd, L.box(0.12, 0.3, 0.08, top=(0.8, 0.7), shift=(0, 0.03)), black2,
          loc=(ft[0][0], ft[0][1] - 0.07, 0.04), bone="foot_" + sd, bevel=0.012)
        o("RIFT_foot_light_" + sd, L.box(0.02, 0.18, 0.015), org, loc=(ft[0][0] + 0.06 * k, ft[0][1] - 0.08, 0.05),
          bone="foot_" + sd)
    # ---- fx: thrust flames, two slash crescents, red burst ring, void core
    fx = []
    for sd, k in (("l", 1), ("r", -1)):
        tb = B["thruster_" + sd]
        f = L.along("RIFT_fx_flame_" + sd, L.prism(6, 0.05, 0.34, r2=0.0), flame, L.lerp(tb[0], tb[1], 1.1),
                    L.lerp(tb[0], tb[1], 2.3), "thruster_" + sd, collection="COL_VFX")
        fx.append(f.name)
    fx.append(o("RIFT_fx_slash_1", L.arc_band(0.75, 0.95, 140, -20, 18, 0.01), fxm, loc=(0.25, -0.55, 1.15), rot=(0, 25, 0),
                collection="COL_VFX").name)
    fx.append(o("RIFT_fx_slash_2", L.arc_band(0.72, 0.9, -150, 10, 18, 0.01), fxm, loc=(0.2, -0.55, 1.1), rot=(0, -20, 0),
                collection="COL_VFX").name)
    fx.append(o("RIFT_fx_burst", L.torus(0.7, 0.03, 32, 4), fxm, loc=(0.0, -0.2, 0.06), collection="COL_VFX").name)
    fx.append(o("RIFT_fx_void", L.ico(0.12, 2), fxd, loc=(0.1, -0.55, 1.0), collection="COL_VFX").name)
    fx.append(o("RIFT_fx_void_ring", L.torus(0.2, 0.018, 24, 4), fxm, loc=(0.1, -0.55, 1.0), rot=(80, 0, 0),
                collection="COL_VFX").name)
    return fx


# ------------------------------------------------------------------ poses
def stance(k=1.0):
    """low assassin guard: blades held reverse-forward at the hips"""
    return merge(crouch(0.22 * k), {
        "spine": {"rx": 6 * k}, "chest": {"rx": 4 * k, "rz": 8 * k}, "head": {"rx": -8 * k, "rz": -6 * k},
        "upperarm_l": {"rx": -14 * k, "ry": -14 * k}, "forearm_l": {"rx": -34 * k, "ry": 10 * k},
        "blade_l": {"rx": 26 * k, "ry": 14 * k},
        "upperarm_r": {"rx": 4 * k, "ry": 18 * k}, "forearm_r": {"rx": -40 * k, "ry": -6 * k},
        "blade_r": {"rx": 22 * k, "ry": 22 * k},
        "thigh_l": {"rx": -10 * k}, "thigh_r": {"rx": 12 * k},
    })


def flames(k):
    return {"RIFT_fx_flame_l": {"s": (1.5, 1.5, 1.5 * k)}, "RIFT_fx_flame_r": {"s": (1.5, 1.5, 1.5 * k)}}


def idle(t):
    p = t * PI2
    pose = merge(idle_body(t, 1.0), stance(), {
        "blade_l": {"rx": 3 * S(p + 0.5)}, "blade_r": {"rx": 3 * S(p + 1.4)},
        "core": {"s": 1.0 + 0.12 * S(p * 2)},
        "_em": {"RIFT_core": 0.85 + 0.3 * (0.5 + 0.5 * S(p * 2)), "RIFT_plasma": 0.9 + 0.12 * S(p * 3),
                "RIFT_thrust": 0.7 + 0.2 * S(p * 4)}})
    pose["_fx"] = flames(0.35 + 0.08 * S(p * 4))
    return pose


def walk(t):
    p = t * PI2
    w = walk_legs(p, amp=32, knee=58, bob=0.05, arms=0)
    pose = merge(w, stance(0.5), {
        "spine": {"rx": 14}, "chest": {"rx": 6}, "head": {"rx": -14},
        "upperarm_l": {"rx": 26 + 8 * S(p), "ry": -22}, "forearm_l": {"rx": -18},
        "upperarm_r": {"rx": 24 - 8 * S(p), "ry": 22}, "forearm_r": {"rx": -16},
        "blade_l": {"rx": 40, "ry": -25}, "blade_r": {"rx": 38, "ry": 25},                # blades trail behind (ninja run)
        "thruster_l": {"rx": 10}, "thruster_r": {"rx": 10},
        "_em": {"RIFT_thrust": 1.1 + 0.2 * S(p * 4), "RIFT_plasma": 1.0}})
    pose["_fx"] = flames(0.9 + 0.15 * S(p * 4))
    return pose


def attack(t):
    # two quick slashes: right blade 0.18-0.34, left blade 0.40-0.56
    a = seg(t, [(0, 0), (0.16, -0.4), (0.3, 1.0), (0.9, 0.8), (1, 0)])
    b = seg(t, [(0, 0), (0.36, -0.4), (0.5, 1.0), (0.9, 0.8), (1, 0)])
    lunge = seg(t, [(0, 0), (0.25, 0.7), (0.5, 1.0), (0.7, 0.9), (1, 0)])
    pose = merge(stance(1.0 - 0.4 * lunge), {
        "hips": {"loc": (0.04 * lunge, -0.12 * lunge, -0.03 * lunge), "rz": 10 * a - 14 * b},
        "chest": {"rz": 26 * a - 34 * b, "rx": 8 * lunge},
        "upperarm_r": {"rx": -70 * a - 10 * b, "ry": -30 * a}, "forearm_r": {"rx": 20 * a},
        "blade_r": {"rx": -40 * a, "ry": -30 * a},
        "upperarm_l": {"rx": -75 * b, "ry": 34 * b}, "forearm_l": {"rx": 22 * b},
        "blade_l": {"rx": -42 * b, "ry": 30 * b},
        "thigh_l": {"rx": -22 * lunge}, "shin_l": {"rx": 20 * lunge}, "thigh_r": {"rx": 16 * lunge},
        "_em": {"RIFT_plasma": 1.0 + 0.5 * max(a, b, 0), "RIFT_core": 1.0 + 0.4 * lunge, "RIFT_thrust": 1.2}})
    fx = flames(0.5 + 0.5 * lunge)
    if 0.22 < t < 0.46:
        u = (t - 0.22) / 0.24
        fx["RIFT_fx_slash_1"] = {"s": 0.8 + 0.35 * u}
    if 0.42 < t < 0.66:
        u = (t - 0.42) / 0.24
        fx["RIFT_fx_slash_2"] = {"s": 0.8 + 0.35 * u}
    pose["_fx"] = fx
    pose["_em"]["RIFT_fx"] = 1.0
    return pose


def cast(t):
    # crouch deep, blades crossed in front, red burst
    ck = seg(t, [(0, 0), (0.3, 1.0), (0.62, 1.0), (1, 0)])
    cross = seg(t, [(0, 0), (0.28, 0.4), (0.5, 1.0), (0.66, 0.3), (1, 0)])
    pose = merge(stance(1 - cross), crouch(0.6 * ck), {
        "spine": {"rx": 16 * ck}, "head": {"rx": -12 * ck},
        "upperarm_l": {"rx": -80 * cross, "ry": 30 * cross}, "forearm_l": {"rx": -30 * cross, "ry": 45 * cross},
        "blade_l": {"rx": -30 * cross, "ry": 50 * cross},
        "upperarm_r": {"rx": -80 * cross, "ry": -30 * cross}, "forearm_r": {"rx": -30 * cross, "ry": -45 * cross},
        "blade_r": {"rx": -30 * cross, "ry": -50 * cross},
        "thruster_l": {"rx": -25 * ck, "ry": -10 * ck}, "thruster_r": {"rx": -25 * ck, "ry": 10 * ck},
        "core": {"s": 1.0 + 0.6 * cross},
        "_em": {"RIFT_core": 1.0 + 1.5 * cross, "RIFT_plasma": 1.0 + 0.8 * cross, "RIFT_energy_red": 1.0 + 0.6 * cross,
                "RIFT_thrust": 1.4}})
    fx = flames(0.4 + 0.8 * ck)
    g = seg(t, [(0, 0), (0.52, 0.0), (0.62, 0.8), (0.85, 1.15), (1, 1.3)])
    if t > 0.52:
        fx["RIFT_fx_burst"] = {"s": g}
        pose["_em"]["RIFT_fx"] = max(0.0, 1.2 - max(0.0, t - 0.66) * 3.5)
    if 0.34 < t < 0.8:
        v = seg(t, [(0.34, 0.2), (0.55, 1.4), (0.8, 0.0)])
        fx["RIFT_fx_void"] = {"s": v}
        fx["RIFT_fx_void_ring"] = {"s": v * 1.2}
    pose["_fx"] = fx
    return pose


CFG = {
    "id": "rift", "name": "RIFT", "height": H_, "width": W_, "extra_bones": EXTRA, "yaw_body": 18.0,
    "energy": RED, "rim": (1.0, 0.25, 0.12), "rim_k": 5.5, "key": 3.6,
    "view": {"frame_w": 4.2, "frame_h": 4.2, "cx": 0.15, "cz": 1.35, "yaw": 18.0, "pitch": 14.0, "res": 374},
    "concept_cam": {"loc": (1.2, -5.3, 1.0), "target": (-0.05, 0, 1.05), "lens": 50},
    "portrait_cam": {"loc": (0.45, -1.5, 2.06), "target": (0.03, 0, 1.95), "lens": 55},
    "anims": {
        "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
        "walk": {"fn": walk, "frames": 24, "loop": True},
        "attack": {"fn": attack, "frames": 16, "impact": 0.32},
        "cast": {"fn": cast, "frames": 22, "impact": 0.6},
    },
}
