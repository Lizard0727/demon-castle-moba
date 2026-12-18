# 深渊引路人·达贡: deep-sea guide, support / tank. Front-facing art: hooded robed priest with a
# tentacle beard, coral-and-bone staff with a glowing orb in the screen-left hand, the screen-right
# hand raised with a glowing sigil, tentacles spreading from under the robe hem. Legs are hidden.
# Special walk = heavy wading lurch: as if pushing through deep water. A slow rolling weight shift
# from side to side, the body leans into each push and sways over, the robe hem and the tentacles
# drag behind every step and only catch up late, the staff is planted like a wading pole.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_dagon.png")
_OUT = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), "dagon", "src")
_ALPHA = os.path.join(_OUT, "sprite_dagon_alpha.png")
_FINAL = os.path.join(_OUT, "sprite_dagon_ready.png")


def _sprite(polys):
    """1) alpha a' = 1 - sqrt(1 - a): every layer mesh has a front and a back surface, so the soft
    orb glow and the ragged edges would otherwise render too opaque.
    2) bridge the tiny tassels and drips to their neighbours so prep's island filter keeps them."""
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


STAFF_CHAIN = ["hips", "spine", "chest", "upperarm_l", "forearm_l", "hand_l"]
SLEEVE_L_CHAIN = ["hips", "spine", "chest", "upperarm_l", "forearm_l"]
SLEEVE_R_CHAIN = ["hips", "spine", "chest", "upperarm_r"]


def _tot(pose, chain, k="roll"):
    return sum(pose.get(b, {}).get(k, 0.0) for b in chain)


UP_BONES = ("hips", "spine", "chest")   # bones pointing up: their fwd tips the world the other way


def _depth(pose):
    """summed depth tilt of the staff's parents, in the staff's (downward bone) convention"""
    return sum(pose.get(b, {}).get("fwd", 0.0) * (-1.0 if b in UP_BONES else 1.0) for b in STAFF_CHAIN)


def _settle(pose, staff=0.0, staff_keep=0.85, sl=0.0, sr=0.0, hang=0.8, staff_fwd=0.0, fwd_keep=0.8):
    """staff stays near upright (cancel most of the parents' screen roll) plus `staff` deg;
    the two big sleeves hang down (cancel `hang` of the parents' roll) plus their own swing."""
    return merge(pose, {
        "staff": {"roll": -staff_keep * _tot(pose, STAFF_CHAIN) + staff,
                  "fwd": -fwd_keep * _depth(pose) + staff_fwd},
        "sleeve_l": {"roll": -hang * _tot(pose, SLEEVE_L_CHAIN) + sl},
        "sleeve_r": {"roll": -hang * _tot(pose, SLEEVE_R_CHAIN) + sr},
    })


def _robe(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    """ripple down the robe (skirt leads, hem lags). swish: sideways sway deg (+ = screen CCW),
    flare: side hems open outward, trail: hem tips away from the camera (dragged behind)."""
    return {
        "skirt_l": {"roll": k * 2.0 * S(p - 0.4) + 0.5 * swish - 0.4 * flare, "fwd": -0.5 * trail},
        "skirt_c": {"roll": k * 1.5 * S(p - 0.6) + 0.5 * swish, "fwd": -0.6 * trail},
        "skirt_r": {"roll": k * 2.0 * S(p - 0.8) + 0.5 * swish + 0.4 * flare, "fwd": -0.5 * trail},
        "hem_l": {"roll": k * 3.5 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 2 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.0 * S(p - 1.7) + 0.8 * swish, "fwd": -1.1 * trail + k * 2 * S(p - 1.3)},
        "hem_r": {"roll": k * 3.5 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 2 * S(p - 1.6)},
    }


def _tent(p, k=1.0, spread=0.0, lash=0.0, lift=0.0):
    """tentacles: slow travelling curl (root leads, tip lags). spread opens them outward
    (left ones CW, right ones CCW on screen), lash whips the tips, lift raises them off the floor."""
    return {
        "tl_a": {"roll": k * 3.0 * S(p - 0.3) + 0.6 * spread + lift, "fwd": k * 3 * S(p - 0.8)},
        "tl_b": {"roll": k * 7.0 * S(p - 1.3) + spread + lash},
        "tl_c": {"roll": -k * 3.0 * S(p - 0.9) + 0.4 * spread - 0.5 * lift, "fwd": k * 3 * S(p - 1.6)},
        "tr_a": {"roll": k * 3.0 * S(p - 0.6) - 0.6 * spread - lift, "fwd": k * 3 * S(p - 1.1)},
        "tr_b": {"roll": k * 7.0 * S(p - 1.6) - spread - lash},
        "tr_c": {"roll": -k * 3.0 * S(p - 1.2) - 0.4 * spread + 0.5 * lift, "fwd": k * 3 * S(p - 1.9)},
    }


# ------------------------------------------------------------------ idle: slow deep breathing
def idle(t, cfg):
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, -0.010 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.4 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.5 * S(p + 0.9), "roll": 1.3 * S(p + 1.5)},
        "upperarm_l": {"roll": -1.0 * S(p + 0.5)},
        "forearm_l": {"roll": 1.0 * S(p + 1.0)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.7)},
        "forearm_r": {"roll": -2.0 * S(p + 1.2)},
        "hand_r": {"roll": 4.0 * S(p + 1.8), "fwd": 2 * S(p + 0.6)},
    }, _robe(p, k=0.6), _tent(p, k=1.0))
    return _settle(pose, staff=1.2 * S(p + 1.3), sl=2.0 * S(p - 1.0), sr=2.0 * S(p - 1.4))


