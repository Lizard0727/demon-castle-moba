# ========================================================================= 阿尔德里克 aldric
# 守灯人：灯油火苗、铁链擦出的火花、像灯罩纸一样透出来的暖黄光。不用光圈符文。
S["aldric.Q"] = [
    arc(arc=110, r_in=0.55, r_out=1.0, sweep=0.12, life=0.34, colors=["#c87a20", "#ffe0a0"], tilt=-5, intensity=0.85),
    puff("flame", at="front", n=14, colors=["#ffcf80", "#ffa030", "#80300000"], size=[0.5, 0.9], life=0.45, emit="sphere",
         emit_rk=0.4, speed=[2, 4], dir=[0, 1, 0.6], spread=50, y=0.9, scale="pop", erode=0.6),
    sparks(at="front", n=16, speed=(5, 9), dir=(0, 0.5, 1), spread=60, colors=("#fff4d0", "#ff8a20")),
    light(at="front", energy=1.8, life=0.3, colors=["#ffb050"]),
]
S["aldric.W"] = [
    puff("flame", at="origin", n=5, colors=["#ffcf80", "#ffa030", "#80300000"], size=[0.5, 0.8], life=0.18, speed=[3, 5],
         dir=[0, 0.1, 1], spread=15, y=1.0, scale="pop", erode=0.5),
    sparks(at="origin", n=10, speed=(4, 7), dir=(0, 0.2, 1), spread=35, colors=("#fff0c0", "#ff9030"), y=1.0),
]
S["aldric.W.proj"] = [
    head("shard", size=0.5, colors=["#d8d0c0", "#8a7a60"], blend="mix", spin=[-600, 600], erode=0.1),
    trail("spark", n=20, life=0.22, size=(0.08, 0.16), colors=["#fff0c0", "#ff8a20"], align="velocity", erode=0.0),
    trail("smoke", n=8, life=0.5, size=(0.25, 0.45), colors=["#5a4a38aa", "#201810aa"], blend="mix", scale="grow", erode=0.8, hq=True),
]
S["aldric.W.hit"] = [
    sparks(at="center", n=20, speed=(5, 10), dir=(0, 0.6, 0), spread=100, colors=("#fff4d0", "#ff8a20"), y=1.0),
    puff("shard", at="center", n=4, blend="mix", colors=["#d8d0c0", "#6a5a48"], size=[0.4, 0.55], life=0.6, speed=[2, 4],
         dir=[0, 1, 0], spread=80, gravity=[0, -12, 0], spin=[-500, 500], scale="const", erode=0.2, y=1.0),
    puff("flame", at="center", n=6, colors=["#ffcf80", "#ffa030", "#80300000"], size=[0.5, 0.9], life=0.3, emit="sphere",
         emit_r=0.3, speed=[1, 3], y=1.0, scale="pop", erode=0.6),
]
# 光幕守护：周围亮起一圈像纸灯罩透出的暖光，火星往上飘
S["aldric.E"] = [
    decal("smoke", at="center", size_rk=1.0, life=1.2, colors=["#2a1404", "#a06020"], grow=[0.6, 1.0, 0.3], erode=0.55, alpha=0.3),
    puff("wisp", at="center", n=10, colors=["#ffd890", "#8a4a10"], size=[0.9, 1.5], life=1.1, emit="ring", emit_rk=0.9, inner=0.8,
         speed=[0.6, 1.4], dir=[0, 1, 0], spread=10, y=0.4, erode=0.85, intensity=0.35, spin=[-30, 30]),
    puff("flame", at="center", n=16, colors=["#ffcf80", "#ffa030", "#80300000"], size=[0.18, 0.32], life=1.2, emit="ring",
         emit_rk=0.9, inner=0.8, speed=[1, 2], dir=[0, 1, 0], spread=15, y=0.5, scale="shrink", erode=0.4),
    light(at="center", energy=1.4, life=0.5, colors=["#ffc060"]),
]
# 点亮领域：脚下的灯一下子烧旺，之后火星和暖光一直在圈里飘
S["aldric.R"] = [
    puff("flame", at="center", n=20, colors=["#ffcf80", "#ffa030", "#80300000"], size=[1.0, 1.9], life=0.6, emit="sphere",
         emit_r=0.6, speed=[3, 6], dir=[0, 1, 0], spread=30, y=0.3, scale="pop", erode=0.6),
    wave(at="center", size_rk=1.0, life=0.6, colors=["#c87a20", "#ffe8b0"], alpha=0.6),
    decal("smoke", at="center", size_rk=1.0, life=1.6, colors=["#2a1404", "#a06020"], grow=[0.3, 1.0, 0.5], erode=0.55, alpha=0.3),
    light(at="center", energy=3.0, life=0.6, colors=["#ffb050"]),
]
S["aldric.R.tick"] = {"every": 0.5, "layers": [
    puff("flame", at="center", n=10, colors=["#ffcf80", "#ff9a30", "#80300000"], size=[0.16, 0.3], life=1.1, emit="sphere",
         emit_rk=0.9, speed=[0.6, 1.4], dir=[0, 1, 0], spread=20, y=0.2, scale="shrink", erode=0.4),
    puff("wisp", at="center", n=4, colors=["#ffd890", "#a86010"], size=[1.2, 2.0], life=1.2, emit="ring", emit_rk=1.0, inner=0.85,
         speed=[0.2, 0.5], dir=[0, 1, 0], spread=10, y=0.3, erode=0.85, intensity=0.45, hq=True),
]}

