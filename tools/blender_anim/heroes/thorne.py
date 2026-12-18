# 索恩 (thorne): tank / lamp-keeper, silent monk. Front-facing art, heavy robe, chains wound round the
# screen-left arm and a censer on a chain hanging from that fist; the screen-right arm hangs empty.
# Attack: whips the censer across in a wide arc. Cast: raises the censer, whirls it once overhead and
# brings it down on the ground in front (唤钟牵引 / 无声圣钟), the free hand raised for silence.
import os, tempfile
import numpy as np
import cv2
from PIL import Image
from anims import seg, merge, idle_base, legs_depth, crouch, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_thorne.png")
_CLEAN = os.path.join(tempfile.gettempdir(), "thorne_sprite_clean.png")


def _clean_sprite():
    """fade out the pale ground mist round the feet so it does not ride on the stepping legs
    (the dark wrapped foot and the robe hem stay; the censer's smoke above y 345 is kept)"""
    if os.path.exists(_CLEAN) and os.path.getmtime(_CLEAN) >= os.path.getmtime(_SRC):
        return _CLEAN
    im = np.array(Image.open(_SRC).convert("RGBA")).astype(np.float32)
    H = im.shape[0]
    lum = im[..., :3].mean(-1)
    ys = np.arange(H)[:, None]
    ramp = np.clip((ys - 342) / 10.0, 0, 1)
    keep = np.clip((118.0 - lum) / 30.0, 0, 1)
    keep *= np.clip((im[..., 3] - 50.0) / 60.0, 0, 1)
    im[..., 3] *= 1 - ramp * (1 - keep)
    # pale incense smoke between the censer and the robe: it would stay behind as a stripe when the
    # censer swings away, so fade it (the dark robe edge is kept)
    xs = np.arange(im.shape[1])[None, :]
    zone = ((xs >= 84) & (xs <= 112) & (ys >= 190) & (ys <= 356)).astype(np.float32)
    zone = cv2.GaussianBlur(zone, (0, 0), 3.0)
    k2 = np.clip((105.0 - lum) / 30.0, 0, 1)
    im[..., 3] *= 1 - zone * (1 - k2)
    Image.fromarray(im.clip(0, 255).astype(np.uint8)).save(_CLEAN)
    return _CLEAN


def _hang(arm_roll, lag=0.0):
    """censer keeps hanging straight down from the fist, plus a pendulum lag"""
    return -arm_roll + lag


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.2), {
        "upperarm_l": {"roll": -1.0 * S(p + 0.5), "fwd": 1.0 * S(p)},
        "forearm_l": {"fwd": 1.5 * S(p + 1.0)},
        "censer": {"roll": 3.5 * S(p + 1.6), "fwd": 2.5 * S(p + 0.4)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.5)},
        "forearm_r": {"fwd": 2.0 * S(p + 1.0)},
    })


def walk(t, cfg):
    # slow, heavy tread: deep bob and a side-to-side lurch; the censer swings on its chain behind the stride
    p = t * PI2
    al = -3.0 - 3.0 * S(p)
    return merge(legs_depth(p, amp=30, knee=48, bob=0.06), {
        "hips": {"roll": 2.5 * S(p), "loc": (0.018 * S(p), 0, 0)},
        "thigh_l": {"roll": -3 * S(p)}, "thigh_r": {"roll": -3 * S(p)},
        "spine": {"fwd": 3.0, "roll": -1.5 * S(p)},
        "chest": {"twist": -4 * S(p)},
        "head": {"roll": 1.5 * S(p + 0.4)},
        "upperarm_l": {"fwd": -12 * S(p), "roll": al},
        "forearm_l": {"fwd": 8 - 5 * S(p)},
        "censer": {"roll": _hang(al, 9 * S(p - 1.2)), "fwd": -16 * S(p - 0.9)},
        "upperarm_r": {"fwd": 16 * S(p), "roll": 3},
        "forearm_r": {"fwd": 10 + 8 * S(p)},
    })


def attack(t, cfg):
    # 0..0.40 censer swung back and up to the left, 0.40..0.52 whipped across the front to the right, then
    # it swings back past the legs and settles (pendulum overshoot)
    arm = seg(t, [(0.0, 0.0), (0.38, -55.0), (0.52, 38.0), (0.72, 20.0), (1.0, 0.0)])
    armf = seg(t, [(0.0, 0.0), (0.38, -18.0), (0.52, 30.0), (0.72, 18.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.38, 25.0), (0.52, 5.0), (1.0, 0.0)])
    cen = seg(t, [(0.0, 0.0), (0.2, -25.0), (0.38, -85.0), (0.52, 70.0), (0.64, 40.0),
                  (0.78, -32.0), (0.9, 8.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.52, 1.0), (0.75, 0.6), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.2), (0.52, 0.7), (0.75, 0.5), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "upperarm_l": {"roll": arm, "fwd": armf},
        "forearm_l": {"fwd": fore},
        "censer": {"roll": cen, "fwd": seg(t, [(0, 0), (0.38, -10.0), (0.52, 22.0), (0.75, 6.0), (1, 0)])},
        "spine": {"roll": -6 * body, "fwd": 6 * max(body, 0)},
        "chest": {"twist": -14 * body, "roll": -4 * body},
        "head": {"roll": 3 * body, "fwd": -4 * max(body, 0)},
        "upperarm_r": {"roll": 10 * max(-body, 0) + 18 * max(body, 0), "fwd": -10 * body},
        "forearm_r": {"fwd": 14 * abs(body)},
    })


