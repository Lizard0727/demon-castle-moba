# 格雷戈尔·墓铲: tank / summoner gravedigger (front-facing art, shovel in the screen-left hand)
# Special walk: heavy plodding gait. Each foot lands hard (fast drop, abrupt stop), the shovel
# jolts with a damped shake on every footfall, the shoulders heave unevenly (shovel side lower).
import math
import anims as A
from anims import seg, merge, idle_base, crouch, ease

PI2 = math.tau
S = math.sin
C = math.cos


def _pw(t, keys):
    """piecewise interpolation with a per-segment curve: keys [(t, v, kind)], kind for the segment that
    ENDS at that key: 's' smooth, 'in' accelerating (falls), 'out' decelerating, 'l' linear"""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0, _), (t1, v1, k) in zip(keys, keys[1:]):
        if t <= t1:
            u = min(max((t - t0) / max(t1 - t0, 1e-6), 0.0), 1.0)
            if k == "in":
                u = u * u
            elif k == "out":
                u = 1 - (1 - u) ** 2
            elif k == "s":
                u = ease(u)
            return v0 + (v1 - v0) * u
    return keys[-1][1]


def _jolt(s, freq=2.0, decay=6.0):
    """damped shake after an impact at s=0 (s in 0..1, exactly 0 at both ends)"""
    return math.exp(-decay * s) * S(PI2 * freq * s)


def _settle(s, decay=7.0):
    """sharp hit that settles: 1 at impact, ~0 by s=1 (made exactly periodic)"""
    e1 = math.exp(-decay)
    return (math.exp(-decay * s) - e1) / (1 - e1)


# ------------------------------------------------------------------ walk: heavy plod
CONTACT = 0.42   # point in each leg's own cycle where its foot slams down


def _leg(u, side, amp, knee):
    """one leg, u = this leg's phase 0..1. swing 0..CONTACT (lift, carry, slam), stance after."""
    if u < CONTACT:
        x = u / CONTACT
        th = _pw(x, [(0.0, -0.55 * amp, "s"), (0.7, 1.05 * amp, "out"), (1.0, amp, "s")])
        sh = -knee * S(math.pi * min(x / 0.85, 1.0)) ** 1.3
        ft = 14 * S(math.pi * x) - 8 * x
    else:
        x = (u - CONTACT) / (1 - CONTACT)
        th = amp + (-0.55 * amp - amp) * x          # planted leg pushed back as the body passes over it
        sh = -7 * _settle(x, 9.0) - 3                # knee gives a little on the hard landing
        ft = -8 * (1 - x) + 6 * x * x
    return {"thigh_" + side: {"fwd": th}, "shin_" + side: {"fwd": sh}, "foot_" + side: {"fwd": ft}}


def walk(t, cfg):
    p = t * PI2
    # left foot lands at t = CONTACT, right foot half a cycle later
    ul = t % 1.0
    ur = (t + 0.5) % 1.0
    sl = ((t - CONTACT) % 1.0)          # time since the left foot landed (0..1 over a full cycle)
    sr = ((t - CONTACT - 0.5) % 1.0)
    hl = (sl % 1.0) / 0.5 if sl < 0.5 else None    # 0..1 inside the half cycle after the left landing
    hr = (sr % 1.0) / 0.5 if sr < 0.5 else None
    # half-cycle phase after the most recent landing and which foot it was
    if hl is not None:
        h, foot = hl, "l"
    else:
        h, foot = hr, "r"
    D = 0.09 if foot == "l" else 0.065       # shovel-side step lands heavier: uneven gait
    Dn = 0.065 if foot == "l" else 0.09      # depth of the next landing (other foot)
    R = 0.018
    # body height: slam at h=0, slow heave up over the planted leg, then a quick fall into the next step
    z = _pw(h, [(0.0, -D, "s"), (0.18, -0.7 * D, "out"), (0.62, R, "s"), (0.82, R * 0.6, "s"), (1.0, -Dn, "in")])
    hit = _settle(h, 8.0)                      # 1 right at a landing
    jl = _jolt(sl, 2.0, 5.5)                   # shake after the left landing (whole cycle long, decays)
    jr = _jolt(sr, 2.0, 5.5)
    sway = _pw((t - CONTACT) % 1.0, [(0.0, 1.0, "s"), (0.5, -1.0, "s"), (1.0, 1.0, "s")])   # weight over the stance leg
    tilt_l = 6.5 * _settle(sl, 4.0)           # shoulders drop toward the landing side, uneven sizes
    tilt_r = 3.5 * _settle(sr, 4.0)
    legs = merge(_leg(ul, "l", 22, 50), _leg(ur, "r", 22, 50))
    return merge(legs, {
        "hips": {"loc": (-0.03 * sway, 0, z), "roll": 2.5 * sway, "twist": 5 * S(p)},
        "spine": {"fwd": 7 + 6 * hit, "roll": -2.0 * sway},
        "chest": {"roll": -tilt_l + tilt_r - 1.5, "twist": -6 * S(p), "fwd": 3 * hit,
                  "loc": (0, 0, -0.012 * (tilt_l / 6.5) - 0.006 * (tilt_r / 3.5))},
        "head": {"fwd": -4 + 6 * _settle(h, 5.0) - 3 * S(PI2 * h * 0.5), "roll": 0.5 * (tilt_l - tilt_r), "twist": 3 * S(p)},
        # shovel arm: carries the shovel low, bounces on each landing
        "upperarm_l": {"fwd": -6 * S(p) + 4 * hit, "roll": -3 - 4 * jl - 2 * jr},
        "forearm_l": {"fwd": 10 - 3 * S(p) + 6 * hit},
        "weapon": {"roll": 9 * jl + 5 * jr - 2 - 3 * S(p), "fwd": 6 * S(p - 0.8) - 5 * hit,
                   "loc": (0, 0, 0.03 * max(jl, 0) + 0.018 * max(jr, 0))},
        # free arm: slow heavy swing
        "upperarm_r": {"fwd": 14 * S(p + 0.3), "roll": 3 + 2 * jr},
        "forearm_r": {"fwd": 12 + 7 * S(p + 0.6)},
        # lantern on the belt swings after each landing
        "lantern": {"roll": 10 * _jolt(sl, 1.3, 3.5) - 8 * _jolt(sr, 1.3, 3.5), "fwd": 6 * S(p + 1.0)},
    })