# ------------------------------------------------------------------ walk: heavy wading lurch
def walk(t, cfg):
    # one loop = two pushes (left at t=0, right at t=0.5). Each push: the body leans in and heaves
    # its weight over to that side, rises a little as it wades, sinks back as the step lands; the
    # robe and the tentacles drag behind and catch up late (the water holds them back).
    p = t * PI2
    side = S(p)                                    # +1 weight over screen-left, -1 over screen-right
    heave = 0.5 - 0.5 * C(2 * p)                   # 0 at each landing, 1 mid-push
    drag = S(2 * p - 1.4)                          # lagging push wave (water resistance)
    pose = merge({
        "hips": {"loc": (-0.085 * side, 0, 0.030 * heave - 0.026), "roll": -6.0 * side, "twist": 8 * C(p)},
        "spine": {"fwd": 9 + 5 * heave, "roll": 2.5 * S(p - 0.7)},       # leans into each push
        "chest": {"fwd": 3 + 2 * S(2 * p - 0.6), "roll": 3.5 * S(p - 1.1), "twist": -6 * C(p - 0.5)},
        "head": {"fwd": -6 - 2 * heave, "roll": 3.0 * S(p - 1.8), "twist": 3 * C(p - 0.9)},
        # staff arm: plants the staff like a wading pole, pushes it back as the body passes over it
        "upperarm_l": {"roll": -2 + 3 * S(p - 0.4), "fwd": 6 * C(p)},
        "forearm_l": {"roll": 3 * S(p - 0.9), "fwd": 4 + 5 * C(p - 0.3)},
        # raised hand drifts as if under water
        "upperarm_r": {"roll": -2 + 2.5 * S(p - 1.0), "fwd": -4},
        "forearm_r": {"roll": 4 * S(p - 1.5), "fwd": -5 + 3 * S(p - 1.2)},
        "hand_r": {"roll": 7 * S(p - 2.1), "fwd": 4 * S(p - 1.7)},
    },
        _robe(p, k=1.6, swish=5.5 * S(p - 1.2), flare=3 * heave, trail=5 + 3 * drag),
        # legs under the robe push the cloth forward on their side, then it drags back
        {"skirt_l": {"fwd": 8 * S(p - 0.3)}, "skirt_r": {"fwd": -8 * S(p - 0.3)},
         "hem_l": {"fwd": 7 * S(p - 1.3)}, "hem_r": {"fwd": -7 * S(p - 1.3)},
         "hem_c": {"roll": 2 * S(2 * p - 1.8)}},
        _tent(p, k=2.0, spread=-2 + 4 * heave, lash=5 * S(2 * p - 2.3)))
    return _settle(pose, staff=-3 * side + 2 * S(p - 0.6), staff_fwd=4 * S(p - 0.4),
                   sl=7 * S(p - 1.8) + 3 * drag, sr=6 * S(p - 2.0) - 3 * drag)


