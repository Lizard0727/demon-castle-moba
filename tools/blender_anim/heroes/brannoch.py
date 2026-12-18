# 布兰诺克·潮契: drowned anchorman, tank / warrior. Front-facing art. Diving helmet, barnacled coat
# hung with seaweed, a chain looped over the screen-left arm and a chain over the screen-right
# shoulder that ends in a huge anchor hanging at his right side.
# Walk = heavy armoured march: real steps (both legs show), a deep bob, the coat and weed strands
# sway, the anchor swings on its chain like a pendulum, lagging the body.
import math
import os
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease, S, C, PI2
import importlib.util as _ilu

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = _ilu.spec_from_file_location("_brannoch_bridge", os.path.join(_HERE, "_bridge.py"))
_br = _ilu.module_from_spec(_spec); _spec.loader.exec_module(_br)

BODY = ["hips", "spine", "chest"]


def _hang(pose, swing=0.0, sway=0.0):
    """keep the chain and anchor hanging: cancel the summed screen roll of the body, then add a
    pendulum swing (chain) and a smaller follow-on swing of the anchor (sway)"""
    tot = sum(pose.get(b, {}).get("roll", 0.0) for b in BODY)
    return merge(pose, {"chain_a": {"roll": -tot + swing}, "chain_b": {"roll": 0.6 * swing}, "anchor": {"roll": sway}})


def _weeds(p, k=1.0, trail=0.0):
    """seaweed strands and coat tails: slow ripple, trail = deg away from the camera"""
    return {
        "coat_l": {"roll": k * 2.0 * S(p - 0.5), "fwd": -0.5 * trail},
        "coat_r": {"roll": k * 2.0 * S(p - 0.9), "fwd": -0.5 * trail},
        "weed_l": {"roll": k * 4.0 * S(p - 1.2), "fwd": -trail},
    }


# ------------------------------------------------------------------ idle: deep slow breath, anchor sways
def idle(t, cfg):
    p = t * PI2
    pose = merge(idle_base(t, 1.4), _weeds(p, 0.8), {
        "upperarm_l": {"roll": 1.2 * S(p + 0.4), "fwd": 1.0 * S(p)},
        "forearm_l": {"roll": 1.5 * S(p + 0.9)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.6)},
        "forearm_r": {"fwd": 2.5 * S(p + 1.0)},
    })
    return _hang(pose, swing=1.5 * S(p - 0.8), sway=2.0 * S(p - 1.6))


# ------------------------------------------------------------------ walk: heavy armoured march
def walk(t, cfg):
    p = t * PI2
    pose = merge(legs_depth(p, amp=24, knee=44, bob=0.05), _weeds(2 * p, 1.6, trail=6.0), {
        "hips": {"roll": 1.0 * S(p)},
        "spine": {"fwd": 3, "roll": -1.0 * S(p)},
        # shoulders heave with each heavy step
        "chest": {"loc": (0, 0, -0.012 * (0.5 + 0.5 * C(2 * p - 0.5))), "fwd": 1.5 * C(2 * p)},
        "upperarm_l": {"roll": -2 * S(p), "fwd": 4 + 5 * S(p)},
        "forearm_l": {"roll": -3 * S(p - 0.5)},
        "weed_l": {"roll": 5 * S(p - 1.4)},
        # arm swings in front of the coat only (never back into it)
        "upperarm_r": {"fwd": 7 + 8 * S(p), "roll": 1.5 + 1.5 * S(p)},
        "forearm_r": {"fwd": 12 + 8 * S(p)},
        # coat tails kicked by the knees
        "coat_l": {"fwd": 8 * S(p)}, "coat_r": {"fwd": -8 * S(p)},
    })
    # anchor drags behind the step: chain swings in depth and sideways, the anchor lags further
    pose = merge(pose, {"chain_a": {"fwd": 8 * S(p - 1.0)}, "anchor": {"fwd": 10 * S(p - 1.8)}})
    return _hang(pose, swing=6 * S(p - 1.1), sway=7 * S(p - 1.9))