# ========================================================================= 奥瑞恩 orrin
# 深海猎手：声呐水波、气泡、暗绿浮游光点。
S["orrin.Q"] = [
    decal("ripple", at="origin", size=2.2, life=0.5, colors=["#106a60", "#b0fff0"], grow=[0.3, 1.0, 0.4], erode=0.8),
]
S["orrin.Q.proj"] = [
    head("ring", size=1.4, colors=["#c0fff4", "#30c8b0"], scale="grow", life=0.3, amount=4, spin=[0, 0], erode=0.5, intensity=0.8),
    trail("bubble", n=26, life=0.7, size=(0.12, 0.28), colors=["#d0fff8", "#30a898"], scale="const", erode=0.1, speed=[0.3, 1.0],
          gravity=[0, 1.5, 0]),
    trail("glint", n=10, life=0.8, size=(0.1, 0.2), colors=["#a0ffb0", "#2a8a50"], scale="pop", erode=0.0, hq=True),
]
S["orrin.Q.hit"] = [
    puff("bubble", at="center", n=12, colors=["#d0fff8", "#30a898"], size=[0.15, 0.35], life=0.8, emit="sphere", emit_r=0.4,
         speed=[1, 3], dir=[0, 1, 0], spread=80, gravity=[0, 2, 0], y=1.0, scale="const", erode=0.1),
    wave(at="center", size=2.0, life=0.35, colors=["#1a8a7a", "#c0fff4"], y=1.0, alpha=0.6),
]
S["orrin.W"] = [
    puff("bubble", at="origin", n=24, colors=["#d0fff8", "#30a898"], size=[0.15, 0.4], life=1.2, emit="sphere", emit_r=0.8,
         speed=[0.5, 1.5], dir=[0, 1, 0], spread=30, gravity=[0, 2, 0], y=0.4, scale="const", erode=0.1),
    puff("wisp", at="origin", n=10, blend="mix", colors=["#0a3a34cc", "#02100eaa"], size=[1.0, 1.6], life=1.0, emit="sphere",
         emit_r=0.6, speed=[0.2, 0.6], y=0.8, erode=0.85),
    decal("ripple", at="origin", size=2.6, life=0.8, colors=["#106a60", "#b0fff0"], grow=[0.3, 1.0, 0.6], erode=0.8),
]
S["orrin.E"] = [   # 设陷阱时只在地上荡一下水纹
    decal("ripple", at="center", size_rk=1.0, life=0.6, colors=["#0a4a44", "#80e0d0"], grow=[0.3, 1.0, 0.5], erode=0.85, alpha=0.6),
]
S["orrin.E.trigger"] = [
    puff("droplet", at="center", n=30, colors=["#8ad8d0", "#2a9a8a"], size=[0.25, 0.5], life=0.9, emit="sphere", emit_rk=0.3,
         speed=[6, 11], dir=[0, 1, 0], spread=25, gravity=[0, -16, 0], scale="const", erode=0.3),
    puff("bubble", at="center", n=14, colors=["#d0fff8", "#30a898"], size=[0.15, 0.35], life=1.0, emit="sphere", emit_rk=0.7,
         speed=[0.5, 1.5], dir=[0, 1, 0], spread=30, gravity=[0, 2, 0], y=0.3, scale="const", erode=0.1),
    wave(at="center", size_rk=1.3, life=0.5, colors=["#1a8a7a", "#c0fff4"], alpha=0.6),
    decal("ripple", at="center", size_rk=1.2, life=1.0, colors=["#0a4a44", "#b0fff0"], grow=[0.3, 1.0, 0.7], erode=0.8),
]
S["orrin.R"] = [
    puff("bubble", at="mid", n=30, emit="line", line_w=0.5, colors=["#d0fff8", "#30a898"], size=[0.15, 0.35], life=0.9,
         speed=[0.3, 1.2], dir=[0, 1, 0], spread=40, gravity=[0, 2, 0], y=0.6, scale="const", erode=0.1),
    puff("wisp", at="mid", n=14, emit="line", line_w=0.4, blend="mix", colors=["#0a3a34cc", "#02100eaa"], size=[0.8, 1.3],
         life=0.7, speed=[0.1, 0.4], y=0.7, erode=0.85),
]
S["orrin.R.land"] = [
    puff("droplet", at="center", n=26, colors=["#8ad8d0", "#2a9a8a"], size=[0.22, 0.45], life=0.8, emit="ring", emit_r=0.8,
         inner=0.4, speed=[5, 9], dir=[0, 1, 0], spread=40, radial=[5, 8], gravity=[0, -15, 0], scale="const", erode=0.3),
    wave(at="center", size_rk=1.2, life=0.45, colors=["#1a8a7a", "#c0fff4"], alpha=0.6),
    motes(at="center", n=12, colors=["#c0ffb0", "#2a8a50"], size=[0.12, 0.25], life=1.0, emit_rk=0.8, hq=True),
    decal("ripple", at="center", size_rk=1.2, life=0.9, colors=["#0a4a44", "#b0fff0"], grow=[0.3, 1.0, 0.6], erode=0.8),
]

