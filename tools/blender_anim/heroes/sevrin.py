# 瑟维恩·裂隙: hooded rift-walker (assassin / raider), long torn coat, curved blade in the left hand (screen left).
# Front-facing art, legs visible below the coat.
import math
import anims as A
from anims import seg, merge, S, C, PI2


def idle(t, cfg):
    p = t * PI2
    return merge(A.idle_base(t, 1.2), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.5 * S(p)},
        "forearm_l": {"fwd": 2.0 * S(p + 1.0)},
        "weapon": {"roll": 2.2 * S(p + 1.4)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.5), "fwd": 1.5 * S(p + 0.3)},
        "forearm_r": {"fwd": 2.5 * S(p + 1.0)},
        "hem_l": {"roll": 1.2 * S(p + 1.2)}, "hem_r": {"roll": -1.2 * S(p + 1.5)},
    })


def walk(t, cfg):
    # light, quick stride: short bouncy steps, blade carried low and steady, free arm swinging, coat flicking
    p = t * PI2
    return merge(A.legs_depth(p, amp=27, knee=46, bob=0.03), {
        "hips": {"loc": (0, 0, 0.012 * (0.5 - 0.5 * C(2 * p)))},
        "spine": {"fwd": 3},
        "upperarm_l": {"fwd": -12 * S(p), "roll": -3},
        "forearm_l": {"fwd": 10 - 5 * S(p)},
        "weapon": {"fwd": 5 * S(p - 0.8), "roll": 4 * S(p - 0.9) - 2},
        "upperarm_r": {"fwd": 22 * S(p), "roll": 3},
        "forearm_r": {"fwd": 16 + 10 * S(p)},
        "hand_r": {"fwd": 6 * S(p - 0.6)},
        "hem_l": {"roll": -5 * S(p - 0.9), "fwd": 6 * S(p - 0.7)},
        "hem_r": {"roll": -5 * S(p - 0.9), "fwd": -6 * S(p - 0.7)},
    })


def attack(t, cfg):
    # 0..0.34 draw the blade back high over the left shoulder, 0.34..0.46 wide slash down and across, recover
    ua = seg(t, [(0.0, 0.0), (0.34, -100.0), (0.46, 46.0), (0.66, 40.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.34, -10.0), (0.46, 26.0), (0.66, 20.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.34, -22.0), (0.46, 14.0), (0.66, 10.0), (1.0, 0.0)])
    wp = seg(t, [(0.0, 0.0), (0.28, -40.0), (0.36, -62.0), (0.46, -18.0), (0.66, -12.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.34, -1.0), (0.46, 1.0), (0.7, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.34, 0.15), (0.46, 0.7), (0.7, 0.55), (1.0, 0.0)])
    return merge(A.idle_base(0.0), A.crouch(ck, 0.8), {
        "hips": {"loc": (0.05 * max(body, 0) - 0.02 * max(-body, 0), 0, 0)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "weapon": {"roll": wp},
        "spine": {"roll": -6 * body, "fwd": 8 * max(body, 0)},
        "chest": {"twist": -18 * body, "roll": -5 * body},
        "head": {"roll": 4 * body, "fwd": -5 * max(body, 0)},
        "upperarm_r": {"roll": 16 * max(-body, 0) + 22 * max(body, 0), "fwd": -14 * body},
        "forearm_r": {"fwd": 18 * abs(body)},
        "hem_l": {"roll": -6 * body}, "hem_r": {"roll": -6 * body},
    })


def cast(t, cfg):
    # rift cleave: rise with the blade raised straight up, the free hand reaching out to hold the rift,
    # cleave straight down (impact 0.6) into a low crouch, recover
    up = seg(t, [(0.0, 0.0), (0.38, 1.0), (0.5, 1.0), (0.6, 0.0), (1.0, 0.0)])
    dn = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.6, 1.0), (0.82, 0.85), (1.0, 0.0)])
    reach = seg(t, [(0.0, 0.0), (0.38, 1.0), (0.6, 0.8), (0.82, 0.6), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.38, 0.05), (0.5, 0.06), (0.6, -0.02), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.15), (0.45, 0.0), (0.6, 1.0), (0.82, 0.85), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.45, -8.0), (0.6, 22.0), (0.82, 18.0), (1.0, 0.0)])
    return merge(A.idle_base(0.0), A.crouch(ck, 0.9), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.4},
        "head": {"fwd": -lean * 0.5},
        "upperarm_l": {"roll": -165 * up + 18 * dn, "fwd": 6 * up + 40 * dn},
        "forearm_l": {"roll": -6 * up + 10 * dn, "fwd": 12 * dn},
        "weapon": {"roll": -40 * up - 12 * dn, "fwd": 20 * dn},
        "upperarm_r": {"roll": 68 * reach, "fwd": 10 * reach},
        "forearm_r": {"roll": 14 * reach},
        "hand_r": {"roll": 20 * reach},
        "hem_l": {"roll": -4 * ck, "fwd": 8 * ck}, "hem_r": {"roll": 4 * ck, "fwd": 8 * ck},
    })


