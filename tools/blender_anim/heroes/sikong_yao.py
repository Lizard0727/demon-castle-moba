# 司空曜·星瞳: star mage / assassin. Long white-and-indigo hanfu with huge hanging sleeves, a blue
# star-gauze scarf streaming to image right, a red star core (W 斥星潮) floating over his right palm
# (image left) and a blue star core (Q 垂星引) over his left palm (image right). Front-facing art.
# Walk = glide: the long robe hides the legs, so he drifts with an easy side sway and a small double
# bob while the boot tips peek out in turn; sleeves, sleeve ribbons and the scarf trail behind, the
# two star cores bob over the palms.
import math, os, importlib.util
import numpy as _np
from PIL import Image as _Image
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)

HID = "sikong_yao"
_SRC = os.path.join(_HERE, "..", "..", "..", "assets", "art", "sprite_sikong_yao.png")
_DIR = os.path.join(os.environ.get("OUT", "/home/user/anim/out"), HID, "src")

# ------------------------------------------------------------------ layer outlines (image px)
P_ORB_R = [(204,74),(256,74),(256,116),(240,114),(232,108),(214,110),(204,106)]
P_ORB_L = [(44,84),(92,84),(92,114),(82,112),(62,112),(44,116)]
P_HAND_R = [(204,106),(214,110),(232,108),(240,114),(244,122),(230,130),(216,138),(204,138),(200,128)]
P_HAND_L = [(44,116),(62,112),(82,112),(88,120),(100,130),(100,146),(90,145),(78,131),(62,128),(48,124)]
P_SCARF = [(178,56),(212,56),(256,58),(256,74),(204,74),(204,88),(190,94),(178,98)]
P_HEAD = [(124,12),(162,12),(176,36),(177,68),(160,73),(140,73),(124,70),(120,40)]
P_SLEEVE_L = [(0,128),(90,128),(100,146),(112,152),(124,162),(126,200),(121,240),(113,264),(104,286),(0,292)]
P_SLEEVE_R = [(200,138),(204,138),(216,138),(230,130),(244,128),(246,184),(272,200),(304,222),(304,304),(244,304),
              (240,262),(226,252),(206,248),(198,222),(196,170)]
P_BOOT_L = [(137,333),(153,333),(153,386),(116,386),(120,352),(134,347)]
P_BOOT_R = [(160,333),(178,333),(186,350),(194,378),(157,378)]
POLYS = [P_ORB_R, P_ORB_L, P_HAND_R, P_HAND_L, P_SCARF, P_HEAD, P_SLEEVE_L, P_SLEEVE_R, P_BOOT_L, P_BOOT_R, None]


def _sprite():
    """1) alpha a' = 1 - sqrt(1 - a): each layer has a front and a back surface, so the gauze sleeves
    and scarf would render too opaque; 2) bridge the tiny star sparks so prep does not drop them."""
    dst = os.path.join(_DIR, "sprite_sikong_yao_src.png")
    key = repr(POLYS)
    stamp = dst + ".key"
    old = open(stamp).read() if os.path.exists(stamp) else None
    if os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(_SRC) and old == key:
        return dst
    os.makedirs(_DIR, exist_ok=True)
    im = _np.array(_Image.open(_SRC).convert("RGBA")).astype(_np.float32)
    a = im[..., 3] / 255.0
    im[..., 3] = _np.round((1.0 - _np.sqrt(_np.clip(1.0 - a, 0, 1))) * 255.0)
    tmp = os.path.join(_DIR, "sprite_sikong_yao_alpha.png")
    _Image.fromarray(im.astype(_np.uint8)).save(tmp)
    _br.bridge(tmp, dst, POLYS)
    with open(stamp, "w") as fh:
        fh.write(key)
    return dst


# ------------------------------------------------------------------ helpers
CHAIN_L = ["hips", "spine", "chest", "upperarm_l", "forearm_l"]
CHAIN_R = ["hips", "spine", "chest", "upperarm_r", "forearm_r"]


