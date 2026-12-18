# 哈斯塔·无面: faceless assassin in tattered yellow robes, hooked sickle in the left hand (screen-left),
# right claw hand holding puppet strings (front-facing art). Legs show between the robe panels -> real steps.
import math, os, importlib.util
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch

_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(os.path.dirname(os.path.abspath(__file__)), "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)

PI2 = math.tau
S = math.sin
C = math.cos


# ------------------------------------------------------------------ helpers
def _ang(a, b):
    return math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))


def _wrap(d):
    return (d + 180.0) % 360.0 - 180.0


def ik2(cfg, upper, fore, target):
    """2D two-bone IK in the screen plane (image px); keeps the elbow on the painted side."""
    B = cfg["bones"]
    sh, el = B[upper][0], B[upper][1]
    tl = B[fore][1]
    L1 = math.dist(sh, el); L2 = math.dist(el, tl)
    dx, dy = target[0] - sh[0], target[1] - sh[1]
    n = max(math.hypot(dx, dy), 1e-6)
    d = min(max(n, abs(L1 - L2) + 1e-3), L1 + L2 - 1e-3)
    ux, uy = dx / n, dy / n
    tgt = (sh[0] + ux * d, sh[1] + uy * d)
    a = (L1 * L1 - L2 * L2 + d * d) / (2 * d)
    h = math.sqrt(max(L1 * L1 - a * a, 0.0))
    mx, my = sh[0] + ux * a, sh[1] + uy * a
    side = (tl[0] - sh[0]) * (el[1] - sh[1]) - (tl[1] - sh[1]) * (el[0] - sh[0])
    best = None
    for sg in (1.0, -1.0):
        e = (mx - sg * uy * h, my + sg * ux * h)
        c = (tgt[0] - sh[0]) * (e[1] - sh[1]) - (tgt[1] - sh[1]) * (e[0] - sh[0])
        if (c >= 0) == (side >= 0) or best is None:
            best = e
            if (c >= 0) == (side >= 0):
                break
    e = best
    ru = _wrap(_ang(sh, e) - _ang(sh, el))
    rf = _wrap(_ang(e, tgt) - _ang(el, tl) - ru)
    return {upper: {"roll": ru}, fore: {"roll": rf}}


WRIST_L = (82, 180)    # rest forearm tails
WRIST_R = (238, 88)
CHAIN_R = ("hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r")


