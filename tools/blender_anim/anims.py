# Keyed poses per animation style. Each fn(t, cfg) -> {bone: {fwd, roll, twist, loc}}
# fwd: deg, bone tip toward camera.  roll: deg, CCW on screen.  twist: deg about vertical.  loc: world offset.
import math

PI2 = math.tau
S = math.sin
C = math.cos


def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def eo(x):
    x = min(max(x, 0.0), 1.0)
    return 1 - (1 - x) ** 3


def seg(t, keys):
    """piecewise smooth interpolation over [(t, value), ...] (values may be tuples)"""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            u = ease((t - t0) / max(t1 - t0, 1e-6))
            if isinstance(v0, tuple):
                return tuple(a + (b - a) * u for a, b in zip(v0, v1))
            return v0 + (v1 - v0) * u
    return keys[-1][1]


def merge(*ps):
    out = {}
    for p in ps:
        for b, d in p.items():
            o = out.setdefault(b, {})
            for k, v in d.items():
                if k == "loc":
                    a = o.get("loc", (0, 0, 0))
                    o["loc"] = tuple(x + y for x, y in zip(a, v))
                else:
                    o[k] = o.get(k, 0.0) + v
    return out


# ------------------------------------------------------------------ shared pieces
def idle_base(t, k=1.0):
    p = t * PI2
    return {
        "hips": {"loc": (0, 0, -0.012 * k * (0.5 - 0.5 * C(p)))},
        "spine": {"fwd": 1.2 * k * S(p)},
        "chest": {"fwd": 1.5 * k * S(p + 0.4), "roll": 0.8 * k * S(p)},
        "head": {"fwd": -1.5 * k * S(p + 0.9), "roll": 1.2 * k * S(p + 1.5)},
        "thigh_l": {"fwd": -0.6 * k * S(p)}, "thigh_r": {"fwd": -0.6 * k * S(p)},
        "shin_l": {"fwd": -1.2 * k * (0.5 - 0.5 * C(p))}, "shin_r": {"fwd": -1.2 * k * (0.5 - 0.5 * C(p))},
    }


def legs_depth(p, amp=26.0, knee=40.0, bob=0.035):
    """front-facing walk: legs swing toward / away from the camera"""
    return {
        "hips": {"loc": (0.012 * S(p), 0, -bob * (0.5 + 0.5 * C(2 * p))), "roll": 2.0 * S(p), "twist": 5 * S(p)},
        "thigh_l": {"fwd": amp * S(p), "roll": -2 * S(p)},
        "thigh_r": {"fwd": -amp * S(p), "roll": -2 * S(p)},
        "shin_l": {"fwd": -knee * max(0.0, S(p + 1.2)) - 4},
        "shin_r": {"fwd": -knee * max(0.0, S(p + 1.2 + math.pi)) - 4},
        "foot_l": {"fwd": 10 * S(p + 0.6)}, "foot_r": {"fwd": -10 * S(p + 0.6)},
        "spine": {"fwd": 4, "roll": -1.5 * S(p)},
        "chest": {"twist": -7 * S(p), "roll": -1.0 * S(p)},
        "head": {"twist": 4 * S(p), "fwd": -2 + 2 * C(2 * p)},
    }


def legs_plane(p, amp=24.0, knee=42.0, bob=0.035):
    """profile walk (art faces right): legs swing along the screen"""
    return {
        "hips": {"loc": (0, 0, -bob * (0.5 + 0.5 * C(2 * p))), "roll": -1.5 * S(2 * p)},
        "thigh_l": {"roll": amp * S(p), "fwd": 4 * S(p)},
        "thigh_r": {"roll": -amp * S(p), "fwd": -4 * S(p)},
        "shin_l": {"roll": -knee * max(0.0, S(p + 1.3))},
        "shin_r": {"roll": -knee * max(0.0, S(p + 1.3 + math.pi))},
        "foot_l": {"roll": 12 * S(p + 0.7)}, "foot_r": {"roll": -12 * S(p + 0.7)},
        "spine": {"roll": -3.5},
        "chest": {"twist": -6 * S(p), "roll": 1.0 * S(2 * p)},
        "head": {"roll": 1.5 * S(2 * p + 0.6)},
    }


def crouch(k, knee=1.0):
    """bend knees (k 0..1) keeping feet roughly planted (front view)"""
    return {
        "hips": {"loc": (0, 0, -0.11 * k)},
        "thigh_l": {"fwd": 30 * k * knee, "roll": -6 * k}, "thigh_r": {"fwd": 30 * k * knee, "roll": 6 * k},
        "shin_l": {"fwd": -55 * k * knee}, "shin_r": {"fwd": -55 * k * knee},
        "foot_l": {"fwd": 25 * k * knee}, "foot_r": {"fwd": 25 * k * knee},
    }


