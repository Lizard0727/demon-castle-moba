"""Source of assets/data/fx_kit.json: one hand-tuned effect recipe per hero skill.
Run: python3 tools/fx-kit/recipes.py   (layer keys are documented at the top of src/gameplay/fx_kit.gd)
"""
import json, os

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "data", "fx_kit.json")
S = {}


# ---- small building blocks (each returns one layer) -------------------------------------
def sparks(at="center", n=18, speed=(5, 10), dir=(0, 0.6, 0), spread=180, colors=("#fff4d8", "$c"), size=(0.12, 0.22),
           life=0.35, grav=-12, y=0.8, **k):
    return dict(type="burst", tex="spark", align="velocity", at=at, amount=n, speed=list(speed), dir=list(dir), spread=spread,
                colors=list(colors), size=list(size), life=life, gravity=[0, grav, 0], y=y, scale="shrink", erode=0.0,
                fade=[0.0, 0.4], rot=False, spin=[0, 0], **k)


def smoke(at="center", n=12, colors=("#3a3440", "#1a161ccc"), size=(0.8, 1.6), life=0.9, speed=(0.4, 1.4), blend="mix",
          y=0.5, **k):
    d = dict(type="burst", tex="smoke", blend=blend, at=at, amount=n, colors=list(colors), size=list(size), life=life,
             speed=list(speed), y=y, scale="grow", erode=0.75, fade=[0.1, 0.35], damping=[1.5, 3], spin=[-30, 30])
    d.update(k)
    return d


def puff(tex, at="center", n=10, **k):
    d = dict(type="burst", tex=tex, at=at, amount=n)
    d.update(k)
    return d


def decal(tex, at="center", size=2.0, life=1.0, colors=("$c", "$w"), blend="add", **k):
    d = dict(type="decal", tex=tex, at=at, size=size, life=life, colors=list(colors), blend=blend)
    d.update(k)
    return d


def wave(at="center", size_rk=1.0, life=0.4, colors=("$c", "$l"), **k):
    d = dict(type="decal", tex="ring", at=at, size_rk=size_rk, life=life, colors=list(colors), grow=[0.15, 1.0, life * 0.7],
             erode=0.9, alpha=1.0, y=0.12)
    d.update(k)
    return d


def arc(**k):
    d = dict(type="arc", at="origin", arc=120, r_in=0.35, r_out=1.0, sweep=0.09, life=0.32, colors=["$c", "$w"], y=0.9)
    d.update(k)
    return d


def light(at="center", energy=2.0, life=0.25, colors=("$c",), **k):
    d = dict(type="light", at=at, energy=energy, life=life, colors=list(colors))
    d.update(k)
    return d


