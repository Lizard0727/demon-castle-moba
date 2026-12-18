# 无面蜕壳者·奈亚: faceless shell-shedding fighter / assassin. Front-facing art (slight 3/4): a hunched
# shapeless black-violet body, smooth faceless head, the screen-left arm is a hanging mass of tentacles,
# the screen-right arm is a bone-plated shell ending in a toothed jaw, wide bare-legged stance with slime
# dripping and pooling on the ground. Walk = a low prowling stride: real steps, hunched forward, the
# tentacle arm sways and trails, the jaw arm swings heavily, drips stay in the slime under it.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2, legs_depth, crouch

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_nyar.png")
_OUT = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "nyar", "src")
_ALPHA = os.path.join(_OUT, "sprite_nyar_alpha.png")
_FINAL = os.path.join(_OUT, "sprite_nyar_ready.png")


def _sprite(polys):
    """1) alpha a' = 1 - sqrt(1 - a): every layer mesh has a front and a back surface, so the soft
    purple haze and smoke tendrils would otherwise render too opaque.
    2) bridge the tiny slime drips and tendril bits to their neighbours so prep keeps them."""
    key = repr(polys)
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


ARM_L_CHAIN = ["hips", "spine", "chest", "upperarm_l"]


def _tent(pose, p, k=1.0, lag=0.0, hang=0.6, swing=0.0, whip=0.0):
    """tentacle arm: the strands keep hanging (cancel `hang` of the parents' roll), sway with a
    travelling wave (root leads, tips lag), `swing` turns all strands, `whip` bends the tips extra."""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in ARM_L_CHAIN)
    return merge(pose, {
        "t1a": {"roll": -hang * tot + k * 4 * S(p - 0.6 - lag) + swing, "fwd": k * 3 * S(p - 1.0 - lag)},
        "t1b": {"roll": k * 8 * S(p - 1.5 - lag) + whip, "fwd": k * 4 * S(p - 1.9 - lag)},
        "t2a": {"roll": -hang * tot + k * 3.5 * S(p - 0.9 - lag) + swing, "fwd": -k * 3 * S(p - 1.2 - lag)},
        "t2b": {"roll": k * 7 * S(p - 1.8 - lag) + 0.8 * whip, "fwd": -k * 4 * S(p - 2.2 - lag)},
    })


# ------------------------------------------------------------------ idle: heavy breathing, writhing strands
def idle(t, cfg):
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, -0.012 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.5 * S(p)},
        "chest": {"fwd": 2.0 * S(p + 0.4), "roll": 1.0 * S(p)},
        "head": {"fwd": -1.5 * S(p + 0.9), "roll": 2.0 * S(p + 1.5), "twist": 2 * S(p + 0.3)},
        "thigh_l": {"fwd": -0.8 * S(p)}, "thigh_r": {"fwd": -0.8 * S(p)},
        "shin_l": {"fwd": -1.2 * (0.5 - 0.5 * C(p))}, "shin_r": {"fwd": -1.2 * (0.5 - 0.5 * C(p))},
        "upperarm_l": {"roll": -1.0 * S(p + 0.5)},
        "upperarm_r": {"roll": 1.5 * S(p + 0.7)},
        "forearm_r": {"roll": 2.0 * S(p + 1.2)},
        "jaw": {"roll": -3.0 * (0.5 - 0.5 * C(p + 0.5))},        # the jaw tip flexes open a little
    })
    return _tent(pose, p, k=1.0)


# ------------------------------------------------------------------ walk: low prowling stride
def walk(t, cfg):
    p = t * PI2
    st = abs(S(p))
    legs = legs_depth(p, amp=20, knee=38, bob=0.03)
    pose = merge(legs, crouch(0.18, 0.8), {
        "hips": {"loc": (0.018 * S(p), 0, 0.004)},
        "spine": {"fwd": 10 + 2 * C(2 * p), "roll": 1.5 * S(p)},          # hunched, pushing ahead
        "chest": {"fwd": 5 + 2 * C(2 * p - 0.5), "twist": -8 * S(p), "roll": 1.5 * S(p - 0.5)},
        "head": {"fwd": -12 - 2 * C(2 * p), "twist": 5 * S(p), "roll": -1.5 * S(p)},   # head level, locked ahead
        # jaw arm: heavy pendulum swing opposite to the screen-right leg
        "upperarm_r": {"fwd": 16 * S(p), "roll": 3 + 3 * S(p + 0.5)},
        "forearm_r": {"fwd": 10 + 8 * S(p - 0.6), "roll": 2 * S(p - 0.4)},
        "jaw": {"roll": -3 * (0.5 + 0.5 * S(2 * p - 0.8))},
        # tentacle arm swings the other way and the strands trail behind
        "upperarm_l": {"fwd": -12 * S(p), "roll": -2 + 2 * S(p + 0.4)},
    })
    return _tent(pose, p, k=1.8, lag=0.3, swing=2 * S(2 * p - 1.0), whip=4 * S(2 * p - 2.0))