# ------------------------------------------------------------------ attack: orb bash (impact 0.46)
def attack(t, cfg):
    # hoist the staff up (orb high, lean back), then swing the orb out and down to the screen-left
    # toward the target, the staff going diagonal across the body, body leaning into it, the left
    # tentacles whip up at the hit; hold a beat so the hit reads, then haul the staff back upright.
    ua = seg(t, [(0.0, 0.0), (0.32, -52.0), (0.46, -26.0), (0.62, -24.0), (1.0, 0.0)])
    uaf = seg(t, [(0.0, 0.0), (0.32, -8.0), (0.46, 24.0), (0.62, 20.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.32, -24.0), (0.46, 6.0), (0.62, 4.0), (1.0, 0.0)])
    st = seg(t, [(0.0, 0.0), (0.32, -10.0), (0.46, 50.0), (0.53, 56.0), (0.66, 48.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.32, -1.0), (0.46, 1.0), (0.66, 0.8), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.32, 0.03), (0.46, -0.03), (0.66, -0.02), (1.0, 0.0)])
    lash = seg(t, [(0.0, 0.0), (0.32, 6.0), (0.46, -22.0), (0.56, -26.0), (0.72, 6.0), (0.86, -3.0), (1.0, 0.0)])
    pose = merge({
        "hips": {"loc": (-0.035 * body, 0, rise), "roll": 2 * body},
        "upperarm_l": {"roll": ua, "fwd": uaf},
        "forearm_l": {"roll": fa, "fwd": 6 * max(body, 0)},
        "spine": {"roll": 6 * body, "fwd": 9 * max(body, 0) - 4 * max(-body, 0)},
        "chest": {"twist": 13 * body, "roll": 4 * body},
        "head": {"roll": -3 * body, "fwd": -5 * max(body, 0)},
        "upperarm_r": {"roll": 6 * max(-body, 0) + 10 * max(body, 0), "fwd": -6 * body},
        "forearm_r": {"roll": -8 * body},
        "hand_r": {"roll": -10 * body},
    }, _robe(0.0, k=0.0, swish=5 * body, flare=6 * max(body, 0), trail=-5 * body),
        {"tl_a": {"roll": 0.6 * lash}, "tl_b": {"roll": 1.2 * lash}, "tl_c": {"roll": 0.4 * lash},
         "tr_a": {"roll": -0.2 * lash}, "tr_b": {"roll": -0.4 * lash}})
    return _settle(pose, staff=st, staff_keep=0.9, sl=8 * body, sr=4 * body, fwd_keep=0.5)


# ------------------------------------------------------------------ cast: call the tide (impact 0.58)
def cast(t, cfg):
    # rise up on the tentacles (they press down), staff hoisted straight up high, the sigil hand drawn
    # back; then slam the staff down into the ground and thrust the sigil palm out at the target
    # (release 0.58): robe and tentacles burst outward like a wave; hold, settle back.
    rise = seg(t, [(0.0, 0.0), (0.42, 0.12), (0.52, 0.14), (0.58, -0.04), (0.78, -0.03), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.42, -96.0), (0.52, -102.0), (0.58, 4.0), (0.8, 2.0), (1.0, 0.0)])
    fa_l = seg(t, [(0.0, 0.0), (0.42, -36.0), (0.52, -40.0), (0.58, 6.0), (0.8, 4.0), (1.0, 0.0)])
    st = seg(t, [(0.0, 0.0), (0.42, -4.0), (0.52, -5.0), (0.58, 3.0), (0.66, -2.0), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.42, 18.0), (0.52, 22.0), (0.58, -10.0), (0.8, -8.0), (1.0, 0.0)])
    fa_r = seg(t, [(0.0, 0.0), (0.42, 24.0), (0.52, 28.0), (0.58, -36.0), (0.8, -30.0), (1.0, 0.0)])
    ff_r = seg(t, [(0.0, 0.0), (0.42, -14.0), (0.52, -16.0), (0.58, 42.0), (0.8, 36.0), (1.0, 0.0)])
    hd_r = seg(t, [(0.0, 0.0), (0.42, 14.0), (0.58, -20.0), (0.8, -16.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.46, -8.0), (0.58, 14.0), (0.8, 11.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.42, 4.0), (0.52, 3.0), (0.6, 22.0), (0.8, 14.0), (1.0, 0.0)])
    spread = seg(t, [(0.0, 0.0), (0.42, 12.0), (0.52, 14.0), (0.6, -16.0), (0.68, -20.0), (0.84, -6.0), (1.0, 0.0)])
    lash = seg(t, [(0.0, 0.0), (0.42, 6.0), (0.52, 8.0), (0.6, -18.0), (0.72, 10.0), (0.86, -4.0), (1.0, 0.0)])
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5, "twist": 8 * max(lean, 0) / 14.0},
        "head": {"fwd": -lean * 0.5 - 5 * ease(t / 0.42) * (1 - ease((t - 0.56) / 0.3))},
        "upperarm_l": {"roll": ua_l, "fwd": 0.4 * max(lean, 0)},
        "forearm_l": {"roll": fa_l},
        "upperarm_r": {"roll": ua_r, "fwd": ff_r * 0.4},
        "forearm_r": {"roll": fa_r, "fwd": ff_r},
        "hand_r": {"roll": hd_r, "fwd": ff_r * 0.3},
    }, _robe(p * 2, k=0.8 * (1 - abs(2 * t - 1)), flare=flare, trail=-0.6 * lean),
        _tent(p * 2, k=1.0, spread=spread, lash=lash))
    sw = seg(t, [(0.0, 0.0), (0.42, 8.0), (0.6, -16.0), (0.74, 8.0), (0.9, -3.0), (1.0, 0.0)])
    return _settle(pose, staff=st, staff_keep=1.0, sl=sw, sr=-sw)