# ========================================================================= 瑟琳娜 selena
# 审判与鲜血：锯齿血弧、血雾、血滴落地成斑。红黑，不用光圈和符文。
S["selena.Q"] = [
    arc(arc=125, r_in=0.62, r_out=1.02, sweep=0.08, life=0.3, colors=["#c0101e", "#ff7a84"], tilt=-6, intensity=0.85),
    arc(arc=105, r_in=0.66, r_out=0.86, sweep=0.1, life=0.26, colors=["#600010", "#ff4050"], flip=True, delay=0.03, tilt=6, y=1.05),
    sparks(at="origin", n=22, speed=(7, 12), dir=(0, 0.25, 1), spread=58, colors=("#fff0d8", "#ff3344", "#40000a"), y=0.9),
    puff("droplet", at="front", n=14, blend="mix", colors=["#c01424", "#5a0010"], size=[0.3, 0.5], life=0.6, speed=[3, 6],
         dir=[0, 0.7, 1], spread=55, gravity=[0, -16, 0], scale="const", erode=0.25, fade=[0, 0.2]),
    decal("ink", at="front", size=1.3, life=1.8, colors=["#4a000cdd", "#8a1020"], blend="mix", erode=0.95, y=0.05, delay=0.12),
]
S["selena.W"] = [
    puff("wisp", at="origin", n=14, blend="mix", colors=["#8a0c18", "#3a0008aa"], size=[0.9, 1.5], life=1.0, emit="ring",
         emit_r=1.1, inner=0.6, speed=[0.6, 1.4], dir=[0, 1, 0], spread=15, tangent=[4, 6], y=0.3, erode=0.8, fade=[0.15, 0.4]),
    puff("cross", at="origin", n=1, colors=["#ff3344", "#ff9090"], size=[1.0, 1.0], life=0.9, speed=[0.6, 0.6], dir=[0, 1, 0],
         spread=0, y=2.4, scale="pop", erode=0.85, rot=False, spin=[0, 0], fade=[0.05, 0.4]),
    puff("droplet", at="origin", n=12, blend="mix", colors=["#d01828", "#600010"], size=[0.14, 0.26], life=0.7, emit="ring",
         emit_r=1.4, inner=0.9, speed=[1, 2], dir=[0, 1, 0], spread=10, gravity=[0, -9, 0], radial=[-6, -4], y=1.6, scale="const",
         erode=0.2),
    wave(at="origin", size_rk=1.0, life=0.45, colors=["#a00818", "#ff8080"], size=1.8),
]
S["selena.E"] = [
    dict(type="beam", width=1.1, life=0.32, colors=["#a00c18", "#ffe8e0"], scroll=9.0, y=0.7, erode=0.7),
    puff("wisp", at="mid", n=16, blend="mix", emit="line", line_w=0.4, colors=["#6a0812cc", "#200004aa"], size=[0.7, 1.2],
         life=0.8, speed=[0.2, 0.8], dir=[0, 1, 0], spread=40, y=0.6, erode=0.8),
    sparks(at="to", n=16, speed=(6, 10), dir=(0, 0.3, 1), spread=70, colors=("#fff0d8", "#ff3344")),
    puff("droplet", at="to", n=10, blend="mix", colors=["#c01424", "#5a0010"], size=[0.26, 0.44], life=0.55, speed=[2.5, 5],
         dir=[0, 0.8, 1], spread=60, gravity=[0, -16, 0], scale="const", erode=0.25),
]
# 圣裁狂舞：引导期间每 0.35 秒在身边转一圈血锯（区域每跳都放一次 .tick）
S["selena.R"] = [
    wave(at="origin", size_rk=1.2, life=0.5, colors=["#900818", "#ff7080"]),
    smoke(at="origin", n=10, colors=["#5a0610", "#1a0004aa"], size=[1.2, 2.0], speed=[2, 4], dir=[0, 0.2, 0], spread=90, y=0.4),
]
S["selena.R.tick"] = {"every": 0.35, "layers": [
    arc(at="center", arc=200, r_in=0.64, r_out=1.0, sweep=0.12, life=0.3, colors=["#b00c1c", "#ff7080"], tilt=-5, y=0.8, yaw_ofs=0, rand=True),
    sparks(at="center", n=8, speed=(6, 9), dir=(0, 0.2, 1), spread=180, colors=("#ffe8d0", "#ff3344"), y=0.8),
    puff("droplet", at="center", n=5, blend="mix", colors=["#c01424", "#5a0010"], size=[0.14, 0.24], life=0.5, speed=[3, 5],
         dir=[0, 0.6, 0], spread=90, gravity=[0, -16, 0], scale="const", erode=0.2, hq=True),
]}

