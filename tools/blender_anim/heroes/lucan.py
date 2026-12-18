# 卢坎·六弹 (lucan): gambler gunslinger, marksman with a long brass six-shooter in the screen-left hand.
# Front-facing art, wide hat, long torn coat with visible legs below the hem.
# Attack: snaps the revolver up level toward screen-left and fires, the muzzle kicking up.
# Cast (终局裁决 / 破甲魔弹): twirls the revolver on his finger while raising it overhead, fires the
# final bullet straight up into the sky (it falls on the target), then drops back to the ready pose.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch

PI2 = math.tau
S = math.sin
C = math.cos


def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.2), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"fwd": 1.8 * S(p + 1.0)},
        "gun": {"roll": 1.6 * S(p + 1.4)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.5), "fwd": 1.2 * S(p + 0.3)},
        "forearm_r": {"fwd": 2.2 * S(p + 1.0)},
        "hand_r": {"roll": 2.5 * S(p + 1.6)},
        "hem_l": {"roll": 1.2 * S(p + 1.2)}, "hem_r": {"roll": -1.2 * S(p + 1.5)},
    })


def walk(t, cfg):
    # unhurried gunslinger stride: the revolver hangs steady at his side, the free hand swings, coat tails flick
    p = t * PI2
    return merge(legs_depth(p, amp=25, knee=44, bob=0.035), {
        "spine": {"fwd": 2},
        "upperarm_l": {"fwd": -9 * S(p), "roll": -3},
        "forearm_l": {"fwd": 7 - 4 * S(p)},
        "gun": {"fwd": 4 * S(p - 0.8), "roll": 4 * S(p - 0.9) - 1.5},
        "upperarm_r": {"fwd": 20 * S(p), "roll": 3},
        "forearm_r": {"fwd": 14 + 9 * S(p)},
        "hand_r": {"fwd": 6 * S(p - 0.6)},
        "hem_l": {"roll": -5 * S(p - 0.9), "fwd": 6 * S(p - 0.7)},
        "hem_r": {"roll": -5 * S(p - 0.9), "fwd": -6 * S(p - 0.7)},
    })


def attack(t, cfg):
    # 0..0.22 snap the revolver up level toward screen-left, 0.28 shot: the muzzle kicks up and the arm
    # is pushed back, body jolts, then the gun drops back to his side
    ua = seg(t, [(0.0, 0.0), (0.2, -74.0), (0.26, -76.0), (0.31, -66.0), (0.5, -70.0), (0.62, -68.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.2, -6.0), (0.31, 4.0), (0.5, -2.0), (1.0, 0.0)])
    hd = seg(t, [(0.0, 0.0), (0.2, 14.0), (0.26, 14.0), (0.31, -30.0), (0.45, -8.0), (0.6, 6.0), (1.0, 0.0)])
    jolt = seg(t, [(0.0, 0.0), (0.26, 0.0), (0.31, 1.0), (0.55, 0.35), (1.0, 0.0)])
    aim = seg(t, [(0.0, 0.0), (0.2, 1.0), (0.62, 1.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(0.15 * aim + 0.12 * jolt, 0.8), {
        "hips": {"loc": (0.03 * jolt, 0, 0)},
        "upperarm_l": {"roll": ua, "fwd": 6 * aim},
        "forearm_l": {"roll": fa},
        "hand_l": {"roll": hd},
        "spine": {"roll": 3 * aim - 4 * jolt},
        "chest": {"roll": 2 * aim - 3 * jolt, "twist": 8 * aim},
        "head": {"roll": -4 * aim + 2 * jolt, "fwd": -2 * jolt},
        "upperarm_r": {"roll": 8 * aim + 6 * jolt, "fwd": -6 * aim},
        "forearm_r": {"fwd": 12 * aim},
        "hem_l": {"roll": -3 * jolt}, "hem_r": {"roll": 4 * jolt},
    })


def cast(t, cfg):
    # 终局裁决: twirl the revolver once on the trigger finger (0.05..0.3) while lifting it, raise it straight
    # overhead, fire the final bullet into the sky at 0.56 (hard kick, knees give), recover
    ua = seg(t, [(0.0, 0.0), (0.12, -30.0), (0.36, -150.0), (0.52, -158.0), (0.58, -146.0), (0.74, -150.0), (1.0, 0.0)])
    spin = seg(t, [(0.0, 0.0), (0.06, 0.0), (0.3, -360.0), (1.0, -360.0)])
    hd = seg(t, [(0.0, 0.0), (0.36, 20.0), (0.52, 22.0), (0.58, -14.0), (0.72, 6.0), (0.85, 10.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.3, 18.0), (0.36, 6.0), (0.58, 12.0), (1.0, 0.0)])
    ar = seg(t, [(0.0, 0.0), (0.36, 46.0), (0.52, 50.0), (0.6, 40.0), (0.85, 34.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.36, -5.0), (0.52, -7.0), (0.58, -2.0), (0.8, -3.0), (1.0, 0.0)])
    side = seg(t, [(0.0, 0.0), (0.36, -4.0), (0.52, -5.0), (0.58, -2.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.1), (0.52, 0.12), (0.6, 0.55), (0.8, 0.45), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.4, 0.03), (0.52, 0.035), (0.58, -0.01), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck, 0.8), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": ua, "fwd": seg(t, [(0, 0), (0.36, 6.0), (1, 0)])},
        "forearm_l": {"roll": fa},
        "hand_l": {"roll": hd},
        "gun": {"roll": spin},
        "upperarm_r": {"roll": ar, "fwd": 8 * ar / 50.0},
        "forearm_r": {"roll": 0.4 * ar},
        "hand_r": {"roll": 0.3 * ar},
        "spine": {"fwd": lean, "roll": side},
        "chest": {"fwd": lean * 0.5, "roll": side * 0.6},
        "head": {"fwd": lean * 1.2, "roll": -side * 0.5},
        "hem_l": {"roll": seg(t, [(0, 0), (0.58, 0.0), (0.64, 6.0), (1, 0)])},
        "hem_r": {"roll": seg(t, [(0, 0), (0.58, 0.0), (0.64, -6.0), (1, 0)])},
    })