# ========================================================================= 哈罗德 harold
# 守塔人：灯塔光柱里飘着灰尘颗粒，信号弹拖着红烟。
S["harold.Q"] = [
    beam(width=1.0, life=0.3, colors=["#5ad8f0", "#ffffff"], scroll=14.0, y=1.0, erode=0.5, intensity=1.3),
    beam(width=2.0, life=0.4, colors=["#1a6a80", "#a0f0ff"], scroll=6.0, y=1.0, erode=0.85, intensity=0.5),
    puff("star", at="mid", n=24, emit="line", line_w=0.5, colors=["#ffffff", "#a0f0ff"], size=[0.08, 0.16], life=0.7,
         speed=[0.05, 0.3], spread=180, y=1.0, scale="pop", erode=0.0),
    sparks(at="to", n=10, speed=(3, 6), dir=(0, 0.6, 1), spread=70, colors=("#ffffff", "#5ad8f0"), y=1.0),
    light(at="origin", energy=1.6, life=0.25, colors=["#a0f0ff"]),
]
S["harold.W"] = [
    puff("flame", at="origin", n=5, colors=["#ffb890", "#ff5040", "#60100000"], size=[0.4, 0.7], life=0.2, speed=[2, 4],
         dir=[0, 0.4, 1], spread=20, y=1.0, scale="pop", erode=0.5),
]
S["harold.W.proj"] = [
    head("flame", size=0.6, colors=["#ffc090", "#ff5a40"], erode=0.4),
    trail("smoke", n=26, life=0.9, size=(0.3, 0.7), colors=["#d06058cc", "#40101099"], blend="mix", scale="grow", erode=0.75),
    trail("spark", n=14, life=0.3, size=(0.08, 0.14), colors=["#fff0c0", "#ff6040"], align="velocity", erode=0.0, gravity=[0, -6, 0]),
]
S["harold.W.hit"] = [
    puff("flame", at="center", n=14, colors=["#ffc090", "#ff5a40", "#60100000"], size=[0.9, 1.6], life=0.4, emit="sphere",
         emit_rk=0.3, speed=[2, 5], dir=[0, 1, 0], spread=80, y=0.6, scale="pop", erode=0.6),
    sparks(at="center", n=26, speed=(6, 12), dir=(0, 1, 0), spread=80, colors=("#fff4d0", "#ff6040"), y=0.6),
    smoke(at="center", n=12, colors=["#b05048cc", "#30101099"], size=[1.2, 2.2], speed=[1, 3], life=1.4, y=0.6),
    light(at="center", energy=3.0, life=0.4, colors=["#ff7050"]),
]
S["harold.W.tick"] = {"every": 0.5, "layers": [   # 信号弹烧完的那片地：红烟和火星慢慢往上飘
    puff("smoke", at="center", n=4, blend="mix", colors=["#a04840aa", "#20080888"], size=[1.2, 2.0], life=1.4, emit="sphere",
         emit_rk=0.7, speed=[0.3, 0.8], dir=[0, 1, 0], spread=20, y=0.2, scale="grow", erode=0.8),
    puff("flame", at="center", n=6, colors=["#fff0d0", "#ff6040", "#60100000"], size=[0.12, 0.22], life=0.9, emit="sphere",
         emit_rk=0.7, speed=[0.6, 1.4], dir=[0, 1, 0], spread=20, y=0.2, scale="shrink", erode=0.4, hq=True),
]}
S["harold.E"] = [
    beam(sky=True, at="center", height=8.0, width=0.5, colors=["#5ad8f0", "#ffffff"], scroll=-10, life=0.4, erode=0.5, y=0.0),
    puff("star", at="center", n=10, colors=["#ffffff", "#a0f0ff"], size=[0.1, 0.2], life=0.8, emit="sphere", emit_r=0.8,
         speed=[0.1, 0.4], y=1.2, scale="pop", erode=0.0),
]
S["harold.R"] = [
    beam(width=2.4, life=0.55, colors=["#5ad8f0", "#ffffff"], scroll=20.0, y=1.0, erode=0.45, intensity=1.5),
    beam(width=4.2, life=0.7, colors=["#0a4a60", "#80e8ff"], scroll=8.0, y=1.0, erode=0.85, intensity=0.45),
    puff("star", at="mid", n=40, emit="line", line_w=1.0, colors=["#ffffff", "#a0f0ff"], size=[0.1, 0.22], life=0.9,
         speed=[0.05, 0.4], spread=180, y=1.0, scale="pop", erode=0.0),
    smoke(at="origin", n=8, colors=["#8aa0a8", "#30404888"], size=[1.0, 1.8], speed=[1, 2], life=1.0, y=1.0),
    light(at="origin", energy=3.2, life=0.5, colors=["#a0f0ff"]),
]