CFG = {
 "id": "sevrin", "sprite": "sprite_sevrin.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "weapon", "poly": [(58,166),(84,164),(92,180),(104,206),(116,229),(132,256),(154,279),(184,292),(186,312),(148,302),(120,284),(100,260),(88,236),(80,234),(60,234)],
   "z": 0.16, "thick": 0.05, "bones": ["weapon"], "inpaint": True},
  {"name": "arm_l", "poly": [(98,68),(126,74),(124,110),(118,150),(110,184),(90,184),(76,178),(74,150),(78,110),(88,80)],
   "z": 0.10, "thick": 0.07, "bones": ["upperarm_l", "forearm_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(194,74),(216,76),(228,110),(236,160),(238,232),(206,232),(204,190),(198,150),(194,110)],
   "z": 0.05, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(130,0),(192,0),(194,52),(182,66),(160,72),(138,64),(130,40)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hem_l", "hem_r", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.3, "thigh_r": 1.3, "hem_l": 1.0, "hem_r": 1.0}},
  {"name": "leg_l", "poly": [(100,318),(148,318),(146,396),(88,396),(96,350)],
   "extend": [(106,236),(152,236),(150,322),(102,322)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(156,300),(198,300),(202,340),(220,370),(220,392),(156,392),(158,340)],
   "extend": [(154,226),(196,226),(198,304),(156,304)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(118,62),(206,62),(210,200),(228,320),(82,320),(92,284),(100,268),(108,252),(112,232),(114,212),(116,170)],
 "bones": {
  "hips": ((155, 200), (155, 170), None),
  "spine": ((155, 170), (155, 120), "hips"),
  "chest": ((155, 120), (157, 72), "spine"),
  "head": ((160, 68), (160, 8), "chest"),
  "upperarm_l": ((112, 82), (98, 140), "chest"),
  "forearm_l": ((98, 140), (90, 188), "upperarm_l"),
  "weapon": ((90, 190), (170, 300), "forearm_l"),
  "upperarm_r": ((205, 82), (214, 140), "chest"),
  "forearm_r": ((214, 140), (220, 195), "upperarm_r"),
  "hand_r": ((220, 195), (222, 226), "forearm_r"),
  "hem_l": ((125, 240), (112, 330), "hips"),
  "hem_r": ((190, 240), (206, 335), "hips"),
  "thigh_l": ((140, 205), (122, 300), "hips"),
  "shin_l": ((122, 300), (116, 370), "thigh_l"),
  "foot_l": ((116, 370), (108, 394), "shin_l"),
  "thigh_r": ((172, 205), (180, 300), "hips"),
  "shin_r": ((180, 300), (186, 360), "thigh_r"),
  "foot_r": ((186, 360), (208, 386), "shin_r"),
 },
 "style": "assassin_blade",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": -0.1, "cz": 1.42, "yaw": 20.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 16, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.46},
  "cast": {"fn": cast, "frames": 20, "impact": 0.6},
 },
}
