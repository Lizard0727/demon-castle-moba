# 以斯拉·赤诫: apostate priest, lifesteal melee warrior. Front-facing art. Long tattered black cassock,
# crown-of-thorns halo, a blood-red cross mace in the screen-left hand, a rosary hanging from the
# screen-right hand. One boot shows in the robe's front opening, the other leg is hidden.
# Walk = solemn priest's march: the visible boot takes real steps, the hidden step shows as the
# robe panel on that side swinging forward; the cross drags low and lags, the rosary swings.
import math
import os
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, idle_base, crouch, ease, S, C, PI2
import importlib.util as _ilu

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = _ilu.spec_from_file_location("_ezra_bridge", os.path.join(_HERE, "_bridge.py"))
_br = _ilu.module_from_spec(_spec); _spec.loader.exec_module(_br)
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_ezra.png")
_OUT = os.environ.get("OUT", "/home/user/anim/out")


MIST_Y = 336   # below this the pale pixels are ground mist and stay as painted


def _defringe(im, y_max):
    """the painting was cut from a pale backdrop (about 215,225,245), leaving a 2-3 px pale-blue rim on
    every edge; when an arm or the mace moves over the dark robe that rim shows as a white outline.
    Un-matte the edge pixels above the mist: take the colour of the nearest solid pixel and lower alpha
    by the share of backdrop mixed into the pixel. The halo (pale light on purpose) is left alone."""
    import cv2
    rgb = im[..., :3]; a = im[..., 3]
    M = _np.array([215.0, 225.0, 245.0])
    lum = rgb.mean(-1)
    pale = (rgb.min(-1) > 140) & (rgb[..., 2] >= rgb[..., 0])
    solid = (a >= 230) & ~pale
    _, lab = cv2.distanceTransformWithLabels((~solid).astype(_np.uint8), cv2.DIST_L2, 5,
                                             labelType=cv2.DIST_LABEL_PIXEL)
    ys, xs = _np.where(solid)
    lut = _np.zeros((lab.max() + 1, 2), int)
    lut[lab[ys, xs]] = _np.stack([ys, xs], 1)
    H, W = a.shape
    yy, xx = _np.mgrid[0:H, 0:W]
    halo = (yy < 82) & (xx > 92) & (xx < 216)
    src = lut[lab]
    near = rgb[src[..., 0], src[..., 1]]
    ln = near.mean(-1)
    share = _np.clip((lum - ln) / _np.maximum(M.mean() - ln, 1.0), 0.0, 1.0)
    # full strength above the mist, fading out over 28 px so there is no visible line in the drips
    w = _np.clip((y_max + 14 - yy) / 28.0, 0.0, 1.0)
    fix = (a > 0) & ~solid & (w > 0) & ~halo & (share > 0.12)
    wf = w[fix][:, None]
    im[..., :3][fix] = near[fix] * wf + rgb[fix] * (1 - wf)
    im[..., 3][fix] = a[fix] * (1.0 - share[fix] * w[fix]) ** 1.6


def _sprite(polys):
    """alpha-compensated copy (a' = 1 - sqrt(1 - a): each layer has a front and a back surface, so the
    soft mist and the pale rim would render too opaque), then tiny detached bits (halo thorns, rosary
    beads, blood drips) bridged so prep's island filter keeps them."""
    d = os.path.join(_OUT, "ezra", "src")
    comp = os.path.join(d, "sprite_ezra_alpha.png")
    dst = os.path.join(d, "sprite_ezra_ready.png")
    key = "v5 unmatte " + repr(polys)
    stamp = dst + ".key"
    old = open(stamp).read() if os.path.exists(stamp) else None
    if os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(_SRC) and old == key:
        return dst
    os.makedirs(d, exist_ok=True)
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    _defringe(im, MIST_Y)
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    _Image.fromarray(im.astype(_np.uint8)).save(comp)
    _br.bridge(comp, dst, polys)
    with open(stamp, "w") as fh:
        fh.write(key)
    return dst


ROSARY_CHAIN = ["hips", "spine", "chest", "upperarm_r", "forearm_r", "hand_r"]


def _rot(axis, deg):
    x, y, z = axis
    c, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg)); k = 1 - c
    return _np.array([[c + x*x*k, x*y*k - z*s_, x*z*k + y*s_],
                      [y*x*k + z*s_, c + y*y*k, y*z*k - x*s_],
                      [z*x*k - y*s_, z*y*k + x*s_, c + z*z*k]])


