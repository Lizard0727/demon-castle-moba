# 吉迪恩·克罗: raven hunter, assassin / scavenger (front-facing art). Big ragged feather cape and wide hat
# with a beaked mask, a curved knife in each hand, a ghostly raven hovering at his shoulder.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch

PI2 = math.tau
S = math.sin
C = math.cos


def raven_hover(p, k=1.0):
    # slow hover with a wing-beat wobble; loops with p
    return {"raven": {"loc": (0.015 * k * S(p), 0, 0.035 * k * S(p) + 0.012 * k * S(4 * p)),
                      "roll": 5 * k * S(p + 0.8) + 3 * k * S(4 * p + 0.3)}}


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.2), raven_hover(p), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5)}, "forearm_l": {"fwd": 1.5 * S(p + 1.0)},
        "blade_l": {"roll": 2.0 * S(p + 1.3)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.5)}, "forearm_r": {"fwd": 1.5 * S(p + 1.0)},
        "blade_r": {"roll": -2.0 * S(p + 1.3)},
        "cape_l": {"roll": -1.6 * S(p + 0.9)},
        "cape_r": {"roll": 1.6 * S(p + 1.2)},
    })


def walk(t, cfg):
    # plain walk: real steps, cape swaying with the stride, knives held low, raven gliding along
    p = t * PI2
    return merge(legs_depth(p, amp=22, knee=40, bob=0.035), raven_hover(p, 0.8), {
        "upperarm_l": {"fwd": -8 * S(p), "roll": -2}, "forearm_l": {"fwd": 6 - 4 * S(p)},
        "blade_l": {"roll": 4 * S(p - 0.8)},
        "upperarm_r": {"fwd": 8 * S(p), "roll": 2}, "forearm_r": {"fwd": 6 + 4 * S(p)},
        "blade_r": {"roll": -4 * S(p - 0.8)},
        "cape_l": {"roll": -3 + 4 * S(p + 1.4), "fwd": -4},
        "cape_r": {"roll": 3 + 4 * S(p + 1.4), "fwd": -4},
    })


def attack(t, cfg):
    # quick twin-knife scissor slash: arms cross in tight in front, then fling out and up to both sides
    # (an X opening), body dipping forward into it; impact at 0.42
    o = seg(t, [(0.0, 0.0), (0.28, -0.35), (0.34, -0.4), (0.42, 1.0), (0.58, 0.9), (1.0, 0.0)])
    on, op = max(-o, 0.0), max(o, 0.0)
    ck = seg(t, [(0.0, 0.0), (0.3, 0.35), (0.42, 0.15), (0.6, 0.2), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.3, 6.0), (0.42, 14.0), (0.6, 12.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), raven_hover(t * PI2 * 0.0), {
        "upperarm_l": {"roll": 70 * on - 105 * op, "fwd": 30 * on + 20 * op},
        "forearm_l": {"roll": 20 * on - 20 * op},
        "blade_l": {"roll": 15 * on - 25 * op},
        "upperarm_r": {"roll": -70 * on + 105 * op, "fwd": 30 * on + 20 * op},
        "forearm_r": {"roll": -20 * on + 20 * op},
        "blade_r": {"roll": -15 * on + 25 * op},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.4},
        "head": {"fwd": -lean * 0.8},
        "cape_l": {"roll": 6 * on - 12 * op},
        "cape_r": {"roll": -6 * on + 12 * op},
        "raven": {"loc": (0, 0, 0.05 * op), "roll": 10 * op},
    })


