# 廷达罗斯·锐角 (tindalos): blind Hound of Tindalos, ranged roamer with a void crossbow held across the body
# in both hands. Front-facing art: canine skull mask in a ragged hood, long torn coat, legs visible.
# Rig: the crossbow is one rigid layer on bone "bow" (pivot at the rear hand). Each arm layer blends from a
# chest-driven bone at the shoulder/elbow to a grip bone parented to the bow at the hand, so both hands stay
# on the crossbow whatever the bow does (no IK needed).
# Special walk: angular skitter. The gait phase advances in four hard snaps per cycle (each step jumps in
# ~1 frame and then holds), the body zigzags left/right with a kinked spine as if cutting through corners,
# and the head jerks on its own 5-snap rhythm like a hound sniffing. The coat tails keep flowing smoothly.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease

PI2 = math.tau
S = math.sin
C = math.cos


def stair(t, n, k=0.3):
    """0..1 over the cycle in n hard snaps: each snap happens in the first k of its slot, then holds."""
    u = (t % 1.0) * n
    i = math.floor(u + 1e-9)
    f = u - i
    return (i + ease(min(f / k, 1.0))) / n


def bump(t, c, w):
    return math.exp(-((t - c) / w) ** 2)


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    # slow breathing, crossbow resting, the head gives a quick sniff twitch once per loop
    p = t * PI2
    tw = bump(t, 0.62, 0.035) - 0.6 * bump(t, 0.7, 0.03)
    return merge(idle_base(t, 1.2), {
        "head": {"roll": 6 * tw, "twist": 8 * tw, "fwd": -3 * tw},
        "bow": {"roll": 1.2 * S(p + 1.0), "loc": (0, 0, 0.004 * S(p + 0.6))},
        "cape_l": {"roll": 1.5 * S(p + 1.3)},
        "hem_l": {"roll": 1.2 * S(p + 1.2)}, "hem_r": {"roll": -1.2 * S(p + 1.5)},
    })


def walk(t, cfg):
    p = t * PI2
    q = stair(t, 4) * PI2                 # snapping gait phase (4 snaps = 2 steps per loop)
    h = stair(t + 0.13, 5, 0.25) * PI2    # head on its own jerky rhythm
    lunge = abs(S(q))                     # 1 on the two lunge holds, 0 on the two gathered holds
    return merge(legs_depth(q, amp=30, knee=52, bob=0.0), crouch(0.28 + 0.12 * lunge, 0.9), {
        "hips": {"loc": (0.1 * S(q), 0, -0.035 * lunge), "roll": 6 * S(q), "twist": 10 * S(q)},
        # kinked, angular torso: spine and chest bend against each other
        "spine": {"roll": 14 * S(q), "fwd": 10 + 5 * lunge},
        "chest": {"roll": -19 * S(q), "fwd": 5, "twist": -12 * S(q)},
        "head": {"roll": 12 * S(h) + 6 * S(q), "twist": 16 * C(h), "fwd": -10 - 4 * lunge},
        # crossbow held low, snapping with the body
        "bow": {"roll": -6 + 5 * S(q + 0.8), "loc": (0, 0, -0.01 * lunge)},
        "cape_l": {"roll": -6 * S(p - 1.0) - 4, "fwd": 6 * S(p - 0.7)},
        "hem_l": {"roll": -7 * S(p - 0.9), "fwd": 8 * S(p - 0.7)},
        "hem_r": {"roll": -7 * S(p - 0.9), "fwd": -8 * S(p - 0.7)},
    })