# ========================================================================= 莉拉 lila
# 低语与疯狂：紫黑烟丝、碎裂的玻璃、向内塌缩的黑洞。烟是"混合"不是发光。
S["lila.Q"] = [
    dict(type="beam", width=1.0, life=0.45, colors=["#5a1a9a", "#f0d0ff"], scroll=8.0, y=1.0, erode=0.8, intensity=1.3),
    puff("wisp", at="mid", n=22, emit="line", line_w=0.5, colors=["#b070ff", "#3a1060"], size=[0.7, 1.2], life=0.75,
         speed=[0.3, 1.0], dir=[0, 1, 0], spread=50, y=1.0, erode=0.8, intensity=0.8, spin=[-90, 90]),
    puff("wisp", at="mid", n=10, emit="line", line_w=0.6, blend="mix", colors=["#1a0828cc", "#0a0410aa"], size=[1.0, 1.6],
         life=0.9, speed=[0.2, 0.6], dir=[0, 1, 0], spread=50, y=0.8, erode=0.85),
    puff("glint", at="to", n=6, colors=["#ffffff", "#c890ff"], size=[0.4, 0.8], life=0.45, emit="sphere", emit_r=0.8,
         speed=[0, 0.4], y=1.0, scale="pop", erode=0.0, fade=[0.0, 0.6]),
    puff("orb", at="origin", n=1, colors=["#e8d0ff", "#b070ff"], size=[1.3, 1.3], life=0.25, speed=[0, 0], y=1.0, scale="pop",
         erode=0.6, rot=False),
]
# 噬语烙印：紫烟和碎玻璃从四周吸进目标，地上的波纹往里收（不用法阵）
S["lila.W"] = [
    puff("wisp", at="center", n=16, colors=["#c080ff", "#4a1a7a"], size=[0.7, 1.2], life=0.8, emit="sphere", emit_rk=1.4,
         speed=[0.5, 1], radial=[-6, -4], y=0.9, erode=0.8, intensity=0.9, spin=[-120, 120]),
    puff("wisp", at="center", n=8, blend="mix", colors=["#14061ecc", "#0a0410aa"], size=[1.0, 1.5], life=0.9, emit="sphere",
         emit_rk=0.6, speed=[0.2, 0.5], y=0.7, erode=0.85),
    puff("shard", at="center", n=12, colors=["#e8c8ff", "#9a50e0"], size=[0.3, 0.55], life=0.55, emit="ring", emit_rk=1.6,
         inner=0.8, speed=[0.5, 1], radial=[-12, -9], y=1.0, scale="shrink", erode=0.3),
    decal("ripple", at="center", size_rk=1.6, life=0.8, colors=["#8a40d0", "#f0d0ff"], grow=[1.5, 0.5, 0.6], erode=0.9),
    puff("glint", at="center", n=1, colors=["#ffffff", "#d9a6ff"], size=[1.4, 1.4], life=0.3, speed=[0, 0], y=1.1, scale="pop",
         erode=0.0, rot=False, delay=0.45),
]
# 虚步：原地碎成玻璃片，落点从烟里拼回来
S["lila.E"] = [
    puff("shard", at="from", n=16, colors=["#e8c8ff", "#9a50e0"], size=[0.35, 0.7], life=0.7, speed=[2, 5], dir=[0, 0.5, 0],
         spread=90, gravity=[0, -6, 0], scale="shrink", erode=0.4),
    puff("wisp", at="from", n=10, colors=["#a060e0", "#2a0a40"], size=[0.8, 1.3], life=0.7, speed=[0.3, 1], y=0.8, erode=0.8,
         intensity=0.8),
    puff("wisp", at="mid", n=10, emit="line", line_w=0.3, colors=["#7a3ab0", "#1a0828"], size=[0.5, 0.9], life=0.5,
         speed=[0.1, 0.4], y=0.9, erode=0.85, intensity=0.7),
    puff("wisp", at="to", n=12, colors=["#c080ff", "#3a1060"], size=[0.8, 1.3], life=0.6, speed=[1.5, 3], radial=[-6, -4],
         emit="sphere", emit_r=1.4, y=0.8, erode=0.8, intensity=0.9),
    puff("glint", at="to", n=1, colors=["#ffffff", "#d9a6ff"], size=[1.6, 1.6], life=0.3, speed=[0, 0], y=1.0, scale="pop",
         erode=0.0, rot=False),
]
# 疯狂降临：地上一个吞光的黑洞，紫烟和碎片绕着往里卷
S["lila.R"] = [
    decal("smoke", at="center", size_rk=1.1, life=3.6, colors=["#05010aee", "#2a1040"], blend="mix", spin=0.7, grow=[0.2, 1.0, 0.5],
          erode=0.5, frames=1, y=0.05),
    decal("ripple", at="center", size_rk=1.1, life=3.6, colors=["#5a2090", "#d0a0ff"], spin=-0.8, grow=[1.5, 1.0, 0.5], erode=0.85,
          alpha=0.4, y=0.08),
    puff("shard", at="center", n=18, colors=["#e8c8ff", "#9a50e0"], size=[0.3, 0.6], life=0.9, emit="ring", emit_rk=1.0, inner=0.7,
         speed=[0.5, 1], radial=[-14, -10], tangent=[8, 10], y=0.8, scale="shrink", erode=0.3),
    puff("orb", at="center", n=1, blend="mix", colors=["#000000ee", "#1a0828cc"], size=[2.2, 2.2], life=0.6, speed=[0, 0], y=0.9,
         scale="pop", erode=0.7, rot=False),
]
S["lila.R.tick"] = {"every": 0.5, "layers": [
    puff("wisp", at="center", n=10, colors=["#a060e0", "#2a0a40"], size=[1.0, 1.8], life=0.9, emit="ring", intensity=0.75,
         emit_rk=1.0, inner=0.5, speed=[0.2, 0.5], radial=[-8, -6], tangent=[6, 9], y=0.5, erode=0.85, spin=[-120, 120]),
    puff("glint", at="center", n=4, colors=["#ffffff", "#b070ff"], size=[0.3, 0.6], life=0.4, emit="sphere", emit_rk=0.7,
         speed=[0, 0], y=1.0, scale="pop", erode=0.0, hq=True),
]}

