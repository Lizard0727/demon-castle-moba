# 伊莎贝拉·停摆: clockwork control mage. Clock-face head, long pale hair blowing to image left,
# hourglass staff in her left hand (image right), free right hand (image left) hanging, long ragged
# dress with only the boot tips showing. Front-facing art.
# Walk = glide: the dress hides the legs, so the body sways with a small double bob while the boot
# tips peek out in short alternating steps, the staff swings like a walking cane, hem and hair trail.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)

HID = "isabeau"
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_isabeau.png")
_DIR = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), HID, "src")

# ------------------------------------------------------------------ layer outlines (image px)
P_ARM_R = [(189,124),(204,127),(214,128),(222,127),(234,130),(237,141),(233,154),(220,155),(206,157),(193,157),(187,142)]
P_STAFF = [(204,0),(272,0),(272,112),(252,116),(246,160),(240,160),(236,176),(240,186),(258,184),(262,204),(240,206),
           (232,212),(215,250),(208,298),(203,338),(199,372),(197,386),(186,386),(189,374),(191,340),(196,298),(206,250),
           (214,212),(206,206),(204,186),(216,176),(220,160),(216,130),(212,112),(204,100)]
P_ARM_L = [(128,70),(146,70),(151,88),(143,100),(141,145),(135,165),(131,185),(129,200),(128,220),(102,220),
           (103,182),(110,150),(116,112),(121,90)]
P_HEAD = [(136,14),(150,0),(168,0),(184,18),(184,58),(172,64),(150,64),(137,58)]
P_HAIR = [(0,0),(136,0),(136,14),(137,58),(128,70),(121,90),(116,112),(110,150),(103,182),(102,240),(0,240)]
P_BOOT_L = [(124,349),(149,347),(150,396),(120,396)]
P_BOOT_R = [(151,338),(173,336),(178,360),(194,372),(194,392),(151,392)]
POLYS = [P_ARM_R, P_STAFF, P_ARM_L, P_HEAD, P_HAIR, P_BOOT_L, P_BOOT_R, None]


def _sprite():
    """1) alpha a' = 1 - sqrt(1 - a): each layer has a front and a back surface, so soft hair edges
    would render too opaque; 2) bridge the tiny sand / hair specks so prep does not drop them."""
    dst = os.path.join(_DIR, "sprite_isabeau_src.png")
    key = repr(POLYS)
    stamp = dst + ".key"
    old = open(stamp).read() if os.path.exists(stamp) else None
    if os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(_SRC) and old == key:
        return dst
    os.makedirs(_DIR, exist_ok=True)
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    tmp = os.path.join(_DIR, "sprite_isabeau_alpha.png")
    _Image.fromarray(im.astype(_np.uint8)).save(tmp)
    _br.bridge(tmp, dst, POLYS)
    with open(stamp, "w") as fh:
        fh.write(key)
    return dst


# ------------------------------------------------------------------ helpers
STAFF_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _staff(pose, tilt=0.0, fwd=None):
    """keep the staff upright in the screen plane (cancel parents' roll) plus a chosen tilt"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in STAFF_CHAIN)
    d = {"roll": -tot + tilt}
    if fwd is not None:
        d["fwd"] = fwd
    return merge(pose, {"staff": d})


def _plant(pose):
    """boots stay on the ground when the hips move: cancel the hips' vertical offset on the thighs"""
    z = pose.get("hips", {}).get("loc", (0, 0, 0))
    out = merge(pose, {})
    for b in ("thigh_l", "thigh_r"):
        out = merge(out, {b: {"loc": (-z[0], 0, -z[2])}})
    return out


