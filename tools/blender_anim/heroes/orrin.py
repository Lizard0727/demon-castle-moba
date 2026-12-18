# 奥瑞恩·塔德: hunched hooded deep-sea hunter (assassin), long clawed arms. Front-facing art, face turned left.
import math
import anims as A
from anims import seg, merge, ease, S, C, PI2


def _lim(v):
    return v


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(A.idle_base(t, 1.3), {
        "spine": {"fwd": 1.0 * S(p)},
        "head": {"twist": 3.0 * S(p + 0.7)},
        "upperarm_l": {"roll": 1.8 * S(p + 0.5), "fwd": 2.0 * S(p)},
        "forearm_l": {"roll": 1.5 * S(p + 1.0)},
        "hand_l": {"roll": 3.0 * S(p + 1.6)},
        "upperarm_r": {"roll": -1.8 * S(p + 0.8), "fwd": 2.0 * S(p + 0.4)},
        "forearm_r": {"roll": -1.5 * S(p + 1.3)},
        "hand_r": {"roll": -3.0 * S(p + 1.9)},
        "hem": {"roll": 1.2 * S(p + 1.1)},
    })


def walk(t, cfg):
    """beast prowl: body kept very low and pitched toward its facing side, hips sway side to side,
    long clawed arms hang and swing like pendulums with the steps (claws trail behind), head low and scanning."""
    p = t * PI2
    sway = S(p)                       # side to side, one sway per step pair
    bob = 0.5 + 0.5 * C(2 * p)        # low point on each footfall
    lift_l = max(0.0, S(p + 1.2))
    lift_r = max(0.0, S(p + 1.2 + math.pi))
    return {
        "hips": {"loc": (0.075 * sway, 0, -0.115 - 0.045 * bob), "roll": 5.0 * sway, "twist": 7 * sway},
        "spine": {"fwd": 16 + 3 * C(2 * p), "roll": 7 - 5.0 * sway},
        "chest": {"fwd": 6, "roll": 3 - 2.0 * sway, "twist": -9 * sway},
        "head": {"fwd": -14 - 3 * C(2 * p), "roll": -5 + 3.0 * sway, "twist": 7 * S(p + 0.4)},
        # legs: deep knee bend (crouched walk), high paw lifts, legs counter the hip roll
        "thigh_l": {"fwd": 24 + 16 * S(p), "roll": -5 * sway - 7 * S(p)},
        "shin_l": {"fwd": -38 - 30 * lift_l, "roll": 8 * lift_l},
        "foot_l": {"fwd": 18 + 10 * S(p + 0.6)},
        "thigh_r": {"fwd": 30 - 16 * S(p), "roll": -5 * sway - 7 * S(p)},
        "shin_r": {"fwd": -50 - 30 * lift_r, "roll": -8 * lift_r},
        "foot_r": {"fwd": 24 - 10 * S(p + 0.6)},
        # arms hang and swing like pendulums opposite to their side's leg; the claws lag behind the swing
        "upperarm_l": {"roll": 4 + 13 * S(p - 0.3), "fwd": -28 * S(p - 0.3)},
        "forearm_l": {"roll": 7 * S(p - 1.0), "fwd": 6 - 10 * S(p - 1.0)},
        "hand_l": {"roll": 16 * S(p - 1.8), "fwd": -10 * S(p - 1.8)},
        "upperarm_r": {"roll": -4 + 13 * S(p - 0.3), "fwd": 28 * S(p - 0.3)},
        "forearm_r": {"roll": 7 * S(p - 1.0), "fwd": 6 + 10 * S(p - 1.0)},
        "hand_r": {"roll": 16 * S(p - 1.8), "fwd": 10 * S(p - 1.8)},
        "hem": {"roll": -8 * S(p - 0.8), "fwd": 4 * C(2 * p)},
    }


def attack(t, cfg):
    # left claw rakes: 0..0.4 coil and draw the arm up and back, 0.4..0.52 slash down-across, recover
    up = seg(t, [(0.0, 0.0), (0.38, -62.0), (0.5, 48.0), (0.68, 42.0), (1.0, 0.0)])
    fo = seg(t, [(0.0, 0.0), (0.38, -30.0), (0.5, 22.0), (0.7, 16.0), (1.0, 0.0)])
    hd = seg(t, [(0.0, 0.0), (0.38, -25.0), (0.5, 30.0), (0.7, 20.0), (1.0, 0.0)])
    fw = seg(t, [(0.0, 0.0), (0.38, -18.0), (0.5, 30.0), (0.7, 24.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.5, 1.0), (0.72, 0.8), (1.0, 0.0)])
    low = seg(t, [(0.0, 0.0), (0.38, 0.06), (0.5, -0.06), (0.72, -0.05), (1.0, 0.0)])
    return merge(A.idle_base(0.0), {
        "hips": {"loc": (-0.06 * max(body, 0) + 0.03 * max(-body, 0), 0, -0.04 + low - 0.04 * abs(body)),
                 "roll": -4 * body},
        "spine": {"roll": 8 * body, "fwd": 10 * max(body, 0)},
        "chest": {"twist": 18 * body, "roll": 6 * body},
        "head": {"roll": -4 * body, "fwd": -6 * max(body, 0)},
        "upperarm_l": {"roll": up, "fwd": fw},
        "forearm_l": {"roll": fo},
        "hand_l": {"roll": hd},
        "upperarm_r": {"roll": -10 * max(body, 0) + 12 * max(-body, 0), "fwd": -8 * body},
        "forearm_r": {"roll": -6 * abs(body)},
        "thigh_l": {"fwd": 10 * max(body, 0)},
        "hem": {"roll": -5 * body},
    })