# ========================================================================= 布拉姆 bram
# 沉船与锚链：海水飞溅、铁锈火花、锚链。蓝绿和铁灰。
S["bram.Q"] = [
    arc(arc=115, r_in=0.6, r_out=1.0, sweep=0.11, life=0.35, colors=["#2a6a88", "#8ad4f0"], tilt=-4, intensity=0.9),
    puff("droplet", at="front", n=20, blend="add", colors=["#c8f0ff", "#3a8ab0"], size=[0.2, 0.42], life=0.7, speed=[4, 8],
         dir=[0, 0.8, 1], spread=60, gravity=[0, -14, 0], scale="const", erode=0.3),
    sparks(at="front", n=12, speed=(5, 9), dir=(0, 0.3, 1), spread=60, colors=("#ffe0b0", "#c06020")),
    decal("ripple", at="front", size=1.8, life=0.8, colors=["#3a8ab0", "#e0f8ff"], grow=[0.3, 1.0, 0.5], erode=0.8),
]
S["bram.Q.反向回摆"] = [
    arc(at="origin", arc=340, r_in=0.62, r_out=1.0, sweep=0.18, life=0.42, colors=["#2a6a88", "#8ad4f0"], intensity=0.9, flip=True, tilt=-4),
    puff("droplet", at="origin", n=26, blend="add", colors=["#c8f0ff", "#3a8ab0"], size=[0.2, 0.42], life=0.8, emit="ring",
         emit_rk=0.7, inner=0.4, speed=[5, 8], dir=[0, 1, 0], spread=50, radial=[6, 10], gravity=[0, -14, 0], scale="const",
         erode=0.3),
    wave(at="origin", size_rk=1.15, life=0.5, colors=["#2a7aa0", "#e0f8ff"]),
    decal("ripple", at="origin", size_rk=1.0, life=1.0, colors=["#2a6a88", "#d0f0ff"], grow=[0.2, 1.0, 0.6], erode=0.8),
]
S["bram.W"] = [
    dict(type="beam", sky=True, at="origin", height=7.0, width=0.6, tex="chainrow", blend="mix", colors=["#3a4248", "#a0aab0"],
         scroll=-14.0, life=0.5, erode=0.3, tile=6.0, y=0.0),
    wave(at="origin", size_rk=1.0, life=0.6, colors=["#2a6a88", "#c8f0ff"]),
    decal("ripple", at="origin", size_rk=1.0, life=2.6, colors=["#1a4a60", "#a0e0ff"], grow=[0.4, 1.0, 0.8], erode=0.7, alpha=0.35),
]
S["bram.W.tick"] = {"every": 0.5, "layers": [
    puff("droplet", at="center", n=10, blend="add", colors=["#a0e0ff", "#2a6a88"], size=[0.16, 0.32], life=0.7, emit="ring",
         emit_rk=1.0, inner=0.8, speed=[0.4, 1], radial=[-8, -6], dir=[0, 1, 0], spread=20, gravity=[0, -4, 0], y=0.4,
         scale="const", erode=0.3),
    puff("wisp", at="center", n=6, blend="mix", colors=["#2a5a70aa", "#0a1a24aa"], size=[1.0, 1.6], life=0.8, emit="ring",
         emit_rk=1.0, inner=0.6, speed=[0.1, 0.3], radial=[-6, -4], tangent=[4, 6], y=0.3, erode=0.85, hq=True),
]}
S["bram.E"] = [
    dict(type="beam", width=0.8, life=0.45, tex="chainrow", blend="mix", colors=["#3a4248", "#a0aab0"], scroll=0.0, y=0.25, erode=0.6),
    sparks(at="mid", n=20, emit="line", line_w=0.3, speed=(3, 6), dir=(0, 1, -0.4), spread=40, colors=("#ffe8c0", "#d07030"), y=0.2),
    puff("droplet", at="to", n=22, blend="add", colors=["#c8f0ff", "#3a8ab0"], size=[0.22, 0.46], life=0.8, emit="ring", emit_r=1.0,
         inner=0.5, speed=[5, 9], dir=[0, 1, 0], spread=40, radial=[5, 8], gravity=[0, -15, 0], scale="const", erode=0.3, delay=0.18),
    wave(at="to", size=2.6, life=0.45, colors=["#2a7aa0", "#e0f8ff"], delay=0.18),
    decal("crack", at="to", size=2.4, life=1.6, colors=["#10202a", "#a0e0ff"], blend="mix", erode=0.9, delay=0.18),
]
S["bram.R"] = [
    dict(type="beam", sky=True, at="center", height=16.0, width=1.0, tex="chainrow", blend="mix", colors=["#30383e", "#9aa4aa"],
         scroll=-30.0, life=0.45, erode=0.2, tile=12.0, y=0.0),
    wave(at="center", size_rk=1.3, life=0.55, colors=["#2a7aa0", "#f0fbff"], delay=0.05),
    puff("droplet", at="center", n=40, blend="add", colors=["#e0f8ff", "#3a8ab0"], size=[0.3, 0.6], life=1.0, emit="ring",
         emit_rk=0.4, inner=0.1, speed=[7, 13], dir=[0, 1, 0], spread=35, radial=[4, 8], gravity=[0, -16, 0], scale="const",
         erode=0.3, delay=0.04),
    smoke(at="center", n=14, colors=["#5a7080", "#20303acc"], size=[1.6, 2.6], speed=[3, 6], dir=[0, 0.3, 0], spread=90,
          damping=[3, 5], y=0.3, delay=0.05),
    decal("crack", at="center", size_rk=1.1, life=2.4, colors=["#0a141a", "#80d0ff"], blend="mix", erode=0.9, delay=0.05),
    decal("ripple", at="center", size_rk=1.4, life=1.3, colors=["#2a6a88", "#d0f4ff"], grow=[0.3, 1.0, 0.9], erode=0.8, delay=0.1),
    light(at="center", energy=2.4, life=0.35, colors=["#a0e0ff"]),
]

