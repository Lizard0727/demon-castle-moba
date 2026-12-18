# 莫薇恩·千针: stealth assassin, needle fan in the screen-left hand, glowing threads hanging from the
# screen-right hand, long tattered cloak (front-facing art).
# Special walk: a sneaking tiptoe. Body kept low, shoulders hunched and head drawn down, each step is a
# slow, high, careful lift that is set down toe first, then a little hold while the weight rolls over
# quietly onto the new foot (creep - pause - creep), needle hand kept up near the chest.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)
_OUT = os.environ.get("OUT", "/home/user/anim/out")


def _src(polys):
    """bridge the loose thread pieces to the hand (so prep keeps them), then compensate alpha for the
    two-sided layer meshes (a' = 1 - sqrt(1 - a)) so the soft needles and threads keep their glow."""
    b = _br.bridged("sprite_morwen.png", "morwen", polys)
    dst = os.path.join(_OUT, "morwen", "src", "sprite_morwen_alpha.png")
    if not os.path.exists(dst) or os.path.getmtime(dst) < os.path.getmtime(b):
        im = _np.array(_Image.open(b).convert("RGBA")).astype(_np.float32)
        a = im[..., 3] / 255.0
        comp = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
        # keep the faint bridge lines (alpha 12) above prep's alpha > 10 cut so they still join
        im[..., 3] = _np.where(im[..., 3] >= 11, _np.maximum(comp, 12.0), comp)
        tmp = dst + ".tmp.png"
        _Image.fromarray(im.astype(_np.uint8)).save(tmp)
        os.replace(tmp, dst)
    return dst


def _warp(t, a=0.55, n=2):
    """time warp with n slow-downs per cycle (w(0)=0, w(1)=1, periodic speed): creep - pause - creep"""
    return t - a * S(PI2 * n * t) / (PI2 * n)


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(A.idle_base(t, 1.2), {
        "upperarm_l": {"roll": -1.5 * S(p + 0.5), "fwd": 1.5 * S(p)},
        "forearm_l": {"roll": -2.0 * S(p + 1.0)},
        "hand_l": {"roll": 3.0 * S(p + 1.6)},
        "upperarm_r": {"roll": 1.5 * S(p + 0.8)},
        "forearm_r": {"roll": 2.0 * S(p + 1.3)},
        "hand_r": {"roll": 2.5 * S(p + 1.9)},
        "thread": {"roll": -4.0 * S(p + 2.4)},
        "cape_l": {"roll": -1.2 * S(p + 1.0)},
        "cape_r": {"roll": 1.2 * S(p + 1.4)},
        "hem": {"roll": 0.8 * S(p + 1.2)},
    })


def walk(t, cfg):
    w = _warp(t)
    p = w * PI2
    sway = S(p)                                   # weight shifts toward the planted foot
    lift_l = max(0.0, S(p + 0.9)) ** 1.5          # a slow, high, careful lift
    lift_r = max(0.0, S(p + 0.9 + math.pi)) ** 1.5
    bob = 0.5 + 0.5 * C(2 * p)
    return {
        "hips": {"loc": (0.03 * sway, 0, -0.10 - 0.015 * bob), "roll": 3.0 * sway, "twist": 4 * sway},
        # hunched: spine curled forward and leaning toward her facing side (screen left), shoulders up,
        # head drawn down and pushed forward
        "spine": {"fwd": 16 + 1.5 * C(2 * p), "roll": 7 - 2.5 * sway},
        "chest": {"fwd": 12, "roll": 3 - 1.5 * sway, "twist": -5 * sway},
        "head": {"fwd": -6 - 2 * C(2 * p), "roll": -4 + 2.0 * sway, "twist": 6 * S(p + 0.5)},
        # knees bent; a lifted leg comes high and is set down toe first (foot pointed while lifted)
        "thigh_l": {"fwd": 30 + 12 * S(p) + 16 * lift_l, "roll": -2 * sway},
        "shin_l": {"fwd": -54 - 30 * lift_l},
        "foot_l": {"fwd": 24 - 26 * lift_l + 6 * S(p + 0.6)},
        "thigh_r": {"fwd": 30 - 12 * S(p) + 16 * lift_r, "roll": -2 * sway},
        "shin_r": {"fwd": -54 - 30 * lift_r},
        "foot_r": {"fwd": 24 - 26 * lift_r - 6 * S(p + 0.6)},
        # needle hand held up near the chest, ready; the thread hand low and slightly back
        "upperarm_l": {"roll": 12 + 2 * sway, "fwd": 12},
        "forearm_l": {"roll": -14 - 3 * S(p - 0.4)},
        "hand_l": {"roll": 8 + 6 * S(p - 1.0)},
        "upperarm_r": {"roll": -8 + 4 * S(p - 0.3), "fwd": -6 * S(p - 0.3)},
        "forearm_r": {"roll": -8 + 3 * S(p - 0.9)},
        "hand_r": {"roll": 4 * S(p - 1.4)},
        "thread": {"roll": -10 * S(p - 2.0)},
        "cape_l": {"roll": -3 * S(p - 0.8), "fwd": 3 * C(2 * p)},
        "cape_r": {"roll": 3 * S(p - 0.8), "fwd": 3 * C(2 * p)},
        "hem": {"roll": -3 * S(p - 0.8) - 2},
    }


