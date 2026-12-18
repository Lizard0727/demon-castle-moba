# 傩面武僧·烬: masked fighting monk, flaming fists (front-facing art, guard stance)
# Special walk: light bouncing martial-arts step (two small hops per cycle, guard fists bobbing).
import math, os, importlib.util
import anims as A
from anims import seg, merge, idle_base, crouch, ease

_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(os.path.dirname(os.path.abspath(__file__)), "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)

PI2 = math.tau
S = math.sin
C = math.cos


# ------------------------------------------------------------------ helpers
def _ang(a, b):
    return math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))   # screen CCW, image y down


def _wrap(d):
    return (d + 180.0) % 360.0 - 180.0


def ik2(cfg, upper, fore, target):
    """2D two-bone IK in the screen plane: rolls for upper/fore so the forearm tail reaches target (image px).
    keeps the elbow on the same side as in the painting."""
    B = cfg["bones"]
    sh, el = B[upper][0], B[upper][1]
    tl = B[fore][1]
    L1 = math.dist(sh, el); L2 = math.dist(el, tl)
    dx, dy = target[0] - sh[0], target[1] - sh[1]
    d = math.hypot(dx, dy)
    d = min(max(d, abs(L1 - L2) + 1e-3), L1 + L2 - 1e-3)
    ux, uy = dx / max(math.hypot(dx, dy), 1e-6), dy / max(math.hypot(dx, dy), 1e-6)
    tgt = (sh[0] + ux * d, sh[1] + uy * d)
    a = (L1 * L1 - L2 * L2 + d * d) / (2 * d)
    h = math.sqrt(max(L1 * L1 - a * a, 0.0))
    mx, my = sh[0] + ux * a, sh[1] + uy * a
    # side of the rest elbow relative to shoulder->rest tail
    side = (tl[0] - sh[0]) * (el[1] - sh[1]) - (tl[1] - sh[1]) * (el[0] - sh[0])
    sg = 1.0 if side >= 0 else -1.0
    e = (mx - sg * uy * h * -1.0, my + sg * ux * h * -1.0)
    # pick the elbow solution on the rest side
    c1 = (tgt[0] - sh[0]) * (e[1] - sh[1]) - (tgt[1] - sh[1]) * (e[0] - sh[0])
    if (c1 >= 0) != (side >= 0):
        e = (mx + sg * uy * h * -1.0, my - sg * ux * h * -1.0)
    ru = _wrap(_ang(sh, e) - _ang(sh, el))
    rf = _wrap(_ang(e, tgt) - _ang(el, tl) - ru)
    return {upper: {"roll": ru}, fore: {"roll": rf}}


GUARD_L = (88, 82)     # rest forearm tails
GUARD_R = (216, 132)


def flaps(p, amp=1.0, ph=0.0):
    return {
        "flap_l": {"roll": amp * 5 * S(p + ph)},
        "flap_r": {"roll": -amp * 6 * S(p + ph + 0.5)},
        "flap_c": {"roll": amp * 3 * S(p + ph + 0.9)},
    }


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.25), flaps(p, 0.5, -0.8), {
        "upperarm_l": {"roll": 1.6 * S(p + 0.5), "fwd": 1.5 * S(p)},
        "forearm_l": {"roll": -1.5 * S(p + 1.0)},
        "upperarm_r": {"roll": -1.8 * S(p + 0.7)},
        "forearm_r": {"roll": 2.0 * S(p + 1.2)},
    })


