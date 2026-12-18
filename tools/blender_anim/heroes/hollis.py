# 霍利斯·窃骨: bone-thief warrior / assassin (front-facing art). Shovel in the screen-left hand pointing
# down-left, a bone-hung lantern hanging from the clawed screen-right hand, a rat on his right shoulder.
# Walk: a stooped scavenger's stride, head low and sniffing side to side, lantern swinging on its hook.
import math
import anims as A
from anims import seg, merge, idle_base, legs_depth, crouch, ease

PI2 = math.tau
S = math.sin
C = math.cos


def _hang(rolls, extra=0.0):
    """roll for a hanging item so it keeps pointing down whatever its parents' rolls are"""
    return -sum(rolls) + extra


# ------------------------------------------------------------------ idle
def idle(t, cfg):
    p = t * PI2
    ua_r = 1.4 * S(p + 0.5)
    fa_r = 1.0 * S(p + 1.0)
    return merge(idle_base(t, 1.3), {
        "head": {"twist": 3.0 * S(p + 0.3), "roll": 1.2 * S(2 * p)},      # slow sniff
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"fwd": 1.6 * S(p + 1.0)},
        "weapon": {"roll": 1.6 * S(p + 1.3)},
        "upperarm_r": {"roll": ua_r},
        "forearm_r": {"roll": fa_r, "fwd": 2.0 * S(p + 1.0)},
        "lantern": {"roll": _hang([ua_r, fa_r], 3.0 * S(p + 2.0)), "fwd": 1.5 * S(p + 1.6)},
    })


# ------------------------------------------------------------------ walk: stooped scavenger stride
def walk(t, cfg):
    p = t * PI2
    ua_r = 3 + 3 * S(p + 0.4)
    fa_r = 2 * S(p + 0.8)
    return merge(legs_depth(p, amp=22, knee=44, bob=0.035), crouch(0.12, 0.8), {
        "spine": {"fwd": 7, "roll": -1.0 * S(p)},
        "chest": {"fwd": 5, "twist": -5 * S(p)},
        # head low and forward, sniffing left and right (twice per cycle)
        "head": {"fwd": -6 + 2 * C(2 * p), "twist": 9 * S(p + 0.6), "roll": 2.5 * S(2 * p + 0.4)},
        # shovel carried low at the side, blade dragging a little behind the step
        "upperarm_l": {"fwd": -9 * S(p), "roll": -3},
        "forearm_l": {"fwd": 8 - 4 * S(p)},
        "weapon": {"fwd": 6 * S(p - 0.8), "roll": 6 * S(p - 1.0) - 2},
        # lantern arm swings, the lantern trails it like a pendulum
        "upperarm_r": {"fwd": 14 * S(p + math.pi), "roll": ua_r},
        "forearm_r": {"fwd": 10 + 6 * S(p + math.pi + 0.5), "roll": fa_r},
        "lantern": {"roll": _hang([ua_r, fa_r], 9 * S(p - 1.1)), "fwd": -10 * S(p + math.pi - 1.0)},
    })


# ------------------------------------------------------------------ attack: 窃骨铲 quick side chop
def attack(t, cfg):
    # 0..0.32 cock the shovel up and back over the left shoulder, 0.44 chop it down and across the front
    # with a lunge (blade ends low on the right), short hold, recover
    ua = seg(t, [(0.0, 0.0), (0.32, -128.0), (0.44, 46.0), (0.6, 50.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.32, -12.0), (0.44, 10.0), (0.6, 8.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.32, 34.0), (0.44, 4.0), (0.6, 6.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.22, -12.0), (0.32, -34.0), (0.44, 24.0), (0.5, 32.0), (0.6, 26.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.32, -1.0), (0.44, 1.0), (0.66, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.32, 0.12), (0.44, 0.8), (0.66, 0.65), (1.0, 0.0)])
    bp, bn = max(body, 0.0), max(-body, 0.0)
    ua_r = 18 * bn + 26 * bp
    fa_r = 10 * bp
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0.05 * bp - 0.02 * bn, 0, 0.02 * bn)},
        "upperarm_l": {"roll": ua, "fwd": uf},
        "forearm_l": {"fwd": fa},
        "weapon": {"roll": wep},
        "spine": {"roll": -8 * bp + 5 * bn, "fwd": 12 * bp},
        "chest": {"twist": -16 * bp + 12 * bn, "roll": -5 * bp + 3 * bn},
        "head": {"roll": 4 * bp - 2 * bn, "fwd": -7 * bp},
        "upperarm_r": {"roll": ua_r, "fwd": -10 * body},
        "forearm_r": {"roll": fa_r, "fwd": 14 * abs(body)},
        "lantern": {"roll": _hang([ua_r, fa_r], seg(t, [(0.0, 0.0), (0.32, -10.0), (0.48, 18.0), (0.64, -10.0), (0.82, 5.0), (1.0, 0.0)]))},
    })