# ========================================================================= 维奥拉 viola
# 疫医：药液飞溅、绿色药泡、缝合线。
S["viola.Q"] = [
    puff("droplet", at="origin", n=6, colors=["#d0ffd8", "#3ab060"], size=[0.15, 0.28], life=0.35, speed=[2, 4],
         dir=[0, 0.4, 1], spread=30, gravity=[0, -10, 0], y=1.0, scale="const", erode=0.3),
]
S["viola.Q.proj"] = [
    head("needle", size=0.7, colors=["#f0fff4", "#80e0a0"], align="velocity", spin=[0, 0], rot=False, erode=0.0),
    trail("droplet", n=20, life=0.45, size=(0.1, 0.2), colors=["#d0ffd8", "#3ab060"], scale="const", erode=0.3, gravity=[0, -8, 0]),
    trail("bubble", n=8, life=0.6, size=(0.1, 0.2), colors=["#e0fff0", "#40c070"], scale="const", erode=0.1, gravity=[0, 1, 0], hq=True),
]
S["viola.Q.hit"] = [
    puff("droplet", at="center", n=14, colors=["#d0ffd8", "#2a9a50"], size=[0.18, 0.35], life=0.6, emit="sphere", emit_r=0.3,
         speed=[2, 5], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.3),
    puff("bubble", at="center", n=8, colors=["#e0fff0", "#40c070"], size=[0.15, 0.3], life=0.7, emit="sphere", emit_r=0.4,
         speed=[0.5, 1.5], gravity=[0, 1.5, 0], y=1.0, scale="const", erode=0.1),
]
S["viola.W"] = [
    decal("ink", at="center", size_rk=1.0, life=4.5, colors=["#1a5a30", "#80f0a0"], blend="add", erode=0.7, alpha=0.35,
          grow=[0.3, 1.0, 0.4]),
    puff("droplet", at="center", n=22, colors=["#d0ffd8", "#3ab060"], size=[0.2, 0.4], life=0.8, emit="sphere", emit_rk=0.2,
         speed=[4, 7], dir=[0, 1, 0], spread=60, gravity=[0, -14, 0], scale="const", erode=0.3),
]
S["viola.W.tick"] = {"every": 0.5, "layers": [
    puff("bubble", at="center", n=8, colors=["#e0fff0", "#40c070"], size=[0.15, 0.35], life=1.2, emit="sphere", emit_rk=0.8,
         speed=[0.4, 1.0], dir=[0, 1, 0], spread=15, gravity=[0, 1, 0], y=0.1, scale="const", erode=0.1),
    puff("glint", at="center", n=3, colors=["#ffffff", "#80f0a0"], size=[0.2, 0.35], life=0.5, emit="sphere", emit_rk=0.7,
         speed=[0.2, 0.5], dir=[0, 1, 0], y=0.8, scale="pop", erode=0.0, hq=True),
]}
S["viola.E"] = [
    puff("droplet", at="center", n=20, colors=["#d0ffd8", "#3ab060"], size=[0.2, 0.38], life=0.6, emit="sphere", emit_rk=0.6,
         speed=[1, 2], dir=[0, -1, 0], spread=10, gravity=[0, -18, 0], y=3.0, scale="const", erode=0.3),
    puff("bubble", at="center", n=14, colors=["#e0fff0", "#40c070"], size=[0.2, 0.45], life=1.0, emit="sphere", emit_rk=0.7,
         speed=[0.4, 1.0], dir=[0, 1, 0], spread=20, gravity=[0, 1, 0], y=0.2, scale="pop", erode=0.1, delay=0.2),
    decal("ink", at="center", size_rk=0.8, life=2.0, colors=["#0a2a10aa", "#2a5a34"], blend="mix", grow=[0.3, 1.0, 0.5], erode=0.85, delay=0.2),
]
# 复苏手术：缝针从身上往外飞一圈，绿色药雾升起
S["viola.R"] = [
    puff("needle", at="center", n=18, colors=["#f0fff4", "#80e0a0"], size=[0.5, 0.7], life=0.6, emit="ring", emit_r=0.8, inner=0.6,
         speed=[0.5, 1], radial=[10, 14], dir=[0, 0, 0], y=1.0, align="velocity", rot=False, spin=[0, 0], scale="const", erode=0.0),
    puff("wisp", at="center", n=16, colors=["#a0ffc0", "#1a6a3a"], size=[1.0, 1.8], life=1.2, emit="ring", emit_rk=0.7, inner=0.3,
         speed=[0.5, 1.2], dir=[0, 1, 0], spread=20, y=0.3, erode=0.8, intensity=0.6),
    puff("bubble", at="center", n=20, colors=["#e0fff0", "#40c070"], size=[0.15, 0.35], life=1.3, emit="sphere", emit_rk=0.8,
         speed=[0.4, 1.0], dir=[0, 1, 0], spread=20, gravity=[0, 1, 0], y=0.2, scale="const", erode=0.1),
    wave(at="center", size_rk=1.0, life=0.6, colors=["#2a9a50", "#d0ffd8"], alpha=0.6),
]