def _hang(pose, swing_l=0.0, swing_r=0.0):
    """the big sleeves hang from the wrists: cancel the summed screen roll of their parents"""
    tl = sum(pose.get(b, {}).get("roll", 0.0) for b in CHAIN_L)
    tr = sum(pose.get(b, {}).get("roll", 0.0) for b in CHAIN_R)
    # fwd is signed by bone direction (up bones: +X, down bones: -X), so a parent's tilt toward the
    # camera would swing the hanging sleeve behind the body: cancel it the same way
    sg = {"upperarm_l": -1.0, "upperarm_r": -1.0}
    fl = sum(sg.get(b, 1.0) * pose.get(b, {}).get("fwd", 0.0) for b in CHAIN_L)
    fr = sum(sg.get(b, 1.0) * pose.get(b, {}).get("fwd", 0.0) for b in CHAIN_R)
    return merge(pose, {"sleeve_l": {"roll": -tl + swing_l, "fwd": fl}, "sleeve_r": {"roll": -tr + swing_r, "fwd": fr}})


def _plant(pose):
    """boots stay on the ground when the hips move"""
    z = pose.get("hips", {}).get("loc", (0, 0, 0))
    return merge(pose, {"thigh_l": {"loc": (-z[0], 0, -z[2])}, "thigh_r": {"loc": (-z[0], 0, -z[2])}})


def _robe(p, k=1.0, swish=0.0, flare=0.0, trail=0.0):
    return {
        "skirt_l": {"roll": k * 1.5 * S(p - 0.4) + 0.4 * swish - 0.4 * flare, "fwd": -0.4 * trail},
        "skirt_c": {"roll": k * 1.2 * S(p - 0.6) + 0.4 * swish, "fwd": -0.5 * trail},
        "skirt_r": {"roll": k * 1.5 * S(p - 0.8) + 0.4 * swish + 0.4 * flare, "fwd": -0.4 * trail},
        "hem_l": {"roll": k * 3.5 * S(p - 1.4) + swish - flare, "fwd": -trail + k * 2 * S(p - 1.0)},
        "hem_c": {"roll": k * 2.5 * S(p - 1.7) + 0.7 * swish, "fwd": -1.0 * trail + k * 2 * S(p - 1.3)},
        "hem_r": {"roll": k * 3.5 * S(p - 2.0) + swish + flare, "fwd": -trail + k * 2 * S(p - 1.6)},
    }


def _cloth(p, k=1.0, flutter=0.0):
    """sleeve ribbons and the scarf: travelling ripple; flutter > 0 lifts them (as if blown)"""
    return {
        "tail_l": {"roll": k * 5 * S(p - 1.2) - flutter},          # left tail hangs down-left: CW lifts
        "tail_r": {"roll": k * 5 * S(p - 1.6) + flutter},          # right tail hangs down-right: CCW lifts
        "scarf_a": {"roll": k * 3 * S(p - 0.5) + 0.3 * flutter, "fwd": k * 2 * S(p - 0.2)},
        "scarf_b": {"roll": k * 6 * S(p - 1.3) + 0.6 * flutter, "fwd": k * 3 * S(p - 1.0)},
    }


def _orbs(p, k=1.0):
    """star cores float over the palms"""
    return {
        "orb_l": {"loc": (0, 0, k * 0.012 * S(p + 0.3) + 0.006 * k), "roll": 6 * k * S(p)},
        "orb_r": {"loc": (0, 0, k * 0.012 * S(p + 2.0) + 0.006 * k), "roll": -6 * k * S(p + 1.0)},
    }


def _ang(a, b):
    return math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))   # screen CCW, image y down


def _wrap(d):
    return (d + 180.0) % 360.0 - 180.0


