# 米蕾尔·雾灯: fog lantern keeper, support / shield caster. Front-facing art. A hooded figure in a
# tattered grey-green cloak; the image-left hand holds a glowing lantern up beside the hood, the
# image-right hand holds a coil of rope with small bells at her side. The cloak hides the legs down
# to the shins; two boots show below the ragged hem.
# Walk = slow lantern-bearer's stride: short real steps (only the boots show under the hem), the
# body sways a little, the lantern is held up steady and swings on its ring, the rope and bells
# swing, and the cloak hem and tatters trail and ripple.
import os
import importlib.util
import anims as A
from anims import seg, merge, ease, S, C, PI2, legs_depth
import numpy as _np
from PIL import Image as _Image

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_mirel.png")
_CLEAN = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "mirel", "src", "sprite_mirel_alpha.png")


def _clean_sprite():
    """The painting's tattered edges are soft and semi-transparent. Each layer mesh has a front and a
    back surface, so a pixel with alpha a renders at about 1-(1-a)^2 and the wispy tatters turn too
    solid. Store a copy with alpha a' = 1 - sqrt(1 - a) so the render matches the painting."""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    os.makedirs(os.path.dirname(_CLEAN), exist_ok=True)
    _Image.fromarray(im.astype(_np.uint8)).save(_CLEAN)
    return _CLEAN


LANTERN_CHAIN = ["hips", "spine", "chest", "upperarm_l", "forearm_l", "hand_l"]
ROPE_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _hang(pose, swing=0.0, rope=0.0):
    """lantern, rope and sleeve hang straight down: cancel the summed screen roll of their parents"""
    tl = sum(pose.get(b, {}).get("roll", 0.0) for b in LANTERN_CHAIN)
    tr = sum(pose.get(b, {}).get("roll", 0.0) for b in ROPE_CHAIN)
    # the ragged sleeve hangs from the elbow too (mostly: cloth is a little stiff)
    ts = sum(pose.get(b, {}).get("roll", 0.0) for b in LANTERN_CHAIN[:4])
    return merge(pose, {"lantern": {"roll": -tl + swing}, "rope": {"roll": -tr + rope},
                        "sleeve_l": {"roll": -0.85 * ts}})


