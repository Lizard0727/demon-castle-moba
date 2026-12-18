# 塔姆辛·锁魂: soul-chain warden, control warrior (front-facing art). A heavy chain with a shackle hangs from
# the screen-left fist (two bones so it bends and whips), chains wound round both arms, keys at the belt.
# Walk: a heavy armoured warden's march, the hanging chain swinging like a pendulum behind the step.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease

PI2 = math.tau
S = math.sin
C = math.cos


def _chain(arm_rolls, w1, lag):
    """w1: world angle of the upper chain (0 = hanging straight down, + = CCW on screen);
    lag: extra angle of the lower chain relative to the upper one"""
    return {"chain1": {"roll": w1 - sum(arm_rolls)}, "chain2": {"roll": lag}}


# ------------------------------------------------------------------ idle
def idle(t, cfg):
    p = t * PI2
    ua = -1.2 * S(p + 0.5)
    fa = 1.0 * S(p + 1.0)
    return merge(idle_base(t, 1.2), _chain([ua, fa], 2.0 * S(p + 1.6), 2.5 * S(p + 0.9)), {
        "upperarm_l": {"roll": ua, "fwd": 1.0 * S(p)},
        "forearm_l": {"roll": fa},
        "chain1": {"fwd": -1.5 * S(p + 1.2)},
        "upperarm_r": {"roll": 1.3 * S(p + 0.5)},
        "forearm_r": {"fwd": 2.0 * S(p + 1.0)},
        "hand_r": {"roll": 2.0 * S(p + 1.4)},
    })


# ------------------------------------------------------------------ walk: heavy warden march
def walk(t, cfg):
    p = t * PI2
    ua = -2.0
    af = -10 * S(p)
    return merge(legs_depth(p, amp=22, knee=40, bob=0.04), _chain([ua], 7 * S(p - 1.1), 6 * S(p - 2.0)), {
        "spine": {"fwd": 3},
        "chest": {"roll": -1.2 * S(2 * p)},
        "head": {"fwd": -2 + 1.5 * C(2 * p)},
        # chain arm swings a little, the chain trails it toward / away from the camera
        "upperarm_l": {"fwd": af, "roll": ua},
        "forearm_l": {"fwd": 6 - 4 * S(p)},
        "chain1": {"fwd": -0.6 * af + 6 * S(p - 1.2)},
        "chain2": {"fwd": 5 * S(p - 2.0)},
        # free fist swings heavily
        "upperarm_r": {"fwd": 16 * S(p), "roll": 2},
        "forearm_r": {"fwd": 12 + 8 * S(p)},
    })


# ------------------------------------------------------------------ attack: 勾魂锁链 sideways chain lash
def attack(t, cfg):
    # 0..0.3 swing the chain arm up high over the left shoulder, chain trailing; 0.42 lash it out to the
    # left so the chain snaps out straight past the fist (shackle at full reach), then it falls back
    ua = seg(t, [(0.0, 0.0), (0.3, -148.0), (0.42, -78.0), (0.56, -70.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.3, -8.0), (0.42, 4.0), (0.56, 4.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.3, 22.0), (0.42, -6.0), (0.56, -4.0), (1.0, 0.0)])
    w1 = seg(t, [(0.0, 0.0), (0.16, 14.0), (0.3, -40.0), (0.42, -84.0), (0.5, -76.0), (0.64, -24.0), (0.78, 12.0), (0.9, -4.0), (1.0, 0.0)])
    lag = seg(t, [(0.0, 0.0), (0.16, 8.0), (0.3, 30.0), (0.38, 16.0), (0.42, -2.0), (0.5, -8.0), (0.64, 16.0), (0.78, 8.0), (0.9, -4.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.42, 1.0), (0.62, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.08), (0.42, 0.6), (0.62, 0.5), (1.0, 0.0)])
    bp, bn = max(body, 0.0), max(-body, 0.0)
    return merge(idle_base(0.0), crouch(ck), _chain([ua, fa], w1, lag), {
        "hips": {"loc": (-0.05 * bp + 0.02 * bn, 0, 0.015 * bn)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "spine": {"roll": 7 * bp - 4 * bn, "fwd": 6 * bp},
        "chest": {"twist": 14 * bp - 10 * bn, "roll": 4 * bp - 3 * bn},
        "head": {"roll": -4 * bp + 2 * bn, "fwd": -4 * bp},
        "upperarm_r": {"roll": 12 * bn + 20 * bp, "fwd": -10 * body},
        "forearm_r": {"fwd": 16 * abs(body)},
    })


# ------------------------------------------------------------------ cast: 囚笼 / 终身监禁 whirl and slam
def cast(t, cfg):
    # 0..0.28 raise the chain fist overhead, the chain whirls round it one and a half turns; 0.58 slam the
    # fist down to the front-left and the chain crashes into the ground past it, deep crouch, the free fist
    # pounds down too; hold; the chain settles back to hanging
    ua = seg(t, [(0.0, 0.0), (0.14, -60.0), (0.28, -160.0), (0.46, -168.0), (0.58, -42.0), (0.82, -36.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.28, -6.0), (0.46, -8.0), (0.58, 12.0), (0.82, 10.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.28, 10.0), (0.46, 12.0), (0.58, -4.0), (1.0, 0.0)])
    w1 = seg(t, [(0.0, 0.0), (0.12, -12.0), (0.28, 170.0), (0.44, 520.0), (0.58, 676.0), (0.66, 680.0), (0.8, 726.0), (0.92, 716.0), (1.0, 720.0)])
    lag = seg(t, [(0.0, 0.0), (0.12, 10.0), (0.28, -26.0), (0.44, -24.0), (0.58, 2.0), (0.66, 6.0), (0.76, 22.0), (0.88, -6.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.28, 0.0), (0.46, 0.05), (0.58, 0.95), (0.82, 0.85), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.3, 0.05), (0.46, 0.06), (0.54, 0.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.4, -8.0), (0.58, 18.0), (0.82, 15.0), (1.0, 0.0)])
    ar = seg(t, [(0.0, 0.0), (0.28, 44.0), (0.46, 52.0), (0.58, 18.0), (0.82, 16.0), (1.0, 0.0)])
    arf = seg(t, [(0.0, 0.0), (0.28, -6.0), (0.58, 34.0), (0.82, 30.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), _chain([ua, fa], w1, lag), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "upperarm_r": {"roll": ar, "fwd": arf},
        "forearm_r": {"fwd": seg(t, [(0, 0), (0.28, 30.0), (0.58, 8.0), (1, 0)])},
        "spine": {"fwd": lean, "roll": seg(t, [(0, 0), (0.4, -4.0), (0.58, 5.0), (0.82, 4.0), (1, 0)])},
        "chest": {"fwd": lean * 0.5, "twist": seg(t, [(0, 0), (0.4, -8.0), (0.58, 10.0), (0.82, 8.0), (1, 0)])},
        "head": {"fwd": -lean * 0.5},
    })