def ik2(cfg, upper, fore, target):
    """2D two-bone IK in the screen plane: rolls for upper/fore so the forearm tail reaches target
    (image px), keeping the elbow on the same side as in the painting."""
    B = cfg["bones"]
    sh, el = B[upper][0], B[upper][1]
    tl = B[fore][1]
    L1 = math.dist(sh, el); L2 = math.dist(el, tl)
    dx, dy = target[0] - sh[0], target[1] - sh[1]
    d0 = max(math.hypot(dx, dy), 1e-6)
    d = min(max(d0, abs(L1 - L2) + 1e-3), L1 + L2 - 1e-3)
    ux, uy = dx / d0, dy / d0
    tgt = (sh[0] + ux * d, sh[1] + uy * d)
    a = (L1 * L1 - L2 * L2 + d * d) / (2 * d)
    h = math.sqrt(max(L1 * L1 - a * a, 0.0))
    mx, my = sh[0] + ux * a, sh[1] + uy * a
    side = (tl[0] - sh[0]) * (el[1] - sh[1]) - (tl[1] - sh[1]) * (el[0] - sh[0])
    e1 = (mx - uy * h, my + ux * h)
    e2 = (mx + uy * h, my - ux * h)
    c1 = (tgt[0] - sh[0]) * (e1[1] - sh[1]) - (tgt[1] - sh[1]) * (e1[0] - sh[0])
    e = e1 if (c1 >= 0) == (side >= 0) else e2
    ru = _wrap(_ang(sh, e) - _ang(sh, el))
    rf = _wrap(_ang(e, tgt) - _ang(el, tl) - ru)
    return {upper: {"roll": ru}, fore: {"roll": rf}}


HAND_L = (80, 124)     # rest forearm tails (wrists)
HAND_R = (224, 122)


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, -0.008 * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.0 * S(p)},
        "chest": {"fwd": 1.3 * S(p + 0.4), "roll": 0.6 * S(p)},
        "head": {"fwd": -1.2 * S(p + 0.9), "roll": 1.4 * S(p + 1.5)},
        "upperarm_l": {"roll": -1.2 * S(p + 0.5)},
        "forearm_l": {"roll": 2.0 * S(p + 1.0), "fwd": 1.5 * S(p)},
        "hand_l": {"roll": 3 * S(p + 1.5)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.8)},
        "forearm_r": {"roll": -2.0 * S(p + 1.3), "fwd": 1.5 * S(p + 0.5)},
        "hand_r": {"roll": -3 * S(p + 1.9)},
    }, _robe(p, k=0.5), _cloth(p, k=0.8, flutter=1.0), _orbs(p, 1.0))
    return _plant(_hang(pose, 1.5 * S(p - 1.0), -1.5 * S(p - 1.4)))


def walk(t, cfg):
    # glide with two hidden steps per loop: side sway, double bob, boot tips peeking in turn,
    # sleeves and ribbons swing against the sway, the scarf streams back.
    p = t * PI2
    sway = S(p)
    bob = 0.022 * (0.5 - 0.5 * C(2 * p)) - 0.011
    lift_l = max(0.0, S(p)) ** 1.5
    lift_r = max(0.0, -S(p)) ** 1.5
    pose = merge({
        "hips": {"loc": (0.020 * sway, 0, bob), "roll": 2.2 * sway, "twist": 6 * sway},
        "spine": {"fwd": 4, "roll": -1.3 * sway},
        "chest": {"twist": -6 * sway, "roll": -1.0 * sway},
        "head": {"twist": 3 * sway, "roll": 1.0 * sway, "fwd": -2 + 1.5 * C(2 * p)},
        # arms stay out, palms up, drifting with the steps
        "upperarm_l": {"roll": 2 * S(p - 0.6), "fwd": -6 * sway},
        "forearm_l": {"roll": 3 * S(p - 1.0), "fwd": -4 * sway},
        "upperarm_r": {"roll": 2 * S(p + 2.5), "fwd": 6 * sway},
        "forearm_r": {"roll": -3 * S(p + 2.1), "fwd": 4 * sway},
        "thigh_l": {"fwd": -3 * lift_l + 2 * lift_r},
        "shin_l": {"fwd": -6 * lift_l},
        "foot_l": {"fwd": 12 * lift_l, "loc": (0, 0, 0.06 * lift_l)},
        "thigh_r": {"fwd": -3 * lift_r + 2 * lift_l},
        "shin_r": {"fwd": -6 * lift_r},
        "foot_r": {"fwd": 12 * lift_r, "loc": (0, 0, 0.06 * lift_r)},
    }, _robe(p, k=1.4, swish=-7 * S(p - 0.9), trail=7 + 3 * C(2 * p)),
        {"hem_c": {"roll": 2.5 * S(2 * p - 1.0)}, "hem_l": {"roll": 2.5 * S(2 * p - 1.4)},
         "hem_r": {"roll": 2.5 * S(2 * p - 0.6)}},
        _cloth(2 * p, k=1.2, flutter=5 + 2 * S(2 * p)), _orbs(2 * p, 1.3),
        {"sleeve_l": {"fwd": -6 - 3 * C(2 * p)}, "sleeve_r": {"fwd": -6 - 3 * C(2 * p + 0.5)}})
    return _plant(_hang(pose, -6 * S(p - 0.9), -6 * S(p - 0.9)))


