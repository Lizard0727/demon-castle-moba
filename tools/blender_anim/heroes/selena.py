# 瑟琳娜·马洛: heretic inquisitor, melee fighter with a long serrated arm-blade (front-facing art,
# already in a forward lunge toward screen-left). Special walk: a low predatory hunting stride.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease

PI2 = math.tau
S = math.sin
C = math.cos


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    # coiled, breathing, blade twitching like it's hungry
    p = t * PI2
    return merge(idle_base(t, 1.25), {
        "upperarm_l": {"roll": -1.4 * S(p + 0.4), "fwd": 1.2 * S(p)},
        "forearm_l": {"roll": 1.2 * S(p + 0.9)},
        "blade": {"roll": 1.8 * S(p + 1.4)},
        "upperarm_r": {"roll": 1.6 * S(p + 0.6)},
        "forearm_r": {"roll": -2.0 * S(p + 1.1)},
        "hand_r": {"roll": 3.0 * S(p + 1.6)},
        "coat_l": {"roll": 1.5 * S(p + 0.8)},
        "coat_r": {"roll": -1.5 * S(p + 1.2)},
    })


def walk(t, cfg):
    """Predatory hunting stride: stays low and leaning into the hunt, blade trailing low at her side,
    quick urgent steps with a sharp drop on each plant, head level and locked on the prey, coat snapping."""
    p = t * PI2
    st = abs(S(p))                       # 0 at each foot plant, 1 mid-stride (two beats per cycle)
    drop = (1 - st) ** 3                 # sharp dip right on the plant
    legs = legs_depth(p, amp=17, knee=38, bob=0.0)
    return merge(legs, crouch(0.32 + 0.12 * drop, 0.9), {
        "hips": {"loc": (0.022 * S(p), 0, -0.035 * drop + 0.01), "roll": 1.5 * S(p)},
        # hunched low over the legs, leaning toward the prey
        "spine": {"roll": 10 + 1.5 * S(2 * p), "fwd": 16 + 3 * drop},
        "chest": {"roll": 4, "fwd": 8 + 3 * drop, "twist": -8 * S(p)},
        # head counter-tilts so the gaze stays level and fixed ahead
        "head": {"roll": -8, "fwd": -16 - 4 * drop, "twist": 5 * S(p)},
        # blade arm hangs back, the blade trailing low beside her, tip skimming the ground
        "upperarm_l": {"roll": 10 + 3 * S(p), "fwd": 28 - 4 * S(p)},
        "forearm_l": {"roll": 6 + 3 * S(p + 0.6)},
        "blade": {"roll": -22 + 5 * S(p + 1.3)},
        # clawed hand reaching ahead toward the prey, grasping in rhythm with the steps
        "upperarm_r": {"roll": -4 + 3 * S(p), "fwd": 46 + 8 * S(p + math.pi)},
        "forearm_r": {"roll": -4, "fwd": 18 + 8 * S(p + math.pi + 0.5)},
        "hand_r": {"roll": 8 * S(2 * p + 0.5), "fwd": 10},
        # coat tails whip behind
        "coat_l": {"roll": -6 + 6 * S(2 * p + 1.0), "fwd": -8},
        "coat_r": {"roll": 6 + 7 * S(2 * p + 1.6), "fwd": -8},
    })


def attack(t, cfg):
    # 裁罪锯斩: cock the blade across and up high on her right side, then a wide sweeping saw-slash over the top
    # that whips out far to the left (her lunge side) with a deep lunge; impact at 0.48
    # one continuous CCW loop: across the front and up the right side (windup), over the top and out
    # to the far left (strike, nearly horizontal), then settle back to the rest angle (+360 = rest)
    ua = seg(t, [(0.0, 0.0), (0.2, 95.0), (0.34, 182.0), (0.4, 188.0), (0.48, 318.0), (0.64, 322.0), (1.0, 360.0)])
    uf = seg(t, [(0.0, 0.0), (0.14, 24.0), (0.34, 0.0), (0.48, 14.0), (0.64, 12.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.34, -12.0), (0.4, -16.0), (0.48, 8.0), (0.62, 6.0), (1.0, 0.0)])
    bl = seg(t, [(0.0, 0.0), (0.34, -6.0), (0.4, -12.0), (0.48, -10.0), (0.62, -8.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.36, -1.0), (0.48, 1.0), (0.66, 0.85), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.12), (0.48, 0.7), (0.68, 0.6), (1.0, 0.0)])
    bp, bn = max(body, 0.0), max(-body, 0.0)
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (-0.09 * bp + 0.03 * bn, 0, 0)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "blade": {"roll": bl},
        "spine": {"roll": 11 * bp - 7 * bn, "fwd": 8 * bp},
        "chest": {"roll": 5 * bp - 4 * bn, "twist": 14 * bp - 12 * bn},
        "head": {"roll": -6 * bp + 4 * bn, "fwd": -6 * bp},
        "upperarm_r": {"roll": 24 * bp - 6 * bn, "fwd": 18 * bn - 8 * bp},
        "forearm_r": {"roll": 12 * bp, "fwd": 10 * bn},
        "coat_l": {"roll": -10 * bp + 5 * bn},
        "coat_r": {"roll": 12 * bp - 4 * bn},
    })