def cast(t, cfg):
    # 0..0.30 lift the censer high; 0.30..0.52 it whirls once round the fist overhead;
    # 0.52..0.60 brought down hard on the ground in front (impact), deep crouch; then rise and let it hang
    arm = seg(t, [(0.0, 0.0), (0.30, -150.0), (0.52, -160.0), (0.60, -40.0), (0.82, -36.0), (1.0, 0.0)])
    armf = seg(t, [(0.0, 0.0), (0.30, -8.0), (0.52, -12.0), (0.60, 42.0), (0.82, 36.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.30, 12.0), (0.52, 8.0), (0.60, 0.0), (1.0, 0.0)])
    # censer angle relative to the arm: hangs while lifted, one full turn (-360) overhead, then in line
    # with the arm as it strikes (rel 0 = pointing along the arm), back to hanging at the end
    # world angle = arm + whirl keeps turning the same way: 0 (hanging) -> -360 overhead -> -395 low out
    # to the left at the strike -> -360 hanging again
    whirl = seg(t, [(0.0, 0.0), (0.30, 150.0), (0.34, 150.0), (0.52, -200.0), (0.60, -355.0),
                    (0.82, -355.0), (1.0, -360.0)])
    cen_fwd = seg(t, [(0.0, 0.0), (0.52, 0.0), (0.60, 20.0), (0.82, 16.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.30, 0.04), (0.50, 0.05), (0.56, 0.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.30, 0.0), (0.52, 0.05), (0.60, 1.0), (0.82, 0.85), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.30, -6.0), (0.52, -8.0), (0.60, 20.0), (0.82, 16.0), (1.0, 0.0)])
    hand_up = seg(t, [(0.0, 0.0), (0.30, 70.0), (0.52, 85.0), (0.60, 60.0), (0.82, 55.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": arm, "fwd": armf},
        "forearm_l": {"fwd": fore},
        "censer": {"roll": whirl, "fwd": cen_fwd},
        "upperarm_r": {"roll": hand_up, "fwd": -hand_up * 0.25},
        "forearm_r": {"roll": hand_up * 0.6},
        "spine": {"fwd": lean, "roll": seg(t, [(0, 0), (0.3, -4.0), (0.52, -5.0), (0.6, 6.0), (0.82, 5.0), (1, 0)])},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": -lean * 0.4},
    })


CFG = {
 "id": "thorne", "sprite": "sprite_thorne.png", "sprite_path": _clean_sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "censer", "poly": [(54,198),(88,198),(90,240),(93,262),(93,300),(88,330),(84,352),(10,352),(8,270),(40,238)],
   "z": 0.16, "thick": 0.06, "bones": ["censer"]},
  {"name": "arm_l", "poly": [(88,68),(126,74),(124,108),(115,128),(112,198),(54,198),(48,150),(26,140),(28,126),
                             (54,128),(62,100)],
   "z": 0.10, "thick": 0.07, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(198,84),(222,90),(242,128),(254,168),(256,240),(210,240),(206,190),(207,150),(200,126)],
   "z": 0.05, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(136,0),(182,0),(182,40),(172,52),(156,57),(138,48)],
   "z": 0.07, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.13,
   "bones": ["spine", "chest", "thigh_l", "thigh_r", "shin_l", "shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.4, "thigh_r": 1.5, "shin_l": 1.0, "shin_r": 1.2}},
  {"name": "leg_l", "poly": [(98,322),(138,322),(140,396),(92,396)],
   "extend": [(102,272),(138,272),(138,330),(102,330)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
 ],
 "body_poly": [(140,38),(182,38),(206,66),(214,110),(216,160),(220,210),(226,240),(234,300),(150,330),(104,330),
               (104,250),(112,200),(112,130),(120,100),(112,70)],
 "bones": {
  "hips": ((165,250),(165,210),None),
  "spine": ((165,210),(163,150),"hips"),
  "chest": ((163,150),(160,62),"spine"),
  "head": ((158,54),(158,4),"chest"),
  "upperarm_l": ((102,82),(86,128),"chest"),
  "forearm_l": ((86,128),(86,160),"upperarm_l"),
  "hand_l": ((86,160),(84,180),"forearm_l"),
  "censer": ((84,180),(56,334),"hand_l"),
  "upperarm_r": ((208,86),(224,150),"chest"),
  "forearm_r": ((224,150),(230,200),"upperarm_r"),
  "hand_r": ((230,200),(232,228),"forearm_r"),
  "thigh_l": ((140,262),(122,330),"hips"),
  "shin_l": ((122,330),(118,365),"thigh_l"),
  "foot_l": ((118,365),(112,388),"shin_l"),
  "thigh_r": ((188,262),(196,330),"hips"),
  "shin_r": ((196,330),(200,372),"thigh_r"),
  "foot_r": ((200,372),(208,388),"shin_r"),
 },
 "style": "thorne_tank",
 "view": {"frame_w": 3.6, "frame_h": 3.6, "cx": 0.0, "cz": 1.42, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.52},
  "cast": {"fn": cast, "frames": 22, "impact": 0.60},
 },
}
