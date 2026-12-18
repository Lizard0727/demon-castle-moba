# 妮可丝·潮语: tide-whisper priestess, control mage. Front-facing art. Coral crown, tentacle hair,
# long sheer gown with a train (legs hidden), pearl-orb coral staff in the screen-left hand.
# Walk = tide glide: no steps, the body sways side to side with a slow swell (one rise and sink per
# step under the gown), the train swishes behind, the staff is set down in rhythm like a walking staff,
# the tentacle hair drifts as if under water.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_nyx.png")
_OUT = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "nyx", "src")
_ALPHA = os.path.join(_OUT, "sprite_nyx_alpha.png")
_FINAL = os.path.join(_OUT, "sprite_nyx_ready.png")


def _sprite(polys):
    """alpha a' = 1 - sqrt(1 - a) (each layer mesh has a front and a back surface, so the sheer
    train and the soft edges would render too opaque), then bridge tiny drips so prep keeps them."""
    key = repr(polys) + "v1"
    stamp = _FINAL + ".key"
    if (os.path.exists(_FINAL) and os.path.getmtime(_FINAL) >= os.path.getmtime(_SRC)
            and os.path.exists(stamp) and open(stamp).read() == key):
        return _FINAL
    os.makedirs(_OUT, exist_ok=True)
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    _Image.fromarray(im.astype(_np.uint8)).save(_ALPHA)
    _br.bridge(_ALPHA, _FINAL, polys)
    with open(stamp, "w") as fh:
        fh.write(key)
    return _FINAL


def _hair(p, k=1.0, flare=0.0):
    """tentacle hair drifting like under water: a wave running down each lock.
    flare: deg the locks lift outward (away from the body)."""
    return {
        "hair_r1": {"roll": k * 4 * S(p) + 0.6 * flare, "fwd": k * 2 * S(p + 0.6)},
        "hair_r2": {"roll": k * 5 * S(p - 0.7) + 0.8 * flare, "fwd": k * 2 * S(p - 0.2)},
        "hair_r3": {"roll": k * 5 * S(p - 1.4) + 1.0 * flare},
        "hair_r4": {"roll": k * 7 * S(p - 2.1) + 0.6 * flare},
        "hair_l": {"roll": -k * 1.5 * S(p - 0.5) - 0.25 * flare},
    }