# ------------------------------------------------------------------ attack: jaw-arm chomp (impact 0.45)
def attack(t, cfg):
    # rear the shell arm up and out with the jaw yawning open, then slam it down and forward to the
    # screen-right, the jaw snapping shut on the hit, the body dropping and leaning into it; recover.
    ua = seg(t, [(0.0, 0.0), (0.32, 72.0), (0.45, -16.0), (0.6, -12.0), (1.0, 0.0)])
    uaf = seg(t, [(0.0, 0.0), (0.32, -8.0), (0.45, 32.0), (0.6, 28.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.32, 38.0), (0.45, -18.0), (0.6, -14.0), (1.0, 0.0)])
    jw = seg(t, [(0.0, 0.0), (0.3, -16.0), (0.42, -18.0), (0.47, 10.0), (0.6, 8.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.32, -1.0), (0.45, 1.0), (0.66, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.32, 0.05), (0.45, 0.7), (0.66, 0.55), (1.0, 0.0)])
    pose = merge(crouch(ck, 0.9), {
        "hips": {"loc": (0.04 * max(body, 0), 0, 0.03 * max(-body, 0)), "roll": -2 * body},
        "upperarm_r": {"roll": ua, "fwd": uaf},
        "forearm_r": {"roll": fa, "fwd": 10 * max(body, 0)},
        "jaw": {"roll": jw},
        "spine": {"roll": -7 * body, "fwd": 10 + 10 * max(body, 0) - 4 * max(-body, 0)},
        "chest": {"twist": -16 * body, "roll": -5 * body},
        "head": {"roll": 5 * body, "fwd": -8 - 6 * max(body, 0)},
        "upperarm_l": {"roll": 10 * max(-body, 0) + 14 * max(body, 0), "fwd": -10 * body},
    })
    whip = seg(t, [(0.0, 0.0), (0.32, -8.0), (0.47, 14.0), (0.62, -8.0), (0.8, 4.0), (1.0, 0.0)])
    return _tent(pose, 0.0, k=0.0, swing=0.5 * whip, whip=whip)


# ------------------------------------------------------------------ cast: 千手鞭笞 tentacle sweep (impact 0.55)
def cast(t, cfg):
    # gather: the tentacle arm is hauled up and out to the screen-left, strands coiled back; then the
    # whole mass whips across the front in a wide flat sweep (tips lagging, then snapping past),
    # the body twisting hard behind it; settle back.
    ua = seg(t, [(0.0, 0.0), (0.38, -78.0), (0.55, 40.0), (0.68, 50.0), (0.84, 30.0), (1.0, 0.0)])
    uaf = seg(t, [(0.0, 0.0), (0.38, -10.0), (0.55, 40.0), (0.68, 30.0), (1.0, 0.0)])
    whip = seg(t, [(0.0, 0.0), (0.38, 28.0), (0.5, 18.0), (0.56, -34.0), (0.66, -40.0), (0.8, 10.0), (0.9, -4.0), (1.0, 0.0)])
    swing = seg(t, [(0.0, 0.0), (0.38, -14.0), (0.55, 26.0), (0.68, 32.0), (0.84, 16.0), (1.0, 0.0)])
    hang = seg(t, [(0.0, 0.6), (0.3, 0.15), (0.6, 0.1), (1.0, 0.6)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.55, 1.0), (0.72, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.25), (0.55, 0.55), (0.72, 0.45), (1.0, 0.0)])
    pose = merge(crouch(ck, 0.9), {
        "hips": {"loc": (-0.04 * body, 0, 0), "roll": 2 * body},
        "upperarm_l": {"roll": ua, "fwd": uaf},
        "spine": {"roll": 6 * body, "fwd": 10 + 8 * max(body, 0)},
        "chest": {"twist": 18 * body, "roll": 5 * body},
        "head": {"roll": -4 * body, "fwd": -10 - 4 * max(body, 0), "twist": -6 * body},
        "upperarm_r": {"roll": 12 * max(-body, 0) - 6 * max(body, 0), "fwd": 12 * body},
        "forearm_r": {"roll": 6 * body},
        "jaw": {"roll": seg(t, [(0.0, 0.0), (0.38, -10.0), (0.56, 6.0), (1.0, 0.0)])},
    })
    return _tent(pose, t * PI2 * 2, k=0.6 * (1 - abs(2 * t - 1)), hang=hang, swing=swing, whip=whip)