def attack(t, cfg):
    # Q 垂星引: draw the blue palm in to the shoulder, then push it straight out to the side (image right)
    # and toward the target; the star core darts off the palm (impact 0.4) and floats back.
    hr = seg(t, [(0.0, HAND_R), (0.28, (208.0, 104.0)), (0.4, (262.0, 108.0)), (0.6, (256.0, 110.0)), (1.0, HAND_R)])
    ff = seg(t, [(0.0, 0.0), (0.28, -8.0), (0.4, 22.0), (0.6, 16.0), (1.0, 0.0)])
    hd = seg(t, [(0.0, 0.0), (0.28, 18.0), (0.4, -24.0), (0.6, -18.0), (1.0, 0.0)])
    dart = seg(t, [(0.0, 0.0), (0.28, -0.01), (0.4, 0.12), (0.5, 0.09), (0.75, 0.02), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.28, -1.0), (0.4, 1.0), (0.65, 0.7), (1.0, 0.0)])
    hl = seg(t, [(0.0, HAND_L), (0.28, (84.0, 128.0)), (0.4, (72.0, 120.0)), (0.65, (74.0, 121.0)), (1.0, HAND_L)])
    pose = merge({
        "hips": {"loc": (0.02 * body, 0, 0)},
        "spine": {"fwd": 4 * max(body, 0)},
        "chest": {"twist": -12 * body},
        "head": {"roll": 3 * body, "fwd": -4 * max(body, 0)},
        "upperarm_r": {"fwd": ff * 0.4},
        "forearm_r": {"fwd": ff},
        "hand_r": {"roll": hd},
        "orb_r": {"loc": (dart, -dart * 0.6, 0.06 * dart), "roll": -200 * dart},
    }, ik2(cfg, "upperarm_r", "forearm_r", hr), ik2(cfg, "upperarm_l", "forearm_l", hl),
        _robe(0.0, k=0.0, swish=-6 * body, flare=3 * max(body, 0), trail=-3 * body),
        _cloth(t * PI2, k=0.6, flutter=2 + 8 * max(body, 0)), _orbs(t * PI2, 0.5))
    return _plant(_hang(pose, -3 * body, 9 * body))