def _world(p, up):
    """world-space rotation one bone's pose adds (the same composition build.set_pose uses)"""
    R = _np.eye(3)
    if p.get("fwd"):
        R = _rot((1, 0, 0) if up else (-1, 0, 0), p["fwd"]) @ R
    if p.get("roll"):
        R = _rot((0, -1, 0), p["roll"]) @ R
    if p.get("twist"):
        R = _rot((0, 0, 1), p["twist"]) @ R
    return R


def _hang(pose, swing=0.0, cfg=None):
    """keep the rosary hanging straight down: forward kinematics of its parent chain, then pick the
    rosary's own fwd and roll so its world direction is straight down (plus a screen swing)."""
    bones = CFG["bones"] if cfg is None else cfg["bones"]
    D = _np.eye(3)
    for b in ROSARY_CHAIN:
        hd, tl, _ = bones[b]
        D = D @ _world(pose.get(b, {}), tl[1] < hd[1])
    v = D.T @ _np.array([0.0, 0.0, -1.0])
    f = math.degrees(math.asin(max(-1.0, min(1.0, -v[1]))))
    r = math.degrees(math.atan2(v[0], -v[2]))
    out = dict(pose)
    out["rosary"] = {"fwd": f, "roll": r + swing}
    return out


def _robe(p, k=1.0, trail=0.0, flare=0.0):
    """slow ripple down the cassock (skirt bones lead, hem bones lag)"""
    return {
        "skirt_l": {"roll": k * 2.0 * S(p - 0.4) - 0.4 * flare, "fwd": -0.4 * trail},
        "skirt_c": {"roll": k * 1.5 * S(p - 0.6), "fwd": -0.5 * trail},
        "skirt_r": {"roll": k * 2.0 * S(p - 0.8) + 0.4 * flare, "fwd": -0.4 * trail},
        "hem_l": {"roll": k * 4.0 * S(p - 1.4) - flare, "fwd": -trail + k * 2 * S(p - 1.0)},
        "hem_c": {"roll": k * 3.0 * S(p - 1.6), "fwd": -1.1 * trail},
        "hem_r": {"roll": k * 4.0 * S(p - 2.0) + flare, "fwd": -trail + k * 2 * S(p - 1.6)},
    }


# ------------------------------------------------------------------ idle: slow breath, rosary sways
def idle(t, cfg):
    p = t * PI2
    pose = merge(idle_base(t, 1.2), _robe(p, k=0.6), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"fwd": 1.5 * S(p + 1.0)},
        "weapon": {"roll": 1.6 * S(p + 1.3)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.6)},
        "forearm_r": {"roll": 1.0 * S(p + 1.0), "fwd": 1.5 * S(p + 0.8)},
    })
    return _hang(pose, swing=2.5 * S(p - 1.0))


# ------------------------------------------------------------------ walk: solemn priest's march
def walk(t, cfg):
    p = t * PI2
    st = S(p)            # + : visible (left) boot forward, right side back
    pose = merge(
        # only the visible boot steps; its thigh swings in depth, the knee folds on the lift
        {"hips": {"loc": (0.02 * st, 0, -0.034 * (0.5 + 0.5 * C(2 * p))), "roll": 2.2 * st, "twist": 6 * st},
         "thigh_l": {"fwd": 26 * st, "roll": -2 * st},
         "shin_l": {"fwd": -44 * max(0.0, S(p + 1.2)) - 3},
         "foot_l": {"fwd": 10 * S(p + 0.6)},
         "spine": {"fwd": 5, "roll": -1.4 * st},
         "chest": {"twist": -6 * st, "roll": -1.0 * st, "fwd": 1.0 * C(2 * p)},
         "head": {"twist": 3 * st, "fwd": -3 + 1.5 * C(2 * p), "roll": 0.8 * S(p + 0.5)}},
        # robe: each panel is pushed forward by the leg under it, hem lags behind
        {"skirt_l": {"fwd": 10 * st, "roll": -2.5 * st},
         "hem_l": {"fwd": 13 * S(p - 0.5), "roll": -4 * S(p - 0.6) + 2 * S(2 * p - 0.8)},
         "skirt_c": {"fwd": 5 * st},
         "hem_c": {"fwd": 6 * S(p - 0.4), "roll": 2 * S(2 * p - 1.0)},
         "skirt_r": {"fwd": -10 * st, "roll": -2.5 * st},
         "hem_r": {"fwd": -13 * S(p - 0.5), "roll": -4 * S(p - 0.6) - 2 * S(2 * p - 0.4)}},
        # cross mace carried low, swinging against the step and lagging
        {"upperarm_l": {"fwd": -9 * st, "roll": -3},
         "forearm_l": {"fwd": 7 - 3 * st},
         "weapon": {"fwd": 6 * S(p - 0.9), "roll": 5 * S(p - 1.0) - 2},
         # rosary arm swings opposite
         "upperarm_r": {"fwd": 12 * st, "roll": 2},
         "forearm_r": {"fwd": 10 + 6 * st}})
    return _hang(pose, swing=6 * S(p - 1.3))