CFG = {
 "id": "lucan", "sprite": "sprite_lucan.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "gun", "poly": [(100,186),(114,188),(114,204),(104,212),(94,224),(86,244),(74,272),(64,296),(36,296),(44,264),(56,232),(66,206),(76,198),(88,206),(98,200)],
   "z": 0.16, "thick": 0.05, "bones": ["gun"], "inpaint": True},
  {"name": "arm_l", "poly": [(116,70),(132,76),(130,100),(126,124),(120,150),(114,172),(112,190),(100,200),(88,206),(76,198),(80,182),(88,158),(96,132),(104,104),(110,84)],
   "z": 0.10, "thick": 0.07, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(204,76),(218,78),(228,108),(240,148),(250,182),(252,238),(227,238),(226,192),(220,180),(216,150),(212,122),(206,96)],
   "z": 0.05, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(116,0),(220,0),(220,40),(202,44),(200,60),(184,68),(160,68),(148,60),(144,44),(116,40)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hem_l", "hem_r", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.3, "thigh_r": 1.3, "hem_l": 1.0, "hem_r": 1.0}},
  {"name": "leg_l", "poly": [(112,288),(148,288),(146,330),(142,396),(94,396),(100,350),(112,334)],
   "extend": [(116,232),(148,232),(148,292),(116,292)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(192,288),(226,288),(226,334),(244,348),(252,396),(194,396),(194,340)],
   "extend": [(192,232),(226,232),(226,292),(192,292)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(126,66),(212,66),(222,180),(240,300),(100,300),(110,240),(116,180),(120,120)],
 "bones": {
  "hips": ((170, 225), (170, 190), None),
  "spine": ((170, 190), (170, 135), "hips"),
  "chest": ((170, 135), (168, 80), "spine"),
  "head": ((166, 70), (166, 8), "chest"),
  "upperarm_l": ((122, 86), (104, 145), "chest"),
  "forearm_l": ((104, 145), (96, 188), "upperarm_l"),
  "hand_l": ((96, 188), (98, 202), "forearm_l"),
  "gun": ((100, 196), (50, 290), "hand_l"),
  "upperarm_r": ((210, 86), (228, 145), "chest"),
  "forearm_r": ((228, 145), (238, 195), "upperarm_r"),
  "hand_r": ((238, 195), (240, 228), "forearm_r"),
  "hem_l": ((132, 240), (110, 340), "hips"),
  "hem_r": ((212, 240), (245, 345), "hips"),
  "thigh_l": ((148, 228), (128, 305), "hips"),
  "shin_l": ((128, 305), (122, 365), "thigh_l"),
  "foot_l": ((122, 365), (108, 390), "shin_l"),
  "thigh_r": ((192, 228), (208, 305), "hips"),
  "shin_r": ((208, 305), (214, 362), "thigh_r"),
  "foot_r": ((214, 362), (236, 388), "shin_r"),
 },
 "style": "ranged_revolver",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": -0.15, "cz": 1.45, "yaw": 18.0, "pitch": 14.0, "res": 340},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.28},
  "cast": {"fn": cast, "frames": 20, "impact": 0.56},
 },
}