def cast(t, cfg):
    # 圣裁狂舞: rise on the blood oath with the blade raised high and the claw flung wide, then a full
    # whirling loop of the blade (over the head, round the right side) that lands in a deep low lunge
    # with the blade whipped out past her rest pose; impact at 0.62
    rise = seg(t, [(0.0, 0.0), (0.36, 0.08), (0.44, 0.09), (0.56, 0.0), (0.62, -0.03), (1.0, 0.0)])
    ua = seg(t, [(0.0, 0.0), (0.36, -146.0), (0.44, -152.0), (0.52, -262.0), (0.62, -372.0), (0.72, -378.0), (1.0, -360.0)])
    uf = seg(t, [(0.0, 0.0), (0.36, -8.0), (0.52, 18.0), (0.62, 14.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.36, -16.0), (0.44, -20.0), (0.62, 6.0), (1.0, 0.0)])
    bl = seg(t, [(0.0, 0.0), (0.36, -8.0), (0.52, 10.0), (0.62, -14.0), (0.72, -16.0), (1.0, 0.0)])
    ar = seg(t, [(0.0, 0.0), (0.36, 62.0), (0.44, 68.0), (0.56, 30.0), (0.62, 24.0), (0.8, 20.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.0), (0.52, 0.3), (0.62, 0.9), (0.8, 0.78), (1.0, 0.0)])
    tw = seg(t, [(0.0, 0.0), (0.44, 16.0), (0.54, -10.0), (0.62, -20.0), (0.8, -16.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.4, -8.0), (0.62, 12.0), (0.8, 10.0), (1.0, 0.0)])
    side = seg(t, [(0.0, 0.0), (0.4, -4.0), (0.62, 12.0), (0.8, 10.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (-0.007 * side, 0, rise), "twist": tw * 0.4},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "blade": {"roll": bl},
        "upperarm_r": {"roll": ar, "fwd": seg(t, [(0, 0), (0.44, -8.0), (0.62, 16.0), (1, 0)])},
        "forearm_r": {"roll": seg(t, [(0, 0), (0.44, 28.0), (0.62, 8.0), (1, 0)])},
        "hand_r": {"roll": seg(t, [(0, 0), (0.44, 22.0), (0.62, 4.0), (1, 0)])},
        "spine": {"fwd": lean, "roll": side, "twist": tw * 0.3},
        "chest": {"fwd": lean * 0.5, "twist": tw * 0.4},
        "head": {"fwd": -lean * 0.6, "roll": -side * 0.6, "twist": -tw * 0.5},
        "coat_l": {"roll": seg(t, [(0, 0), (0.44, 8.0), (0.62, -14.0), (0.85, -6.0), (1, 0)])},
        "coat_r": {"roll": seg(t, [(0, 0), (0.44, -8.0), (0.62, 16.0), (0.85, 8.0), (1, 0)])},
    })


CFG = {
 "id": "selena", "sprite": "sprite_selena.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "blade", "poly": [(52,152),(104,184),(70,200),(57,215),(50,232),(40,252),(28,282),(0,290),(0,190),(20,175)],
   "z": 0.15, "thick": 0.04, "bones": ["blade"]},
  {"name": "arm_l", "poly": [(98,84),(142,90),(142,108),(128,122),(114,140),(106,160),(104,184),(52,152),(66,128),(84,100)],
   "z": 0.11, "thick": 0.06, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(204,92),(240,95),(262,135),(290,185),(290,252),(234,252),(232,212),(232,196),(222,162),(205,132)],
   "z": 0.05, "thick": 0.06, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(112,4),(218,4),(218,68),(196,92),(138,92),(114,70)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "front_leg", "poly": [(128,212),(168,206),(166,236),(152,262),(146,300),(142,345),(150,396),(55,396),(80,352),(92,300),(108,256),(120,232)],
   "z": 0.03, "thick": 0.07, "bones": ["thigh_l","shin_l","foot_l"], "inpaint": True, "wpow": 5.0},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","coat_l","coat_r","thigh_l","thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 0.5, "thigh_r": 0.7, "coat_l": 1.4, "coat_r": 1.4}},
  {"name": "leg_r", "poly": [(166,256),(200,256),(204,300),(202,336),(150,336),(158,292)],
   "extend": [(170,206),(206,206),(206,262),(168,262)],
   "z": -0.06, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(140,86),(194,86),(214,100),(222,160),(226,200),(212,252),(128,252),(118,150),(122,102)],
 "bones": {
  "hips": ((168,205),(168,170),None),
  "spine": ((168,170),(166,130),"hips"),
  "chest": ((166,130),(165,88),"spine"),
  "head": ((165,86),(163,14),"chest"),
  "upperarm_l": ((124,100),(100,138),"chest"),
  "forearm_l": ((100,138),(78,170),"upperarm_l"),
  "hand_l": ((78,170),(72,180),"forearm_l"),
  "blade": ((76,172),(10,266),"hand_l"),
  "upperarm_r": ((212,104),(238,160),"chest"),
  "forearm_r": ((238,160),(254,205),"upperarm_r"),
  "hand_r": ((254,205),(262,242),"forearm_r"),
  "coat_l": ((128,190),(78,262),"hips"),
  "coat_r": ((212,225),(244,312),"hips"),
  "thigh_l": ((158,204),(142,242),"hips"),
  "shin_l": ((142,242),(114,345),"thigh_l"),
  "foot_l": ((114,345),(100,386),"shin_l"),
  "thigh_r": ((190,210),(196,262),"hips"),
  "shin_r": ((196,262),(190,300),"thigh_r"),
  "foot_r": ((190,300),(182,322),"shin_r"),
 },
 "style": "melee_hunter",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": -0.15, "cz": 1.3, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.48},
  "cast": {"fn": cast, "frames": 20, "impact": 0.62},
 },
}