def walk(t, cfg):
    # light martial-arts bounce: two small hops per loop (one per step) on the balls of the feet,
    # a little side-to-side shuffle, guard fists bobbing just after each landing
    p = t * PI2
    hop = abs(S(p)) ** 0.7                  # 0 at contact, 1 in the air (sharp turn at contact = bounce)
    land = max(0.0, C(2 * p)) ** 4          # short knee give right at contact
    bob = S(2 * p - 0.9)                    # fists lag the bounce
    side = S(p)
    gl = (GUARD_L[0] + 3 * side, GUARD_L[1] + 7 * bob)
    gr = (GUARD_R[0] - 3 * side, GUARD_R[1] + 8 * bob)
    return merge(flaps(2 * p, 1.8, -1.4), ik2(cfg, "upperarm_l", "forearm_l", gl), ik2(cfg, "upperarm_r", "forearm_r", gr), {
        "hips": {"loc": (0.045 * side, 0, 0.10 * hop - 0.06 * land), "roll": 3.0 * side, "twist": 7 * side},
        "thigh_l": {"fwd": 20 * side + 14 * land, "roll": -4 * land},
        "thigh_r": {"fwd": -20 * side + 14 * land, "roll": 4 * land},
        "shin_l": {"fwd": -12 - 30 * max(0.0, S(p)) * hop - 22 * land},
        "shin_r": {"fwd": -12 - 30 * max(0.0, -S(p)) * hop - 22 * land},
        "foot_l": {"fwd": 16 + 10 * hop},       # heels up: toes point down
        "foot_r": {"fwd": 16 + 10 * hop},
        "spine": {"fwd": 6 + 4 * land, "roll": -2 * side},
        "chest": {"twist": -8 * side, "roll": -1.5 * side, "fwd": 3 * land},
        "head": {"fwd": -4 - 4 * land, "twist": 5 * side},
        "hand_l": {"roll": -4 * bob}, "hand_r": {"roll": 4 * bob},
    })


def attack(t, cfg):
    # combo: quick lead jab (t .12), rear hook across the chest (t .27), load, strong lead punch with lunge (t .5)
    rl = seg(t, [(0.0, GUARD_L), (0.16, GUARD_L), (0.22, (100, 112)), (0.28, (142, 104)), (0.38, (104, 92)),
                 (0.5, (96, 86)), (0.7, (92, 84)), (1.0, GUARD_L)])
    rr = seg(t, [(0.0, GUARD_R), (0.05, (208, 136)), (0.12, (232, 112)), (0.2, GUARD_R), (0.38, (196, 126)),
                 (0.5, (240, 96)), (0.66, (239, 98)), (1.0, GUARD_R)])
    tw = seg(t, [(0.0, 0.0), (0.12, 0.3), (0.2, 0.0), (0.28, -0.4), (0.38, -0.8), (0.5, 1.0), (0.66, 0.85), (1.0, 0.0)])
    lunge = seg(t, [(0.0, 0.0), (0.12, 0.03), (0.2, 0.0), (0.38, -0.04), (0.5, 0.17), (0.66, 0.15), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.6), (0.5, 0.5), (0.66, 0.45), (1.0, 0.0)])
    pk = max(tw, 0.0)
    return merge(idle_base(0.0), crouch(ck, 0.7), flaps(PI2 * t, 1.2 * abs(tw) + 0.2),
                 ik2(cfg, "upperarm_l", "forearm_l", rl), ik2(cfg, "upperarm_r", "forearm_r", rr), {
        "hips": {"loc": (lunge, 0, 0), "twist": 8 * tw},
        "hand_r": {"roll": 10 * pk},
        "spine": {"roll": -11 * tw, "fwd": 8 * pk},
        "chest": {"twist": 12 * tw, "roll": -7 * tw},
        "head": {"roll": 4 * tw, "twist": -5 * tw},
    })