def crouch_plane(k):
    return {
        "hips": {"loc": (-0.03 * k, 0, -0.09 * k)},
        "thigh_l": {"roll": 26 * k}, "thigh_r": {"roll": 18 * k},
        "shin_l": {"roll": -46 * k}, "shin_r": {"roll": -38 * k},
        "foot_l": {"roll": 20 * k}, "foot_r": {"roll": 20 * k},
    }


# ------------------------------------------------------------------ 布拉姆 (heavy melee, anchor)
def bram_idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.3), {
        "upperarm_l": {"roll": -1.5 * S(p + 0.5), "fwd": 1.5 * S(p)},
        "forearm_l": {"fwd": 2 * S(p + 1.0)},
        "weapon": {"roll": 2.5 * S(p + 1.3)},
        "upperarm_r": {"roll": 1.5 * S(p + 0.5)},
        "forearm_r": {"fwd": 3 * S(p + 1.0)},
    })


def bram_walk(t, cfg):
    p = t * PI2
    return merge(legs_depth(p, amp=24, knee=42, bob=0.04), {
        "upperarm_l": {"fwd": -10 * S(p), "roll": -4},
        "forearm_l": {"fwd": 8 - 4 * S(p)},
        "weapon": {"fwd": 6 * S(p - 0.8), "roll": 7 * S(p - 0.9) - 3},   # the anchor drags
        "upperarm_r": {"fwd": 18 * S(p), "roll": 3},
        "forearm_r": {"fwd": 14 + 8 * S(p)},
    })


def bram_attack(t, cfg):
    # 0..0.42 windup (anchor up over the left shoulder), 0.42..0.55 slam down-right, then recover
    r_arm = seg(t, [(0.0, 0.0), (0.36, -150.0), (0.48, -318.0), (0.66, -326.0), (1.0, -360.0)])
    f_arm = seg(t, [(0.0, 0.0), (0.36, -25.0), (0.48, 40.0), (0.7, 32.0), (1.0, 0.0)])
    fore = seg(t, [(0.0, 0.0), (0.36, 30.0), (0.48, 0.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.28, -10.0), (0.4, -30.0), (0.48, 22.0), (0.66, 16.0), (1.0, 0.0)])
    body = seg(t, [(0.0, 0.0), (0.36, -1.0), (0.48, 1.0), (0.75, 0.7), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.36, 0.1), (0.48, 0.85), (0.75, 0.65), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "upperarm_l": {"roll": r_arm, "fwd": f_arm},
        "forearm_l": {"fwd": fore},
        "weapon": {"roll": wep},
        "spine": {"roll": -7 * body, "fwd": 10 * max(body, 0)},
        "chest": {"twist": -16 * body, "roll": -5 * body},
        "head": {"roll": 4 * body, "fwd": -6 * max(body, 0)},
        "upperarm_r": {"roll": 18 * max(-body, 0) + 25 * max(body, 0), "fwd": -15 * body},
        "forearm_r": {"fwd": 20 * abs(body)},
    })