def hang(pose, sway=0.0):
    """keep the puppet strings hanging straight down whatever the arm does (plus a little sway)"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in CHAIN_R)
    return merge(pose, {"strings": {"roll": -tot + sway}})


def hems(p, amp=1.0, ph=0.0):
    return {
        "hem_l": {"roll": amp * 4 * S(p + ph), "fwd": amp * 2 * S(p + ph + 0.8)},
        "hem_r": {"roll": amp * 4 * S(p + ph + 0.6), "fwd": -amp * 2 * S(p + ph + 1.2)},
        "hem_c": {"roll": amp * 2.5 * S(p + ph + 0.3)},
        "sleeve": {"roll": amp * 3 * S(p + ph + 1.0)},
    }


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    pose = merge(idle_base(t, 1.2), hems(p, 0.6, -0.9), {
        "upperarm_l": {"roll": 1.2 * S(p + 0.4)},
        "forearm_l": {"roll": -1.5 * S(p + 0.9)},
        "blade": {"roll": 2.0 * S(p + 1.4)},
        "upperarm_r": {"roll": -1.0 * S(p + 0.6)},
        "forearm_r": {"roll": 1.5 * S(p + 1.0)},
        "hand_r": {"roll": 4.0 * S(2 * p + 0.5)},      # puppeteer's fingers twitch
    })
    return hang(pose, 2.0 * S(p - 0.6))


def walk(t, cfg):
    p = t * PI2
    pose = merge(legs_depth(p, amp=20, knee=36, bob=0.03), hems(p, 1.6, -1.0), {
        "hem_l": {"fwd": 5 * S(p - 0.6)}, "hem_r": {"fwd": -5 * S(p - 0.6)},
        "upperarm_l": {"fwd": -8 * S(p), "roll": -2 * S(p)},
        "forearm_l": {"fwd": 6 - 4 * S(p)},
        "blade": {"roll": 5 * S(p - 0.9)},
        "upperarm_r": {"roll": -2 * S(2 * p)},
        "hand_r": {"roll": 3 * S(2 * p + 0.8)},
    })
    return hang(pose, 4.0 * S(p - 1.2) + 1.5 * S(2 * p - 1.0))


def attack(t, cfg):
    # sickle slash: raise it up over the left shoulder, rip it down and across to the lower right, recover
    w = seg(t, [(0.0, WRIST_L), (0.3, (76, 48)), (0.37, (70, 44)), (0.43, (62, 132)), (0.48, (118, 184)),
                (0.54, (204, 172)), (0.7, (198, 172)), (1.0, WRIST_L)])
    hand = seg(t, [(0.0, 0.0), (0.3, -35.0), (0.37, -40.0), (0.45, 25.0), (0.54, 70.0), (0.7, 60.0), (1.0, 0.0)])
    tw = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.37, -1.0), (0.54, 1.0), (0.7, 0.85), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.1), (0.54, 0.55), (0.7, 0.45), (1.0, 0.0)])
    lunge = seg(t, [(0.0, 0.0), (0.3, -0.03), (0.54, 0.1), (0.7, 0.09), (1.0, 0.0)])
    pose = merge(idle_base(0.0), crouch(ck, 0.6), hems(PI2 * t, 0.5 + 1.5 * abs(tw), -0.5),
                 ik2(cfg, "upperarm_l", "forearm_l", w), {
        "hand_l": {"roll": hand},
        "hips": {"loc": (lunge, 0, 0), "twist": 6 * tw},
        "spine": {"roll": -6 * tw, "fwd": 6 * max(tw, 0)},
        "chest": {"twist": 12 * tw, "roll": -5 * tw},
        "head": {"roll": 4 * tw, "fwd": -4 * max(tw, 0)},
        "upperarm_r": {"roll": 10 * tw}, "forearm_r": {"roll": 8 * max(-tw, 0)},
        "hem_l": {"roll": -10 * max(tw, 0)}, "hem_r": {"roll": 12 * max(tw, 0)},
        "sleeve": {"roll": 18 * max(-tw, 0) - 12 * max(tw, 0)},
    })
    return hang(pose, -8 * tw)


def cast(t, cfg):
    # 不可名状之舞: coil (sickle crossed to the right, crouch), then whip round: sickle sweeps out to the far left,
    # claw hand flings the strings up, robes flare out (t .55), hold, settle
    wl = seg(t, [(0.0, WRIST_L), (0.32, (150, 168)), (0.45, (158, 170)), (0.55, (34, 122)), (0.75, (38, 128)), (1.0, WRIST_L)])
    wr = seg(t, [(0.0, WRIST_R), (0.32, (224, 112)), (0.45, (222, 116)), (0.55, (240, 52)), (0.75, (240, 56)), (1.0, WRIST_R)])
    k = seg(t, [(0.0, 0.0), (0.32, -1.0), (0.45, -1.0), (0.55, 1.0), (0.75, 0.9), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.32, 0.6), (0.45, 0.7), (0.55, 0.0), (0.75, 0.1), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.47, 0.0), (0.55, 0.07), (0.7, 0.04), (0.85, 0.0), (1.0, 0.0)])
    f = max(k, 0.0)
    pose = merge(idle_base(0.0), crouch(ck, 0.7), hems(PI2 * t * 1.5, 0.6 + 1.2 * f, 0.0),
                 ik2(cfg, "upperarm_l", "forearm_l", wl), ik2(cfg, "upperarm_r", "forearm_r", wr), {
        "hand_l": {"roll": seg(t, [(0.0, 0.0), (0.45, 40.0), (0.55, -30.0), (0.75, -25.0), (1.0, 0.0)])},
        "hand_r": {"roll": 15 * f},
        "hips": {"loc": (0, 0, rise), "twist": 12 * k},
        "spine": {"fwd": 8 * max(-k, 0) - 4 * f},
        "chest": {"twist": 16 * k, "fwd": 4 * max(-k, 0)},
        "head": {"roll": -5 * k, "fwd": -6 * f},
        "hem_l": {"roll": -22 * f + 6 * max(-k, 0), "fwd": 8 * f},
        "hem_r": {"roll": 24 * f - 6 * max(-k, 0), "fwd": -8 * f},
        "hem_c": {"roll": 6 * k},
        "sleeve": {"roll": -20 * f + 10 * max(-k, 0)},
    })
    return hang(pose, 10 * k)


CFG = {
 "id": "hastur", "sprite": "sprite_hastur.png", "height_px": 396,
 "face": 0,
 "layers": [
  # sickle arm (screen-left) with the sleeve tatters hanging from it
  {"name": "arm_l", "poly": [(102,106),(124,106),(122,126),(112,146),(102,168),(96,184),(88,200),(74,222),(64,250),(58,268),
                             (26,270),(28,200),(50,192),(66,170),(80,150),(90,128)],
   "z": 0.10, "thick": 0.06, "bones": ["upperarm_l","forearm_l","hand_l","blade"], "inpaint": True},
  {"name": "head", "poly": [(126,0),(170,0),(180,28),(178,56),(162,66),(138,66),(124,52)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  # claw hand (screen-right) and the puppet strings hanging from it
  {"name": "arm_r", "poly": [(198,104),(230,70),(276,62),(276,292),(227,292),(227,118),(214,122),(200,120)],
   "z": 0.03, "thick": 0.05, "bones": ["upperarm_r","forearm_r","hand_r","strings"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","sleeve","hem_l","hem_r","hem_c","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.5, "thigh_r": 1.5, "shin_l": 0.9, "shin_r": 0.9, "hem_l": 1.1, "hem_r": 1.1, "hem_c": 0.6, "sleeve": 0.8}},
  {"name": "leg_l", "poly": [(121,298),(150,298),(150,340),(150,396),(116,396),(121,345)],
   "extend": [(126,272),(148,272),(148,300),(126,300)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(150,298),(168,298),(170,342),(198,352),(198,378),(150,378),(150,340)],
   "extend": [(152,276),(166,276),(167,300),(152,300)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(126,56),(178,56),(200,100),(206,200),(196,296),(108,296),(94,200),(90,160),(94,124),(104,92),(114,68)],
 "bones": {
  "hips": ((150,240),(150,200),None),
  "spine": ((150,200),(150,140),"hips"),
  "chest": ((150,140),(151,72),"spine"),
  "head": ((152,66),(150,4),"chest"),
  "upperarm_l": ((118,100),(104,138),"chest"),
  "forearm_l": ((104,138),(82,180),"upperarm_l"),
  "hand_l": ((82,180),(74,192),"forearm_l"),
  "blade": ((76,192),(46,240),"hand_l"),
  "sleeve": ((100,112),(52,162),"chest"),
  "upperarm_r": ((182,100),(208,110),"chest"),
  "forearm_r": ((208,110),(238,88),"upperarm_r"),
  "hand_r": ((238,88),(258,82),"forearm_r"),
  "strings": ((248,98),(248,280),"hand_r"),
  "hem_l": ((114,196),(70,330),"hips"),
  "hem_r": ((190,196),(206,334),"hips"),
  "hem_c": ((178,226),(180,330),"hips"),
  "thigh_l": ((138,240),(136,310),"hips"),
  "shin_l": ((136,310),(138,368),"thigh_l"),
  "foot_l": ((138,368),(138,392),"shin_l"),
  "thigh_r": ((164,240),(158,318),"hips"),
  "shin_r": ((158,318),(160,360),"thigh_r"),
  "foot_r": ((160,360),(186,370),"shin_r"),
 },
 "style": "hastur_assassin",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.0, "cz": 1.42, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.53},
  "cast": {"fn": cast, "frames": 20, "impact": 0.55},
 },
}
# tiny detached bits (sparks / strings / charms) joined so prep keeps them, within their own layer
CFG["sprite_path"] = _br.bridged("sprite_hastur.png", "hastur", [L["poly"] for L in CFG["layers"]])