def _gown(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    return {
        "skirt_l": {"roll": k * 2.0 * S(p - 0.4) + 0.5 * swish - 0.4 * flare, "fwd": -0.4 * trail},
        "skirt_c": {"roll": k * 1.5 * S(p - 0.6) + 0.5 * swish, "fwd": -0.5 * trail},
        "skirt_r": {"roll": k * 2.0 * S(p - 0.8) + 0.5 * swish + 0.4 * flare, "fwd": -0.4 * trail},
        "hem_l": {"roll": k * 4.0 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 2 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.0 * S(p - 1.7) + 0.8 * swish, "fwd": -1.1 * trail + k * 2 * S(p - 1.3)},
        "hem_r": {"roll": k * 4.0 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 2 * S(p - 1.6)},
    }


def idle(t, cfg):
    p = t * PI2
    return merge({
        "hips": {"loc": (0, 0, -0.010 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.4 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.4 * S(p + 0.9), "roll": 1.4 * S(p + 1.5)},
        "upperarm_l": {"roll": 1.0 * S(p + 0.5)},
        "forearm_l": {"roll": -1.0 * S(p + 0.9)},
        "staff": {"roll": 0.8 * S(p + 1.3)},
        "upperarm_r": {"roll": 0.8 * S(p + 0.8)},
        "forearm_r": {"roll": 1.0 * S(p + 1.3)},
    }, _hair(p, 1.0), _gown(p, 0.6))


def walk(t, cfg):
    # tide glide: side sway, a swell per step, train swishing behind, staff set down each step
    p = t * PI2
    side = S(p)
    swell = 0.5 - 0.5 * C(2 * p)                 # two per loop (one per hidden step)
    return merge({
        "hips": {"loc": (0.022 * side, 0, 0.03 * swell), "roll": 1.8 * side, "twist": 4 * side},
        "spine": {"fwd": 4 + 1.0 * S(2 * p - 0.5), "roll": -1.5 * side},
        "chest": {"twist": -4 * side, "roll": -0.8 * side, "fwd": 1.0 * S(2 * p - 0.9)},
        "head": {"roll": 1.6 * side, "fwd": -3 + 1.2 * S(2 * p - 1.3)},
        # walking staff: the arm swings it ahead, it is planted and passed (one plant per loop)
        "upperarm_l": {"roll": 3 * S(p - 0.3), "fwd": -6 * S(p)},
        "forearm_l": {"roll": -2 * S(p - 0.6), "fwd": 4 * S(p - 0.4)},
        "staff": {"roll": -4 * S(p - 0.5), "fwd": 7 * S(p - 0.2)},
        "upperarm_r": {"roll": 2.5 * S(p + 0.8), "fwd": 8 * S(p)},
        "forearm_r": {"roll": 2.0 * S(p + 0.3)},
    }, _hair(p, 1.8, flare=-3.0), {"hair_r3": {"roll": 3 * S(2 * p - 1.6)}, "hair_r4": {"roll": 4 * S(2 * p - 2.2)}},
        _gown(2 * p, k=1.6, swish=-5.0 * S(p - 0.8), trail=8.0 + 3.0 * C(2 * p - 0.6)))


def attack(t, cfg):
    # 潮汐浪涌: draw the staff back (orb tips to screen-right), then sweep the orb out and down toward
    # screen-left in a wide arc as the wave is loosed (impact 0.45), the hair whips, recover
    ua = seg(t, [(0.0, 0.0), (0.3, 10.0), (0.45, -58.0), (0.65, -50.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.3, -6.0), (0.45, 12.0), (0.65, 10.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.3, 12.0), (0.45, -14.0), (0.65, -10.0), (1.0, 0.0)])
    # staff tilt on screen (rolls add up down the chain): drawn back top-right, swept out top-left
    tilt = seg(t, [(0.0, 0.0), (0.3, -20.0), (0.45, 48.0), (0.65, 40.0), (1.0, 0.0)])
    st = tilt - ua - fa
    sf = seg(t, [(0.0, 0.0), (0.3, -8.0), (0.45, 16.0), (0.65, 12.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.45, 1.0), (0.68, 0.75), (1.0, 0.0)])
    whip = seg(t, [(0.0, 0.0), (0.3, -6.0), (0.47, 4.0), (0.58, 12.0), (0.78, -3.0), (1.0, 0.0)])
    return merge({
        "hips": {"loc": (-0.03 * max(body, 0) + 0.012 * max(-body, 0), 0, -0.02 * max(body, 0))},
        "spine": {"roll": 5 * body, "fwd": 5 * max(body, 0)},
        "chest": {"twist": 12 * body, "roll": 2 * body},
        "head": {"roll": 3 * body, "twist": -4 * body, "fwd": -3 * max(body, 0)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "staff": {"roll": st, "fwd": sf},
        "upperarm_r": {"roll": 6 * max(body, 0), "fwd": -6 * body},
        "forearm_r": {"roll": 5 * max(body, 0)},
    }, _hair(t * PI2, 0.6, flare=whip), _gown(0.0, 0.0, swish=-4 * body, flare=4 * max(body, 0)))


def cast(t, cfg):
    # 深海恐惧: lift the staff high over the head as the tide rises (she rises with it, the hair
    # lifts and fans out), then drive the staff down into the ground (release 0.56): the gown and
    # hair burst outward, a low settle, recover
    up = seg(t, [(0.0, 0.0), (0.4, 1.0), (0.5, 1.0), (0.57, 0.0), (1.0, 0.0)])
    dn = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.57, 1.0), (0.8, 0.85), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.4, 0.09), (0.5, 0.11), (0.57, -0.05), (0.8, -0.035), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.42, -6.0), (0.57, 10.0), (0.8, 8.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.4, 10.0), (0.5, 12.0), (0.6, 24.0), (0.8, 14.0), (1.0, 0.0)])
    gfl = seg(t, [(0.0, 0.0), (0.4, 3.0), (0.57, 4.0), (0.62, 18.0), (0.8, 11.0), (1.0, 0.0)])
    p = t * PI2
    return merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.4},
        "head": {"fwd": -lean * 0.6 - 6 * up},
        # staff arm: elbow out to the side, hand up beside the head, staff upright (rolls add up
        # down the chain, so the staff roll cancels the arm's); then slammed down in front
        "upperarm_l": {"roll": -100 * up - 22 * dn, "fwd": 6 * up + 10 * dn},
        "forearm_l": {"roll": 63 * up - 4 * dn, "fwd": 6 * dn},
        "staff": {"roll": 37 * up + 40 * dn, "fwd": 14 * dn},
        # free hand opens out to the side
        "upperarm_r": {"roll": 10 * up + 6 * dn},
        "forearm_r": {"roll": 8 * up + 6 * dn},
    }, _hair(2 * p, 0.7, flare=flare), _gown(2 * p, 0.6 * (1 - abs(2 * t - 1)), flare=gfl, trail=-6 * dn))


