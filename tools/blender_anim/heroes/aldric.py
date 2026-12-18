# 阿尔德里克 (aldric): tank / initiator. Front-facing art, heavy armour and long torn coat.
# Spiked club in the screen-left hand, the last lantern hanging from the screen-right hand.
# Attack: overhead club smash. Cast: lifts the lantern high overhead and flares it (光幕守护 / 点亮领域).
import os, tempfile
import numpy as np
from PIL import Image
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_aldric.png")
_CLEAN = os.path.join(tempfile.gettempdir(), "aldric_sprite_clean.png")


def _clean_sprite():
    """the painting has a soft ground mist under the left boot; fade it out so it does not ride on the foot"""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = np.array(Image.open(_SRC).convert("RGBA")).astype(np.float32)
    H = im.shape[0]
    lum = im[..., :3].mean(-1)
    ys = np.arange(H)[:, None]
    ramp = np.clip((ys - 352) / 8.0, 0, 1)                 # only below the boots' ankles
    keep = np.clip((100.0 - lum) / 24.0, 0, 1)              # dark boot stays, grey mist goes
    keep *= np.clip((im[..., 3] - 60.0) / 60.0, 0, 1)       # thin haze around the sole goes too
    im[..., 3] *= 1 - ramp * (1 - keep)
    Image.fromarray(im.clip(0, 255).astype(np.uint8)).save(_CLEAN)
    return _CLEAN


# ------------------------------------------------------------------ actions
def _lantern_hang(arm_roll, lag=0.0):
    """lantern counter-rotates so it keeps hanging down from the fist, plus a pendulum lag"""
    return -arm_roll * 0.92 + lag


def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.3), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"fwd": 2.0 * S(p + 1.0)},
        "club": {"roll": 1.8 * S(p + 1.3)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.5)},
        "forearm_r": {"fwd": 2.0 * S(p + 1.0)},
        "lantern": {"roll": 3.0 * S(p + 1.9), "fwd": 2.0 * S(p + 0.7)},
    })


def walk(t, cfg):
    # heavy, grounded march: deep bob, short stride, the lantern swings like a pendulum behind the arm
    p = t * PI2
    ar = 4.0 + 4.0 * S(p)
    return merge(legs_depth(p, amp=28, knee=46, bob=0.055), {
        "hips": {"roll": 1.5 * S(p)},
        "spine": {"fwd": 3.0, "roll": -1.0 * S(p)},
        "chest": {"twist": -4 * S(p)},
        "upperarm_l": {"fwd": -18 * S(p), "roll": -4},
        "forearm_l": {"fwd": 10 - 8 * S(p)},
        "club": {"fwd": 7 * S(p - 0.8), "roll": 6 * S(p - 0.9) + 1},
        "upperarm_r": {"fwd": 18 * S(p), "roll": ar},
        "forearm_r": {"fwd": 10 + 8 * S(p)},
        "lantern": {"roll": _lantern_hang(ar, -9 * S(p - 1.1)), "fwd": -16 * S(p - 0.9)},
    })


def attack(t, cfg):
    # 0..0.40 club hauled up over the left shoulder, 0.40..0.50 smash down and across, then recover
    r_arm = seg(t, [(0.0, 0.0), (0.18, -60.0), (0.38, -165.0), (0.50, -322.0), (0.68, -328.0), (1.0, -360.0)])
    f_arm = seg(t, [(0.0, 0.0), (0.38, -22.0), (0.50, 38.0), (0.70, 30.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.38, 38.0), (0.50, 0.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.30, -12.0), (0.40, -28.0), (0.50, 18.0), (0.68, 12.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.50, 1.0), (0.75, 0.75), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.12), (0.50, 0.9), (0.75, 0.7), (1.0, 0.0)])
    # lantern arm braces out for balance, the lantern itself lags and swings
    ar = 14 * max(-body, 0) + 22 * max(body, 0)
    lag = seg(t, [(0.0, 0.0), (0.38, 10.0), (0.52, -22.0), (0.7, 12.0), (0.85, -5.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "upperarm_l": {"roll": r_arm, "fwd": f_arm},
        "forearm_l": {"fwd": fore},
        "club": {"roll": wep},
        "spine": {"roll": -7 * body, "fwd": 9 * max(body, 0)},
        "chest": {"twist": -15 * body, "roll": -5 * body},
        "head": {"roll": 4 * body, "fwd": -6 * max(body, 0)},
        "upperarm_r": {"roll": ar, "fwd": -12 * body},
        "forearm_r": {"fwd": 18 * abs(body)},
        "lantern": {"roll": _lantern_hang(ar + 7 * body, lag)},
    })


def cast(t, cfg):
    # lift the lantern straight up over the head (light flares at impact 0.55), club arm flung out, then lower
    up = seg(t, [(0.0, 0.0), (0.25, 35.0), (0.45, 128.0), (0.55, 146.0), (0.78, 142.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.25, 30.0), (0.45, 14.0), (0.55, 0.0), (0.78, 4.0), (1.0, 0.0)])
    swing = seg(t, [(0.0, 0.0), (0.4, 16.0), (0.55, -14.0), (0.68, 8.0), (0.85, -3.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.3, -0.04), (0.5, 0.05), (0.6, 0.06), (0.8, 0.03), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.3, 0.45), (0.5, 0.0), (0.8, 0.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.3, 6.0), (0.55, -10.0), (0.8, -8.0), (1.0, 0.0)])
    club = seg(t, [(0.0, 0.0), (0.3, 10.0), (0.55, -48.0), (0.8, -44.0), (1.0, 0.0)])
    clubf = seg(t, [(0.0, 0.0), (0.55, -14.0), (0.8, -12.0), (1.0, 0.0)])
    arm_total = up + fore * 0.3
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_r": {"roll": up, "fwd": seg(t, [(0, 0), (0.45, -8.0), (0.8, -8.0), (1, 0)])},
        "forearm_r": {"fwd": fore},
        "lantern": {"roll": _lantern_hang(arm_total, swing) - 6.0 * ease(min(t / 0.45, 1.0)) * (1 - ease((t - 0.8) / 0.2))},
        "upperarm_l": {"roll": club, "fwd": clubf},
        "forearm_l": {"fwd": seg(t, [(0, 0), (0.55, 14.0), (0.8, 12.0), (1, 0)])},
        "club": {"roll": seg(t, [(0, 0), (0.55, -14.0), (0.8, -12.0), (1, 0)])},
        "spine": {"fwd": lean, "roll": seg(t, [(0, 0), (0.55, 4.0), (0.8, 3.0), (1, 0)])},
        "chest": {"fwd": lean * 0.6, "roll": seg(t, [(0, 0), (0.55, 4.0), (0.8, 3.0), (1, 0)])},
        "head": {"fwd": seg(t, [(0, 0), (0.55, -12.0), (0.8, -10.0), (1, 0)]), "roll": seg(t, [(0, 0), (0.55, 6.0), (0.8, 5.0), (1, 0)])},
    })