# ------------------------------------------------------------------ idle
def idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.3), {
        "chest": {"roll": -1.0},
        "upperarm_l": {"roll": -1.2 * S(p + 0.5), "fwd": 1.2 * S(p)},
        "forearm_l": {"fwd": 1.5 * S(p + 1.0)},
        "weapon": {"roll": 1.8 * S(p + 1.3)},
        "upperarm_r": {"roll": 1.5 * S(p + 0.5)},
        "forearm_r": {"fwd": 2.5 * S(p + 1.0)},
        "lantern": {"roll": 2.5 * S(p + 2.0)},
    })


# ------------------------------------------------------------------ attack: 骨铲重拍 overhead slam
def attack(t, cfg):
    # 0..0.38 heave the shovel up overhead (blade trailing behind), 0.48 chop it down hard to the
    # shovel side, reaching far out, body leaning into it; short hold so the hit reads; drag it back
    r_arm = seg(t, [(0.0, 0.0), (0.38, -165.0), (0.48, -34.0), (0.62, -30.0), (1.0, 0.0)])
    f_arm = seg(t, [(0.0, 0.0), (0.38, -20.0), (0.48, 22.0), (0.62, 18.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.38, 30.0), (0.48, -6.0), (0.62, -4.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.26, -14.0), (0.38, -40.0), (0.48, -4.0), (0.54, 4.0), (0.62, -2.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.38, -1.0), (0.48, 1.0), (0.66, 0.8), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.1), (0.48, 0.9), (0.66, 0.7), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (-0.04 * max(body, 0), 0, 0.03 * max(-body, 0))},
        "upperarm_l": {"roll": r_arm, "fwd": f_arm},
        "forearm_l": {"fwd": fore},
        "weapon": {"roll": wep},
        "spine": {"roll": 7 * body, "fwd": 12 * max(body, 0)},
        "chest": {"twist": 12 * body, "roll": 5 * body},
        "head": {"roll": -3 * body, "fwd": -6 * max(body, 0)},
        "upperarm_r": {"roll": 20 * max(-body, 0) + 30 * max(body, 0), "fwd": -12 * body},
        "forearm_r": {"fwd": 20 * abs(body)},
        "lantern": {"roll": seg(t, [(0.0, 0.0), (0.38, -8.0), (0.5, 14.0), (0.66, -8.0), (0.82, 4.0), (1.0, 0.0)])},
    })


