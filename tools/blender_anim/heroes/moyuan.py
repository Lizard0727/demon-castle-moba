# 墨渊·影兽: ink-shadow assassin / control (front-facing art). Giant brush strapped across the back
# (screen left), white crow on the screen-right shoulder, scroll held in the screen-right hand, ink
# splashes all around him.
# Special walk: shadow-beast prowl. He sinks low on deeply bent knees and flows forward in one smooth,
# continuous lope (no footfall jolts): a wave rolls up the spine from the hips to the shoulders, the
# shoulders rise and fall in turn like a big cat's, the head stays level and locked on the prey, the
# free hand hangs forward like a clawed foreleg and reaches with the steps, and the ink around him trails
# behind and ripples.
import math, os, importlib.util
import anims as A
from anims import seg, merge, ease, S, C, PI2

_HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("hero_bridge", os.path.join(_HERE, "_bridge.py"))
_br = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_br)


def _ink(p, k=1.0):
    """ink wisps ripple and trail (lagging phases)"""
    return {
        "wisp_l": {"roll": k * 3.0 * S(p - 1.4), "fwd": k * 2.0 * S(p - 0.7)},
        "wisp_r": {"roll": -k * 3.0 * S(p - 1.9), "fwd": k * 2.0 * S(p - 1.2)},
        "swirl_l": {"roll": k * 1.6 * S(p - 0.9)},
        "swirl_r": {"roll": -k * 1.6 * S(p - 1.6)},
    }


# ------------------------------------------------------------------ actions
def idle(t, cfg):
    p = t * PI2
    return merge(A.idle_base(t, 1.2), _ink(p, 1.0), {
        "upperarm_l": {"roll": -1.2 * S(p + 0.5)},
        "forearm_l": {"roll": -1.5 * S(p + 1.0)},
        "upperarm_r": {"roll": 1.2 * S(p + 0.8)},
        "forearm_r": {"roll": 1.0 * S(p + 1.2)},
        "hand_r": {"roll": 1.8 * S(p + 2.0)},          # the scroll sways
        "crow": {"roll": 3.0 * S(2 * p + 0.3), "fwd": 2.0 * S(p)},   # the crow shifts on his shoulder
        "brush": {"roll": 0.8 * S(p + 0.9)},
        "hem": {"roll": 0.8 * S(p + 1.2)},
    })


def walk(t, cfg):
    p = t * PI2
    # wave travelling up the spine (side roll) - each segment later than the one below
    wv = 4.5
    r_h, r_s, r_c = wv * S(p), wv * S(p - 0.7), wv * S(p - 1.4)
    # front/back undulation, two per cycle (once per stride)
    u_s, u_c = 4.0 * S(2 * p - 0.4), 4.0 * S(2 * p - 1.2)
    lift_l = max(0.0, S(p + 1.3))
    lift_r = max(0.0, S(p + 1.3 + math.pi))
    surge = S(2 * p - 0.6)
    pose = {
        "hips": {"loc": (-0.02 * surge, 0, -0.14 - 0.012 * C(2 * p)), "roll": r_h, "twist": 6 * S(p)},
        "spine": {"fwd": 18 + u_s, "roll": 9 + r_s - r_h},
        "chest": {"fwd": 9 + u_c, "roll": 4 + r_c - r_s, "twist": -8 * S(p - 0.5)},
        # head stays level: cancels the spine's lean and wave
        "head": {"fwd": -20 - u_s - u_c, "roll": -11 - r_c * 0.9, "twist": -2 * S(p - 0.5)},
        # long low strides on deeply bent knees, the trailing foot kicks up behind
        "thigh_l": {"fwd": 40 + 22 * S(p), "roll": -3 - 3 * S(p)},
        "shin_l": {"fwd": -66 - 32 * lift_l},
        "foot_l": {"fwd": 26 + 12 * S(p + 0.6)},
        "thigh_r": {"fwd": 40 - 22 * S(p), "roll": 3 - 3 * S(p)},
        "shin_r": {"fwd": -66 - 32 * lift_r},
        "foot_r": {"fwd": 26 - 12 * S(p + 0.6)},
        # free hand hangs forward like a clawed foreleg and reaches opposite the left leg
        "upperarm_l": {"fwd": 22 - 26 * S(p), "roll": 6 + 4 * S(p - 0.4)},
        "forearm_l": {"fwd": 18 + 12 * S(p - 0.6), "roll": -6},
        "hand_l": {"fwd": 20 + 10 * S(p - 1.2)},
        # scroll hand drawn in close, the scroll swings back
        "upperarm_r": {"fwd": 10 + 10 * S(p), "roll": -4},
        "forearm_r": {"roll": 6 + 2 * S(p - 0.8)},
        "hand_r": {"roll": -10 + 5 * S(p - 1.6), "fwd": -4 * S(p - 1.6)},
        "crow": {"roll": -r_c * 0.8 + 3 * S(2 * p - 2.0), "fwd": 3 * S(2 * p - 1.6)},
        "brush": {"roll": 2.0 * S(p - 1.8)},
        "hem": {"roll": -4 * S(p - 1.0), "fwd": 3 * S(2 * p - 1.0)},
    }
    return merge(pose, _ink(p, 2.6))