def bram_cast(t, cfg):
    # raise the anchor straight up with both hands, rise, then drive it into the ground in front
    r_arm = seg(t, [(0.0, 0.0), (0.4, -150.0), (0.55, -178.0), (0.66, -322.0), (0.85, -328.0), (1.0, -360.0)])
    f_arm = seg(t, [(0.0, 0.0), (0.4, -10.0), (0.55, -20.0), (0.66, 30.0), (0.85, 28.0), (1.0, 0.0)])
    r_arm2 = seg(t, [(0.0, 0.0), (0.4, 150.0), (0.55, 165.0), (0.66, 40.0), (0.85, 35.0), (1.0, 0.0)])
    f_arm2 = seg(t, [(0.0, 0.0), (0.55, -10.0), (0.66, 35.0), (0.85, 30.0), (1.0, 0.0)])
    wep = seg(t, [(0.0, 0.0), (0.4, -15.0), (0.55, -20.0), (0.66, 30.0), (0.85, 24.0), (1.0, 0.0)])
    rise = seg(t, [(0.0, 0.0), (0.45, 0.06), (0.55, 0.07), (0.62, -0.02), (1.0, 0.0)])
    ck = seg(t, [(0.0, 0.0), (0.4, 0.1), (0.55, 0.0), (0.66, 1.0), (0.85, 0.85), (1.0, 0.0)])
    lean = seg(t, [(0.0, 0.0), (0.5, -8.0), (0.66, 22.0), (0.85, 18.0), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch(ck), {
        "hips": {"loc": (0, 0, rise)},
        "upperarm_l": {"roll": r_arm, "fwd": f_arm},
        "forearm_l": {"fwd": seg(t, [(0, 0), (0.55, 20.0), (0.66, 0.0), (1, 0)])},
        "weapon": {"roll": wep},
        "upperarm_r": {"roll": r_arm2, "fwd": f_arm2},
        "forearm_r": {"fwd": seg(t, [(0, 0), (0.55, 25.0), (0.66, 10.0), (1, 0)])},
        "spine": {"fwd": lean},
        "chest": {"fwd": lean * 0.5},
        "head": {"fwd": -lean * 0.4},
    })


# ------------------------------------------------------------------ 哈罗德 (rifle marksman, faces right)
def harold_idle(t, cfg):
    p = t * PI2
    return merge(idle_base(t, 1.2), {
        "gun": {"roll": 1.2 * S(p + 0.6), "loc": (0, 0, 0.004 * S(p))},
    })


def harold_walk(t, cfg):
    p = t * PI2
    return merge(legs_plane(p, amp=22, knee=44, bob=0.035), {
        "gun": {"roll": -2.0 * S(2 * p + 0.5) + 1.0, "loc": (0.006 * S(p), 0, 0)},
    })


def harold_attack(t, cfg):
    # impact (shot) at t ~ 0.25
    rec = seg(t, [(0.0, 0.0), (0.18, -2.0), (0.25, 13.0), (0.4, 9.0), (1.0, 0.0)])
    kick = seg(t, [(0.0, 0.0), (0.18, 0.01), (0.25, -0.07), (0.45, -0.04), (1.0, 0.0)])
    return merge(idle_base(0.0), {
        "gun": {"roll": rec, "loc": (kick, 0, 0.012 * rec / 13.0)},
        "chest": {"roll": rec * 0.35},
        "spine": {"roll": rec * 0.15},
        "head": {"roll": rec * 0.3},
        "hips": {"loc": (kick * 0.15, 0, 0)},
    })


def harold_cast(t, cfg):
    # brace low, aim, heavy shot at t ~ 0.55 that shoves him back
    ck = seg(t, [(0.0, 0.0), (0.35, 0.9), (0.55, 0.95), (0.75, 0.6), (1.0, 0.0)])
    aim = seg(t, [(0.0, 0.0), (0.35, 6.0), (0.5, 4.0), (0.56, 30.0), (0.7, 18.0), (1.0, 0.0)])
    kick = seg(t, [(0.0, 0.0), (0.5, 0.02), (0.56, -0.13), (0.75, -0.08), (1.0, 0.0)])
    push = seg(t, [(0.0, 0.0), (0.5, 0.0), (0.58, -0.07), (0.8, -0.05), (1.0, 0.0)])
    return merge(idle_base(0.0), crouch_plane(ck), {
        "hips": {"loc": (push, 0, 0)},
        "gun": {"roll": aim, "loc": (kick, 0, 0.02 * aim / 30.0)},
        "spine": {"roll": -6 * ck + aim * 0.2},
        "chest": {"roll": aim * 0.4, "twist": 8 * ck},
        "head": {"roll": aim * 0.25 - 4 * ck},
    })


VIEW = {
    "melee_heavy": {"frame_w": 3.6, "frame_h": 3.6, "cx": -0.15, "cz": 1.42, "yaw": 25.0, "pitch": 14.0, "res": 320},
    "ranged_rifle": {"frame_w": 3.0, "frame_h": 3.0, "cx": 0.15, "cz": 1.42, "yaw": 14.0, "pitch": 14.0, "res": 300},
}

ANIMS = {
    "melee_heavy": {
        "idle": {"fn": bram_idle, "frames": 24, "loop": True, "fps": 10},
        "walk": {"fn": bram_walk, "frames": 20, "loop": True},
        "attack": {"fn": bram_attack, "frames": 16, "impact": 0.48},
        "cast": {"fn": bram_cast, "frames": 20, "impact": 0.66},
    },
    "ranged_rifle": {
        "idle": {"fn": harold_idle, "frames": 24, "loop": True, "fps": 10},
        "walk": {"fn": harold_walk, "frames": 20, "loop": True},
        "attack": {"fn": harold_attack, "frames": 12, "impact": 0.25},
        "cast": {"fn": harold_cast, "frames": 18, "impact": 0.56},
    },
}