def _dress(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    """ripple down the dress (skirt leads, hem lags); swish = sideways sway deg, flare = side hems open,
    trail = hem tips away from the camera"""
    return {
        "skirt_l": {"roll": k * 2.0 * S(p - 0.4) + 0.4 * swish - 0.4 * flare, "fwd": -0.4 * trail},
        "skirt_c": {"roll": k * 1.6 * S(p - 0.6) + 0.4 * swish, "fwd": -0.5 * trail},
        "skirt_r": {"roll": k * 1.6 * S(p - 0.8) + 0.4 * swish + 0.3 * flare, "fwd": -0.4 * trail},
        "hem_l": {"roll": k * 4.5 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 2.5 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.0 * S(p - 1.7) + 0.7 * swish, "fwd": -1.0 * trail + k * 2.5 * S(p - 1.3)},
        "hem_r": {"roll": k * 3.0 * S(p - 2.0) + 0.6 * swish + 0.6 * flare, "fwd": -0.8 * trail + k * 2 * S(p - 1.6)},
    }


def _hair(p, k=1.0, blow=0.0):
    """hair streams to image left; blow > 0 lifts it (CW roll = up for a left-pointing strand)"""
    return {
        "hair_a": {"roll": k * 2.0 * S(p - 0.5) - 0.5 * blow},
        "hair_b": {"roll": k * 4.0 * S(p - 1.3) - blow, "fwd": k * 2 * S(p - 0.9)},
    }


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    # clockwork tick: the head ticks a hair to each side twice per loop (soft square wave)
    tick = math.tanh(3.0 * S(2 * p)) / math.tanh(3.0)
    pose = merge({
        "hips": {"loc": (0, 0, -0.008 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.3 * S(p + 0.4), "roll": 0.7 * S(p)},
        "head": {"fwd": -1.0 * S(p + 0.9), "roll": 1.6 * tick},
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"roll": 1.5 * S(p + 1.0)},
        "hand_l": {"roll": 4 * S(p + 1.6)},
        "forearm_r": {"roll": 1.0 * S(p + 0.8)},
    }, _dress(p, k=0.6), _hair(p, k=1.0, blow=1.5 + 1.5 * S(p - 0.3)))
    return _plant(_staff(pose, tilt=0.8 * S(p + 1.2)))


def walk(t, cfg):
    # glide: two hidden steps per loop. The boot tips peek out in turn (short lift and slide),
    # the hips sway, the staff swings like a walking cane, the dress swishes against the sway.
    p = t * PI2
    sway = S(p)
    bob = 0.022 * (0.5 - 0.5 * C(2 * p)) - 0.011
    lift_l = max(0.0, S(p)) ** 1.5
    lift_r = max(0.0, -S(p)) ** 1.5
    pose = merge({
        "hips": {"loc": (0.022 * sway, 0, bob), "roll": 2.4 * sway, "twist": 5 * sway},
        "spine": {"fwd": 5, "roll": -1.4 * sway},
        "chest": {"twist": -5 * sway, "roll": -1.0 * sway},
        "head": {"twist": 3 * sway, "roll": 1.0 * sway, "fwd": -2 + 1.5 * C(2 * p)},
        "upperarm_l": {"roll": 2.5 * S(p - 0.6), "fwd": -10 * sway},
        "forearm_l": {"fwd": 6 - 5 * sway, "roll": 2 * S(p - 1.0)},
        "hand_l": {"roll": -6 * S(p - 1.3)},
        "forearm_r": {"roll": 4 * S(p + 0.3)},
        # boots: lift and step toward the camera in turn (the dress hides the rest of the leg)
        "thigh_l": {"fwd": -3 * lift_l + 2 * lift_r},
        "shin_l": {"fwd": -6 * lift_l},
        "foot_l": {"fwd": 12 * lift_l, "loc": (0, 0, 0.06 * lift_l)},
        "thigh_r": {"fwd": -3 * lift_r + 2 * lift_l},
        "shin_r": {"fwd": -6 * lift_r},
        "foot_r": {"fwd": 12 * lift_r, "loc": (0, 0, 0.06 * lift_r)},
    }, _dress(p, k=1.5, swish=-8 * S(p - 0.9), trail=7 + 3 * C(2 * p)),
        {"hem_c": {"roll": 2.5 * S(2 * p - 1.0)}, "hem_l": {"roll": 3 * S(2 * p - 1.4)},
         "hem_r": {"roll": 2 * S(2 * p - 0.6)}},
        _hair(p * 2, k=1.2, blow=6 + 2 * S(2 * p)))
    # the staff swings with the steps: tip planted forward, then dragged back
    return _plant(_staff(pose, tilt=-4 * S(p + 0.4), fwd=6 * S(p + 0.2)))


def attack(t, cfg):
    # 秒针: draw the hourglass back, then jab it out to the side (image right) so the sand shot
    # leaves the glass (impact 0.42); the free hand flicks out for balance; recover.
    tilt = seg(t, [(0.0, 0.0), (0.28, 16.0), (0.42, -34.0), (0.6, -27.0), (1.0, 0.0)])
    sfwd = seg(t, [(0.0, 0.0), (0.28, -8.0), (0.42, 22.0), (0.6, 18.0), (1.0, 0.0)])
    fr = seg(t, [(0.0, 0.0), (0.28, 26.0), (0.42, -18.0), (0.6, -14.0), (1.0, 0.0)])
    ffw = seg(t, [(0.0, 0.0), (0.28, -6.0), (0.42, 20.0), (0.6, 16.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.28, -1.0), (0.42, 1.0), (0.65, 0.7), (1.0, 0.0)])
    ual = seg(t, [(0.0, 0.0), (0.28, 6.0), (0.42, -22.0), (0.6, -18.0), (1.0, 0.0)])
    pose = merge({
        "hips": {"loc": (0.02 * body, 0, 0)},
        "spine": {"roll": -4 * body, "fwd": 4 * max(body, 0)},
        "chest": {"twist": -12 * body, "roll": -3 * body},
        "head": {"roll": 4 * body, "fwd": -3 * max(body, 0)},
        "upperarm_r": {"roll": 6 * body},
        "forearm_r": {"roll": fr, "fwd": ffw},
        "upperarm_l": {"roll": ual, "fwd": 6 * max(body, 0)},
        "forearm_l": {"roll": 0.6 * ual},
        "hand_l": {"roll": seg(t, [(0.0, 0.0), (0.28, 10.0), (0.42, -24.0), (0.62, -16.0), (1.0, 0.0)])},
    }, _dress(0.0, k=0.0, swish=-7 * body, flare=4 * max(body, 0), trail=-4 * body),
        _hair(0.0, k=0.0, blow=2 + 7 * max(body, 0) - 3 * max(-body, 0)))
    return _plant(_staff(pose, tilt=tilt, fwd=sfwd))


def cast(t, cfg):
    # 凝滞时刻: lift the hourglass staff high, free hand raised palm up, she rises a little; then
    # she drives the staff butt into the ground (release 0.6): a dip, the dress and hair burst out
    # with the time ripple; everything settles back.
    rise = seg(t, [(0.0, 0.0), (0.45, 0.07), (0.54, 0.08), (0.6, -0.03), (0.78, -0.02), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.45, 24.0), (0.54, 26.0), (0.6, -6.0), (0.8, -4.0), (1.0, 0.0)])
    fa_r = seg(t, [(0.0, 0.0), (0.45, 62.0), (0.54, 66.0), (0.6, -14.0), (0.8, -10.0), (1.0, 0.0)])
    ff_r = seg(t, [(0.0, 0.0), (0.45, -6.0), (0.6, 14.0), (0.8, 10.0), (1.0, 0.0)])
    stilt = seg(t, [(0.0, 0.0), (0.45, 6.0), (0.54, 4.0), (0.6, 0.0), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.45, -118.0), (0.54, -126.0), (0.6, -46.0), (0.8, -38.0), (1.0, 0.0)])
    fa_l = seg(t, [(0.0, 0.0), (0.45, -24.0), (0.54, -28.0), (0.6, 8.0), (0.8, 6.0), (1.0, 0.0)])
    hd_l = seg(t, [(0.0, 0.0), (0.45, -20.0), (0.6, 18.0), (0.8, 12.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -6.0), (0.6, 10.0), (0.8, 8.0), (1.0, 0.0)])
    back = seg(t, [(0.0, 0.0), (0.45, -10.0), (0.54, -12.0), (0.6, 6.0), (0.8, 4.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.45, 4.0), (0.56, 2.0), (0.64, 22.0), (0.8, 13.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.45, 6.0), (0.62, -10.0), (0.8, -6.0), (1.0, 0.0)])
    blow = seg(t, [(0.0, 2.0), (0.45, 5.0), (0.62, 20.0), (0.8, 12.0), (1.0, 2.0)])
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5 + back * 0.3},
        "head": {"fwd": back - lean * 0.3},
        "upperarm_r": {"roll": ua_r, "fwd": ff_r * 0.4},
        "forearm_r": {"roll": fa_r, "fwd": ff_r},
        "upperarm_l": {"roll": ua_l, "fwd": seg(t, [(0, 0), (0.5, -6.0), (0.62, 14.0), (1, 0)])},
        "forearm_l": {"roll": fa_l},
        "hand_l": {"roll": hd_l},
    }, _dress(p * 2, k=0.7 * (1 - abs(2 * t - 1)), flare=flare, trail=trail),
        _hair(p * 2, k=0.8, blow=blow))
    return _plant(_staff(pose, tilt=stilt))