CFG = {
 "id": "tamsin", "sprite": "sprite_tamsin.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "chain", "poly": [(50,190),(84,190),(86,250),(88,285),(92,310),(84,350),(30,350),(34,300),(44,280),(48,250)],
   # links continued up inside the fist so the grip never shows a gap
   "extend": [(56,178),(78,178),(78,194),(56,194)],
   "z": 0.15, "thick": 0.04, "bones": ["chain1","chain2"], "wpow": 5.0},
  {"name": "arm_l", "poly": [(98,60),(128,58),(134,80),(122,114),(108,144),(100,164),(95,198),(44,198),(44,170),(60,146),(76,118),(86,88)],
   "z": 0.11, "thick": 0.07, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(194,46),(224,42),(250,60),(264,98),(270,140),(268,190),(264,238),(222,240),(220,205),(216,175),(210,140),(205,110),(196,88)],
   "z": 0.03, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(138,10),(156,0),(178,2),(192,28),(194,54),(182,64),(150,66),(136,50)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(100,301),(153,301),(154,396),(76,396),(82,352),(100,338)],
   "extend": [(108,255),(150,255),(150,306),(108,306)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(194,301),(252,301),(252,396),(196,396),(195,340)],
   "extend": [(198,255),(244,255),(244,306),(198,306)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(124,70),(140,60),(190,60),(204,90),(206,140),(210,200),(242,300),(92,300),(100,200),(108,150),(118,110)],
 "bones": {
  "hips": ((168,240),(168,200),None),
  "spine": ((168,200),(166,145),"hips"),
  "chest": ((166,145),(165,68),"spine"),
  "head": ((165,64),(165,6),"chest"),
  "upperarm_l": ((118,82),(88,140),"chest"),
  "forearm_l": ((88,140),(68,178),"upperarm_l"),
  "hand_l": ((68,178),(66,192),"forearm_l"),
  "chain1": ((66,188),(64,268),"hand_l"),
  "chain2": ((64,268),(60,344),"chain1"),
  "upperarm_r": ((222,78),(240,150),"chest"),
  "forearm_r": ((240,150),(242,205),"upperarm_r"),
  "hand_r": ((242,205),(242,234),"forearm_r"),
  "thigh_l": ((130,245),(126,322),"hips"),
  "shin_l": ((126,322),(122,366),"thigh_l"),
  "foot_l": ((122,366),(100,386),"shin_l"),
  "thigh_r": ((215,245),(220,322),"hips"),
  "shin_r": ((220,322),(222,368),"thigh_r"),
  "foot_r": ((222,368),(226,390),"shin_r"),
 },
 "style": "melee_control",
 # frame grown for the chain lash and the overhead whirl; res raised so pixels per world unit match bram
 "view": {"frame_w": 4.6, "frame_h": 4.6, "cx": -0.35, "cz": 1.7, "yaw": 18.0, "pitch": 14.0, "res": 409},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.42},
  "cast": {"fn": cast, "frames": 22, "impact": 0.58},
 },
}
