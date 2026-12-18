# 莉拉·艾什: whispering seer, control mage. Long dark violet gown dissolving into mist, blindfold,
# left hand (image left) reaching out, right hand (image right) open low at her side.
# Front-facing art. Walk = glide: legs hidden by the gown, so the body sways side to side with a
# small double bob (steps under the dress) while the hem swishes and the mist drifts.
import anims as A
from anims import seg, merge, ease, S, C, PI2
import os
import numpy as _np
from PIL import Image as _Image

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_lila.png")
_CLEAN = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "lila", "src", "sprite_lila_alpha.png")


def _clean_sprite():
    """The layer meshes have a front and a back surface, so a pixel with alpha a renders at about
    1-(1-a)^2: the faint light haze around this dark painting turned into a bright rim. Store a copy
    with alpha a' = 1 - sqrt(1 - a) so the render matches the painting. Rebuilt when missing."""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    os.makedirs(os.path.dirname(_CLEAN), exist_ok=True)
    _Image.fromarray(im.astype(_np.uint8)).save(_CLEAN)
    return _CLEAN




def _gown(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    """ripple down the gown (skirt leads, hem lags); swish = sideways sway deg (+ = to the right
    of the screen), flare = side hems open outward, trail = hem tips away from the camera."""
    return {
        "skirt_l": {"roll": k * 2.5 * S(p - 0.4) + 0.5 * swish - 0.4 * flare, "fwd": -0.5 * trail},
        "skirt_c": {"roll": k * 2.0 * S(p - 0.6) + 0.5 * swish, "fwd": -0.6 * trail},
        "skirt_r": {"roll": k * 2.5 * S(p - 0.8) + 0.5 * swish + 0.4 * flare, "fwd": -0.5 * trail},
        "hem_l": {"roll": k * 5.0 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 3 * S(p - 1.0)},
        "hem_c": {"roll": k * 4.0 * S(p - 1.7) + 0.8 * swish, "fwd": -1.1 * trail + k * 3 * S(p - 1.3)},
        "hem_r": {"roll": k * 5.0 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 3 * S(p - 1.6)},
        "mist_l": {"roll": k * 3.0 * S(p - 0.9) - 0.3 * flare},
        "mist_r": {"roll": k * 3.0 * S(p - 1.3) + 0.3 * flare},
    }


def idle(t, cfg):
    p = t * PI2
    return merge({
        "hips": {"loc": (0, 0, -0.010 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.4 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.5 * S(p + 0.9), "roll": 1.5 * S(p + 1.5)},
        "upperarm_l": {"roll": -1.5 * S(p + 0.5)},
        "hand_l": {"roll": -5 * S(p + 1.2), "fwd": 3 * S(p + 0.3)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.9)},
        "hand_r": {"roll": 6 * S(p + 1.8)},
    }, _gown(p, k=0.7))


def walk(t, cfg):
    # glide: two hidden steps per loop (double bob), hips sway, gown swishes against the sway
    p = t * PI2
    sway = S(p)
    return merge({
        "hips": {"loc": (0.026 * sway, 0, 0.026 * (0.5 - 0.5 * C(2 * p)) - 0.013),
                 "roll": 3.0 * sway, "twist": 6 * sway},
        "spine": {"fwd": 5, "roll": -1.6 * sway},
        "chest": {"twist": -6 * sway, "roll": -1.0 * sway},
        "head": {"twist": 3 * sway, "roll": 1.2 * sway, "fwd": -2 + 1.5 * C(2 * p)},
        "upperarm_l": {"roll": 3 * S(p - 0.6), "fwd": -4 * sway},     # sleeves drift with the sway
        "hand_l": {"roll": -8 * S(p - 1.2)},
        "upperarm_r": {"roll": 3 * S(p + 2.4), "fwd": 4 * sway},
        "hand_r": {"roll": 8 * S(p + 1.8)},
    }, _gown(p, k=1.6, swish=-9 * S(p - 0.9), trail=8 + 3 * C(2 * p)),
        {"hem_c": {"roll": 3 * S(2 * p - 1.0)}, "hem_l": {"roll": 2.5 * S(2 * p - 1.4)},
         "hem_r": {"roll": 2.5 * S(2 * p - 0.6)}})


def attack(t, cfg):
    # 低语: draw the reaching hand in toward the chest, then push the palm out at the target (0.4)
    arm = seg(t, [(0.0, 0.0), (0.28, 16.0), (0.4, -26.0), (0.6, -22.0), (1.0, 0.0)])
    afwd = seg(t, [(0.0, 0.0), (0.28, -8.0), (0.4, 22.0), (0.6, 18.0), (1.0, 0.0)])
    hand = seg(t, [(0.0, 0.0), (0.28, 28.0), (0.4, -34.0), (0.62, -26.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.28, -1.0), (0.4, 1.0), (0.65, 0.7), (1.0, 0.0)])
    return merge({
        "hips": {"loc": (-0.03 * body, 0, 0)},
        "upperarm_l": {"roll": arm, "fwd": afwd},
        "hand_l": {"roll": hand},
        "spine": {"roll": 5 * body, "fwd": 5 * max(body, 0)},
        "chest": {"twist": 12 * body, "roll": 3 * body},
        "head": {"roll": -3 * body, "fwd": -3 * max(body, 0)},
        "upperarm_r": {"roll": -6 * max(body, 0)},
        "hand_r": {"roll": -14 * max(body, 0)},
    }, _gown(0.0, k=0.0, swish=8 * body, flare=4 * max(body, 0), trail=-4 * body),
        {"mist_l": {"roll": 7 * body}, "mist_r": {"roll": 4 * body}})


def cast(t, cfg):
    # 疯狂降临: head tips back, both sleeves rise with the palms turned up, she lifts off the ground,
    # then flings the hands out and down (release 0.6): the gown and the mist burst outward.
    rise = seg(t, [(0.0, 0.0), (0.48, 0.12), (0.56, 0.13), (0.62, 0.03), (0.8, 0.02), (1.0, 0.0)])
    al = seg(t, [(0.0, 0.0), (0.48, -32.0), (0.56, -36.0), (0.62, 10.0), (0.8, 7.0), (1.0, 0.0)])
    ar = seg(t, [(0.0, 0.0), (0.48, 32.0), (0.56, 36.0), (0.62, -8.0), (0.8, -6.0), (1.0, 0.0)])
    hl = seg(t, [(0.0, 0.0), (0.48, -34.0), (0.56, -38.0), (0.62, 22.0), (0.8, 16.0), (1.0, 0.0)])
    hr = seg(t, [(0.0, 0.0), (0.48, 40.0), (0.56, 44.0), (0.62, -22.0), (0.8, -16.0), (1.0, 0.0)])
    ffw = seg(t, [(0.0, 0.0), (0.56, -6.0), (0.62, 22.0), (0.8, 18.0), (1.0, 0.0)])
    back = seg(t, [(0.0, 0.0), (0.48, -12.0), (0.56, -14.0), (0.62, 8.0), (0.8, 6.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -5.0), (0.62, 10.0), (0.8, 8.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.48, 5.0), (0.56, 3.0), (0.64, 22.0), (0.8, 13.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.48, 6.0), (0.62, -12.0), (0.8, -7.0), (1.0, 0.0)])
    mist = seg(t, [(0.0, 0.0), (0.48, 4.0), (0.64, 16.0), (0.8, 10.0), (1.0, 0.0)])
    p = t * PI2
    return merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5 + back * 0.3},
        "head": {"fwd": back - lean * 0.3},
        "upperarm_l": {"roll": al, "fwd": ffw},
        "hand_l": {"roll": hl},
        "upperarm_r": {"roll": ar, "fwd": ffw},
        "hand_r": {"roll": hr},
    }, _gown(p * 2, k=0.8 * (1 - abs(2 * t - 1)), flare=flare, trail=trail),
        {"mist_l": {"roll": -mist}, "mist_r": {"roll": mist}})