# ------------------------------------------------------------------ attack: 破城锚击 wide anchor sweep
def attack(t, cfg):
    # 0..0.36 haul the anchor out and back to the right (body turns away, weight on the right leg),
    # 0.50 sweep it round in front of him to the left, low and wide (120 deg cone), the anchor
    # trailing the chain; follow through, then let it swing back down to his side
    tw = seg(t, [(0.0, 0.0), (0.36, 1.0), (0.50, -1.0), (0.64, -1.15), (1.0, 0.0)])
    ch_roll = seg(t, [(0.0, 0.0), (0.36, 58.0), (0.44, 32.0), (0.50, -18.0), (0.62, -46.0), (0.80, -20.0), (1.0, 0.0)])
    ch_fwd = seg(t, [(0.0, 0.0), (0.36, -32.0), (0.44, 18.0), (0.50, 62.0), (0.62, 52.0), (0.80, 20.0), (1.0, 0.0)])
    # the anchor hangs heavy at the top of the windup, then trails the chain through the sweep
    b_roll = seg(t, [(0.0, 0.0), (0.36, -22.0), (0.44, 26.0), (0.50, -8.0), (0.62, -24.0), (0.82, 8.0), (1.0, 0.0)])
    an = seg(t, [(0.0, 0.0), (0.36, -18.0), (0.44, 28.0), (0.50, -12.0), (0.64, -22.0), (0.84, 10.0), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.36, 46.0), (0.50, -26.0), (0.62, -36.0), (1.0, 0.0)])
    uf_r = seg(t, [(0.0, 0.0), (0.36, -6.0), (0.50, 52.0), (0.62, 46.0), (1.0, 0.0)])
    fo_r = seg(t, [(0.0, 0.0), (0.36, 24.0), (0.50, 10.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.25), (0.50, 0.55), (0.66, 0.45), (1.0, 0.0)])
    pose = merge(idle_base(0.0), crouch(ck), _weeds(0.0, 0.0, trail=-6 * tw), {
        "hips": {"loc": (0.04 * tw, 0, 0), "twist": 6 * tw},
        "spine": {"twist": 8 * tw, "roll": 4 * tw, "fwd": 6 * max(-tw, 0)},
        "chest": {"twist": 14 * tw, "roll": 3 * tw},
        "head": {"twist": -6 * tw, "roll": -2 * tw},
        "upperarm_r": {"roll": ua_r, "fwd": uf_r},
        "forearm_r": {"fwd": fo_r},
        "upperarm_l": {"roll": -10 * max(-tw, 0) + 6 * max(tw, 0), "fwd": -10 * tw},
        "weed_l": {"roll": 10 * tw},
        "chain_a": {"roll": ch_roll, "fwd": ch_fwd},
        "chain_b": {"roll": b_roll},
        "anchor": {"roll": an},
    })
    return pose


# ------------------------------------------------------------------ cast: whirl the anchor overhead, slam the sea up
def cast(t, cfg):
    # 0..0.40 heave the anchor up over his head on its chain, rising onto the toes; 0.58 slam it down
    # into the ground in front of him, dropping into a deep crouch (tidal wave), hold, stand up
    ch_roll = seg(t, [(0.0, 0.0), (0.24, 70.0), (0.42, 160.0), (0.50, 168.0), (0.58, -4.0), (0.84, -2.0), (1.0, 0.0)])
    ch_fwd = seg(t, [(0.0, 0.0), (0.42, -10.0), (0.50, -14.0), (0.58, 52.0), (0.84, 46.0), (1.0, 0.0)])
    b_roll = seg(t, [(0.0, 0.0), (0.24, -16.0), (0.42, 8.0), (0.50, 14.0), (0.56, -24.0), (0.62, 8.0), (0.84, 4.0), (1.0, 0.0)])
    an = seg(t, [(0.0, 0.0), (0.24, -18.0), (0.42, 6.0), (0.50, 10.0), (0.56, -20.0), (0.62, 6.0), (1.0, 0.0)])
    ua_r = seg(t, [(0.0, 0.0), (0.42, 150.0), (0.50, 158.0), (0.58, 12.0), (0.84, 10.0), (1.0, 0.0)])
    uf_r = seg(t, [(0.0, 0.0), (0.42, -8.0), (0.58, 46.0), (0.84, 42.0), (1.0, 0.0)])
    fo_r = seg(t, [(0.0, 0.0), (0.42, 18.0), (0.58, 6.0), (1.0, 0.0)])
    ua_l = seg(t, [(0.0, 0.0), (0.42, -36.0), (0.50, -40.0), (0.58, 10.0), (0.84, 8.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.42, 0.05), (0.50, 0.06), (0.56, -0.02), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.42, 0.0), (0.58, 1.0), (0.84, 0.85), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.45, -7.0), (0.58, 20.0), (0.84, 16.0), (1.0, 0.0)])
    pose = merge(idle_base(0.0), crouch(ck), _weeds(0.0, 0.0, trail=-0.5 * lean), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": -lean * 0.4 - 6 * ease(t / 0.45) * (1 - ease((t - 0.55) / 0.1))},
        "upperarm_r": {"roll": ua_r, "fwd": uf_r},
        "forearm_r": {"fwd": fo_r},
        "upperarm_l": {"roll": ua_l, "fwd": 0.6 * lean},
        "forearm_l": {"roll": 0.5 * ua_l},
        # the weed keeps hanging while the chain loop lifts, with a little swing after the slam
        "weed_l": {"roll": -1.5 * ua_l + seg(t, [(0, 0), (0.45, 6.0), (0.6, -10.0), (0.75, 5.0), (1, 0)])},
        "chain_a": {"roll": ch_roll, "fwd": ch_fwd},
        "chain_b": {"roll": b_roll},
        "anchor": {"roll": an},
    })
    return pose


