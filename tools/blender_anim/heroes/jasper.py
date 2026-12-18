# 贾斯珀·齿轮: marksman / summoner with a steam-cannon arm (front-facing art, cannon on the screen-left side)
# The cannon arm (with its shoulder boilers and coils) is one rigid layer on one bone, so the machinery
# never bends; it pivots at the shoulder.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch

PI2 = math.tau
S = math.sin
C = math.cos


def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.2), {
        "gun": {"roll": 1.6 * S(p + 0.6), "fwd": 1.0 * S(p + 1.2), "loc": (0, 0, 0.005 * S(p))},
        "upperarm_r": {"roll": 1.4 * S(p + 0.5)},
        "forearm_r": {"fwd": 2.5 * S(p + 1.0)},
        "hand_r": {"roll": 3 * S(p + 1.6)},
    })


def walk(t, cfg):
    p = t * PI2
    return merge(legs_depth(p, amp=24, knee=42, bob=0.035), {
        # the heavy cannon arm lags and sways with the steps
        "gun": {"roll": 3.0 * S(p - 0.7) - 1.0, "fwd": -6 * S(p - 0.5), "loc": (0, 0, 0.008 * C(2 * p))},
        "chest": {"roll": 1.5 * S(p)},
        "upperarm_r": {"fwd": 18 * S(p), "roll": 3},
        "forearm_r": {"fwd": 14 + 9 * S(p + 0.4)},
        "hand_r": {"fwd": 6 * S(p + 0.8)},
    })


def attack(t, cfg):
    # 0..0.3 swing the cannon up level and aim to the cannon side, shot at 0.36 kicks the muzzle up and
    # the whole arm back, body rocks, recover
    aim = seg(t, [(0.0, 0.0), (0.3, -58.0), (0.36, -60.0), (1.0, 0.0)])
    kick = seg(t, [(0.0, 0.0), (0.33, 0.0), (0.38, -14.0), (0.55, -6.0), (0.75, -2.0), (1.0, 0.0)])
    back = seg(t, [(0.0, 0.0), (0.33, 0.0), (0.38, 0.07), (0.6, 0.03), (1.0, 0.0)])
    rock = seg(t, [(0.0, 0.0), (0.3, 1.0), (0.38, 1.6), (0.6, 0.9), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.25), (0.4, 0.35), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck, 0.7), {
        "gun": {"roll": aim + kick, "fwd": seg(t, [(0.0, 0.0), (0.3, 8.0), (1.0, 0.0)]), "loc": (back, 0, 0.01 * rock)},
        "hips": {"loc": (0.02 * rock, 0, 0)},
        "spine": {"roll": -3.0 * rock},
        "chest": {"roll": -3.5 * rock + kick * 0.2, "twist": 6 * rock},
        "head": {"roll": 2.5 * rock, "fwd": -2 * rock},
        "upperarm_r": {"roll": 10 * rock},
        "forearm_r": {"fwd": 12 * rock},
    })


def cast(t, cfg):
    # overload: brace low, raise the cannon high to the sky, free fist clenches up, big blast at 0.56 that
    # slams him down and back, recover
    raise_ = seg(t, [(0.0, 0.0), (0.4, -118.0), (0.54, -122.0), (0.58, -98.0), (0.7, -106.0), (0.8, -108.0), (1.0, 0.0)])
    kick = seg(t, [(0.0, 0.0), (0.54, 0.0), (0.58, 0.11), (0.8, 0.05), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.4, 0.55), (0.54, 0.6), (0.6, 0.95), (0.8, 0.7), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.4, -6.0), (0.56, -8.0), (0.62, -2.0), (1.0, 0.0)])
    fist = seg(t, [(0.0, 0.0), (0.4, 1.0), (0.8, 1.0), (1.0, 0.0)])
    shake = 2.5 * S(t * PI2 * 9) * seg(t, [(0.0, 0.0), (0.3, 1.0), (0.54, 1.0), (0.6, 0.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck, 0.8), {
        "gun": {"roll": raise_ + shake, "fwd": seg(t, [(0.0, 0.0), (0.4, 6.0), (1.0, 0.0)]), "loc": (kick, 0, -0.5 * kick)},
        "spine": {"fwd": lean, "roll": -4 * fist},
        "chest": {"fwd": lean * 0.5, "roll": -4 * fist},
        "head": {"fwd": -lean * 0.6 - 4 * fist, "roll": -4 * fist},
        "upperarm_r": {"roll": 40 * fist, "fwd": 25 * fist},
        "forearm_r": {"fwd": 70 * fist},
        "hand_r": {"fwd": 10 * fist},
    })


CFG = {
 "id": "jasper", "sprite": "sprite_jasper.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "gun", "poly": [(92,10),(140,10),(147,30),(147,60),(141,85),(130,104),(123,130),(119,155),(110,170),(101,190),(90,205),(78,228),(28,228),(28,168),(46,150),(53,110),(60,80),(78,52),(85,28)],
   "z": 0.12, "thick": 0.08, "bones": ["gun"], "inpaint": True},
  {"name": "arm_r", "poly": [(186,72),(200,70),(207,100),(214,138),(224,168),(234,190),(234,224),(204,224),(203,192),(199,160),(193,122),(185,96)],
   "z": 0.03, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(141,6),(166,4),(192,12),(195,44),(187,62),(172,69),(152,67),(145,52),(139,28)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(72,318),(105,318),(108,396),(62,396)],
   "extend": [(85,262),(103,262),(103,322),(81,322)], "mist_y": 360,
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(182,322),(215,322),(230,348),(234,396),(178,396)],
   "extend": [(186,258),(213,258),(213,326),(186,326)], "mist_y": 360,
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(150,40),(196,55),(204,120),(212,190),(232,300),(72,300),(100,200),(104,110),(110,75),(126,50)],
 "bones": {
  "hips": ((148,240),(148,200),None),
  "spine": ((148,200),(150,140),"hips"),
  "chest": ((150,140),(160,72),"spine"),
  "head": ((166,66),(166,8),"chest"),
  "gun": ((125,76),(55,196),"chest"),
  "upperarm_r": ((196,76),(210,140),"chest"),
  "forearm_r": ((210,140),(219,190),"upperarm_r"),
  "hand_r": ((219,190),(220,218),"forearm_r"),
  "thigh_l": ((90,245),(88,320),"hips"),
  "shin_l": ((88,320),(87,366),"thigh_l"),
  "foot_l": ((87,366),(84,382),"shin_l"),
  "thigh_r": ((198,245),(200,322),"hips"),
  "shin_r": ((200,322),(203,360),"thigh_r"),
  "foot_r": ((203,360),(220,372),"shin_r"),
 },
 "style": "ranged_cannon", "mist_y": 360,
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": -0.2, "cz": 1.5, "yaw": 18.0, "pitch": 14.0, "res": 340},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.36},
  "cast": {"fn": cast, "frames": 20, "impact": 0.58},
 },
}