def attack(t, cfg):
    # shadow-claw rake with the free (screen-left) hand: 0..0.38 rear back and lift the clawed hand high
    # out to the side, 0.38..0.48 lunge and rake it down across the body, hold, recover.
    # the sleeve is cut from the robe at the upper arm, so most of the swing is in the elbow and wrist
    up = seg(t, [(0.0, 0.0), (0.36, -42.0), (0.48, 18.0), (0.68, 14.0), (1.0, 0.0)])
    fo = seg(t, [(0.0, 0.0), (0.36, -95.0), (0.48, 40.0), (0.68, 32.0), (1.0, 0.0)])
    hd = seg(t, [(0.0, 0.0), (0.36, -30.0), (0.48, 34.0), (0.68, 26.0), (1.0, 0.0)])
    fw = seg(t, [(0.0, 0.0), (0.36, 8.0), (0.48, 30.0), (0.68, 26.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.36, -1.0), (0.48, 1.0), (0.72, 0.8), (1.0, 0.0)])
    bp, bn = max(body, 0.0), max(-body, 0.0)
    ck = seg(t, [(0.0, 0.0), (0.36, 0.2), (0.48, 0.75), (0.72, 0.6), (1.0, 0.0)])
    ink = seg(t, [(0.0, 0.0), (0.36, -0.5), (0.48, 1.0), (0.7, 0.4), (1.0, 0.0)])
    return merge(A.idle_base(0.0), A.crouch(ck * 0.8), {
        "hips": {"loc": (-0.06 * bp + 0.015 * bn, 0, 0), "roll": 2 * bp},
        "spine": {"roll": 7 * bp - 3 * bn, "fwd": 12 * bp},
        "chest": {"twist": 16 * body, "roll": 5 * bp - 4 * bn, "fwd": 4 * bp},
        "head": {"roll": -4 * bp, "fwd": -8 * bp},
        "upperarm_l": {"roll": up, "fwd": fw},
        "forearm_l": {"roll": fo},
        "hand_l": {"roll": hd},
        "upperarm_r": {"roll": 12 * bp + 6 * bn, "fwd": -8 * bp},
        "forearm_r": {"roll": 6 * bp},
        "hand_r": {"roll": -10 * bp},
        "crow": {"roll": seg(t, [(0.0, 0.0), (0.36, 6.0), (0.5, -12.0), (0.7, 4.0), (1.0, 0.0)]),
                 "loc": (0, 0, seg(t, [(0.0, 0.0), (0.46, 0.0), (0.52, 0.03), (0.7, 0.0), (1.0, 0.0)]))},
        "wisp_l": {"roll": 10 * ink, "fwd": 6 * ink},
        "wisp_r": {"roll": 8 * ink},
        "swirl_l": {"roll": 3 * ink}, "swirl_r": {"roll": 3 * ink},
        "hem": {"roll": 4 * bp},
        "brush": {"roll": 3 * bp},
    })


def cast(t, cfg):
    # 禁卷·万象墨海: rise and lift the scroll high (the crow takes off), then stamp down into a low stance
    # with the free hand thrust out, palm toward the enemy, as the ink sea bursts out (impact 0.6); the
    # crow lands back, settle.
    lift = seg(t, [(0.0, 0.0), (0.4, 1.0), (0.52, 1.0), (0.6, 0.35), (0.82, 0.3), (1.0, 0.0)])
    stamp = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.6, 1.0), (0.82, 0.85), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.42, 0.05), (0.52, 0.06), (0.6, -0.02), (1.0, 0.0)])
    fly = seg(t, [(0.0, 0.0), (0.3, 0.0), (0.5, 1.0), (0.72, 1.0), (0.92, 0.0), (1.0, 0.0)])
    burst = seg(t, [(0.0, 0.0), (0.52, -0.3), (0.62, 1.0), (0.85, 0.6), (1.0, 0.0)])
    return merge(A.idle_base(0.0), A.crouch(stamp * 0.85), {
        "hips": {"loc": (0, 0, rise)},
        "spine": {"fwd": -6 * lift + 14 * stamp},
        "chest": {"fwd": -4 * lift + 6 * stamp},
        "head": {"fwd": 8 * lift - 12 * stamp},
        # scroll arm: up high, the scroll kept hanging from the hand (hand counter-rotates)
        "upperarm_r": {"roll": 120 * lift + 25 * stamp, "fwd": 10 * lift},
        "forearm_r": {"roll": 40 * lift - 10 * stamp},
        "hand_r": {"roll": -150 * lift - 12 * stamp},
        # free hand: drawn back with the rise, thrust out (palm forward) on the stamp
        "upperarm_l": {"roll": 14 * lift - 30 * stamp, "fwd": -8 * lift + 22 * stamp},
        "forearm_l": {"roll": -10 * lift - 58 * stamp, "fwd": 14 * stamp},
        "hand_l": {"roll": -28 * stamp},
        # the crow takes off from the shoulder, hovers, lands again
        "crow": {"loc": (0.10 * fly, 0, 0.42 * fly), "roll": -14 * fly + 10 * S(t * PI2 * 3) * fly},
        "brush": {"roll": 4 * stamp},
        "wisp_l": {"roll": -14 * burst, "fwd": 8 * burst},
        "wisp_r": {"roll": 14 * burst, "fwd": 8 * burst},
        "swirl_l": {"roll": -6 * burst}, "swirl_r": {"roll": 6 * burst},
        "hem": {"fwd": 6 * burst},
    })