# ========================================================================= 吉迪恩 gideon
# 鸦人：黑色羽毛飘落、鸦影俯冲。
S["gideon.Q"] = [
    puff("feather", at="origin", n=6, blend="mix", colors=["#2a2834", "#0a0a10"], size=[0.35, 0.55], life=0.9, speed=[1, 3],
         dir=[0, 1, 1], spread=50, gravity=[0, -2, 0], y=1.0, spin=[-200, 200], scale="const", erode=0.3),
]
S["gideon.Q.proj"] = [
    head("wisp", size=1.0, colors=["#1a1820ee", "#05050aaa"], blend="mix", erode=0.6),
    head("feather", size=0.6, colors=["#3a3848", "#101018"], blend="mix", amount=2, spin=[-400, 400], erode=0.2),
    trail("feather", n=14, life=0.9, size=(0.25, 0.45), colors=["#2a2834", "#0a0a10"], blend="mix", scale="const", erode=0.3,
          gravity=[0, -1.5, 0], spin=[-200, 200]),
    trail("wisp", n=12, life=0.5, size=(0.4, 0.8), colors=["#9a8ac0", "#2a2040"], erode=0.85, intensity=0.5, hq=True),
]
S["gideon.Q.hit"] = [
    puff("feather", at="center", n=12, blend="mix", colors=["#2a2834", "#0a0a10"], size=[0.3, 0.5], life=1.1, emit="sphere",
         emit_r=0.4, speed=[2, 4], dir=[0, 1, 0], spread=90, gravity=[0, -2, 0], damping=[2, 3], y=1.0, spin=[-300, 300],
         scale="const", erode=0.3),
]
S["gideon.W"] = [
    puff("feather", at="center", n=18, blend="mix", colors=["#2a2834", "#0a0a10"], size=[0.3, 0.55], life=1.3, emit="sphere",
         emit_r=1.0, speed=[1, 3], dir=[0, 1, 0], spread=90, gravity=[0, -1.5, 0], damping=[1, 2], y=1.2, spin=[-200, 200],
         scale="const", erode=0.3),
    smoke(at="center", n=8, colors=["#1a1820cc", "#05050aaa"], size=[1.0, 1.8], speed=[0.5, 1.5], life=0.9, y=0.6),
]
S["gideon.E"] = [
    puff("feather", at="mid", n=20, emit="line", line_w=0.4, blend="mix", colors=["#2a2834", "#0a0a10"], size=[0.3, 0.5],
         life=1.1, speed=[0.5, 1.5], dir=[0, 1, 0], spread=90, gravity=[0, -1.5, 0], y=1.0, spin=[-250, 250], scale="const",
         erode=0.3),
    puff("wisp", at="mid", n=12, emit="line", line_w=0.3, blend="mix", colors=["#1a1820cc", "#05050aaa"], size=[0.7, 1.2],
         life=0.6, speed=[0.1, 0.4], y=0.9, erode=0.85),
]
# 终末鸦鸣：一团鸦影从天上扎下来，炸开一地黑羽
S["gideon.R"] = [
    puff("wisp", at="center", n=10, blend="mix", colors=["#0a0a10ee", "#05050aaa"], size=[1.2, 1.8], life=0.35, emit="sphere",
         emit_r=0.4, speed=[14, 18], dir=[0, -1, 0], spread=8, y=7.0, scale="shrink", erode=0.6),
    puff("feather", at="center", n=26, blend="mix", colors=["#2a2834", "#0a0a10"], size=[0.35, 0.6], life=1.4, emit="sphere",
         emit_r=0.4, speed=[4, 8], dir=[0, 1, 0], spread=80, gravity=[0, -2.5, 0], damping=[2, 3], y=0.6, spin=[-300, 300],
         scale="const", erode=0.3, delay=0.3),
    smoke(at="center", n=12, colors=["#2a2040cc", "#05050aaa"], size=[1.2, 2.2], speed=[2, 4], dir=[0, 0.3, 0], spread=90,
          life=1.0, y=0.4, delay=0.3),
    decal("ink", at="center", size_rk=1.6, life=1.8, colors=["#05050add", "#2a2040"], blend="mix", erode=0.9, delay=0.3),
    puff("glint", at="center", n=1, colors=["#ffffff", "#c0b0ff"], size=[1.8, 1.8], life=0.25, speed=[0, 0], y=1.0, scale="pop",
         erode=0.0, delay=0.3),
]