CFG = {
 "id": "lila", "sprite": "sprite_lila.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "arm_l", "poly": [(108,112),(124,110),(134,115),(141,126),(137,136),(126,136),(120,143),(116,151),(108,150),(100,142),(99,133),(105,123)],
   "z": 0.13, "thick": 0.04, "bones": ["forearm_l", "hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(213,159),(226,153),(235,155),(245,162),(251,170),(247,179),(233,183),(220,185),(212,183),(210,170)],
   "z": 0.10, "thick": 0.04, "bones": ["forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(118,24),(194,24),(198,60),(188,84),(172,94),(150,94),(130,90),(116,70)],
   "z": 0.13, "thick": 0.07, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "upperarm_l", "upperarm_r", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r", "mist_l", "mist_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "mist_l": 0.9, "mist_r": 0.7, "upperarm_l": 0.6, "upperarm_r": 0.8}},
 ],
 "body_poly": [(135,84),(180,84),(200,110),(208,145),(209,192),(225,250),(80,250),(92,160),(96,108),(128,92)],
 "bones": {
  "hips": ((152,215),(152,180),None),
  "spine": ((152,180),(152,132),"hips"),
  "chest": ((152,132),(156,92),"spine"),
  "head": ((156,92),(156,28),"chest"),
  "upperarm_l": ((146,96),(131,121),"chest"),     # sleeve (torso)
  "forearm_l": ((131,121),(126,126),"upperarm_l"),  # wrist
  "hand_l": ((126,126),(106,143),"forearm_l"),
  "upperarm_r": ((184,98),(212,170),"chest"),     # sleeve (torso)
  "forearm_r": ((212,170),(219,172),"upperarm_r"),  # wrist
  "hand_r": ((219,172),(246,170),"forearm_r"),
  "mist_l": ((92,100),(52,262),"chest"),
  "mist_r": ((200,86),(252,250),"chest"),
  "skirt_l": ((130,215),(92,290),"hips"),
  "hem_l": ((92,290),(46,336),"skirt_l"),
  "skirt_c": ((152,215),(158,300),"hips"),
  "hem_c": ((158,300),(164,386),"skirt_c"),
  "skirt_r": ((174,215),(210,290),"hips"),
  "hem_r": ((210,290),(252,328),"skirt_r"),
 },
 "style": "glide caster (long gown)",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": 0.0, "cz": 1.45, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.4},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