CFG = {
 "id": HID, "sprite": "sprite_isabeau.png", "sprite_path": _sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "arm_r", "poly": P_ARM_R, "z": 0.13, "thick": 0.04, "bones": ["forearm_r", "hand_r"], "inpaint": True},
  {"name": "staff", "poly": P_STAFF, "extend": [(222,124),(233,124),(233,160),(222,160)], "z": 0.11, "thick": 0.04, "bones": ["staff"], "inpaint": True},
  {"name": "arm_l", "poly": P_ARM_L, "z": 0.05, "thick": 0.06, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "head", "poly": P_HEAD, "z": 0.09, "thick": 0.07, "bones": ["head"], "inpaint": True},
  {"name": "hair", "poly": P_HAIR, "z": 0.07, "thick": 0.03, "bones": ["head", "hair_a", "hair_b"],
   "wscale": {"head": 0.5}},
  {"name": "boot_l", "poly": P_BOOT_L, "extend": [(131,326),(145,326),(145,352),(131,352)],
   "z": -0.04, "thick": 0.04, "bones": ["shin_l", "foot_l"]},
  {"name": "boot_r", "poly": P_BOOT_R, "extend": [(157,318),(170,318),(170,342),(157,342)],
   "z": -0.05, "thick": 0.04, "bones": ["shin_r", "foot_r"]},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "upperarm_r", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "upperarm_r": 0.7}},
 ],
 "body_poly": [(142,58),(180,58),(196,84),(200,140),(204,250),(201,300),(198,335),(190,346),(80,350),(100,262),
               (118,220),(126,190),(134,160),(140,140),(140,100)],
 "bones": {
  "hips": ((160,180),(160,145),None),
  "spine": ((160,145),(160,110),"hips"),
  "chest": ((160,110),(160,66),"spine"),
  "head": ((158,64),(158,10),"chest"),
  "hair_a": ((140,38),(112,110),"head"),
  "hair_b": ((112,110),(70,190),"hair_a"),
  "upperarm_l": ((136,84),(120,145),"chest"),
  "forearm_l": ((120,145),(112,190),"upperarm_l"),
  "hand_l": ((112,190),(112,214),"forearm_l"),
  "upperarm_r": ((186,84),(194,132),"chest"),
  "forearm_r": ((194,132),(220,140),"upperarm_r"),
  "hand_r": ((220,140),(232,143),"forearm_r"),
  "staff": ((227,142),(194,372),"hand_r"),
  "skirt_l": ((145,180),(115,270),"hips"),
  "hem_l": ((115,270),(76,362),"skirt_l"),
  "skirt_c": ((160,180),(155,275),"hips"),
  "hem_c": ((155,275),(150,366),"skirt_c"),
  "skirt_r": ((178,180),(192,270),"hips"),
  "hem_r": ((192,270),(198,342),"skirt_r"),
  "thigh_l": ((150,190),(138,282),"hips"),
  "shin_l": ((138,282),(137,352),"thigh_l"),
  "foot_l": ((137,352),(136,393),"shin_l"),
  "thigh_r": ((170,190),(165,282),"hips"),
  "shin_r": ((165,282),(162,346),"thigh_r"),
  "foot_r": ((162,346),(186,380),"shin_r"),
 },
 "style": "glide clockwork mage (hourglass staff)",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": 0.0, "cz": 1.45, "yaw": 12.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.42},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