# ========================================================================= 玛拉 mara
# 墨笔书写：书法笔划（"混合"的黑墨，不发光）、纸屑、墨渍。
S["mara.Q"] = [
    arc(at="origin", arc=70, r_in_m=0.6, r_out_m=1.6, sweep=0.12, life=0.5, blend="mix", colors=["#0a0a18", "#3a3a80"], y=1.0,
        tilt=-20),
]
S["mara.Q.proj"] = [
    head("ink", size=0.7, colors=["#0a0a18ee", "#2a2a60"], blend="mix", erode=0.4),
    trail("droplet", n=22, life=0.6, size=(0.12, 0.25), colors=["#0a0a18", "#30307a"], blend="mix", scale="const", erode=0.3,
          gravity=[0, -9, 0]),
    trail("paper", n=6, life=0.8, size=(0.2, 0.32), colors=["#f0ece0", "#c8c0b0"], blend="mix", scale="const", erode=0.4,
          gravity=[0, -2, 0], spin=[-300, 300], hq=True),
]
S["mara.Q.hit"] = [
    puff("droplet", at="center", n=14, blend="mix", colors=["#0a0a18", "#30307a"], size=[0.2, 0.36], life=0.6, emit="sphere",
         emit_r=0.3, speed=[2, 5], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.3),
    decal("ink", at="center", size=2.0, life=1.4, colors=["#05050ccc", "#2a2a70"], blend="mix", erode=0.9),
]
S["mara.Q.tick"] = {"every": 0.5, "layers": [   # 墨池：墨烟一缕缕往上冒
    puff("wisp", at="center", n=5, blend="mix", colors=["#0a0a18cc", "#1a1a40aa"], size=[0.8, 1.4], life=1.0, emit="sphere",
         emit_rk=0.7, speed=[0.3, 0.8], dir=[0, 1, 0], spread=15, y=0.1, erode=0.85),
    puff("ink", at="center", n=2, blend="mix", align="ground", colors=["#05050ccc", "#2a2a60"], size=[0.6, 1.0], life=1.2,
         emit="sphere", emit_rk=0.7, speed=[0, 0], y=0.05, spin=[0, 0], scale="grow", erode=0.7, hq=True),
]}
S["mara.W"] = [
    decal("ink", at="center", size=2.6, life=2.0, colors=["#05050cdd", "#30307a"], blend="mix", erode=0.9, grow=[0.3, 1.0, 0.3]),
    puff("droplet", at="center", n=16, blend="mix", colors=["#0a0a18", "#30307a"], size=[0.2, 0.4], life=0.7, emit="sphere",
         emit_r=0.6, speed=[3, 6], dir=[0, 1, 0], spread=50, gravity=[0, -14, 0], y=0.3, scale="const", erode=0.3),
]
# 擦除：纸屑一下子被掀飞，墨迹被抹开
S["mara.E"] = [
    puff("paper", at="center", n=22, blend="mix", colors=["#f4f0e4", "#c8c0b0"], size=[0.3, 0.5], life=1.2, emit="sphere",
         emit_rk=0.6, speed=[3, 6], dir=[0, 1, 0], spread=80, gravity=[0, -3, 0], damping=[1, 2], y=0.6, spin=[-400, 400],
         scale="const", erode=0.4),
    smoke(at="center", n=12, colors=["#14142acc", "#05050caa"], size=[1.0, 1.8], speed=[1.5, 3], life=0.9, y=0.5),
    decal("ink", at="center", size_rk=1.2, life=1.6, colors=["#05050ccc", "#2a2a70"], blend="mix", erode=0.9),
    arc(at="center", arc=200, r_in=0.5, r_out=0.9, sweep=0.18, life=0.55, blend="mix", colors=["#0a0a18", "#3a3a80"], y=0.3,
        yaw_ofs=0),
]
# 终章·墨军：大片墨迹在地上晕开，纸页绕着转
S["mara.R"] = [
    decal("ink", at="center", size_rk=1.1, life=2.6, colors=["#04040add", "#12122a"], blend="mix", erode=0.9, grow=[0.2, 1.0, 0.6]),
    arc(at="center", arc=300, r_in=0.55, r_out=0.85, sweep=0.3, life=0.8, blend="mix", colors=["#0a0a18", "#4a4aa0"], y=0.3),
    puff("paper", at="center", n=28, blend="mix", colors=["#f4f0e4", "#c8c0b0"], size=[0.3, 0.55], life=1.8, emit="ring",
         emit_rk=0.8, inner=0.5, speed=[1, 2], dir=[0, 1, 0], spread=20, tangent=[6, 9], damping=[0.5, 1], y=0.8,
         spin=[-300, 300], scale="const", erode=0.4),
    puff("wisp", at="center", n=16, blend="mix", colors=["#0a0a18cc", "#1a1a40aa"], size=[1.4, 2.4], life=1.4, emit="ring",
         emit_rk=0.8, inner=0.3, speed=[0.4, 1], dir=[0, 1, 0], spread=20, y=0.3, erode=0.85),
]

