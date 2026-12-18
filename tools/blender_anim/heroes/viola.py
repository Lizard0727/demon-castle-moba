# 维奥拉·斯通: asylum physician (plague-doctor mask), healer / lantern keeper. Front-facing art.
# Image-right hand holds a green lantern out to her side, image-left hand open, a medicine bag with
# vials hangs at her image-left hip. Long tattered coat over the legs, one boot peeks out below.
# Walk = glide: the coat hides the legs, so the body sways with a double bob (steps under the
# coat), the hem swishes, the lantern swings on its handle, the bag bounces and the boot toe
# peeks forward on each step.
import anims as A
from anims import seg, merge, ease, S, C, PI2
import os
import numpy as _np
from PIL import Image as _Image

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_viola.png")
_CLEAN = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "viola", "src", "sprite_viola_alpha.png")


def _clean_sprite():
    """(v2) The painting has a soft pale halo around the outline. Each layer mesh has a front and a back
    surface, so a pixel with alpha a renders at about 1-(1-a)^2 and the halo turns into a bright rim.
    Store a copy with alpha a' = 1 - sqrt(1 - a) so the render matches the painting."""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    # the pale halo under the lantern forearm sits on the coat edge; with the arm raised it would be
    # left behind as a faint tick, so drop that small piece of halo
    box = im[144:157, 119:141]
    halo = (box[..., :3].mean(-1) > 150) & (box[..., 3] < 235)
    box[..., 3][halo] = 0
    os.makedirs(os.path.dirname(_CLEAN), exist_ok=True)
    _Image.fromarray(im.astype(_np.uint8)).save(_CLEAN)
    return _CLEAN