LAYERS = [
  {"name": "staff", "poly": [(28,2),(90,2),(90,58),(79,96),(79,130),(83,150),(86,175),(94,200),(99,250),(104,290),(110,320),(113,354),(96,360),(80,354),(82,300),(76,250),(68,200),(54,180),(52,120),(46,96),(28,60)],
   "z": 0.16, "thick": 0.05, "bones": ["staff"], "inpaint": True},
  {"name": "arm_l", "poly": [(79,96),(96,88),(112,94),(115,120),(110,150),(100,162),(88,158),(83,150),(79,130)],
   "z": 0.10, "thick": 0.06, "bones": ["upperarm_l", "forearm_l"], "inpaint": True},
  {"name": "head", "poly": [(116,2),(184,2),(186,30),(177,58),(167,78),(157,88),(140,87),(129,74),(121,56),(114,30)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "hair_r", "poly": [(195,48),(268,48),(268,272),(207,272),(206,226),(202,180),(200,120),(196,80)],
   "z": 0.03, "thick": 0.06, "bones": ["hair_r0", "hair_r1", "hair_r2", "hair_r3", "hair_r4"],
   "wpow": 4.0, "wscale": {"hair_r0": 1.6}},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hair_l", "upperarm_r", "forearm_r",
             "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "hair_l": 0.6, "upperarm_r": 0.7, "forearm_r": 0.8}},
]

CFG = {
 "id": "nyx", "sprite": "sprite_nyx.png", "sprite_path": _sprite([L["poly"] for L in LAYERS]), "height_px": 396,
 "face": 0,
 "layers": LAYERS,
 "body_poly": [(112,62),(186,62),(194,150),(204,300),(150,362),(116,364),(84,358),(100,334),(104,290),(104,160),(106,100)],
 "bones": {
  "hips": ((150, 232), (150, 192), None),
  "spine": ((150, 192), (148, 140), "hips"),
  "chest": ((148, 140), (148, 92), "spine"),
  "head": ((150, 88), (148, 14), "chest"),
  "upperarm_l": ((108, 98), (96, 150), "chest"),
  "forearm_l": ((96, 150), (72, 118), "upperarm_l"),
  "staff": ((70, 112), (58, 30), "forearm_l"),
  "upperarm_r": ((178, 96), (186, 160), "chest"),
  "forearm_r": ((186, 160), (196, 215), "upperarm_r"),
  "hair_l": ((106, 70), (92, 210), "chest"),
  "hair_r0": ((197, 60), (200, 262), "chest"),
  "hair_r1": ((200, 78), (242, 104), "hair_r0"),
  "hair_r2": ((202, 128), (234, 166), "hair_r0"),
  "hair_r3": ((204, 182), (234, 214), "hair_r0"),
  "hair_r4": ((216, 214), (214, 256), "hair_r3"),
  "skirt_l": ((135, 235), (112, 310), "hips"),
  "hem_l": ((112, 310), (52, 368), "skirt_l"),
  "skirt_c": ((150, 235), (152, 310), "hips"),
  "hem_c": ((152, 310), (150, 386), "skirt_c"),
  "skirt_r": ((166, 235), (196, 310), "hips"),
  "hem_r": ((196, 310), (258, 366), "skirt_r"),
 },
 "style": "tide glide mage (coral staff)",
 "view": {"frame_w": 4.0, "frame_h": 4.0, "cx": 0.0, "cz": 1.5, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.45},
  "cast": {"fn": cast, "frames": 22, "impact": 0.57},
 },
}