def _cloak(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    """ripple down the cloak (skirt leads, hem lags, the long tatters lag most)"""
    return {
        "skirt_l": {"roll": k * 2.2 * S(p - 0.4) + 0.5 * swish - 0.4 * flare, "fwd": -0.5 * trail},
        "skirt_c": {"roll": k * 1.8 * S(p - 0.6) + 0.5 * swish, "fwd": -0.6 * trail},
        "skirt_r": {"roll": k * 2.2 * S(p - 0.8) + 0.5 * swish + 0.4 * flare, "fwd": -0.5 * trail},
        "hem_l": {"roll": k * 4.5 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 3 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.5 * S(p - 1.7) + 0.8 * swish, "fwd": -1.1 * trail + k * 3 * S(p - 1.3)},
        "hem_r": {"roll": k * 4.5 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 3 * S(p - 1.6)},
        "tat_l": {"roll": k * 4.0 * S(p - 1.1) + 0.7 * swish - 0.8 * flare, "fwd": -0.6 * trail},
        "sleeve_l": {"roll": k * 4.0 * S(p - 0.9) + 0.5 * swish - 0.3 * flare},
    }


def idle(t, cfg):
    p = t * PI2
    pose = merge(A.idle_base(t, 0.9), {
        "head": {"fwd": -1.2 * S(p + 0.9), "roll": 1.0 * S(p + 1.5)},
        "upperarm_l": {"roll": -1.0 * S(p + 0.4)},
        "forearm_l": {"roll": 1.2 * S(p + 0.9), "fwd": 1.5 * S(p + 0.2)},
        "hand_l": {"roll": 2.0 * S(p + 1.3)},
        "upperarm_r": {"roll": 0.6 * S(p + 0.7)},
        "forearm_r": {"roll": 0.8 * S(p + 1.1)},
    }, _cloak(p, k=0.7))
    return _hang(pose, swing=2.5 * S(p - 1.2), rope=1.8 * S(p - 1.6))


def walk(t, cfg):
    # short, measured steps: only the boots show, the cloak sways and trails
    p = t * PI2
    sway = S(p)
    legs = legs_depth(p, amp=13, knee=18, bob=0.028)
    for b in ("spine", "chest", "head"):     # upper body is calmer than the shared walk
        legs.pop(b, None)
    pose = merge(legs, {
        "spine": {"fwd": 4, "roll": -1.2 * sway},
        "chest": {"twist": -5 * sway, "roll": -0.8 * sway},
        "head": {"twist": 3 * sway, "fwd": -2 + 1.2 * C(2 * p), "roll": 0.8 * sway},
        # the lantern is held up and kept steady against the step
        "upperarm_l": {"roll": -1.5 * sway, "fwd": -3 + 2 * S(2 * p)},
        "forearm_l": {"roll": 1.5 * S(p - 0.4)},
        "upperarm_r": {"roll": 2 * S(p + 2.6), "fwd": 5 * sway},
        "forearm_r": {"roll": 2 * S(p + 2.0), "fwd": 4 * sway},
    }, _cloak(p, k=1.6, swish=-7 * S(p - 0.9), trail=2 + 1.5 * C(2 * p)),
        # the stepping knee pushes the front of the cloak toward the camera (keeps the shins covered)
        {"skirt_c": {"fwd": 3 * abs(S(p))}, "hem_c": {"fwd": 4 * abs(S(p - 0.3))},
         "skirt_l": {"fwd": 3 * max(0.0, S(p))}, "skirt_r": {"fwd": 3 * max(0.0, -S(p))}},
        {"hem_c": {"roll": 3 * S(2 * p - 1.0)}, "hem_l": {"roll": 2.5 * S(2 * p - 1.4)},
         "hem_r": {"roll": 2.5 * S(2 * p - 0.6)}, "tat_l": {"roll": 3 * S(2 * p - 1.6)}})
    return _hang(pose, swing=-6 * S(p - 1.1) + 2.5 * S(2 * p - 1.5), rope=-8 * S(p - 1.3) + 3 * S(2 * p - 1.8))


def attack(t, cfg):
    # basic attack: pull the lantern back up and in beside the hood, then swing it out toward the
    # target (impact 0.4): the light lunges out on its ring and swings back.
    # The lantern arm and the body only rotate in the screen plane here: a fwd / twist on any bone of
    # the lantern chain tilts the axis the hanging lantern is counter-rotated about, and the lantern
    # would drift off the hand (its mesh sits in front of the bone plane).
    ua = seg(t, [(0.0, 0.0), (0.28, -26.0), (0.4, 28.0), (0.6, 24.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.28, -14.0), (0.4, 50.0), (0.6, 44.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.28, -1.0), (0.4, 1.0), (0.65, 0.7), (1.0, 0.0)])
    pose = merge(A.idle_base(0.0, 0.0), {
        "hips": {"loc": (-0.04 * body, 0, 0)},
        "upperarm_l": {"roll": ua},
        "forearm_l": {"roll": fa},
        "hand_l": {"roll": seg(t, [(0, 0), (0.28, -10.0), (0.4, 14.0), (0.62, 8.0), (1, 0)])},
        "spine": {"roll": 5 * body},
        "chest": {"roll": 4 * body},
        "head": {"roll": -3 * body, "fwd": -4 * max(body, 0), "twist": 8 * body},
        "upperarm_r": {"roll": -4 * body, "fwd": 6 * body},
        "forearm_r": {"roll": -3 * body},
    }, _cloak(0.0, k=0.0, swish=7 * body, flare=4 * max(body, 0), trail=-4 * body),
        {"sleeve_l": {"roll": seg(t, [(0, 0), (0.28, 6.0), (0.45, -14.0), (0.7, 6.0), (1, 0)])}})
    swing = seg(t, [(0.0, 0.0), (0.28, 9.0), (0.42, -22.0), (0.58, 12.0), (0.78, -6.0), (1.0, 0.0)])
    rope = seg(t, [(0.0, 0.0), (0.3, -4.0), (0.45, 8.0), (0.7, -4.0), (1.0, 0.0)])
    return _hang(pose, swing=swing, rope=rope)


def cast(t, cfg):
    # 浓雾 / 大雾封城: raise the lantern high over the hood and the rope hand out to the side, the cloak
    # gathers in, then sweep the lantern down and out (release 0.6): the cloak and tatters billow out
    # as the fog rolls off, then settle.
    rise = seg(t, [(0.0, 0.0), (0.46, 0.05), (0.55, 0.06), (0.62, -0.03), (0.8, -0.02), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.46, -82.0), (0.55, -88.0), (0.62, 30.0), (0.8, 26.0), (1.0, 0.0)])
    fa_l = seg(t, [(0.0, 0.0), (0.46, 64.0), (0.55, 70.0), (0.62, 60.0), (0.8, 52.0), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.46, 40.0), (0.55, 44.0), (0.62, 20.0), (0.8, 16.0), (1.0, 0.0)])
    fa_r = seg(t, [(0.0, 0.0), (0.46, 28.0), (0.55, 30.0), (0.62, 10.0), (1.0, 0.0)])
    ff_r = seg(t, [(0.0, 0.0), (0.56, -4.0), (0.62, 18.0), (0.8, 14.0), (1.0, 0.0)])
    back = seg(t, [(0.0, 0.0), (0.46, -9.0), (0.55, -10.0), (0.62, 6.0), (0.8, 4.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -5.0), (0.62, 12.0), (0.8, 9.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.46, 0.0), (0.62, 0.5), (0.8, 0.4), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.46, -3.0), (0.55, -2.0), (0.64, 22.0), (0.8, 13.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.46, 5.0), (0.62, -12.0), (0.8, -7.0), (1.0, 0.0)])
    p = t * PI2
    pose = merge(A.idle_base(0.0, 0.0), A.crouch(ck, 0.5), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"roll": 0.25 * lean},
        "chest": {"roll": 0.15 * lean},
        "head": {"fwd": 1.6 * back - lean * 0.8},
        "upperarm_l": {"roll": ua_l},
        "forearm_l": {"roll": fa_l},
        "hand_l": {"roll": seg(t, [(0, 0), (0.46, -8.0), (0.62, 14.0), (1, 0)])},
        "upperarm_r": {"roll": ua_r, "fwd": ff_r * 0.5},
        "forearm_r": {"roll": fa_r, "fwd": ff_r},
    }, _cloak(p * 2, k=0.8 * (1 - abs(2 * t - 1)), flare=flare, trail=trail),
        {"tat_l": {"roll": -seg(t, [(0, 0), (0.46, 4.0), (0.64, 18.0), (0.8, 10.0), (1, 0)])},
         "sleeve_l": {"roll": seg(t, [(0, 0), (0.46, 8.0), (0.62, -16.0), (0.8, 8.0), (1, 0)])}})
    swing = seg(t, [(0.0, 0.0), (0.46, 6.0), (0.55, 2.0), (0.62, -26.0), (0.74, 12.0), (0.9, -4.0), (1.0, 0.0)])
    rope = seg(t, [(0.0, 0.0), (0.46, -6.0), (0.62, 12.0), (0.76, -8.0), (0.9, 3.0), (1.0, 0.0)])
    return _hang(pose, swing=swing, rope=rope)