# ------------------------------------------------------------------ attack: overhead cross-mace smash
def attack(t, cfg):
    # 0..0.40 heave the cross up over the left shoulder, 0.50 smash it down across the body to the
    # front right, lunging into it; hold the hit, then drag the mace back to the side
    r_arm = seg(t, [(0.0, 0.0), (0.38, -152.0), (0.50, -318.0), (0.66, -324.0), (1.0, -360.0)])
    f_arm = seg(t, [(0.0, 0.0), (0.38, -22.0), (0.50, 38.0), (0.66, 30.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.38, 28.0), (0.50, 0.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.26, -10.0), (0.40, -32.0), (0.50, 20.0), (0.56, 26.0), (0.66, 16.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.50, 1.0), (0.72, 0.75), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.05), (0.50, 0.6), (0.72, 0.45), (1.0, 0.0)])
    pose = merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0.03 * max(body, 0), 0, 0.02 * max(-body, 0))},
        "upperarm_l": {"roll": r_arm, "fwd": f_arm},
        "forearm_l": {"fwd": fore},
        "weapon": {"roll": wep},
        "spine": {"roll": -7 * body, "fwd": 10 * max(body, 0)},
        "chest": {"twist": -15 * body, "roll": -5 * body},
        "head": {"roll": 4 * body, "fwd": -6 * max(body, 0)},
        "upperarm_r": {"roll": 18 * max(-body, 0) + 22 * max(body, 0), "fwd": -12 * body},
        "forearm_r": {"fwd": 18 * abs(body)},
    }, _robe(0.0, k=0.0, trail=-7 * body, flare=7 * max(body, 0)),
        {"hem_l": {"roll": -6 * body}, "hem_r": {"roll": 4 * body}})
    swing = seg(t, [(0.0, 0.0), (0.38, 10.0), (0.52, -16.0), (0.68, 10.0), (0.86, -4.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


# ------------------------------------------------------------------ cast: raise the cross to the sky, drive it down (blood rite)
def cast(t, cfg):
    # 0..0.42 lift the cross high overhead, cross head pointing at the sky, head thrown back, the
    # rosary hand drawn to the chest in prayer; 0.56 drive it down into the ground in front, kneeling
    # into it, the robe bursts out; hold the rite, recover
    arm = seg(t, [(0.0, 0.0), (0.42, -168.0), (0.50, -176.0), (0.56, -330.0), (0.84, -332.0), (1.0, -360.0)])
    armf = seg(t, [(0.0, 0.0), (0.42, -10.0), (0.56, 28.0), (0.84, 26.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.42, 14.0), (0.50, 18.0), (0.56, -4.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.42, 22.0), (0.50, 26.0), (0.56, -24.0), (0.84, -22.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.42, 0.05), (0.50, 0.06), (0.56, -0.02), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.42, 0.0), (0.56, 0.85), (0.84, 0.75), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.42, -9.0), (0.50, -10.0), (0.56, 16.0), (0.84, 13.0), (1.0, 0.0)])
    pray = seg(t, [(0.0, 0.0), (0.30, 1.0), (0.84, 1.0), (1.0, 0.0)])
    look = seg(t, [(0.0, 0.0), (0.42, -14.0), (0.50, -15.0), (0.56, 6.0), (0.84, 5.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.42, 3.0), (0.54, 2.0), (0.60, 18.0), (0.84, 10.0), (1.0, 0.0)])
    pose = merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": arm, "fwd": armf},
        "forearm_l": {"fwd": fore},
        "weapon": {"roll": wep},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": look - lean * 0.3},
        # rosary hand to the chest: upper arm in, forearm folded up
        "upperarm_r": {"roll": 10 * pray, "fwd": 20 * pray},
        "forearm_r": {"roll": -112 * pray, "fwd": 34 * pray},
        "hand_r": {"roll": -12 * pray},
    }, _robe(0.0, k=0.0, trail=-8 * (flare / 18.0), flare=flare))
    swing = seg(t, [(0.0, 0.0), (0.42, -6.0), (0.58, 14.0), (0.70, -9.0), (0.86, 4.0), (1.0, 0.0)])
    return _hang(pose, swing=swing)