CFG = {
 "id": "moyuan", "sprite": "sprite_moyuan.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "crow", "poly": [(166,38),(186,36),(196,46),(196,62),(198,80),(202,98),(190,99),(182,87),(174,83),(167,77),(164,58)],
   "z": 0.09, "thick": 0.06, "bones": ["crow"], "inpaint": True},
  {"name": "arm_r", "poly": [(198,126),(222,136),(262,138),(262,205),(248,212),(238,264),(220,264),(206,228),(200,160),(196,148)],
   "z": 0.06, "thick": 0.05, "bones": ["upperarm_r", "forearm_r", "hand_r"], "inpaint": True},
  {"name": "head", "poly": [(127,20),(168,20),(170,60),(166,92),(150,97),(132,93),(125,60)],
   "z": 0.05, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "arm_l", "poly": [(99,126),(112,130),(115,170),(111,200),(111,223),(93,223),(91,200),(94,160)],
   "z": 0.04, "thick": 0.06, "bones": ["upperarm_l", "forearm_l", "hand_l"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine", "chest", "hem", "thigh_l", "thigh_r", "wisp_l", "wisp_r", "swirl_l", "swirl_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 0.35, "thigh_r": 0.35, "hem": 1.0, "wisp_l": 0.9, "wisp_r": 0.9,
              "swirl_l": 1.2, "swirl_r": 1.2}},
  {"name": "brush", "poly": [(58,10),(104,12),(124,62),(127,93),(116,94),(100,100),(88,108),(84,114),(70,116),(62,108),(58,80)],
   "z": -0.05, "thick": 0.05, "bones": ["brush"]},
  # the two legs are pressed together into one column in the painting: split down the middle
  {"name": "leg_l", "poly": [(130,294),(148,294),(148,386),(136,386),(136,318),(130,318)],
   "extend": [(134,246),(148,246),(148,300),(134,300)],
   "z": -0.06, "thick": 0.05, "bones": ["thigh_l", "shin_l", "foot_l"]},
  {"name": "leg_r", "poly": [(148,294),(168,294),(168,386),(148,386)],
   "extend": [(148,246),(162,246),(162,300),(148,300)],
   "z": -0.08, "thick": 0.05, "bones": ["thigh_r", "shin_r", "foot_r"]},
 ],
 "body_poly": [(112,92),(186,92),(200,130),(204,240),(190,300),(110,300),(104,240),(104,130)],
 "bones": {
  "hips": ((148, 232), (148, 195), None),
  "spine": ((148, 195), (148, 140), "hips"),
  "chest": ((148, 140), (148, 94), "spine"),
  "head": ((148, 92), (146, 24), "chest"),
  "crow": ((176, 90), (178, 42), "chest"),
  "brush": ((118, 102), (72, 22), "chest"),
  "upperarm_r": ((188, 106), (200, 148), "chest"),
  "forearm_r": ((200, 148), (228, 150), "upperarm_r"),
  "hand_r": ((228, 150), (232, 225), "forearm_r"),
  "upperarm_l": ((114, 108), (102, 162), "chest"),
  "forearm_l": ((102, 162), (100, 200), "upperarm_l"),
  "hand_l": ((100, 200), (100, 220), "forearm_l"),
  "wisp_l": ((100, 150), (50, 290), "spine"),
  "wisp_r": ((205, 170), (255, 285), "spine"),
  "hem": ((148, 240), (148, 300), "hips"),
  "swirl_l": ((140, 350), (50, 330), None),
  "swirl_r": ((156, 350), (250, 330), None),
  "thigh_l": ((144, 236), (146, 312), "hips"),
  "shin_l": ((146, 312), (148, 362), "thigh_l"),
  "foot_l": ((148, 362), (146, 382), "shin_l"),
  "thigh_r": ((152, 236), (152, 312), "hips"),
  "shin_r": ((152, 312), (150, 362), "thigh_r"),
  "foot_r": ((150, 362), (146, 382), "shin_r"),
 },
 "style": "shadow_beast",
 "view": {"frame_w": 3.8, "frame_h": 3.8, "cx": 0.0, "cz": 1.42, "yaw": 18.0, "pitch": 14.0, "res": 320},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.48},
  "cast": {"fn": cast, "frames": 22, "impact": 0.6},
 },
}
CFG["sprite_path"] = _br.bridged("sprite_moyuan.png", "moyuan", [L["poly"] for L in CFG["layers"]])