def attack(t, cfg):
    # snap the crossbow up level, shot at 0.32 kicks it up and back, body jolts, recover
    aim = seg(t, [(0.0, 0.0), (0.22, 1.0), (0.66, 1.0), (1.0, 0.0)])
    kick = seg(t, [(0.0, 0.0), (0.28, 0.0), (0.33, 1.0), (0.5, 0.35), (0.7, 0.1), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(0.18 * aim + 0.1 * kick, 0.8), {
        "hips": {"loc": (-0.03 * kick, 0, 0)},
        "bow": {"roll": 24 * aim + 10 * kick, "loc": (-0.05 * kick, 0, 0.03 * aim)},
        "upperarm_r": {"roll": 14 * aim + 4 * kick},
        "spine": {"roll": 3 * aim + 4 * kick},
        "chest": {"roll": 2 * aim + 3 * kick, "twist": -6 * aim},
        "head": {"roll": -5 * aim - 3 * kick, "fwd": -4 * aim, "twist": -6 * aim},
        "cape_l": {"roll": 5 * kick},
        "hem_l": {"roll": 3 * kick}, "hem_r": {"roll": 3 * kick},
    })


def cast(t, cfg):
    # 空间夹角: three hard angular snaps that fold the hound lower and lower from side to side (as if slipping
    # through corners), then a long lunge to the right with the crossbow levelled; prism shot at 0.55, recover
    def snaps(v1, v2, v3, v4, v5):
        return seg(t, [(0.0, 0.0), (0.07, 0.0), (0.1, v1), (0.18, v1), (0.21, v2), (0.28, v2), (0.31, v3),
                       (0.38, v3), (0.48, v4), (0.72, v5), (1.0, 0.0)])
    coil = snaps(20.0, -18.0, 26.0, -20.0, -16.0)          # spine roll
    ck = snaps(0.3, 0.5, 0.75, 0.8, 0.7)                    # knees
    hd = snaps(-26.0, 22.0, -30.0, 14.0, 10.0)              # head jerks against the body
    sx = snaps(-0.08, 0.07, -0.11, 0.24, 0.2)               # hips side shift (zigzag, then the lunge)
    aim = snaps(-10.0, 8.0, -14.0, 26.0, 24.0)              # crossbow angle
    kick = seg(t, [(0.0, 0.0), (0.51, 0.0), (0.56, 1.0), (0.72, 0.4), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck, 0.9), {
        "hips": {"loc": (sx - 0.04 * kick, 0, -0.07 * ck), "roll": 0.4 * coil},
        "spine": {"roll": coil, "fwd": 10 * ck},
        "chest": {"roll": -0.7 * coil + 4 * kick, "twist": -0.8 * coil},
        "head": {"roll": hd, "twist": -hd * 0.7, "fwd": -8 * ck},
        "bow": {"roll": aim + 14 * kick, "loc": (-0.07 * kick, 0, 0.03 * max(aim, 0) / 26.0)},
        "upperarm_r": {"roll": 0.55 * max(aim, 0) + 5 * kick},
        "cape_l": {"roll": -0.6 * coil + 8 * kick},
        "hem_l": {"roll": -0.5 * coil - 30 * sx}, "hem_r": {"roll": -0.5 * coil - 30 * sx},
    })


CFG = {
 "id": "tindalos", "sprite": "sprite_tindalos.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "arm_l", "poly": [(64,116),(92,117),(114,117),(132,117),(144,126),(144,142),(136,151),(118,149),(100,143),(86,143),(70,143),(62,130)],
   "z": 0.16, "thick": 0.06, "bones": ["forearm_l", "grip_l"], "inpaint": True, "wpow": 3.0},
  {"name": "arm_r", "poly": [(160,96),(186,98),(190,124),(192,152),(186,160),(166,160),(162,130)],
   "z": 0.08, "thick": 0.06, "bones": ["upperarm_r", "grip_r"], "inpaint": True, "wpow": 3.0},
  {"name": "bow", "poly": [(94,96),(110,99),(140,122),(165,138),(182,141),(243,150),(249,155),(251,190),(258,210),(264,229),(250,233),(236,224),(218,213),(180,213),(150,207),(149,192),(165,188),(165,178),(164,160),(150,153),(140,147),(118,129),(100,115),(92,105)],
   "z": 0.12, "thick": 0.05, "bones": ["bow"], "inpaint": True},
  {"name": "head", "poly": [(110,0),(170,0),(170,70),(152,70),(138,64),(124,68),(114,64),(106,40)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "cape_l", "hem_l", "hem_r", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.3, "thigh_r": 1.3, "hem_l": 1.0, "hem_r": 1.0, "cape_l": 0.8}},
  {"name": "leg_l", "poly": [(104,246),(140,246),(140,330),(132,396),(74,396),(96,366),(104,330)],
   "extend": [(106,200),(149,200),(149,304),(140,304),(140,250),(106,250)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(158,246),(182,246),(184,330),(198,340),(210,396),(162,396),(164,340),(158,300)],
   "extend": [(149,200),(184,200),(184,250),(158,250),(158,304),(149,304)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(100,58),(186,58),(196,120),(198,150),(196,200),(206,232),(190,250),(100,250),(92,150),(60,146),(60,114),(90,110)],
 "bones": {
  "hips": ((148, 215), (148, 180), None),
  "spine": ((148, 180), (146, 135), "hips"),
  "chest": ((146, 135), (140, 90), "spine"),
  "head": ((138, 66), (140, 6), "chest"),
  "cape_l": ((92, 100), (62, 175), "chest"),
  "forearm_l": ((74, 130), (114, 132), "chest"),
  "upperarm_r": ((176, 96), (178, 148), "chest"),
  "bow": ((128, 132), (240, 212), "chest"),
  "grip_l": ((118, 132), (138, 138), "bow"),
  "grip_r": ((176, 152), (182, 176), "bow"),
  "hem_l": ((106, 225), (62, 340), "hips"),
  "hem_r": ((186, 225), (214, 340), "hips"),
  "thigh_l": ((128, 218), (122, 300), "hips"),
  "shin_l": ((122, 300), (116, 362), "thigh_l"),
  "foot_l": ((116, 362), (88, 386), "shin_l"),
  "thigh_r": ((166, 218), (172, 300), "hips"),
  "shin_r": ((172, 300), (182, 362), "thigh_r"),
  "foot_r": ((182, 362), (202, 390), "shin_r"),
 },
 "style": "ranged_hound",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.05, "cz": 1.4, "yaw": 18.0, "pitch": 14.0, "res": 340},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.32},
  "cast": {"fn": cast, "frames": 20, "impact": 0.55},
 },
}