def attack(t, cfg):
    # needle stab toward her facing side (screen left): 0..0.36 cock the needle hand up and back beside the
    # hood while leaning away, 0.36..0.48 lunge and thrust the arm straight out, needles first, hold, recover.
    STR = (0.0, 0.36, 0.48, 0.68, 1.0)
    up = seg(t, list(zip(STR, (0.0, -34.0, -78.0, -72.0, 0.0))))
    fo = seg(t, list(zip(STR, (0.0, -38.0, 108.0, 100.0, 0.0))))
    hd = seg(t, list(zip(STR, (0.0, -12.0, 22.0, 18.0, 0.0))))
    fw = seg(t, list(zip(STR, (0.0, -12.0, 4.0, 4.0, 0.0))))
    body = seg(t, [(0.0, 0.0), (0.36, -1.0), (0.48, 1.0), (0.72, 0.8), (1.0, 0.0)])
    low = seg(t, [(0.0, 0.0), (0.36, -0.02), (0.48, -0.07), (0.72, -0.06), (1.0, 0.0)])
    bp, bn = max(body, 0.0), max(-body, 0.0)
    return merge(A.idle_base(0.0), {
        "hips": {"loc": (-0.07 * bp + 0.01 * bn, 0, low), "roll": 2 * bp},
        "spine": {"roll": 8 * bp - 3 * bn, "fwd": 8 * bp},
        "chest": {"twist": 14 * body, "roll": 5 * bp - 3 * bn},
        "head": {"roll": -3 * body, "fwd": -4 * bp},
        "upperarm_l": {"roll": up, "fwd": fw},
        "forearm_l": {"roll": fo},
        "hand_l": {"roll": hd},
        # thread hand swings back for balance
        "upperarm_r": {"roll": 22 * bp + 6 * bn, "fwd": -8 * bp},
        "forearm_r": {"roll": 12 * bp},
        "thread": {"roll": seg(t, [(0.0, 0.0), (0.4, -6.0), (0.52, 16.0), (0.75, 4.0), (1.0, 0.0)])},
        "thigh_l": {"fwd": 16 * bp, "roll": -8 * bp}, "shin_l": {"fwd": -20 * bp},
        "thigh_r": {"fwd": 8 * bp, "roll": 6 * bp}, "shin_r": {"fwd": -14 * bp},
        "cape_l": {"roll": 7 * bp + 2 * bn, "fwd": 4 * bp},
        "cape_r": {"roll": 6 * bp - 2 * bn},
        "hem": {"roll": 4 * bp},
    })