def cast(t, cfg):
    # gather the fire: crouch, both fists pulled together at the chest (t .3-.48),
    # then burst out wide and up with a small jump (t .6), land, recover
    rl = seg(t, [(0.0, GUARD_L), (0.3, (126, 120)), (0.48, (130, 122)), (0.6, (52, 34)), (0.8, (58, 40)), (1.0, GUARD_L)])
    rr = seg(t, [(0.0, GUARD_R), (0.3, (176, 124)), (0.48, (172, 126)), (0.6, (226, 52)), (0.8, (224, 58)), (1.0, GUARD_R)])
    burst = seg(t, [(0.0, 0.0), (0.48, 0.0), (0.6, 1.0), (0.8, 0.85), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.9), (0.48, 1.0), (0.56, 0.0), (0.66, 0.05), (0.74, 0.45), (0.86, 0.3), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.6, 0.13), (0.68, 0.08), (0.74, 0.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.3, 14.0), (0.48, 16.0), (0.6, -9.0), (0.8, -6.0), (1.0, 0.0)])
    b = burst
    return merge(idle_base(0.0), crouch(ck, 0.9), flaps(PI2 * t * 1.5, 2.2 * b + 0.3),
                 ik2(cfg, "upperarm_l", "forearm_l", rl), ik2(cfg, "upperarm_r", "forearm_r", rr), {
        "hips": {"loc": (0, 0, rise)},
        "hand_l": {"roll": 15 * b}, "hand_r": {"roll": -15 * b},
        "thigh_l": {"roll": -8 * b}, "thigh_r": {"roll": 8 * b},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": -lean * 0.5 - 4 * b},
    })


CFG = {
 "id": "jin", "sprite": "sprite_jin.png", "height_px": 396,
 "face": 0,
 "layers": [
  # rear arm (screen-left), raised flaming fist; folded arm: upper arm goes down-left, forearm up
  {"name": "arm_l", "poly": [(30,30),(116,30),(122,56),(126,72),(124,92),(114,112),(102,132),(86,152),(30,152)],
   "z": 0.11, "thick": 0.07, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "head", "poly": [(124,0),(178,0),(178,40),(170,56),(158,64),(142,64),(132,54),(126,40)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  # lead arm (screen-right): upper arm by the robe, wrapped forearm, flaming fist
  {"name": "arm_r", "poly": [(184,96),(200,88),(262,88),(262,168),(206,166),(194,146),(186,126),(182,108)],
   "z": 0.05, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","flap_l","flap_r","flap_c","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.7, "thigh_r": 1.7, "shin_l": 0.9, "shin_r": 0.9, "flap_l": 0.8, "flap_r": 0.8, "flap_c": 0.6}},
  {"name": "leg_l", "poly": [(20,300),(108,300),(136,302),(136,318),(110,336),(100,396),(20,396)],
   "extend": [(88,278),(126,278),(130,302),(88,302)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(184,302),(222,300),(222,328),(258,334),(258,360),(186,360),(186,330)],
   "extend": [(188,276),(214,276),(214,304),(188,304)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(136,44),(166,44),(170,58),(186,68),(194,92),(196,150),(212,232),(96,240),(106,140),(103,108),(104,80),(112,64),(132,56)],
 "bones": {
  "hips": ((150,238),(150,200),None),
  "spine": ((150,200),(150,150),"hips"),
  "chest": ((150,150),(150,70),"spine"),
  "head": ((152,62),(150,4),"chest"),
  "upperarm_l": ((118,80),(78,118),"chest"),
  "forearm_l": ((78,118),(88,82),"upperarm_l"),
  "hand_l": ((88,82),(94,62),"forearm_l"),
  "upperarm_r": ((184,96),(195,126),"chest"),
  "forearm_r": ((195,126),(216,132),"upperarm_r"),
  "hand_r": ((216,132),(236,134),"forearm_r"),
  "flap_l": ((110,222),(72,262),"hips"),
  "flap_r": ((196,196),(238,262),"hips"),
  "flap_c": ((158,250),(160,325),"hips"),
  "thigh_l": ((126,240),(88,304),"hips"),
  "shin_l": ((88,304),(72,358),"thigh_l"),
  "foot_l": ((72,358),(58,388),"shin_l"),
  "thigh_r": ((178,240),(203,300),"hips"),
  "shin_r": ((203,300),(203,336),"thigh_r"),
  "foot_r": ((203,336),(238,345),"shin_r"),
 },
 "style": "jin_monk",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.05, "cz": 1.42, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.5},
  "cast": {"fn": cast, "frames": 20, "impact": 0.6},
 },
}
# tiny detached bits (sparks / strings / charms) joined so prep keeps them, within their own layer
CFG["sprite_path"] = _br.bridged("sprite_jin.png", "jin", [L["poly"] for L in CFG["layers"]])
