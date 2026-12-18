# 玛莉丝·镜纱: control mage, ghostly woman, dress dissolving into mist, lantern in her left hand
# (image right). Front-facing art. Walk = ghost float: no steps, the body hovers and bobs while
# the hem and the mist wisps trail behind and ripple.
import math
import anims as A
from anims import seg, merge, ease, S, C, PI2
import os
import numpy as _np
from PIL import Image as _Image

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_maelis.png")
_CLEAN = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "maelis", "src", "sprite_maelis_alpha.png")


def _clean_sprite():
    """The layer meshes have a front and a back surface, so a pixel with alpha a renders at about
    1-(1-a)^2: the faint light haze around the painting renders too opaque. Store a copy
    with alpha a' = 1 - sqrt(1 - a) so the render matches the painting. Rebuilt when missing."""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    os.makedirs(os.path.dirname(_CLEAN), exist_ok=True)
    _Image.fromarray(im.astype(_np.uint8)).save(_CLEAN)
    return _CLEAN





LANTERN_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _hang(pose, chain=LANTERN_CHAIN, bone="lantern", swing=0.0):
    """keep the lantern hanging down: cancel the summed screen roll of its parents"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in chain)
    return merge(pose, {bone: {"roll": -tot + swing}})


def _hem(p, k=1.0, trail=0.0, flare=0.0):
    """travelling ripple down the dress: skirt bones lead, hem bones lag.
    trail: deg the hem tips away from the camera (left behind while gliding forward).
    flare: deg the side hems open outward."""
    return {
        "skirt_l": {"roll": k * 3.0 * S(p - 0.5) - 0.4 * flare, "fwd": -0.5 * trail + k * 2 * S(p - 0.3)},
        "skirt_c": {"roll": k * 2.5 * S(p - 0.7), "fwd": -0.6 * trail + k * 2 * S(p - 0.5)},
        "skirt_r": {"roll": k * 3.0 * S(p - 0.9) + 0.4 * flare, "fwd": -0.5 * trail + k * 2 * S(p - 0.7)},
        "hem_l": {"roll": k * 6.0 * S(p - 1.5) - flare, "fwd": -trail + k * 4 * S(p - 1.2)},
        "hem_c": {"roll": k * 5.0 * S(p - 1.8), "fwd": -1.2 * trail + k * 4 * S(p - 1.5)},
        "hem_r": {"roll": k * 6.0 * S(p - 2.1) + flare, "fwd": -trail + k * 4 * S(p - 1.8)},
        "wisp_l": {"roll": k * 5.0 * S(p - 1.0) - 0.5 * flare, "fwd": -0.6 * trail},
    }


def idle(t, cfg):
    p = t * PI2
    base = {
        "hips": {"loc": (0, 0, 0.016 * (0.5 - 0.5 * C(p)))},       # faint hover
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.3 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.2 * S(p + 0.9), "roll": 1.4 * S(p + 1.5)},
        "upperarm_l": {"roll": 1.5 * S(p + 0.3)},
        "forearm_l": {"roll": -2.5 * S(p + 0.8), "fwd": 2 * S(p + 0.2)},
        "hand_l": {"roll": 4 * S(p + 1.4)},
        "upperarm_r": {"roll": 0.8 * S(p + 0.6)},
        "forearm_r": {"roll": 1.0 * S(p + 1.0)},
    }
    pose = merge(base, _hem(p, k=0.7))
    return _hang(pose, swing=2.5 * S(p - 1.2))


def walk(t, cfg):
    # ghost float: one slow rise-and-sink per loop, the whole body leans into the glide, no steps.
    p = t * PI2
    bob = 0.06 * (1 - C(p))                 # 0 .. 0.12 world (character is 2.1 tall)
    vel = S(p)                              # + rising, - sinking
    flare = 10.0 * (0.5 - 0.5 * S(p - 0.5))  # hem opens up as she sinks (air under the dress)
    trail = 12.0 + 4.0 * C(p - 0.6)         # hem and mist left behind
    pose = merge({
        "hips": {"loc": (0.010 * S(p), 0, bob), "roll": 1.2 * S(p), "twist": 3 * S(p)},
        "spine": {"fwd": 7 + 1.5 * S(p - 0.4), "roll": -1.0 * S(p)},
        "chest": {"fwd": 2 + 1.5 * S(p - 0.8), "twist": -3 * S(p)},
        "head": {"fwd": -5 - 1.5 * S(p - 1.2), "roll": 1.5 * S(p + 0.5)},
        # arms drift like they are under water: raised hand trails, lantern arm sways
        "upperarm_l": {"roll": 4 + 3 * S(p - 0.8), "fwd": -6},
        "forearm_l": {"roll": 6 + 5 * S(p - 1.3), "fwd": -8 + 3 * S(p - 1.0)},
        "hand_l": {"roll": 8 * S(p - 1.9)},
        "upperarm_r": {"roll": -3 + 2.5 * S(p - 1.0), "fwd": -5},
        "forearm_r": {"roll": 3 * S(p - 1.5), "fwd": -6},
    }, _hem(p, k=2.2, trail=trail, flare=flare),
        # second, faster ripple on the hem tips so the mist edge shivers
        {"hem_l": {"roll": 4 * S(2 * p - 0.7)}, "hem_r": {"roll": -4 * S(2 * p - 1.1)},
         "hem_c": {"roll": 3 * S(2 * p - 1.4)}, "wisp_l": {"roll": 4 * S(2 * p - 0.4)}})
    return _hang(pose, swing=-6 * vel * 0.5 + 4 * S(p - 1.6))


def attack(t, cfg):
    # 镜丝追魂: draw the raised hand in, then flick it out toward the target (impact 0.42)
    fore = seg(t, [(0.0, 0.0), (0.3, -30.0), (0.42, 52.0), (0.6, 44.0), (1.0, 0.0)])
    ffwd = seg(t, [(0.0, 0.0), (0.3, -12.0), (0.42, 12.0), (0.6, 10.0), (1.0, 0.0)])
    up = seg(t, [(0.0, 0.0), (0.3, -10.0), (0.42, 9.0), (0.6, 7.0), (1.0, 0.0)])
    hand = seg(t, [(0.0, 0.0), (0.3, -20.0), (0.42, 30.0), (0.62, 18.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.42, 1.0), (0.65, 0.7), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.3, 0.04), (0.42, 0.0), (1.0, 0.0)])
    pose = merge({
        "hips": {"loc": (0.02 * body, 0, rise)},
        "upperarm_l": {"roll": up, "fwd": 4 * max(body, 0)},
        "forearm_l": {"roll": fore, "fwd": ffwd},
        "hand_l": {"roll": hand},
        "spine": {"roll": 5 * body, "fwd": 6 * max(body, 0)},
        "chest": {"twist": 12 * body, "roll": 3 * body},
        "head": {"roll": -3 * body, "fwd": -4 * max(body, 0)},
        "upperarm_r": {"roll": -6 * body},
        "forearm_r": {"roll": -4 * body},
    }, _hem(0.0, k=0.0, trail=-6 * body, flare=5 * max(body, 0)),
        {"wisp_l": {"roll": 10 * body}, "hem_l": {"roll": 6 * body}})
    swing = seg(t, [(0.0, 0.0), (0.3, 6.0), (0.45, -14.0), (0.65, 9.0), (0.85, -4.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


def cast(t, cfg):
    # rise from the ground, raised hand high overhead and the lantern lifted out to the side,
    # then thrust both forward (release 0.6): the dress and mist burst outward, sink back down.
    rise = seg(t, [(0.0, 0.0), (0.45, 0.16), (0.56, 0.18), (0.62, 0.08), (0.8, 0.06), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.45, -48.0), (0.56, -52.0), (0.62, 18.0), (0.8, 14.0), (1.0, 0.0)])
    fa_l = seg(t, [(0.0, 0.0), (0.45, -22.0), (0.56, -26.0), (0.62, 30.0), (0.8, 24.0), (1.0, 0.0)])
    ff_l = seg(t, [(0.0, 0.0), (0.45, -6.0), (0.62, 38.0), (0.8, 30.0), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.45, 34.0), (0.56, 38.0), (0.62, 14.0), (0.8, 12.0), (1.0, 0.0)])
    fa_r = seg(t, [(0.0, 0.0), (0.45, 30.0), (0.56, 34.0), (0.62, 10.0), (1.0, 0.0)])
    ff_r = seg(t, [(0.0, 0.0), (0.56, -6.0), (0.62, 34.0), (0.8, 28.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -7.0), (0.62, 12.0), (0.8, 9.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.45, 4.0), (0.56, 2.0), (0.64, 26.0), (0.8, 15.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.45, 6.0), (0.62, -14.0), (0.8, -8.0), (1.0, 0.0)])
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": -lean * 0.6 - 4 * ease(t / 0.45) * (1 - ease((t - 0.6) / 0.3))},
        "upperarm_l": {"roll": ua_l, "fwd": ff_l * 0.4},
        "forearm_l": {"roll": fa_l, "fwd": ff_l},
        "hand_l": {"roll": seg(t, [(0, 0), (0.45, -15.0), (0.62, 25.0), (1, 0)])},
        "upperarm_r": {"roll": ua_r, "fwd": ff_r * 0.5},
        "forearm_r": {"roll": fa_r, "fwd": ff_r},
    }, _hem(p * 2, k=0.8 * (1 - abs(2 * t - 1)), trail=trail, flare=flare))
    swing = seg(t, [(0.0, 0.0), (0.45, -10.0), (0.6, 14.0), (0.72, -10.0), (0.88, 5.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


CFG = {
 "id": "maelis", "sprite": "sprite_maelis.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "lantern", "poly": [(215,176),(251,176),(252,284),(240,286),(235,300),(225,300),(221,286),(215,284)],
   "z": 0.15, "thick": 0.05, "bones": ["lantern"], "inpaint": True},
  {"name": "arm_r", "poly": [(176,84),(200,86),(240,94),(282,100),(284,190),(240,186),(238,177),(222,177),(212,178),(201,176),(197,150),(194,118),(184,100)],
   "z": 0.09, "thick": 0.05, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "arm_l", "poly": [(0,0),(112,0),(112,40),(106,74),(104,95),(99,104),(91,112),(86,130),(80,152),(70,178),(40,184),(0,176)],
   "z": 0.10, "thick": 0.05, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "head", "poly": [(116,0),(192,0),(194,50),(185,72),(160,82),(135,82),(122,75),(114,50)],
   "z": 0.13, "thick": 0.07, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r", "wisp_l"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "wisp_l": 0.8}},
 ],
 "body_poly": [(100,60),(200,60),(206,180),(226,300),(82,300),(94,150)],
 "bones": {
  "hips": ((152,225),(152,188),None),
  "spine": ((152,188),(152,135),"hips"),
  "chest": ((152,135),(150,84),"spine"),
  "head": ((148,82),(146,10),"chest"),
  "upperarm_l": ((122,86),(98,104),"chest"),
  "forearm_l": ((98,104),(72,72),"upperarm_l"),
  "hand_l": ((72,72),(62,50),"forearm_l"),
  "upperarm_r": ((182,86),(206,132),"chest"),
  "forearm_r": ((206,132),(226,160),"upperarm_r"),
  "hand_r": ((226,160),(230,175),"forearm_r"),
  "lantern": ((230,176),(231,292),"hand_r"),
  "wisp_l": ((102,160),(66,300),"spine"),
  "skirt_l": ((132,225),(108,310),"hips"),
  "hem_l": ((108,310),(78,388),"skirt_l"),
  "skirt_c": ((152,225),(156,305),"hips"),
  "hem_c": ((156,305),(160,392),"skirt_c"),
  "skirt_r": ((172,225),(198,310),"hips"),
  "hem_r": ((198,310),(232,386),"skirt_r"),
 },
 "style": "ghost float mage (lantern)",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": -0.05, "cz": 1.5, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.42},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