# ========================================================================= 卢坎 lucan
# 赌徒枪手：枪口火、硝烟、飞散的扑克牌和筹码。金色与暗红。
S["lucan.Q"] = [
    dict(type="beam", width=0.22, life=0.16, colors=["#ffa030", "#fff4d0"], scroll=30.0, y=1.0, erode=0.3, intensity=1.4),
    puff("flame", at="origin", n=6, colors=["#fff0c0", "#ff9020", "#80200000"], size=[0.6, 1.0], life=0.16, speed=[3, 6],
         dir=[0, 0.1, 1], spread=12, y=1.0, scale="pop", erode=0.5, rot=False, spin=[0, 0]),
    smoke(at="origin", n=6, colors=["#8a8070", "#3a342ccc"], size=[0.5, 0.9], speed=[0.8, 2], dir=[0, 0.4, 1], spread=30,
          life=0.8, y=1.0),
    puff("cards", at="to", n=6, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.35, 0.5], life=0.9, speed=[2, 4],
         dir=[0, 1, 0], spread=70, gravity=[0, -5, 0], spin=[-360, 360], scale="const", erode=0.5, y=1.0),
]
S["lucan.W"] = [
    puff("cards", at="origin", n=12, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.4, 0.55], life=1.1, emit="ring", emit_r=1.0,
         inner=0.7, speed=[1, 2], dir=[0, 1, 0], spread=10, tangent=[6, 8], gravity=[0, -1, 0], spin=[-200, 200], scale="const",
         erode=0.5, y=0.8),
    puff("glint", at="origin", n=8, colors=["#ffffff", "#ffd868"], size=[0.4, 0.7], life=0.5, emit="sphere", emit_r=1.0,
         speed=[0, 0.4], y=1.3, scale="pop", erode=0.0, hq=True),
    puff("orb", at="origin", n=1, colors=["#ffe8a0", "#e0b040"], size=[2.0, 2.0], life=0.35, speed=[0, 0], y=1.0, scale="pop",
         erode=0.7, rot=False),
]
S["lucan.E"] = [
    decal("ring", at="center", size_rk=1.0, life=5.0, colors=["#8a6018", "#ffe0a0"], grow=[0.3, 1.0, 0.25], erode=0.5, alpha=0.6,
          y=0.09),
    puff("cards", at="center", n=16, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.4, 0.6], life=0.9, emit="sphere",
         emit_rk=0.3, speed=[3, 6], dir=[0, 1, 0], spread=60, gravity=[0, -8, 0], spin=[-360, 360], scale="const", erode=0.5),
    puff("cards", at="center", n=12, blend="mix", align="ground", colors=["#fff4e0", "#e0c090"], size=[0.45, 0.6], life=5.0,
         emit="sphere", emit_rk=0.8, speed=[0, 0], y=0.06, spin=[0, 0], scale="const", erode=0.3, fade=[0.05, 0.15], hq=True),
    wave(at="center", size_rk=1.0, life=0.5, colors=["#c8a040", "#fff0c0"]),
]
# 赌桌领域：桌面上的牌不时翻起、筹码弹起闪光（区域每跳都放一次 .tick）
S["lucan.E.tick"] = {"every": 0.6, "layers": [
    puff("cards", at="center", n=3, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.4, 0.55], life=0.8, emit="sphere",
         emit_rk=0.8, speed=[2, 3], dir=[0, 1, 0], spread=20, gravity=[0, -7, 0], spin=[-400, 400], scale="const", erode=0.5, y=0.1),
    puff("glint", at="center", n=3, colors=["#ffffff", "#ffd868"], size=[0.3, 0.5], life=0.4, emit="sphere", emit_rk=0.8,
         speed=[0, 0.2], y=0.5, scale="pop", erode=0.0, hq=True),
]}
S["lucan.R"] = [
    dict(type="beam", sky=True, at="center", height=18.0, width=0.6, colors=["#ffb040", "#fffbe0"], scroll=-40, life=0.22, erode=0.3),
    puff("flame", at="center", n=12, colors=["#fff4d0", "#ffa030", "#80200000"], size=[1.2, 2.2], life=0.4, emit="sphere",
         emit_rk=0.25, speed=[3, 7], dir=[0, 1, 0], spread=70, y=0.4, scale="pop", erode=0.6),
    smoke(at="center", n=16, colors=["#6a6050", "#2a2420cc"], size=[1.4, 2.4], speed=[3, 6], dir=[0, 0.4, 0], spread=90,
          damping=[3, 5], life=1.2, y=0.4, delay=0.05),
    puff("cards", at="center", n=24, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.45, 0.65], life=1.3, emit="sphere",
         emit_rk=0.2, speed=[5, 10], dir=[0, 1, 0], spread=75, gravity=[0, -7, 0], spin=[-500, 500], scale="const", erode=0.5),
    sparks(at="center", n=30, speed=(8, 14), dir=(0, 1, 0), spread=80, colors=("#fff4d0", "#ffa030"), y=0.3),
    decal("crack", at="center", size_rk=0.9, life=2.0, colors=["#1a1008", "#ffb040"], blend="mix", erode=0.9),
    light(at="center", energy=3.0, life=0.3, colors=["#ffc060"]),
]


# The rest of the roster lives in tools/fx-kit/heroes/*.py (run in name order, sharing the helpers and S above).
import glob as _glob
for _f in sorted(_glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)), "heroes", "*.py"))):
    exec(compile(open(_f, encoding="utf-8").read(), _f, "exec"), globals())


def main():
    data = {"_doc": "Per-skill effect recipes for src/gameplay/fx_kit.gd, generated by tools/fx-kit/recipes.py. "
                    "Key: <hero id>.<skill key>[.<skill name> for recasts / form skills][.tick for zones and channels].",
            "skills": S}
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    print("wrote", len(S), "recipes")


if __name__ == "__main__":
    main()