def cast(t, cfg):
    # 鸦群 / 终末鸦鸣: rise and throw both arms wide and up, cape flaring like wings, the raven climbing
    # high; then he flings his left knife hand out and the raven dives past him at the target; release at 0.6
    up = seg(t, [(0.0, 0.0), (0.42, 1.0), (0.5, 1.0), (0.6, -0.6), (0.8, -0.5), (1.0, 0.0)])
    u, d = max(up, 0.0), max(-up, 0.0)
    rise = seg(t, [(0.0, 0.0), (0.42, 0.06), (0.5, 0.07), (0.6, -0.02), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.45, 0.0), (0.6, 0.55), (0.8, 0.45), (1.0, 0.0)])
    # raven: climbs high above his head, then swoops down and out past his left side, circles back
    rx = seg(t, [(0.0, 0.0), (0.42, -0.08), (0.5, -0.12), (0.6, -1.45), (0.72, -1.6), (0.88, -0.6), (1.0, 0.0)])
    rz = seg(t, [(0.0, 0.0), (0.42, 0.5), (0.5, 0.55), (0.6, -0.2), (0.72, -0.3), (0.88, 0.1), (1.0, 0.0)])
    rr = seg(t, [(0.0, 0.0), (0.42, 14.0), (0.5, 18.0), (0.6, 40.0), (0.72, 30.0), (0.88, 6.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": -125 * u - 150 * d, "fwd": -10 * u + 20 * d},
        "forearm_l": {"roll": -20 * u + 15 * d, "fwd": 10 * d},
        "blade_l": {"roll": -10 * u},
        "upperarm_r": {"roll": 125 * u - 25 * d, "fwd": -10 * u + 35 * d},
        "forearm_r": {"roll": 20 * u, "fwd": 10 * d},
        "blade_r": {"roll": 10 * u},
        "spine": {"fwd": -6 * u + 12 * d},
        "chest": {"fwd": -4 * u + 6 * d},
        "head": {"fwd": 10 * u - 10 * d},
        "cape_l": {"roll": -16 * u + 4 * d, "fwd": 6 * u},
        "cape_r": {"roll": 16 * u - 4 * d, "fwd": 6 * u},
        "raven": {"loc": (rx, 0, rz), "roll": rr},
    })


CFG = {
 "id": "gideon", "sprite": "sprite_gideon.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "raven", "poly": [(208,98),(240,98),(300,116),(300,184),(262,184),(232,150),(220,128)],
   "z": 0.12, "thick": 0.03, "bones": ["raven"]},
  {"name": "blade_l", "poly": [(86,213),(105,213),(104,230),(110,247),(119,261),(128,277),(118,281),(103,266),(95,250),(87,232)],
   "z": 0.14, "thick": 0.03, "bones": ["blade_l"], "inpaint": True},
  {"name": "blade_r", "poly": [(211,226),(221,217),(264,263),(255,273)],
   "z": 0.14, "thick": 0.03, "bones": ["blade_r"], "inpaint": True},
  {"name": "arm_l", "poly": [(90,138),(114,138),(112,190),(108,213),(86,213),(86,192),(90,170)],
   "z": 0.1, "thick": 0.06, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(193,148),(210,148),(218,185),(222,214),(214,224),(204,222),(202,200),(193,178)],
   "z": 0.1, "thick": 0.06, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(96,4),(184,4),(214,48),(204,62),(174,68),(168,82),(126,82),(120,60),(98,32)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","cape_l","cape_r","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.4, "thigh_r": 1.4, "shin_l": 0.8, "shin_r": 0.8, "cape_l": 1.3, "cape_r": 1.3}},
  {"name": "leg_l", "poly": [(97,322),(134,322),(136,396),(88,396),(93,350)],
   "extend": [(100,268),(132,268),(132,330),(100,330)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(157,322),(191,322),(191,344),(222,362),(222,382),(156,382)],
   "extend": [(158,268),(190,268),(190,330),(158,330)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(102,60),(194,60),(206,120),(206,200),(214,228),(226,285),(84,285),(86,150)],
 "bones": {
  "hips": ((145,232),(145,190),None),
  "spine": ((145,190),(145,140),"hips"),
  "chest": ((145,140),(146,86),"spine"),
  "head": ((147,84),(150,14),"chest"),
  "upperarm_l": ((110,118),(103,165),"chest"),
  "forearm_l": ((103,165),(98,200),"upperarm_l"),
  "hand_l": ((98,200),(97,214),"forearm_l"),
  "blade_l": ((97,214),(122,276),"hand_l"),
  "upperarm_r": ((188,118),(203,165),"chest"),
  "forearm_r": ((203,165),(212,200),"upperarm_r"),
  "hand_r": ((212,200),(215,220),"forearm_r"),
  "blade_r": ((216,221),(258,268),"hand_r"),
  "cape_l": ((105,110),(40,290),"spine"),
  "cape_r": ((190,110),(250,290),"spine"),
  "thigh_l": ((128,236),(114,310),"hips"),
  "shin_l": ((114,310),(112,358),"thigh_l"),
  "foot_l": ((112,358),(108,388),"shin_l"),
  "thigh_r": ((162,236),(174,310),"hips"),
  "shin_r": ((174,310),(176,352),"thigh_r"),
  "foot_r": ((176,352),(212,372),"shin_r"),
  "raven": ((236,140),(288,162),None),
 },
 "style": "assassin_raven",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.0, "cz": 1.4, "yaw": 20.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.42},
  "cast": {"fn": cast, "frames": 20, "impact": 0.6},
 },
}