def cast(t, cfg):
    # 交食星炮: both arms spread wide and rise, the cores flare; then the hands sweep in and the
    # red and blue cores meet in front of his chest (0.5); he thrusts the joined cores forward
    # (release 0.62): lean in, sleeves, scarf and robe burst back; recover.
    hl = seg(t, [(0.0, HAND_L), (0.3, (58.0, 104.0)), (0.5, (136.0, 120.0)), (0.62, (166.0, 120.0)),
                 (0.8, (156.0, 122.0)), (1.0, HAND_L)])
    hr = seg(t, [(0.0, HAND_R), (0.3, (248.0, 96.0)), (0.5, (172.0, 120.0)), (0.62, (204.0, 114.0)),
                 (0.8, (196.0, 117.0)), (1.0, HAND_R)])
    ff = seg(t, [(0.0, 0.0), (0.3, -6.0), (0.5, 8.0), (0.62, 16.0), (0.8, 12.0), (1.0, 0.0)])
    # the cores leave the palms for the last stretch and meet at the centre line
    meet = seg(t, [(0.0, 0.0), (0.38, 0.0), (0.5, 1.0), (0.7, 1.0), (0.88, 0.0), (1.0, 0.0)])
    push = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.62, 1.0), (0.78, 0.6), (0.92, 0.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.3, 0.05), (0.5, 0.03), (0.62, -0.02), (0.8, -0.01), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.3, -6.0), (0.5, -2.0), (0.62, 8.0), (0.8, 6.0), (1.0, 0.0)])
    flare = seg(t, [(0.0, 0.0), (0.3, 5.0), (0.5, 3.0), (0.64, 18.0), (0.8, 10.0), (1.0, 0.0)])
    trail = seg(t, [(0.0, 0.0), (0.3, 4.0), (0.62, 12.0), (0.8, 8.0), (1.0, 0.0)])
    flut = seg(t, [(0.0, 1.0), (0.3, 6.0), (0.5, 4.0), (0.64, 18.0), (0.8, 10.0), (1.0, 1.0)])
    spin = seg(t, [(0.0, 0.0), (0.5, 240.0), (0.7, 420.0), (1.0, 720.0)])
    p = t * PI2
    pose = merge({
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": lean, "roll": -0.6 * max(lean, 0)},
        "chest": {"fwd": lean * 0.5, "twist": -1.2 * max(lean, 0)},
        "head": {"fwd": -lean * 0.4 - 4 * ease(t / 0.3) * (1 - ease((t - 0.5) / 0.2))},
        "upperarm_l": {"fwd": ff * 0.5},
        "forearm_l": {"fwd": ff},
        "hand_l": {"roll": seg(t, [(0, 0), (0.3, 8.0), (0.5, -20.0), (0.8, -16.0), (1, 0)])},
        "upperarm_r": {"fwd": ff * 0.5},
        "forearm_r": {"fwd": ff},
        "hand_r": {"roll": seg(t, [(0, 0), (0.3, -8.0), (0.5, 20.0), (0.8, 16.0), (1, 0)])},
        "orb_l": {"loc": (0.10 * meet + 0.10 * push, -0.05 * push, 0.02 * push), "roll": spin},
        "orb_r": {"loc": (-0.10 * meet + 0.10 * push, -0.05 * push, 0.02 * push), "roll": -spin},
    }, ik2(cfg, "upperarm_l", "forearm_l", hl), ik2(cfg, "upperarm_r", "forearm_r", hr),
        _robe(p * 2, k=0.6 * (1 - abs(2 * t - 1)), flare=flare, trail=trail),
        _cloth(p * 2, k=0.8, flutter=flut))
    sw = seg(t, [(0.0, 0.0), (0.3, 4.0), (0.5, -6.0), (0.64, 10.0), (0.8, 6.0), (1.0, 0.0)])
    return _plant(_hang(pose, -sw, sw))