# ------------------------------------------------------------------ cast: stab the shovel into the earth, raise the dead
def cast(t, cfg):
    # 0..0.38 hoist the shovel high on the left, blade hanging down; 0.52 drive it straight down into the
    # soil and lean on it; the free hand rises open toward the sky calling the dead up; hold; recover
    arm = seg(t, [(0.0, 0.0), (0.38, -100.0), (0.52, -26.0), (0.84, -24.0), (1.0, 0.0)])
    armf = seg(t, [(0.0, 0.0), (0.38, 12.0), (0.52, 6.0), (0.84, 6.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.38, 10.0), (0.52, 0.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.38, 116.0), (0.52, 42.0), (0.84, 40.0), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.38, 0.0), (0.52, 0.75), (0.66, 0.55), (0.84, 0.5), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.38, 0.05), (0.5, 0.0), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.38, -6.0), (0.52, 12.0), (0.84, 9.0), (1.0, 0.0)])
    call = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.66, 1.0), (0.84, 1.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": arm, "fwd": armf},
        "forearm_l": {"fwd": fore},
        "weapon": {"roll": wep},
        "spine": {"fwd": lean, "roll": -4 * call},
        "chest": {"fwd": lean * 0.4, "twist": -6 * call, "roll": 4 * call},
        "head": {"fwd": -lean * 0.3 - 12 * call, "roll": -3 * call},
        "upperarm_r": {"roll": 140 * call + 4 * call * S(t * PI2 * 4), "fwd": 12 * call},
        "forearm_r": {"roll": 10 * call, "fwd": 6 * call},
        "lantern": {"roll": seg(t, [(0.0, 0.0), (0.38, -6.0), (0.54, 12.0), (0.7, -6.0), (0.85, 3.0), (1.0, 0.0)])},
    })


CFG = {
 "id": "gregor", "sprite": "sprite_gregor.png", "height_px": 396,
 "face": 0,
 "layers": [
  {"name": "weapon", "poly": [(97,190),(115,190),(107,214),(95,245),(96,260),(103,264),(101,300),(97,322),(88,352),(50,386),(26,368),(26,300),(40,260),(74,256),(82,240),(92,212)],
   # handle continued up inside the fist (hidden behind the hand) so the grip never shows a gap
   "extend": [(98,158),(112,158),(114,194),(96,194)],
   "z": 0.10, "thick": 0.05, "bones": ["weapon"]},
  {"name": "lantern", "poly": [(203,138),(221,138),(227,158),(229,212),(198,212),(198,158)],
   "z": 0.09, "thick": 0.05, "bones": ["lantern"], "inpaint": True},
  {"name": "arm_l", "poly": [(130,40),(152,46),(148,76),(136,110),(126,140),(122,162),(119,196),(92,196),(90,150),(95,110),(104,76),(116,52)],
   "z": 0.11, "thick": 0.07, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(220,56),(236,60),(246,96),(254,140),(262,170),(262,214),(230,214),(230,186),(226,150),(220,110),(216,80)],
   "z": 0.03, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(162,18),(195,0),(229,0),(252,50),(252,60),(232,59),(222,70),(206,77),(186,75),(176,62),(171,36)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(120,327),(152,325),(155,396),(108,396),(112,360),(117,345)],
   "extend": [(121,265),(151,265),(151,330),(121,330)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(202,316),(237,316),(238,348),(262,352),(264,396),(198,396),(200,340)],
   "extend": [(203,265),(236,265),(236,320),(203,320)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(136,40),(222,45),(232,120),(236,205),(258,300),(108,300),(120,190),(122,100)],
 "bones": {
  "hips": ((178,228),(178,190),None),
  "spine": ((178,190),(180,135),"hips"),
  "chest": ((180,135),(186,62),"spine"),
  "head": ((193,70),(206,6),"chest"),
  "upperarm_l": ((134,58),(112,120),"chest"),
  "forearm_l": ((112,120),(106,170),"upperarm_l"),
  "hand_l": ((106,170),(105,190),"forearm_l"),
  "weapon": ((105,182),(62,330),"hand_l"),
  "upperarm_r": ((228,62),(240,125),"chest"),
  "forearm_r": ((240,125),(246,176),"upperarm_r"),
  "hand_r": ((246,176),(247,206),"forearm_r"),
  "lantern": ((212,140),(213,206),"spine"),
  "thigh_l": ((138,232),(136,318),"hips"),
  "shin_l": ((136,318),(134,372),"thigh_l"),
  "foot_l": ((134,372),(128,392),"shin_l"),
  "thigh_r": ((214,232),(218,318),"hips"),
  "shin_r": ((218,318),(220,365),"thigh_r"),
  "foot_r": ((220,365),(246,378),"shin_r"),
 },
 "style": "melee_heavy",
 # frame grown for the overhead shovel swing; res raised with it so pixels per world unit match bram (320 / 3.6)
 "view": {"frame_w": 4.4, "frame_h": 4.4, "cx": -0.2, "cz": 1.75, "yaw": 22.0, "pitch": 14.0, "res": 392},
 "anims": {
  "idle": {"fn": idle, "frames": 24, "loop": True, "fps": 10},
  "walk": {"fn": walk, "frames": 24, "loop": True},
  "attack": {"fn": attack, "frames": 16, "impact": 0.48},
  "cast": {"fn": cast, "frames": 20, "impact": 0.52},
 },
}