def cast(t, cfg):
    # 千针归寂: gather both hands crossed in front of the chest, crouching, then rise on the toes and fling
    # both arms up and out wide (the needles burst out, impact 0.56), hold, settle.
    gather = seg(t, [(0.0, 0.0), (0.36, 1.0), (0.46, 1.0), (0.56, 0.0), (1.0, 0.0)])
    fling = seg(t, [(0.0, 0.0), (0.46, 0.0), (0.56, 1.0), (0.78, 0.9), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.8), (0.46, 0.9), (0.56, 0.0), (0.78, 0.05), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.46, -0.08), (0.56, 0.05), (0.78, 0.04), (1.0, 0.0)])
    p = t * PI2
    return merge(A.idle_base(0.0), A.crouch(ck * 0.8), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": 12 * gather - 6 * fling},
        "chest": {"fwd": 8 * gather - 6 * fling},
        "head": {"fwd": 6 * gather - 10 * fling},
        # gather: needle arm folds across to the right, thread arm folds across to the left
        "upperarm_l": {"roll": 34 * gather - 125 * fling, "fwd": 25 * gather + 10 * fling},
        "forearm_l": {"roll": 40 * gather + 98 * fling, "fwd": 10 * gather},
        "hand_l": {"roll": 10 * gather + 14 * fling},
        "upperarm_r": {"roll": -30 * gather + 105 * fling, "fwd": 25 * gather + 10 * fling},
        "forearm_r": {"roll": -45 * gather + 25 * fling, "fwd": 10 * gather},
        "hand_r": {"roll": -10 * gather + 20 * fling},
        "thread": {"roll": seg(t, [(0.0, 0.0), (0.36, -10.0), (0.5, 20.0), (0.6, -30.0), (0.8, 10.0), (1.0, 0.0)])},
        "foot_l": {"fwd": -18 * fling}, "foot_r": {"fwd": -18 * fling},
        "cape_l": {"roll": 6 * gather - 10 * fling, "fwd": 6 * fling},
        "cape_r": {"roll": -6 * gather + 10 * fling, "fwd": 6 * fling},
        "hem": {"fwd": 5 * fling - 3 * gather},
    })


CFG = {
 "id": "morwen", "sprite": "sprite_morwen.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "arm_l", "poly": [(52,68),(88,68),(92,96),(102,104),(106,114),(106,138),(96,143),(84,137),(70,129),(58,120),(52,100)],
   "z": 0.10, "thick": 0.05, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "head", "poly": [(110,0),(170,0),(172,40),(167,56),(153,62),(140,65),(126,62),(113,56),(106,40)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "cape_l", "cape_r", "hem", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 0.28, "thigh_r": 0.28, "cape_l": 1.1, "cape_r": 1.1, "hem": 0.9}},
  {"name": "arm_r", "poly": [(182,116),(200,120),(212,140),(228,160),(240,180),(242,264),(214,264),(214,200),(206,180),(200,162),(194,148),(184,140)],
   "z": -0.03, "thick": 0.05, "bones": ["upperarm_r", "forearm_r", "hand_r", "thread"]},
  {"name": "leg_r", "poly": [(131,224),(148,224),(148,318),(150,352),(150,378),(104,378),(104,352),(131,352)],
   "extend": [(131,196),(150,196),(150,240),(131,240)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
  {"name": "leg_l", "poly": [(112,224),(131,224),(131,378),(146,378),(146,396),(100,396),(100,352),(112,318)],
   "extend": [(110,196),(131,196),(131,350),(133,350),(133,378),(116,378),(116,350),(124,350),(124,240),(110,240)],
   "z": -0.08, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
 ],
 "body_poly": [(92,60),(190,60),(198,140),(200,260),(110,300),(80,250),(84,140)],
 "bones": {
  "hips": ((130, 214), (130, 178), None),
  "spine": ((130, 178), (132, 128), "hips"),
  "chest": ((132, 128), (138, 68), "spine"),
  "head": ((140, 64), (142, 4), "chest"),
  "upperarm_l": ((106, 102), (100, 132), "chest"),
  "forearm_l": ((100, 132), (82, 118), "upperarm_l"),
  "hand_l": ((82, 118), (66, 82), "forearm_l"),
  "upperarm_r": ((180, 104), (200, 138), "chest"),
  "forearm_r": ((200, 138), (222, 178), "upperarm_r"),
  "hand_r": ((222, 178), (230, 194), "forearm_r"),
  "thread": ((230, 194), (232, 258), "hand_r"),
  "cape_l": ((100, 120), (70, 320), "chest"),
  "cape_r": ((174, 110), (194, 320), "chest"),
  "hem": ((130, 240), (130, 340), "hips"),
  "thigh_l": ((122, 222), (122, 300), "hips"),
  "shin_l": ((122, 300), (122, 372), "thigh_l"),
  "foot_l": ((122, 372), (108, 390), "shin_l"),
  "thigh_r": ((139, 222), (140, 300), "hips"),
  "shin_r": ((140, 300), (136, 360), "thigh_r"),
  "foot_r": ((136, 360), (110, 373), "shin_r"),
 },
 "style": "assassin_sneak",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.05, "cz": 1.42, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.48},
  "cast": {"fn": cast, "frames": 20, "impact": 0.56},
 },
}
CFG["sprite_path"] = _src([L["poly"] for L in CFG["layers"]])