CFG = {
 "id": HID, "sprite": "sprite_sikong_yao.png", "sprite_path": _sprite(), "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "orb_r", "poly": P_ORB_R, "z": 0.17, "thick": 0.05, "bones": ["orb_r"]},
  {"name": "orb_l", "poly": P_ORB_L, "z": 0.17, "thick": 0.05, "bones": ["orb_l"]},
  {"name": "hand_r", "poly": P_HAND_R, "z": 0.14, "thick": 0.03, "bones": ["forearm_r", "hand_r"]},
  {"name": "hand_l", "poly": P_HAND_L, "z": 0.14, "thick": 0.03, "bones": ["forearm_l", "hand_l"]},
  {"name": "scarf", "poly": P_SCARF, "z": 0.10, "thick": 0.02, "bones": ["chest", "scarf_a", "scarf_b"],
   "wscale": {"chest": 0.6}},
  {"name": "head", "poly": P_HEAD, "z": 0.08, "thick": 0.07, "bones": ["head"], "inpaint": True},
  {"name": "sleeve_l", "poly": P_SLEEVE_L, "z": 0.06, "thick": 0.04, "bones": ["sleeve_l", "tail_l"],
   "inpaint": True, "wscale": {"tail_l": 0.8}},
  {"name": "sleeve_r", "poly": P_SLEEVE_R, "z": 0.06, "thick": 0.04, "bones": ["sleeve_r", "tail_r"],
   "inpaint": True, "wscale": {"tail_r": 0.8}},
  {"name": "boot_l", "poly": P_BOOT_L, "extend": [(128,318),(150,318),(150,340),(128,340)],
   "z": -0.04, "thick": 0.04, "bones": ["shin_l", "foot_l"]},
  {"name": "boot_r", "poly": P_BOOT_R, "extend": [(163,318),(182,318),(182,340),(163,340)],
   "z": -0.05, "thick": 0.04, "bones": ["shin_r", "foot_r"]},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "upperarm_l", "upperarm_r", "skirt_l", "skirt_c", "skirt_r", "hem_l", "hem_c", "hem_r"],
   "wpow": 3.0, "wscale": {"chest": 1.3, "upperarm_l": 0.6, "upperarm_r": 0.6}},
 ],
 "body_poly": [(126,70),(176,70),(196,96),(198,140),(196,200),(206,250),(240,330),(60,335),(96,300),(106,284),(114,262),
               (122,230),(124,150),(116,96)],
 "bones": {
  "hips": ((155,190),(155,150),None),
  "spine": ((155,150),(155,120),"hips"),
  "chest": ((155,120),(155,86),"spine"),
  "head": ((155,82),(152,20),"chest"),
  "scarf_a": ((176,80),(206,74),"chest"),
  "scarf_b": ((206,74),(248,66),"scarf_a"),
  "upperarm_l": ((122,98),(105,147),"chest"),
  "forearm_l": ((105,147),(80,124),"upperarm_l"),
  "hand_l": ((80,124),(70,112),"forearm_l"),
  "orb_l": ((71,104),(71,88),"hand_l"),
  "sleeve_l": ((97,140),(84,215),"forearm_l"),
  "tail_l": ((84,215),(28,258),"sleeve_l"),
  "upperarm_r": ((188,98),(207,147),"chest"),
  "forearm_r": ((207,147),(224,122),"upperarm_r"),
  "hand_r": ((224,122),(230,110),"forearm_r"),
  "orb_r": ((229,97),(229,80),"hand_r"),
  "sleeve_r": ((212,140),(224,215),"forearm_r"),
  "tail_r": ((224,215),(268,242),"sleeve_r"),
  "skirt_l": ((140,190),(112,262),"hips"),
  "hem_l": ((112,262),(70,334),"skirt_l"),
  "skirt_c": ((155,190),(155,262),"hips"),
  "hem_c": ((155,262),(155,345),"skirt_c"),
  "skirt_r": ((170,190),(198,262),"hips"),
  "hem_r": ((198,262),(232,330),"skirt_r"),
  "thigh_l": ((145,200),(140,290),"hips"),
  "shin_l": ((140,290),(138,340),"thigh_l"),
  "foot_l": ((138,340),(131,382),"shin_l"),
  "thigh_r": ((165,200),(170,290),"hips"),
  "shin_r": ((170,290),(172,338),"thigh_r"),
  "foot_r": ((172,338),(186,374),"shin_r"),
 },
 "style": "glide star mage (twin star cores, long sleeves)",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.0, "cz": 1.45, "yaw": 12.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.4},
  "cast": {"fn": cast, "frames": 22, "impact": 0.62},
 },
}