# ------------------------------------------------------------------ cast: 腐臭随身 / 盗命 lantern raised and flung
def cast(t, cfg):
    # 0..0.38 hoist the lantern high on the right, it dangles and sways; 0.54 fling it down and out toward
    # the target (lantern whips outward on its hook), deep crouch, shovel braced low; hold; recover
    ua = seg(t, [(0.0, 0.0), (0.38, 118.0), (0.46, 126.0), (0.54, 58.0), (0.78, 54.0), (1.0, 0.0)])
    fa = seg(t, [(0.0, 0.0), (0.38, 14.0), (0.46, 20.0), (0.54, -10.0), (0.78, -8.0), (1.0, 0.0)])
    uf = seg(t, [(0.0, 0.0), (0.38, 14.0), (0.54, 26.0), (0.78, 22.0), (1.0, 0.0)])
    swing = seg(t, [(0.0, 0.0), (0.3, -14.0), (0.42, 12.0), (0.5, 4.0), (0.56, 62.0), (0.67, -6.0), (0.77, 20.0), (0.88, -6.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.0), (0.54, 0.8), (0.78, 0.7), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.4, 0.05), (0.5, 0.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.4, -7.0), (0.54, 13.0), (0.78, 10.0), (1.0, 0.0)])
    side = seg(t, [(0.0, 0.0), (0.4, -5.0), (0.54, 6.0), (0.78, 5.0), (1.0, 0.0)])
    brace = seg(t, [(0.0, 0.0), (0.4, 0.3), (0.54, 1.0), (0.78, 1.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0.01 * side, 0, rise)},
        "upperarm_r": {"roll": ua, "fwd": uf},
        "forearm_r": {"roll": fa, "fwd": seg(t, [(0, 0), (0.38, 10.0), (0.54, 6.0), (1, 0)])},
        "lantern": {"roll": _hang([ua, fa], swing), "fwd": seg(t, [(0, 0), (0.46, -10.0), (0.56, 24.0), (0.78, 14.0), (1, 0)])},
        # shovel arm braces out low, blade planted toward the ground
        "upperarm_l": {"roll": -22 * brace, "fwd": 8 * brace},
        "forearm_l": {"fwd": 12 * brace},
        "weapon": {"roll": 18 * brace},
        "spine": {"fwd": lean, "roll": side},
        "chest": {"fwd": lean * 0.5, "twist": seg(t, [(0, 0), (0.4, 10.0), (0.54, -12.0), (0.78, -10.0), (1, 0)])},
        "head": {"fwd": -lean * 0.5 - 4 * brace, "roll": -side * 0.7, "twist": seg(t, [(0, 0), (0.4, 8.0), (0.54, -6.0), (1, 0)])},
    })


CFG = {
 "id": "hollis", "sprite": "sprite_hollis.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "weapon", "poly": [(97,198),(114,198),(104,226),(92,256),(84,278),(94,290),(82,320),(58,356),(32,370),(34,340),(42,310),(46,282),(60,272),(72,262),(84,230),(93,206)],
   # handle continued up inside the fist so the grip never shows a gap
   "extend": [(100,176),(113,176),(114,200),(98,200)],
   "z": 0.14, "thick": 0.05, "bones": ["weapon"]},
  {"name": "arm_l", "poly": [(120,60),(140,64),(141,96),(135,128),(129,158),(125,184),(120,212),(94,212),(98,184),(104,150),(110,116),(114,84)],
   "z": 0.11, "thick": 0.07, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(196,60),(214,58),(226,84),(234,110),(242,138),(254,158),(266,176),(268,202),(250,206),(238,200),(230,180),(222,160),(212,142),(202,118),(196,90)],
   "z": 0.03, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "lantern", "poly": [(236,190),(260,190),(264,214),(268,240),(268,290),(264,332),(230,332),(226,290),(227,240),(231,214)],
   "z": 0.06, "thick": 0.05, "bones": ["lantern"]},
  {"name": "head", "poly": [(124,10),(148,0),(176,0),(182,16),(181,46),(176,60),(162,70),(136,66),(122,42)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(128,297),(173,297),(175,396),(106,396),(110,372),(124,348),(129,322)],
   "extend": [(134,250),(171,250),(171,302),(134,302)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(180,297),(224,297),(228,396),(182,396),(183,350)],
   "extend": [(184,250),(219,250),(219,302),(184,302)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(130,66),(140,58),(180,58),(200,55),(205,100),(202,140),(220,160),(226,210),(232,300),(112,300),(118,210),(126,150),(131,100)],
 "bones": {
  "hips": ((172,236),(172,195),None),
  "spine": ((172,195),(170,140),"hips"),
  "chest": ((170,140),(165,72),"spine"),
  "head": ((160,68),(157,8),"chest"),
  "upperarm_l": ((128,74),(116,140),"chest"),
  "forearm_l": ((116,140),(108,186),"upperarm_l"),
  "hand_l": ((108,186),(106,204),"forearm_l"),
  "weapon": ((106,194),(56,340),"hand_l"),
  "upperarm_r": ((206,72),(224,130),"chest"),
  "forearm_r": ((224,130),(242,170),"upperarm_r"),
  "hand_r": ((242,170),(249,192),"forearm_r"),
  "lantern": ((248,194),(246,322),"hand_r"),
  "thigh_l": ((152,240),(150,322),"hips"),
  "shin_l": ((150,322),(146,368),"thigh_l"),
  "foot_l": ((146,368),(126,388),"shin_l"),
  "thigh_r": ((200,240),(202,322),"hips"),
  "shin_r": ((202,322),(204,368),"thigh_r"),
  "foot_r": ((204,368),(214,390),"shin_r"),
 },
 "style": "melee_hunter",
 # frame grown for the raised shovel and lantern; res raised with it so pixels per world unit match bram
 "view": {"frame_w": 4.4, "frame_h": 4.4, "cx": -0.1, "cz": 1.7, "yaw": 18.0, "pitch": 14.0, "res": 392},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 20, "loop": True},
  "attack": {"fn": attack, "frames": 14, "impact": 0.44},
  "cast": {"fn": cast, "frames": 20, "impact": 0.54},
 },
}