CFG = {
 "id": "brannoch", "sprite": "sprite_brannoch.png", "height_px": 396,
 "face": 0,
 "layers": [
  # chain from the shoulder down to the anchor, the anchor and its weeds
  {"name": "anchor", "poly": [(186,62),(200,70),(210,95),(222,125),(232,150),(244,175),(252,200),(252,232),(292,230),
                               (298,330),(280,345),(270,396),(212,396),(206,335),(200,300),(198,262),(204,248),(222,240),
                               (214,230),(205,216),(198,200),(196,180),(194,150),(190,120),(186,95)],
   "z": 0.13, "thick": 0.06, "bones": ["chain_a", "chain_b", "anchor"], "wpow": 5.0},
  {"name": "arm_r", "poly": [(156,60),(182,52),(186,62),(186,95),(190,120),(194,150),(196,180),(194,214),(156,216),(150,182),(154,140),(150,100)],
   "z": 0.08, "thick": 0.07, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  # chain looped over the left arm, with its hanging weed
  {"name": "arm_l", "poly": [(4,84),(36,72),(60,56),(82,56),(86,70),(72,86),(58,100),(50,120),(47,150),(46,232),(4,232)],
   "z": 0.10, "thick": 0.07, "bones": ["upperarm_l", "forearm_l", "weed_l"], "inpaint": True},
  {"name": "head", "poly": [(84,4),(126,2),(146,6),(147,30),(139,46),(133,58),(118,64),(98,64),(86,56),(82,30)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "coat_l", "coat_r", "thigh_l", "thigh_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.3, "thigh_r": 1.3, "chest": 1.2}},
  {"name": "leg_l", "poly": [(74,252),(110,248),(114,300),(113,352),(116,394),(50,394),(54,360),(80,346),(79,300)],
   "extend": [(80,214),(110,214),(110,256),(80,256)],
   "z": -0.05, "thick": 0.07, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(130,248),(168,248),(172,300),(170,346),(190,360),(190,396),(142,396),(146,350),(142,300)],
   "extend": [(134,214),(166,214),(166,256),(134,256)],
   "z": -0.07, "thick": 0.07, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 # right side stops at the inner edge of the arm: the arm hangs outside the body, so only a narrow
 # strip of coat is filled in behind it (a wide fill showed as a flat black cape when the arm lifts)
 "body_poly": [(70,54),(150,40),(163,58),(166,100),(168,150),(172,205),(196,214),(200,330),(40,330),(50,150),(60,90)],
 "bones": {
  "hips": ((120,236),(120,196),None),
  "spine": ((120,196),(118,140),"hips"),
  "chest": ((118,140),(115,70),"spine"),
  "head": ((113,62),(112,6),"chest"),
  "upperarm_r": ((170,72),(178,140),"chest"),
  "forearm_r": ((178,140),(172,190),"upperarm_r"),
  "hand_r": ((172,190),(172,210),"forearm_r"),
  "chain_a": ((192,74),(222,186),"chest"),
  "chain_b": ((222,186),(236,242),"chain_a"),
  "anchor": ((236,242),(244,328),"chain_b"),
  "upperarm_l": ((80,66),(48,88),"chest"),
  "forearm_l": ((48,88),(28,108),"upperarm_l"),
  "weed_l": ((28,108),(28,214),"forearm_l"),
  "coat_l": ((82,190),(46,330),"hips"),
  "coat_r": ((158,190),(192,330),"hips"),
  "thigh_l": ((92,246),(95,310),"hips"),
  "shin_l": ((95,310),(92,360),"thigh_l"),
  "foot_l": ((92,360),(80,386),"shin_l"),
  "thigh_r": ((148,246),(155,310),"hips"),
  "shin_r": ((155,310),(160,358),"thigh_r"),
  "foot_r": ((160,358),(166,388),"shin_r"),
 },
 "style": "drowned anchorman tank (chain + anchor)",
 # frame grown for the overhead anchor swing; res keeps bram's pixels per world unit (320 / 3.6)
 "view": {"frame_w": 5.2, "frame_h": 5.2, "cx": 0.3, "cz": 1.9, "yaw": 18.0, "pitch": 14.0, "res": 462},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 22, "loop": True},
  "attack": {"fn": attack, "frames": 18, "impact": 0.50},
  "cast": {"fn": cast, "frames": 22, "impact": 0.58},
 },
}
CFG["sprite_path"] = _br.bridged("sprite_brannoch.png", "brannoch", [L["poly"] for L in CFG["layers"]])