CFG = {
 "id": "ezra", "sprite": "sprite_ezra.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "rosary", "poly": [(212,197),(240,195),(247,262),(234,302),(215,302),(213,250)],
   "z": 0.14, "thick": 0.03, "bones": ["rosary"]},
  {"name": "weapon", "poly": [(86,182),(101,180),(102,200),(94,225),(86,240),(84,252),(96,262),(103,270),(103,297),
                               (86,301),(74,298),(68,312),(66,332),(60,348),(54,364),(38,364),(35,345),(30,320),
                               (18,302),(13,280),(15,255),(30,251),(52,251),(62,244),(70,224),(80,200)],
   # shaft continued up inside the fist (hidden behind the hand) so the grip never shows a gap
   "extend": [(88,166),(102,166),(102,184),(88,184)],
   "z": 0.10, "thick": 0.05, "bones": ["weapon"]},
  {"name": "arm_r", "poly": [(189,128),(200,138),(207,165),(222,171),(236,181),(238,197),(212,199),(204,198),(195,185),(189,160)],
   "z": 0.08, "thick": 0.06, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "arm_l", "poly": [(104,90),(124,93),(128,110),(121,135),(115,160),(109,180),(103,196),(93,204),(82,206),
                              (74,214),(72,252),(54,254),(48,236),(54,200),(60,160),(64,132),(78,116),(94,102)],
   "z": 0.12, "thick": 0.07, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "head", "poly": [(96,0),(212,0),(212,60),(200,72),(184,78),(174,84),(160,88),(146,86),(134,80),(120,78),(104,70),(96,56)],
   "z": 0.06, "thick": 0.08, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r", "ground"], "wpow": 3.0,
   "wscale": {"chest": 1.3, "ground": 0.7}},
  {"name": "leg_l", "poly": [(122,300),(151,300),(151,336),(154,374),(120,374),(121,336)],
   "extend": [(124,262),(150,262),(150,304),(124,304)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l", "shin_l", "foot_l"]},
 ],
 "body_poly": [(122,78),(186,78),(198,88),(204,110),(207,150),(210,200),(225,300),(70,330),(88,205),(93,160),(96,118),(101,96),(110,84)],
 "bones": {
  "hips": ((150,228),(150,190),None),
  "spine": ((150,190),(152,135),"hips"),
  "chest": ((152,135),(155,86),"spine"),
  "head": ((155,84),(155,14),"chest"),
  "upperarm_l": ((120,100),(106,150),"chest"),
  "forearm_l": ((106,150),(96,182),"upperarm_l"),
  "hand_l": ((96,182),(93,198),"forearm_l"),
  "weapon": ((94,186),(48,332),"hand_l"),
  "upperarm_r": ((186,100),(199,150),"chest"),
  "forearm_r": ((199,150),(216,182),"upperarm_r"),
  "hand_r": ((216,182),(222,196),"forearm_r"),
  "rosary": ((222,196),(225,296),"hand_r"),
  "skirt_l": ((136,228),(110,300),"hips"),
  "hem_l": ((110,300),(76,350),"skirt_l"),
  "skirt_c": ((150,228),(142,300),"hips"),
  "hem_c": ((142,300),(150,345),"skirt_c"),
  "skirt_r": ((166,228),(194,300),"hips"),
  "hem_r": ((194,300),(222,348),"skirt_r"),
  "thigh_l": ((140,234),(137,308),"hips"),
  "shin_l": ((137,308),(136,352),"thigh_l"),
  "foot_l": ((136,352),(136,372),"shin_l"),
  # mist on the ground: a root bone that never moves, so the mist stays put while the body bobs
  "ground": ((30,370),(230,370),None),
 },
 "style": "apostate priest, cross mace (lifesteal warrior)",
 # frame grown for the overhead cross swing; res keeps bram's pixels per world unit (320 / 3.6)
 "view": {"frame_w": 4.6, "frame_h": 4.6, "cx": -0.25, "cz": 1.8, "yaw": 18.0, "pitch": 14.0, "res": 408},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 22, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.50},
  "cast": {"fn": cast, "frames": 20, "impact": 0.56},
 },
}
CFG["sprite_path"] = _sprite([L["poly"] for L in CFG["layers"]])