CFG = {
 "id": "aldric", "sprite": "sprite_aldric.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "lantern", "poly": [(200,183),(232,183),(234,198),(238,214),(240,262),(234,272),(221,279),(220,293),(205,293),
                              (204,279),(196,272),(192,262),(192,214),(196,198)],
   "z": 0.16, "thick": 0.05, "bones": ["lantern"], "inpaint": True},
  {"name": "club", "poly": [(38,208),(72,208),(58,240),(51,270),(46,300),(40,340),(0,340),(0,290),(22,250)],
   "z": 0.14, "thick": 0.05, "bones": ["club"]},
  {"name": "arm_l", "poly": [(70,60),(100,68),(98,100),(88,140),(76,165),(71,200),(72,208),(38,208),(38,160),(54,130),(62,95)],
   "z": 0.10, "thick": 0.07, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(176,98),(226,96),(240,130),(242,160),(238,184),(194,184),(190,160),(186,132),(174,114)],
   "z": 0.06, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(104,2),(154,2),(154,40),(146,52),(130,60),(112,56),(104,40)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "thigh_l", "thigh_r", "shin_l", "shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.5, "thigh_r": 1.5, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(98,298),(142,298),(144,396),(66,396),(76,352),(98,342)],
   "extend": [(100,250),(142,250),(142,305),(100,305)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(166,322),(200,332),(214,322),(222,396),(160,396)],
   "extend": [(166,262),(212,262),(214,335),(166,335)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(100,44),(160,44),(200,58),(208,100),(196,130),(183,150),(188,196),(208,238),(216,256),(224,270),(234,284),
               (245,305),(55,305),(68,240),(78,200),(78,150),(82,100),(90,60)],
 "bones": {
  "hips": ((142,255),(142,215),None),
  "spine": ((142,215),(140,160),"hips"),
  "chest": ((140,160),(136,70),"spine"),
  "head": ((130,60),(128,6),"chest"),
  "upperarm_l": ((86,88),(66,148),"chest"),
  "forearm_l": ((66,148),(56,192),"upperarm_l"),
  "hand_l": ((56,192),(52,208),"forearm_l"),
  "club": ((52,205),(20,318),"hand_l"),
  "upperarm_r": ((190,96),(204,140),"chest"),
  "forearm_r": ((204,140),(212,175),"upperarm_r"),
  "hand_r": ((212,175),(212,192),"forearm_r"),
  "lantern": ((212,190),(212,292),"hand_r"),
  "thigh_l": ((122,258),(120,322),"hips"),
  "shin_l": ((120,322),(116,358),"thigh_l"),
  "foot_l": ((116,358),(100,380),"shin_l"),
  "thigh_r": ((164,258),(188,324),"hips"),
  "shin_r": ((188,324),(192,362),"thigh_r"),
  "foot_r": ((192,362),(206,380),"shin_r"),
 },
 "style": "aldric_tank",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": -0.1, "cz": 1.42, "yaw": 20.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.50},
  "cast": {"fn": cast, "frames": 20, "impact": 0.55},
 },
}