def cast(t, cfg):
    # 深渊猎杀: drop into a deep coil, spring up with both claws raised high, crash down claws-first
    # into the target in front (impact 0.62), stay low, recover.
    coil = seg(t, [(0.0, 0.0), (0.28, 1.0), (0.4, 0.1), (0.56, 0.0), (0.64, 1.0), (0.82, 0.8), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.28, -0.05), (0.44, 0.46), (0.5, 0.48), (0.62, -0.06), (0.82, -0.05), (1.0, 0.0)])
    up = seg(t, [(0.0, 0.0), (0.28, 0.0), (0.42, 1.0), (0.52, 1.0), (0.6, 0.0), (1.0, 0.0)])
    down = seg(t, [(0.0, 0.0), (0.28, 0.3), (0.42, 0.0), (0.52, 0.0), (0.62, 1.0), (0.82, 0.85), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.28, 14.0), (0.44, -12.0), (0.52, -8.0), (0.62, 26.0), (0.82, 22.0), (1.0, 0.0)])
    tuck = seg(t, [(0.0, 0.0), (0.4, 0.0), (0.48, 1.0), (0.58, 0.0), (1.0, 0.0)])
    return merge(A.idle_base(0.0), {
        "hips": {"loc": (0, 0, rise - 0.10 * coil)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.4},
        "head": {"fwd": -lean * 0.6},
        "upperarm_l": {"roll": -100 * up + 30 * down, "fwd": 8 * up + 34 * down},
        "forearm_l": {"roll": -30 * up + 14 * down, "fwd": 12 * down},
        "hand_l": {"roll": -15 * up + 20 * down},
        "upperarm_r": {"roll": 100 * up - 30 * down, "fwd": 8 * up + 34 * down},
        "forearm_r": {"roll": 30 * up - 14 * down, "fwd": 12 * down},
        "hand_r": {"roll": 15 * up - 20 * down},
        "thigh_l": {"fwd": 30 * coil + 22 * tuck, "roll": -4 * coil},
        "shin_l": {"fwd": -50 * coil - 40 * tuck},
        "foot_l": {"fwd": 20 * coil},
        "thigh_r": {"fwd": 30 * coil + 22 * tuck, "roll": 4 * coil},
        "shin_r": {"fwd": -50 * coil - 40 * tuck},
        "foot_r": {"fwd": 20 * coil},
        "hem": {"fwd": -14 * tuck + 6 * coil, "roll": 4 * tuck},
    })


CFG = {
 "id": "orrin", "sprite": "sprite_orrin.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "arm_l", "poly": [(98,70),(128,74),(126,96),(100,116),(76,134),(68,150),(66,245),(4,245),(4,120),(40,112),(66,88)],
   "z": 0.12, "thick": 0.06, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "fleg_l", "poly": [(132,172),(168,176),(170,212),(152,252),(124,316),(92,366),(66,392),(10,392),(30,340),(66,292),(96,236),(112,196)],
   "z": 0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"], "inpaint": True},
  {"name": "head", "poly": [(162,0),(246,0),(250,88),(222,96),(182,96),(166,76)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hem", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 0.6, "thigh_r": 0.6, "hem": 1.4}},
  {"name": "arm_r", "poly": [(224,96),(256,112),(282,140),(306,160),(306,230),(258,230),(258,182),(244,156),(224,146)],
   "z": -0.03, "thick": 0.06, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "leg_r", "poly": [(208,212),(248,214),(266,240),(254,272),(240,300),(290,345),(280,372),(190,372),(198,306),(214,262),(206,240)],
   "extend": [(196,196),(246,196),(250,250),(204,250)],
   "z": -0.06, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(110,64),(248,64),(250,92),(230,100),(230,150),(226,206),(220,300),(130,300),(122,210),(104,120)],
 "bones": {
  "hips": ((185, 200), (182, 165), None),
  "spine": ((182, 165), (178, 122), "hips"),
  "chest": ((178, 122), (186, 86), "spine"),
  "head": ((200, 88), (205, 10), "chest"),
  "upperarm_l": ((120, 88), (76, 108), "chest"),
  "forearm_l": ((76, 108), (46, 146), "upperarm_l"),
  "hand_l": ((46, 146), (44, 210), "forearm_l"),
  "upperarm_r": ((220, 100), (246, 130), "chest"),
  "forearm_r": ((246, 130), (268, 160), "upperarm_r"),
  "hand_r": ((268, 160), (286, 206), "forearm_r"),
  "hem": ((178, 222), (176, 300), "hips"),
  "thigh_l": ((158, 190), (106, 276), "hips"),
  "shin_l": ((106, 276), (62, 350), "thigh_l"),
  "foot_l": ((62, 350), (30, 384), "shin_l"),
  "thigh_r": ((206, 206), (246, 242), "hips"),
  "shin_r": ((246, 242), (226, 306), "thigh_r"),
  "foot_r": ((226, 306), (246, 348), "shin_r"),
 },
 "style": "assassin_prowl",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": -0.05, "cz": 1.42, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.5},
  "cast": {"fn": cast, "frames": 22, "impact": 0.62},
 },
}