# ========================================================================= 索恩 thorne
# 敲钟人：铜色钟声冲击波、灰白尘埃、钟体碎片。
S["thorne.Q"] = [   # 唤钟牵引：尘土和铜色波纹往身边收
    decal("ring", at="center", size_rk=1.0, life=0.6, colors=["#5a4418", "#b89850"], grow=[1.1, 0.3, 0.55], erode=0.9, alpha=0.4, y=0.12),
    puff("smoke", at="center", n=18, blend="mix", colors=["#b8b0a0aa", "#5a504888"], size=[0.8, 1.4], life=0.7, emit="ring",
         emit_rk=1.0, inner=0.8, speed=[0.5, 1], radial=[-14, -10], y=0.3, scale="shrink", erode=0.75),
    wave(at="center", size=2.4, life=0.4, colors=["#a07a30", "#fff0c0"], delay=0.45, alpha=0.6),
]
S["thorne.W"] = [
    wave(at="center", size_rk=1.0, life=0.5, colors=["#a07a30", "#fff0c0"], alpha=0.6),
    decal("ring", at="center", size_rk=1.0, life=4.0, colors=["#6a5020", "#e8c880"], grow=[0.8, 1.0, 0.3], erode=0.5, alpha=0.5, y=0.09),
    puff("smoke", at="center", n=14, blend="mix", colors=["#c8c0b0aa", "#6a605888"], size=[0.9, 1.5], life=1.0, emit="ring",
         emit_rk=1.0, inner=0.9, speed=[0.4, 1], dir=[0, 1, 0], spread=15, y=0.2, erode=0.8),
]
S["thorne.W.tick"] = {"every": 0.5, "layers": [   # 圣域的边上灰尘一直往上飘
    puff("smoke", at="center", n=5, blend="mix", colors=["#c8c0b099", "#6a605866"], size=[0.7, 1.2], life=1.1, emit="ring",
         emit_rk=1.0, inner=0.92, speed=[0.4, 0.9], dir=[0, 1, 0], spread=10, y=0.1, erode=0.85),
    puff("glint", at="center", n=3, colors=["#fff4d0", "#c8a050"], size=[0.15, 0.3], life=0.7, emit="ring", emit_rk=1.0, inner=0.9,
         speed=[0.4, 0.9], dir=[0, 1, 0], y=0.5, scale="pop", erode=0.0, hq=True),
]}
S["thorne.E"] = [
    decal("ring", at="center", size=2.4, life=1.2, colors=["#8a6a30", "#ffe8b0"], grow=[0.4, 1.0, 0.25], erode=0.5, alpha=0.8),
    puff("glint", at="center", n=6, colors=["#ffffff", "#e8c880"], size=[0.25, 0.45], life=0.5, emit="sphere", emit_r=0.8,
         speed=[0, 0.3], y=1.2, scale="pop", erode=0.0),
    puff("smoke", at="center", n=8, blend="mix", colors=["#c8c0b0aa", "#6a605888"], size=[0.6, 1.0], life=0.8, emit="ring",
         emit_r=1.0, inner=0.7, speed=[0.5, 1], dir=[0, 1, 0], spread=20, y=0.2, erode=0.8),
]
# 无声圣钟：一口钟砸下去，三道铜色声波接连推开，地面裂开，钟片飞溅
S["thorne.R"] = [
    wave(at="center", size_rk=1.1, life=0.55, colors=["#a07a30", "#fff4d0"], alpha=0.6),
    wave(at="center", size_rk=1.3, life=0.6, colors=["#8a6020", "#ffe8b0"], delay=0.12, alpha=0.6),
    wave(at="center", size_rk=1.5, life=0.65, colors=["#6a4a18", "#e8c880"], delay=0.24, alpha=0.6),
    puff("shard", at="center", n=16, colors=["#ffe8b0", "#a07a30"], size=[0.3, 0.55], life=0.9, emit="sphere", emit_r=0.6,
         speed=[6, 11], dir=[0, 1, 0], spread=70, gravity=[0, -16, 0], scale="const", erode=0.3, intensity=0.8),
    smoke(at="center", n=18, colors=["#c8c0b0aa", "#5a504888"], size=[1.4, 2.4], speed=[4, 7], dir=[0, 0.15, 0], spread=90,
          damping=[3, 5], life=1.2, y=0.3),
    decal("crack", at="center", size_rk=0.7, life=2.4, colors=["#140e06", "#5a4424"], blend="mix", erode=0.9),
    light(at="center", energy=3.0, life=0.4, colors=["#ffd890"]),
]