CFG = {
 "id": "mirel", "sprite": "sprite_mirel.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "lantern", "poly": [(74,57),(89,59),(90,64),(94,64),(95,82),(98,96),(100,140),(94,158),(78,158),(60,140),(56,96),(64,66),(74,66)],
   "z": 0.16, "thick": 0.05, "bones": ["lantern"]},
  {"name": "arm_l", "poly": [(80,36),(106,36),(110,58),(114,78),(124,74),(136,80),(136,100),(130,122),(128,150),(120,178),(102,176),(98,142),(98,110),(100,86),(98,70),(80,64)],
   "z": 0.12, "thick": 0.05, "bones": ["upperarm_l", "forearm_l", "hand_l", "sleeve_l"], "inpaint": True,
   "wscale": {"sleeve_l": 1.4}},
  {"name": "rope", "poly": [(206,156),(226,156),(238,196),(240,246),(236,298),(208,298),(207,244),(207,200)],
   "z": 0.10, "thick": 0.05, "bones": ["hand_r", "rope"], "wscale": {"rope": 1.5}},
  {"name": "head", "poly": [(118,0),(200,0),(208,40),(204,66),(196,82),(170,94),(150,94),(124,82),(114,50)],
   "z": 0.12, "thick": 0.08, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "upperarm_r", "forearm_r", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r", "tat_l"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "upperarm_r": 0.6, "forearm_r": 0.7, "tat_l": 0.9}},
  {"name": "leg_l", "poly": [(146,344),(162,344),(164,362),(162,396),(134,396),(140,366),(146,360)],
   "extend": [(149,296),(159,296),(161,350),(147,350)],
   "z": -0.05, "thick": 0.05, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(164,350),(180,352),(186,362),(204,370),(204,388),(176,390),(164,372)],
   "extend": [(168,296),(178,296),(180,358),(166,358)],
   "z": -0.07, "thick": 0.05, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(122,58),(200,58),(206,150),(208,250),(114,250),(118,150)],
 "bones": {
  "hips": ((160,230),(160,190),None),
  "spine": ((160,190),(160,140),"hips"),
  "chest": ((160,140),(160,92),"spine"),
  "head": ((160,90),(158,10),"chest"),
  "upperarm_l": ((134,86),(110,106),"chest"),
  "forearm_l": ((110,106),(96,62),"upperarm_l"),
  "hand_l": ((96,62),(90,46),"forearm_l"),
  "lantern": ((89,52),(80,154),"hand_l"),
  "sleeve_l": ((112,104),(112,174),"upperarm_l"),
  "upperarm_r": ((190,90),(204,130),"chest"),
  "forearm_r": ((204,130),(214,166),"upperarm_r"),
  "hand_r": ((214,166),(217,180),"forearm_r"),
  "rope": ((217,176),(220,290),"hand_r"),
  "tat_l": ((118,150),(96,335),"chest"),
  "skirt_l": ((140,230),(114,300),"hips"),
  "hem_l": ((114,300),(92,346),"skirt_l"),
  "skirt_c": ((160,230),(162,300),"hips"),
  "hem_c": ((162,300),(165,346),"skirt_c"),
  "skirt_r": ((180,230),(200,300),"hips"),
  "hem_r": ((200,300),(216,342),"skirt_r"),
  "thigh_l": ((150,232),(152,318),"hips"),
  "shin_l": ((152,318),(152,372),"thigh_l"),
  "foot_l": ((152,372),(150,392),"shin_l"),
  "thigh_r": ((170,232),(172,320),"hips"),
  "shin_r": ((172,320),(176,360),"thigh_r"),
  "foot_r": ((176,360),(196,380),"shin_r"),
 },
 "style": "lantern keeper (cloak, short steps)",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": 0.0, "cz": 1.45, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.4},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
