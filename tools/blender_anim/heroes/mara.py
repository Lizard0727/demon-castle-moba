# 玛拉·墨痕: ink scribe, summoner mage. Front-facing art. Long dark robe with the boots showing below
# the ragged hem; living ink tentacles coil round the screen-left arm, a glowing book floats over the
# screen-right hand. Walk = a calm scholar's stride: short real steps (boots show under the hem), the
# robe swings with the legs, the ink writhes and trails, the book bobs over the hand.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_mara.png")
_OUT = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "mara", "src")
_ALPHA = os.path.join(_OUT, "sprite_mara_alpha.png")
_FINAL = os.path.join(_OUT, "sprite_mara_ready.png")


def _sprite(polys):
    """1) alpha a' = 1 - sqrt(1 - a): each layer mesh has a front and a back surface, so the soft
    haze round the ink and the book smoke would otherwise render too opaque.
    2) bridge the tiny ink drops to the tentacles so prep's island filter keeps them."""
    key = repr(polys) + "gap3"
    stamp = _FINAL + ".key"
    if (os.path.exists(_FINAL) and os.path.getmtime(_FINAL) >= os.path.getmtime(_SRC)
            and os.path.exists(stamp) and open(stamp).read() == key):
        return _FINAL
    os.makedirs(_OUT, exist_ok=True)
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    # the light backdrop painted in the gap between the ink arm and the robe: outside the robe it is
    # cleared (a see-through gap), inside the robe outline it is painted over in dark robe colour, so
    # no pale stripe floats there when the arm moves away
    y0, y1, x0, x1 = 120, 206, 86, 122
    sub = im[y0:y1, x0:x1]
    lum = sub[..., :3].mean(-1)
    grey = (sub[..., 2] - sub[..., 0]) > -6
    k = _np.clip((lum - 80.0) / 50.0, 0, 1) * grey
    xs = _np.arange(x0, x1)[None, :]
    out = (xs < 101) & _np.ones_like(k, bool)
    a[y0:y1, x0:x1] *= _np.where(out, 1.0 - k, 1.0)
    dark = _np.array([30.0, 30.0, 36.0])
    kin = _np.where(out, 0.0, k)[..., None]
    sub[..., :3] = sub[..., :3] * (1 - kin) + dark * kin
    # the white paper matte left between the ink coils (pockets several px wide, not the glossy
    # highlights on the ink): fade it out so the coils read as ink on any ground, also when they move
    import cv2 as _cv2
    y0, y1, x0, x1 = 26, 272, 0, 100
    sub = im[y0:y1, x0:x1]
    lum = sub[..., :3].mean(-1)
    grey = (sub[..., 2] - sub[..., 0]) > -8
    lm = ((lum > 105) & grey).astype(_np.uint8)
    lm = _cv2.dilate(_cv2.erode(lm, _np.ones((3, 3), _np.uint8)), _np.ones((5, 5), _np.uint8)) > 0
    k = _np.clip((lum - 95.0) / 60.0, 0, 1) * grey * lm
    a[y0:y1, x0:x1] *= (1.0 - 0.85 * k)
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    _Image.fromarray(im.astype(_np.uint8)).save(_ALPHA)
    _br.bridge(_ALPHA, _FINAL, polys)
    with open(stamp, "w") as fh:
        fh.write(key)
    return _FINAL