LAYERS = [
  # staff: orb head + shaft corridor; the gripping hand (66..94, 127..156) is cut out and belongs to arm_l
  {"name": "staff", "poly": [(26,0),(112,0),(112,36),(104,66),(98,96),(93,127),(62,127),(62,156),(94,156),(96,200),
                             (98,224),(100,260),(101,300),(102,340),(103,396),(85,396),(86,340),(87,300),(85,260),
                             (81,224),(77,200),(73,165),(58,158),(26,140)],
   "extend": [(74,130),(88,130),(90,155),(76,155)],          # shaft continues inside the fist
   "z": 0.11, "thick": 0.05, "bones": ["staff"]},
  {"name": "arm_l", "poly": [(62,127),(93,127),(100,100),(124,94),(128,118),(114,140),(106,160),(103,200),(102,250),
                             (80,254),(60,244),(56,200),(58,158),(62,156)],
   "z": 0.12, "thick": 0.06, "bones": ["upperarm_l", "forearm_l", "hand_l", "sleeve_l"], "inpaint": True,
   "wscale": {"hand_l": 4.0}},
  {"name": "arm_r", "poly": [(194,96),(202,60),(236,60),(236,112),(242,165),(248,232),(214,232),(204,200),(198,160),(192,124)],
   "z": 0.08, "thick": 0.06, "bones": ["upperarm_r", "forearm_r", "hand_r", "sleeve_r"], "inpaint": True},
  {"name": "head", "poly": [(126,22),(190,20),(196,60),(192,92),(182,112),(174,130),(144,130),(134,112),(126,92),(120,60)],
   "z": 0.09, "thick": 0.08, "bones": ["head"], "inpaint": True},
  {"name": "tent_l", "poly": [(0,290),(100,290),(102,396),(0,396)],
   # tentacles continue behind the staff shaft and under the robe (two bands, C-shaped)
   "extend": [(86,309),(98,307),(112,312),(112,376),(100,381),(90,380),(85,372),(84,345),(87,330)],
   "z": -0.05, "thick": 0.05, "bones": ["tl_a", "tl_b", "tl_c"], "wpow": 4.0},
  {"name": "tent_r", "poly": [(208,276),(304,276),(304,396),(198,396),(200,362),(212,342),(211,300)],
   "extend": [(194,320),(211,320),(211,360),(194,360)],
   "z": -0.05, "thick": 0.05, "bones": ["tr_a", "tr_b", "tr_c"], "wpow": 4.0},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3}},
]

CFG = {
 "id": "dagon", "sprite": "sprite_dagon.png", "sprite_path": _sprite([L["poly"] for L in LAYERS]), "height_px": 396,
 "face": 0,
 "layers": LAYERS,
 "body_poly": [(112,90),(200,90),(206,180),(214,300),(100,300),(104,180)],
 "bones": {
  "hips": ((155,232),(155,195),None),
  "spine": ((155,195),(155,150),"hips"),
  "chest": ((155,150),(156,100),"spine"),
  "head": ((157,100),(156,28),"chest"),
  "upperarm_l": ((118,104),(100,132),"chest"),
  "forearm_l": ((100,132),(84,140),"upperarm_l"),
  "hand_l": ((84,140),(78,146),"forearm_l"),
  "staff": ((80,141),(95,388),"hand_l"),
  "sleeve_l": ((96,150),(78,240),"forearm_l"),
  "upperarm_r": ((190,108),(213,162),"chest"),
  "forearm_r": ((213,162),(220,120),"upperarm_r"),
  "hand_r": ((220,120),(219,78),"forearm_r"),
  "sleeve_r": ((212,168),(230,226),"upperarm_r"),
  "skirt_l": ((135,232),(120,310),"hips"),
  "hem_l": ((120,310),(108,388),"skirt_l"),
  "skirt_c": ((155,232),(155,310),"hips"),
  "hem_c": ((155,310),(156,392),"skirt_c"),
  "skirt_r": ((176,232),(194,310),"hips"),
  "hem_r": ((194,310),(208,384),"skirt_r"),
  "tl_a": ((100,332),(62,330),"hem_l"),
  "tl_b": ((62,330),(38,352),"tl_a"),
  "tl_c": ((100,372),(56,374),"hem_l"),
  "tr_a": ((205,318),(240,318),"hem_r"),
  "tr_b": ((240,318),(270,346),"tr_a"),
  "tr_c": ((205,374),(246,380),"hem_r"),
 },
 "style": "deep-sea priest, staff + raised sigil hand, tentacle hem; wading walk",
 # frame grown for the hoisted staff and the tentacle burst; res keeps bram's pixels per world unit
 "view": {"frame_w": 4.2, "frame_h": 4.2, "cx": -0.15, "cz": 1.6, "yaw": 15.0, "pitch": 14.0, "res": 374},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.46},
  "cast": {"fn": cast, "frames": 22, "impact": 0.58},
 },
}