LAYERS = [
  # tentacle arm (screen-left), hangs in front of the left thigh
  {"name": "tentacles", "poly": [(86,74),(116,78),(122,108),(118,132),(110,165),(104,200),(100,232),(90,258),(82,280),(76,302),(0,302),(0,74)],
   "z": 0.10, "thick": 0.06, "bones": ["upperarm_l", "t1a", "t1b", "t2a", "t2b"], "inpaint": True, "wpow": 4.0},
  # jaw arm (screen-right): shell-plated arm, toothed jaw and the slime string hanging off its tip
  {"name": "arm_r", "poly": [(200,98),(232,94),(256,110),(276,140),(292,170),(296,232),(288,292),(272,300),(272,334),(244,334),
                             (244,290),(232,262),(220,232),(212,200),(204,165),(196,130)],
   "z": 0.08, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "jaw"], "inpaint": True},
  {"name": "head", "poly": [(94,18),(142,18),(168,40),(174,80),(164,108),(148,120),(122,116),(108,96),(102,62),(92,40)],
   "z": 0.09, "thick": 0.08, "bones": ["head"], "inpaint": True},
  # front (screen-left) leg, from the hip down to the clawed foot and its puddle
  {"name": "leg_l", "poly": [(108,166),(154,166),(154,205),(142,240),(128,272),(116,300),(108,340),(103,366),(103,377),(120,377),(120,392),(24,392),(32,366),
                             (60,350),(74,312),(88,272),(98,228),(104,195)],
   "z": 0.03, "thick": 0.07, "bones": ["thigh_l", "shin_l", "foot_l"], "inpaint": True, "wpow": 5.0},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest"], "wpow": 3.0},
  # back (screen-right) leg, bent knee, foot in its slime puddle; continued up behind the pelvis
  {"name": "leg_r", "poly": [(160,166),(208,150),(216,200),(228,246),(230,272),(208,282),(204,300),(230,310),(236,336),
                             (150,336),(160,318),(168,300),(162,276),(158,240),(158,205)],
   "extend": [(158,140),(204,140),(206,172),(160,172)],
   "z": -0.04, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"], "wpow": 5.0},
  # slime pooled on the ground away from the feet: stays where it is
  {"name": "ground", "poly": [(102,338),(304,330),(304,396),(102,396)],
   "z": -0.08, "thick": 0.01, "bones": ["ground"]},
]

CFG = {
 "id": "nyar", "sprite": "sprite_nyar.png", "sprite_path": _sprite([L["poly"] for L in LAYERS]), "height_px": 396,
 "face": 0,
 "layers": LAYERS,
 "body_poly": [(104,60),(200,50),(224,100),(214,170),(196,200),(110,200),(100,140)],
 "bones": {
  "hips": ((150,186),(150,150),None),
  "spine": ((150,150),(152,112),"hips"),
  "chest": ((152,112),(158,70),"spine"),
  "head": ((140,104),(134,40),"chest"),
  "upperarm_l": ((110,96),(84,130),"chest"),
  "t1a": ((84,130),(42,194),"upperarm_l"),
  "t1b": ((42,194),(48,264),"t1a"),
  "t2a": ((88,132),(82,206),"upperarm_l"),
  "t2b": ((82,206),(94,278),"t2a"),
  "upperarm_r": ((206,104),(236,160),"chest"),
  "forearm_r": ((236,160),(256,214),"upperarm_r"),
  "jaw": ((256,214),(264,274),"forearm_r"),
  "thigh_l": ((132,182),(102,268),"hips"),
  "shin_l": ((102,268),(80,352),"thigh_l"),
  "foot_l": ((80,352),(68,382),"shin_l"),
  "thigh_r": ((172,182),(206,254),"hips"),
  "shin_r": ((206,254),(190,304),"thigh_r"),
  "foot_r": ((190,304),(202,324),"shin_r"),
  "ground": ((150,396),(150,380),None),
 },
 "style": "hunched shapeshifter: tentacle arm + jaw arm, bare legs",
 "view": {"frame_w": 4.2, "frame_h": 4.2, "cx": -0.05, "cz": 1.5, "yaw": 15.0, "pitch": 14.0, "res": 374},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.45},
  "cast": {"fn": cast, "frames": 22, "impact": 0.55},
 },
}