BOOK_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _float_book(pose, keep=0.8, tilt=0.0, lift=0.0):
    """the book hovers over the hand: cancel most of the parents' screen roll so it stays level"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in BOOK_CHAIN)
    return merge(pose, {"book": {"roll": -keep * tot + tilt, "loc": (0, 0, lift)}})


def _ink(p, k=1.0, spread=0.0, lash=0.0):
    """slow writhing of the ink tentacles (each one a wave travelling to its tip).
    spread: deg the tentacles open away from the arm. lash: deg they whip toward screen-left."""
    return {
        "ink_up": {"roll": k * 5 * S(p) + 0.6 * spread + 0.5 * lash, "fwd": k * 3 * S(p + 0.8)},
        "ink_tip": {"roll": k * 9 * S(p - 1.0) + 0.6 * spread + 0.8 * lash},
        "ink_side": {"roll": -k * 5 * S(p + 1.4) + 0.4 * spread + 0.7 * lash, "fwd": k * 3 * S(p + 0.4)},
        "ink_lo": {"roll": k * 4 * S(p + 2.2) - 0.6 * spread + 0.6 * lash},
        "ink_drip": {"roll": k * 7 * S(p + 1.2) - 0.8 * spread + 0.9 * lash},
    }


def _hem(p, k=1.0, flare=0.0, trail=0.0):
    return {
        "hem_l": {"roll": k * 2.5 * S(p - 0.8) - flare, "fwd": -trail + k * 2 * S(p - 0.5)},
        "hem_c": {"roll": k * 2.0 * S(p - 1.1), "fwd": -1.1 * trail + k * 2 * S(p - 0.8)},
        "hem_r": {"roll": k * 2.5 * S(p - 1.4) + flare, "fwd": -trail + k * 2 * S(p - 1.1)},
    }


def idle(t, cfg):
    p = t * PI2
    pose = merge(A.idle_base(t, 1.1), _ink(p, 1.0), _hem(p, 0.5), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"roll": 1.5 * S(p + 1.0)},
        "hand_l": {"roll": 3 * S(p + 1.6)},
        "upperarm_r": {"roll": 1.0 * S(p + 0.6)},
        "forearm_r": {"roll": 1.2 * S(p + 1.1)},
    })
    return _float_book(pose, tilt=2.0 * S(p + 0.7), lift=0.012 * S(p - 0.4))


def walk(t, cfg):
    # calm scholar's stride: short steps under the robe, the ink trails and writhes, book bobs
    p = t * PI2
    pose = merge(A.legs_depth(p, amp=20, knee=34, bob=0.028), _ink(2 * p, 1.2, spread=-4, lash=-3), {
        "hips": {"loc": (0, 0, 0.010 * (0.5 - 0.5 * C(2 * p)))},
        "spine": {"fwd": -1},
        "head": {"fwd": -1},
        "upperarm_l": {"fwd": -9 * S(p), "roll": -2},
        "forearm_l": {"fwd": 6 - 4 * S(p), "roll": 2 * S(p - 0.6)},
        "hand_l": {"roll": 4 * S(p - 1.0)},
        "upperarm_r": {"fwd": 4 * S(p), "roll": 1.0},
        "forearm_r": {"roll": 1.5 * S(p + 0.5)},
        "hem_l": {"roll": -3 * S(p - 0.9), "fwd": 5 * S(p - 0.7)},
        "hem_c": {"roll": 2 * S(2 * p - 1.2)},
        "hem_r": {"roll": -3 * S(p - 0.9), "fwd": -5 * S(p - 0.7)},
    })
    return _float_book(pose, tilt=2.5 * S(2 * p - 0.8), lift=0.018 * S(2 * p - 1.0))


def attack(t, cfg):
    # 墨线书写: draw the inked hand in to the chest (the tentacles coil close), then fling the arm
    # out to screen-left; the tentacles whip after it (impact 0.44), recover
    ua = seg(t, [(0.0, 0.0), (0.3, 22.0), (0.44, -52.0), (0.64, -46.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.3, -4.0), (0.44, 10.0), (0.64, 8.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.3, 30.0), (0.44, -16.0), (0.64, -12.0), (1.0, 0.0)])
    hd = seg(t, [(0.0, 0.0), (0.3, 12.0), (0.44, -14.0), (0.64, -8.0), (1.0, 0.0)])
    lash = seg(t, [(0.0, 0.0), (0.3, 6.0), (0.42, -3.0), (0.5, -10.0), (0.66, -6.0), (0.82, 2.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.3, -1.0), (0.44, 1.0), (0.66, 0.75), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.1), (0.44, 0.3), (0.66, 0.25), (1.0, 0.0)])
    pose = merge(A.idle_base(0.0), A.crouch(ck, 0.6), _ink(t * PI2, 0.4, spread=-6 * max(-body, 0), lash=lash), {
        "hips": {"loc": (-0.03 * max(body, 0) + 0.01 * max(-body, 0), 0, 0)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"roll": fa},
        "hand_l": {"roll": hd},
        "spine": {"roll": -4 * body, "fwd": 4 * max(body, 0)},
        "chest": {"twist": 10 * body, "roll": -3 * body},
        "head": {"roll": 3 * body, "twist": -4 * body},
        "upperarm_r": {"roll": 5 * max(body, 0), "fwd": -5 * body},
        "forearm_r": {"roll": 4 * max(body, 0)},
        "hem_l": {"roll": -4 * body}, "hem_c": {"roll": -2 * body}, "hem_r": {"roll": -3 * body},
    })
    return _float_book(pose, tilt=-4 * body, lift=0.01 * max(body, 0))


def cast(t, cfg):
    # 终章: raise the book high, the ink tentacles rear up and spread wide behind the open hand,
    # rise a little, then thrust the book forward and down (release 0.6), the ink lashes, recover
    up = seg(t, [(0.0, 0.0), (0.42, 1.0), (0.52, 1.0), (0.6, 0.0), (1.0, 0.0)])
    th = seg(t, [(0.0, 0.0), (0.52, 0.0), (0.6, 1.0), (0.8, 0.8), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.42, 0.06), (0.52, 0.07), (0.6, -0.015), (0.8, -0.01), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.4, 0.0), (0.6, 0.55), (0.8, 0.45), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.45, -7.0), (0.6, 14.0), (0.8, 11.0), (1.0, 0.0)])
    p = t * PI2
    pose = merge(A.idle_base(0.0), A.crouch(ck, 0.6), _ink(2 * p, 0.6, spread=12 * up - 4 * th, lash=-10 * th), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.4},
        "head": {"fwd": -lean * 0.6 - 5 * up},
        # book arm: up and out, then forward
        "upperarm_r": {"roll": 100 * up + 62 * th, "fwd": 10 * up + 12 * th},
        "forearm_r": {"roll": 35 * up - 12 * th, "fwd": 8 * th},
        # ink arm: opens out to the side, palm up, then sweeps forward
        "upperarm_l": {"roll": -42 * up - 24 * th, "fwd": 4 * up + 8 * th},
        "forearm_l": {"roll": -26 * up - 8 * th, "fwd": 6 * th},
        "hand_l": {"roll": -15 * up},
        "hem_l": {"roll": -5 * th - 2 * up}, "hem_r": {"roll": 5 * th + 2 * up},
        "hem_c": {"fwd": 4 * th},
    })
    return _float_book(pose, keep=0.85, tilt=10 * up - 16 * th, lift=0.12 * up + 0.03 * th)


LAYERS = [
  {"name": "book", "poly": [(166,58),(268,58),(268,178),(180,176),(174,160),(172,140),(166,128)],
   "z": 0.16, "thick": 0.05, "bones": ["book"], "inpaint": True},
  {"name": "arm_l", "poly": [(0,26),(84,26),(86,68),(96,86),(108,94),(111,110),(105,140),(101,178),(99,205),(92,214),(92,232),(84,240),(76,246),(66,258),(58,272),(0,272)],
   "z": 0.10, "thick": 0.06, "bones": ["upperarm_l", "forearm_l", "hand_l", "ink_up", "ink_tip", "ink_side", "ink_lo", "ink_drip"],
   "inpaint": True, "wpow": 4.0, "wscale": {"upperarm_l": 1.3, "forearm_l": 1.4, "hand_l": 1.2}},
  {"name": "arm_r", "poly": [(150,90),(162,92),(170,112),(176,134),(180,150),(178,168),(170,184),(158,186),(152,170),(149,130),(146,100)],
   "z": 0.05, "thick": 0.06, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(86,6),(162,6),(162,40),(154,60),(142,68),(118,68),(98,68),(88,58),(84,36)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hem_l", "hem_c", "hem_r", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.1, "thigh_r": 1.1, "hem_c": 0.8}},
  {"name": "leg_l", "poly": [(70,343),(108,343),(108,396),(66,396)],
   "extend": [(80,286),(104,286),(104,346),(80,346)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(114,352),(162,352),(162,362),(176,370),(176,396),(112,396)],
   "extend": [(122,290),(152,290),(152,355),(122,355)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
]

CFG = {
 "id": "mara", "sprite": "sprite_mara.png", "sprite_path": _sprite([L["poly"] for L in LAYERS]), "height_px": 396,
 "face": 0,
 "layers": LAYERS,
 "body_poly": [(98,60),(160,60),(163,100),(165,150),(172,190),(204,300),(70,312),(96,212),(101,200),(101,140),(98,90)],
 "bones": {
  "hips": ((124, 205), (126, 172), None),
  "spine": ((126, 172), (128, 128), "hips"),
  "chest": ((128, 128), (132, 70), "spine"),
  "head": ((134, 66), (128, 10), "chest"),
  "upperarm_l": ((106, 100), (88, 136), "chest"),
  "forearm_l": ((88, 136), (76, 170), "upperarm_l"),
  "hand_l": ((76, 170), (72, 190), "forearm_l"),
  "ink_up": ((78, 112), (60, 70), "forearm_l"),
  "ink_tip": ((60, 70), (64, 42), "ink_up"),
  "ink_side": ((70, 112), (18, 100), "forearm_l"),
  "ink_lo": ((72, 186), (52, 222), "hand_l"),
  "ink_drip": ((52, 222), (64, 256), "ink_lo"),
  "upperarm_r": ((154, 98), (162, 146), "chest"),
  "forearm_r": ((162, 146), (174, 146), "upperarm_r"),
  "hand_r": ((174, 146), (182, 142), "forearm_r"),
  "book": ((182, 142), (236, 112), "hand_r"),
  "hem_l": ((104, 236), (70, 320), "hips"),
  "hem_c": ((128, 250), (126, 345), "hips"),
  "hem_r": ((160, 236), (198, 325), "hips"),
  "thigh_l": ((112, 210), (94, 300), "hips"),
  "shin_l": ((94, 300), (90, 366), "thigh_l"),
  "foot_l": ((90, 366), (86, 390), "shin_l"),
  "thigh_r": ((140, 210), (138, 300), "hips"),
  "shin_r": ((138, 300), (138, 362), "thigh_r"),
  "foot_r": ((138, 362), (152, 382), "shin_r"),
 },
 "style": "ink summoner mage (book + ink tentacles)",
 "view": {"frame_w": 4.0, "frame_h": 4.0, "cx": 0.05, "cz": 1.45, "yaw": 15.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.44},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