LANTERN_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _hang(pose, swing=0.0):
    """keep the lantern hanging straight down from the hand: cancel the summed screen roll of its
    parents, then add its own swing"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in LANTERN_CHAIN)
    return merge(pose, {"lantern": {"roll": -tot + swing}})


def _coat(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    """ripple down the coat (skirt leads, hem lags). swish: sideways sway deg (+ toward screen right),
    flare: side hems open outward, trail: hem tips away from the camera."""
    return {
        "skirt_l": {"roll": k * 2.2 * S(p - 0.4) + 0.5 * swish - 0.4 * flare, "fwd": -0.5 * trail},
        "skirt_c": {"roll": k * 1.8 * S(p - 0.6) + 0.5 * swish, "fwd": -0.6 * trail},
        "skirt_r": {"roll": k * 2.2 * S(p - 0.8) + 0.5 * swish + 0.4 * flare, "fwd": -0.5 * trail},
        "hem_l": {"roll": k * 4.5 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 3 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.5 * S(p - 1.7) + 0.8 * swish, "fwd": -1.1 * trail + k * 3 * S(p - 1.3)},
        "hem_r": {"roll": k * 4.5 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 3 * S(p - 1.6)},
    }


def idle(t, cfg):
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, -0.010 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.4 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.6 * S(p + 0.9), "roll": 1.5 * S(p + 1.5)},
        "upperarm_l": {"roll": -1.2 * S(p + 0.5)},
        "forearm_l": {"roll": -1.5 * S(p + 0.9)},
        "hand_l": {"roll": -4 * S(p + 1.3), "fwd": 2 * S(p + 0.3)},
        "upperarm_r": {"roll": 0.8 * S(p + 0.7)},
        "forearm_r": {"roll": 1.0 * S(p + 1.1)},
        "bag": {"roll": 1.2 * S(p - 0.6)},
    }, _coat(p, k=0.6))
    return _hang(pose, swing=2.2 * S(p - 1.2))


def walk(t, cfg):
    # glide: two hidden steps per loop (double bob), hips sway, coat swishes against the sway,
    # the boot toe pushes out on the step that falls on its side.
    p = t * PI2
    sway = S(p)
    step = max(0.0, S(p + 0.3))           # the visible boot's step (one per loop)
    pose = merge({
        "hips": {"loc": (0.028 * sway, 0, 0.028 * (0.5 - 0.5 * C(2 * p)) - 0.014),
                 "roll": 3.0 * sway, "twist": 6 * sway},
        "spine": {"fwd": 5, "roll": -1.5 * sway},
        "chest": {"twist": -6 * sway, "roll": -1.0 * sway},
        "head": {"twist": 3 * sway, "roll": 1.2 * sway, "fwd": -2 + 1.5 * C(2 * p)},
        "upperarm_l": {"roll": -2 - 4 * S(p - 0.5), "fwd": -6 * sway},   # open hand swings with the step
        "forearm_l": {"roll": -3 * S(p - 1.0), "fwd": -4 * sway},
        "hand_l": {"roll": -6 * S(p - 1.4)},
        "upperarm_r": {"roll": 2 * S(p + 2.4), "fwd": 3 * sway},          # lantern arm stays steady
        "forearm_r": {"roll": 1.5 * S(p + 2.0)},
        "bag": {"roll": -5 * S(p - 0.9) + 2.5 * S(2 * p - 0.6), "fwd": 3 * S(2 * p - 0.4)},
        "foot": {"fwd": 16 * step, "loc": (0, 0, 0.012 * step)},
    }, _coat(p, k=1.5, swish=-8 * S(p - 0.9), trail=7 + 3 * C(2 * p)),
        {"hem_c": {"roll": 3 * S(2 * p - 1.0)}, "hem_l": {"roll": 2.5 * S(2 * p - 1.4)},
         "hem_r": {"roll": 2.5 * S(2 * p - 0.6)}})
    # the lantern lags behind the sway and bounces on each hidden step
    return _hang(pose, swing=-7 * S(p - 1.2) + 2.5 * S(2 * p - 1.6))


def attack(t, cfg):
    # 针剂飞弹: overhand dart throw with the open hand. Wind-up: the hand rises beside her head,
    # elbow out, body leans back; snap (impact 0.42): the arm whips out and toward the target,
    # the body leans in; the lantern swings from the twist.
    ua = seg(t, [(0.0, 0.0), (0.3, -112.0), (0.42, -68.0), (0.6, -60.0), (1.0, 0.0)])
    ufw = seg(t, [(0.0, 0.0), (0.3, -14.0), (0.42, 30.0), (0.6, 24.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.3, -62.0), (0.42, -16.0), (0.6, -10.0), (1.0, 0.0)])
    ffw = seg(t, [(0.0, 0.0), (0.3, -10.0), (0.42, 22.0), (0.6, 16.0), (1.0, 0.0)])
    hand = seg(t, [(0.0, 0.0), (0.3, 28.0), (0.42, -36.0), (0.62, -24.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.42, 1.0), (0.65, 0.7), (1.0, 0.0)])
    pose = merge({
        "hips": {"loc": (-0.03 * body, 0, 0)},
        "upperarm_l": {"roll": ua, "fwd": ufw},
        "forearm_l": {"roll": fa, "fwd": ffw},
        "hand_l": {"roll": hand},
        "spine": {"roll": 4 * body, "fwd": 6 * body},
        "chest": {"twist": 14 * body, "roll": 3 * body},
        "head": {"roll": -3 * body, "fwd": -4 * max(body, 0), "twist": 4 * body},
        "upperarm_r": {"roll": -4 * body},
        "forearm_r": {"roll": -3 * body},
        "bag": {"roll": -6 * body},
    }, _coat(0.0, k=0.0, swish=7 * body, flare=4 * max(body, 0), trail=-4 * body))
    swing = seg(t, [(0.0, 0.0), (0.3, 7.0), (0.45, -12.0), (0.62, 8.0), (0.82, -3.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


def cast(t, cfg):
    # 愈合力场 / 复苏手术: she lifts the lantern high out to her side, the open hand rises palm up,
    # she floats up a little, then thrusts the lantern down and forward at the ground (release 0.6):
    # the coat bursts outward, then everything settles.
    rise = seg(t, [(0.0, 0.0), (0.46, 0.07), (0.55, 0.08), (0.62, -0.03), (0.8, -0.02), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.46, 122.0), (0.55, 128.0), (0.62, 38.0), (0.8, 34.0), (1.0, 0.0)])
    fa_r = seg(t, [(0.0, 0.0), (0.46, -60.0), (0.55, -64.0), (0.62, -12.0), (0.8, -10.0), (1.0, 0.0)])
    ff_r = seg(t, [(0.0, 0.0), (0.46, -6.0), (0.62, 30.0), (0.8, 26.0), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.46, -38.0), (0.55, -42.0), (0.62, 6.0), (0.8, 4.0), (1.0, 0.0)])
    fa_l = seg(t, [(0.0, 0.0), (0.46, -30.0), (0.55, -34.0), (0.62, 10.0), (0.8, 8.0), (1.0, 0.0)])
    ffw_l = seg(t, [(0.0, 0.0), (0.56, -4.0), (0.62, 18.0), (0.8, 14.0), (1.0, 0.0)])
    hand_l = seg(t, [(0.0, 0.0), (0.46, -22.0), (0.62, 20.0), (1.0, 0.0)])
    back = seg(t, [(0.0, 0.0), (0.46, -9.0), (0.55, -10.0), (0.62, 7.0), (0.8, 5.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -5.0), (0.62, 12.0), (0.8, 9.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.46, -4.0), (0.62, 6.0), (0.8, 4.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.46, 4.0), (0.55, 2.0), (0.64, 22.0), (0.8, 13.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.46, 5.0), (0.62, -12.0), (0.8, -7.0), (1.0, 0.0)])
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, rise), "roll": ck * 0.4},
        "spine": {"fwd": lean, "roll": ck * 0.5},
        "chest": {"fwd": lean * 0.5 + back * 0.3},
        "head": {"fwd": back - lean * 0.3, "roll": -ck * 0.6},
        "upperarm_r": {"roll": ua_r, "fwd": ff_r * 0.5},
        "forearm_r": {"roll": fa_r, "fwd": ff_r},
        "upperarm_l": {"roll": ua_l, "fwd": ffw_l},
        "forearm_l": {"roll": fa_l, "fwd": ffw_l * 0.5},
        "hand_l": {"roll": hand_l},
        "bag": {"roll": seg(t, [(0, 0), (0.46, 3.0), (0.62, -8.0), (0.8, 4.0), (1, 0)])},
    }, _coat(p * 2, k=0.8 * (1 - abs(2 * t - 1)), flare=flare, trail=trail))
    swing = seg(t, [(0.0, 0.0), (0.46, -8.0), (0.55, -4.0), (0.62, 16.0), (0.72, -10.0), (0.88, 4.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


CFG = {
 "id": "viola", "sprite": "sprite_viola.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "lantern", "poly": [(140,143),(163,143),(165,163),(174,168),(174,234),(162,242),(158,262),(144,262),(140,242),(126,234),(126,168),(138,163)],
   "z": 0.16, "thick": 0.05, "bones": ["lantern"]},
  {"name": "arm_r", "poly": [(100,80),(112,82),(120,98),(126,118),(140,122),(156,120),(168,126),(168,147),(160,150),(150,145),(132,146),(120,150),(110,148),(107,132),(104,112),(100,95)],
   "z": 0.10, "thick": 0.05, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "arm_l", "poly": [(40,62),(58,60),(62,80),(58,102),(54,122),(50,136),(47,146),(40,156),(36,176),(2,176),(2,156),(18,146),(24,130),(24,108),(30,84)],
   "z": 0.11, "thick": 0.05, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "bag", "poly": [(18,166),(46,160),(62,162),(70,168),(70,232),(66,268),(50,268),(44,252),(24,254),(8,244),(4,204),(12,184)],
   "z": 0.13, "thick": 0.06, "bones": ["bag"], "inpaint": True},
  {"name": "head", "poly": [(54,8),(80,0),(122,12),(130,40),(122,60),(112,82),(98,86),(80,82),(62,66),(50,66),(44,40)],
   "z": 0.12, "thick": 0.08, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3}},
  {"name": "boot", "poly": [(56,352),(70,349),(82,346),(98,350),(108,358),(114,376),(114,396),(50,396)],
   "extend": [(62,318),(100,318),(104,352),(60,352)],
   "z": -0.05, "thick": 0.05, "bones": ["foot"]},
 ],
 "body_poly": [(58,62),(104,60),(108,100),(110,150),(118,200),(124,272),(24,272),(30,230),(40,180),(50,120)],
 "bones": {
  "hips": ((92,225),(92,185),None),
  "spine": ((92,185),(91,135),"hips"),
  "chest": ((91,135),(89,86),"spine"),
  "head": ((90,84),(90,12),"chest"),
  "upperarm_l": ((52,78),(38,126),"chest"),
  "forearm_l": ((38,126),(25,150),"upperarm_l"),
  "hand_l": ((25,150),(10,166),"forearm_l"),
  "upperarm_r": ((110,88),(120,130),"chest"),
  "forearm_r": ((120,130),(150,134),"upperarm_r"),
  "hand_r": ((150,134),(152,142),"forearm_r"),
  "lantern": ((152,142),(150,258),"hand_r"),
  "bag": ((58,166),(38,246),"hips"),
  "skirt_l": ((74,225),(48,300),"hips"),
  "hem_l": ((48,300),(26,352),"skirt_l"),
  "skirt_c": ((92,225),(92,300),"hips"),
  "hem_c": ((92,300),(94,356),"skirt_c"),
  "skirt_r": ((110,225),(122,292),"hips"),
  "hem_r": ((122,292),(132,346),"skirt_r"),
  "foot": ((82,320),(90,388),"hips"),
 },
 "style": "glide healer (lantern, long coat)",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": 0.0, "cz": 1.45, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.42},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