# ========================================================================= 妮可丝 nyx
# 潮语者：浪花、泡沫、水下触手的影子。
S["nyx.Q"] = [
    puff("droplet", at="origin", n=10, colors=["#8ad8d0", "#2ab8a8"], size=[0.2, 0.36], life=0.5, speed=[3, 6], dir=[0, 0.5, 1],
         spread=40, gravity=[0, -12, 0], y=0.8, scale="const", erode=0.3),
]
S["nyx.Q.proj"] = [
    head("wisp", size=1.6, colors=["#c0fff4", "#2ab8a8"], erode=0.6, intensity=0.8),
    trail("droplet", n=34, life=0.6, size=(0.18, 0.36), colors=["#8ad8d0", "#2ab8a8"], scale="const", erode=0.3, gravity=[0, -10, 0],
          speed=[1, 2.5], dir=[0, 1, 0], spread=70),
    trail("bubble", n=16, life=0.7, size=(0.1, 0.22), colors=["#ffffff", "#80e8d8"], scale="const", erode=0.1, gravity=[0, 1, 0]),
]
S["nyx.Q.hit"] = [
    puff("droplet", at="center", n=12, colors=["#8ad8d0", "#2ab8a8"], size=[0.2, 0.4], life=0.6, emit="sphere", emit_r=0.4,
         speed=[2, 5], dir=[0, 1, 0], spread=70, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.3),
]
S["nyx.W"] = [   # 涨潮接引：队友脚下涌起一股水
    puff("droplet", at="center", n=24, colors=["#8ad8d0", "#2ab8a8"], size=[0.2, 0.42], life=0.9, emit="ring", emit_r=0.8,
         inner=0.5, speed=[4, 7], dir=[0, 1, 0], spread=15, gravity=[0, -12, 0], scale="const", erode=0.3),
    puff("bubble", at="center", n=12, colors=["#ffffff", "#80e8d8"], size=[0.15, 0.3], life=1.0, emit="sphere", emit_r=0.8,
         speed=[0.5, 1.5], dir=[0, 1, 0], gravity=[0, 1, 0], y=0.4, scale="const", erode=0.1),
]
S["nyx.E"] = [   # 退潮牵引：一个往里转的漩涡
    decal("smoke", at="center", size_rk=1.1, life=1.0, colors=["#021a18bb", "#0a3a36"], blend="mix", grow=[1.0, 0.5, 0.8], spin=-3.0, erode=0.8),
    puff("droplet", at="center", n=24, colors=["#8ad8d0", "#2ab8a8"], size=[0.18, 0.34], life=0.8, emit="ring", emit_rk=1.0,
         inner=0.8, speed=[0.5, 1], radial=[-10, -7], tangent=[8, 12], y=0.4, scale="const", erode=0.3),
    puff("bubble", at="center", n=10, colors=["#ffffff", "#80e8d8"], size=[0.12, 0.26], life=0.9, emit="sphere", emit_rk=0.6,
         speed=[0.4, 1], dir=[0, 1, 0], gravity=[0, 1, 0], y=0.3, scale="const", erode=0.1),
]
# 深海恐惧：地上浮出巨大的触手影子在转，暗水往外翻
S["nyx.R"] = [
    decal("tentacle", at="center", size_rk=2.2, life=1.8, colors=["#000a0aee", "#0a3a38"], blend="mix", spin=0.8, grow=[0.3, 1.0, 0.6],
          erode=0.6),
    wave(at="center", size_rk=1.1, life=0.55, colors=["#126a60", "#5ac0b4"], alpha=0.45),
    puff("droplet", at="center", n=34, colors=["#8ad8d0", "#2ab8a8"], size=[0.25, 0.5], life=1.0, emit="ring", emit_rk=0.5, inner=0.2,
         speed=[6, 10], dir=[0, 1, 0], spread=40, radial=[4, 7], gravity=[0, -15, 0], scale="const", erode=0.3),
    puff("wisp", at="center", n=14, blend="mix", colors=["#021412cc", "#000808aa"], size=[1.4, 2.4], life=1.2, emit="ring",
         emit_rk=0.8, inner=0.3, speed=[0.5, 1.2], dir=[0, 1, 0], spread=20, y=0.3, erode=0.85),
]
