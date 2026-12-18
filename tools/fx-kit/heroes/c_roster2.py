# ========================================================================= 贾斯珀 jasper
# 机械师：齿轮、蒸汽、焊花、过热的橙红。
S["jasper.Q"] = [
    puff("smoke", at="origin", n=6, blend="mix", colors=["#e8e4dcaa", "#9a948888"], size=[0.5, 0.9], life=0.6, speed=[2, 4],
         dir=[0, 0.4, 1], spread=30, y=1.0, scale="grow", erode=0.75),
    sparks(at="origin", n=10, speed=(6, 10), dir=(0, 0.2, 1), spread=25, colors=("#fff4d0", "#ff9030"), y=1.0),
]
S["jasper.Q.proj"] = [
    head("gear", size=0.75, colors=["#e0d0b0", "#8a6a40"], blend="mix", spin=[-720, -720], erode=0.1),
    trail("spark", n=22, life=0.25, size=(0.08, 0.15), colors=["#fff4d0", "#ff8a20"], align="velocity", erode=0.0, gravity=[0, -6, 0]),
    trail("smoke", n=8, life=0.6, size=(0.25, 0.5), colors=["#e8e4dc88", "#8a847866"], blend="mix", scale="grow", erode=0.8, hq=True),
]
S["jasper.Q.hit"] = [
    puff("gear", at="center", n=5, blend="mix", colors=["#e0d0b0", "#6a5030"], size=[0.25, 0.45], life=0.8, emit="sphere", emit_r=0.3,
         speed=[3, 6], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], spin=[-600, 600], y=1.0, scale="const", erode=0.15),
    sparks(at="center", n=16, speed=(5, 10), dir=(0, 0.6, 0), spread=100, colors=("#fff4d0", "#ff8a20"), y=1.0),
]
S["jasper.W"] = [   # 超频：身上喷出两股白蒸汽，齿轮转得发红
    puff("smoke", at="center", n=16, blend="mix", colors=["#f4f0e8cc", "#a09a9088"], size=[0.6, 1.2], life=0.9, emit="sphere",
         emit_r=0.5, speed=[3, 6], dir=[0, 1, 0], spread=35, damping=[2, 3], y=1.2, scale="grow", erode=0.75),
    puff("gear", at="center", n=3, colors=["#ffd090", "#ff5020"], size=[0.6, 0.9], life=0.8, emit="sphere", emit_r=0.8,
         speed=[0.2, 0.5], dir=[0, 1, 0], y=1.0, spin=[-500, 500], scale="pop", erode=0.3, intensity=0.9),
    sparks(at="center", n=18, speed=(4, 8), dir=(0, 1, 0), spread=70, colors=("#fff4d0", "#ff8a20"), y=1.0),
    light(at="center", energy=1.6, life=0.4, colors=["#ff9040"]),
]
S["jasper.E"] = [
    decal("gear", at="center", size_rk=0.6, life=0.6, colors=["#2a2014", "#6a5434"], blend="mix", grow=[0.5, 1.0, 0.3], erode=0.6,
          alpha=0.45, spin=2.0),
]
S["jasper.E.trigger"] = [   # 弹簧夹一下合上：铁片飞起、火花、一圈灰
    puff("shard", at="center", n=10, colors=["#e8e0d0", "#7a7468"], size=[0.3, 0.5], life=0.6, emit="ring", emit_rk=0.8, inner=0.6,
         speed=[1, 2], radial=[-9, -7], dir=[0, 1, 0], y=0.4, scale="shrink", erode=0.3),
    sparks(at="center", n=24, speed=(5, 10), dir=(0, 1, 0), spread=70, colors=("#fff4d0", "#ff8a20"), y=0.4),
    puff("smoke", at="center", n=10, blend="mix", colors=["#b8b0a0aa", "#5a504888"], size=[0.8, 1.4], life=0.9, emit="ring",
         emit_rk=0.7, inner=0.3, speed=[2, 4], radial=[3, 5], y=0.3, scale="grow", erode=0.75),
    decal("gear", at="center", size_rk=0.7, life=1.0, colors=["#2a2014", "#7a5428"], grow=[1.2, 0.8, 0.2], erode=0.65, alpha=0.5, spin=-6.0),
]
S["jasper.R"] = [   # 失控巨像：天上砸下一道焊光，落地喷蒸汽、齿轮乱飞
    bolt(sky=8.0, at="center", width=0.35, life=0.3, jag=0.35, colors=["#ff9a40", "#ffd8a0"], flicker=2),
    puff("smoke", at="center", n=22, blend="mix", colors=["#f4f0e8cc", "#9a948888"], size=[1.2, 2.2], life=1.3, emit="sphere",
         emit_r=0.8, speed=[3, 6], dir=[0, 0.4, 0], spread=90, damping=[2, 3], y=0.4, scale="grow", erode=0.75, delay=0.1),
    puff("gear", at="center", n=10, blend="mix", colors=["#e0d0b0", "#6a5030"], size=[0.3, 0.6], life=1.0, emit="sphere", emit_r=0.5,
         speed=[5, 9], dir=[0, 1, 0], spread=70, gravity=[0, -14, 0], spin=[-600, 600], y=0.5, scale="const", erode=0.15, delay=0.1),
    sparks(at="center", n=30, speed=(6, 12), dir=(0, 1, 0), spread=80, colors=("#fff4d0", "#ff8a20"), y=0.4, delay=0.1),
    decal("crack", at="center", size=3.6, life=2.0, colors=["#1a1008", "#5a3a1c"], blend="mix", erode=0.9, delay=0.1),
    light(at="center", energy=2.0, life=0.4, colors=["#ffb060"], delay=0.08),
]

# ========================================================================= 以斯拉 ezra
# 赤诫：血红的刑链、教堂的烛火、黑烟。
S["ezra.Q"] = [
    beam(tex="chainrow", blend="mix", width=0.5, life=0.4, colors=["#5a0a10", "#d04048"], scroll=12.0, y=1.0, erode=0.3, tile=4.0),
    sparks(at="to", n=14, speed=(4, 8), dir=(0, 0.5, 1), spread=70, colors=("#ffe0d0", "#d02030"), y=1.0),
    puff("flame", at="to", n=6, colors=["#ffb890", "#e03040", "#40000800"], size=[0.4, 0.7], life=0.35, emit="sphere", emit_r=0.4,
         speed=[1, 2], dir=[0, 1, 0], y=0.9, scale="pop", erode=0.6),
]
S["ezra.W"] = [   # 献祭：烛火一圈往下熄，红雾从身上冒出来
    puff("flame", at="center", n=10, colors=["#ffc090", "#ff6040", "#60100000"], size=[0.2, 0.34], life=0.9, emit="ring", emit_r=1.2,
         inner=0.95, speed=[0.2, 0.5], dir=[0, 1, 0], spread=5, y=0.1, scale="shrink", erode=0.4),
    puff("wisp", at="center", n=12, blend="mix", colors=["#7a0a14cc", "#200004aa"], size=[0.8, 1.4], life=1.0, emit="sphere",
         emit_r=0.5, speed=[0.5, 1.2], dir=[0, 1, 0], spread=25, y=0.6, erode=0.8),
    puff("droplet", at="center", n=8, blend="mix", colors=["#c01424", "#5a0010"], size=[0.14, 0.24], life=0.6, emit="sphere",
         emit_r=0.4, speed=[1, 2], dir=[0, 1, 0], spread=60, gravity=[0, -12, 0], y=1.2, scale="const", erode=0.2),
]
S["ezra.E"] = [   # 忏悔祷言：一圈烛火同时燃起，黑烟往外推
    puff("flame", at="center", n=18, colors=["#ffc090", "#ff7040", "#60100000"], size=[0.3, 0.55], life=0.9, emit="ring", emit_rk=0.8,
         inner=0.95, speed=[0.4, 1], dir=[0, 1, 0], spread=5, y=0.1, scale="pop", erode=0.45),
    smoke(at="center", n=14, colors=["#2a1418cc", "#0a0406aa"], size=[1.0, 1.8], speed=[3, 5], dir=[0, 0.1, 0], spread=90,
          damping=[3, 4], life=1.0, y=0.4),
    wave(at="center", size_rk=1.0, life=0.5, colors=["#8a0c18", "#ffb0a0"], alpha=0.6),
    light(at="center", energy=2.0, life=0.5, colors=["#ff8050"]),
]
S["ezra.R"] = [   # 血色圣餐：天上垂下一束红光，地上血迹晕开，烛火往上窜
    beam(sky=True, at="center", height=9.0, width=1.6, colors=["#8a0614", "#ff9a8a"], scroll=-12.0, life=0.6, erode=0.55, y=0.0),
    decal("ink", at="center", size_rk=0.9, life=2.0, colors=["#1a0004bb", "#4a0a12"], blend="mix", erode=0.9, grow=[0.3, 1.0, 0.5]),
    puff("flame", at="center", n=22, colors=["#ffc090", "#ff5040", "#60100000"], size=[0.4, 0.8], life=1.0, emit="ring", emit_rk=0.9,
         inner=0.85, speed=[1.5, 3], dir=[0, 1, 0], spread=10, y=0.1, scale="pop", erode=0.5),
    puff("droplet", at="center", n=20, blend="mix", colors=["#c01424", "#5a0010"], size=[0.18, 0.32], life=0.8, emit="sphere",
         emit_rk=0.6, speed=[0.5, 1], dir=[0, -1, 0], spread=10, gravity=[0, -14, 0], y=3.5, scale="const", erode=0.2),
    light(at="center", energy=2.0, life=0.6, colors=["#ff5050"]),
]

# ========================================================================= 格雷戈尔 gregor
# 掘墓人：泥土、碎骨、绿色鬼火。
S["gregor.Q"] = [
    arc(arc=150, r_in=0.5, r_out=1.0, sweep=0.14, life=0.38, blend="mix", colors=["#3a2a1a", "#8a7050"], tilt=-8, y=0.9),
    puff("smoke", at="front", n=16, blend="mix", colors=["#6a5038cc", "#2a1e1488"], size=[0.9, 1.6], life=0.9, emit="sphere",
         emit_rk=0.4, speed=[2, 4], dir=[0, 0.5, 1], spread=50, damping=[2, 3], y=0.3, scale="grow", erode=0.75),
    puff("bone", at="front", n=6, blend="mix", colors=["#f0e8d8", "#a09078"], size=[0.25, 0.45], life=0.8, emit="sphere",
         emit_rk=0.4, speed=[3, 6], dir=[0, 1, 0.5], spread=50, gravity=[0, -14, 0], spin=[-500, 500], y=0.3, scale="const", erode=0.2),
    decal("crack", at="front", size_rk=0.9, life=1.6, colors=["#140e08", "#4a3a24"], blend="mix", erode=0.9),
]
S["gregor.W"] = [   # 墓中之手：地上裂开，绿鬼火从裂缝冒出
    decal("crack", at="center", size=2.6, life=2.0, colors=["#0a1408", "#2a6a34"], blend="mix", erode=0.9),
    puff("flame", at="center", n=14, colors=["#a0f0b0", "#40d060", "#00300800"], size=[0.3, 0.6], life=1.0, emit="sphere", emit_r=0.8,
         speed=[0.8, 1.8], dir=[0, 1, 0], spread=15, y=0.1, scale="shrink", erode=0.5),
    puff("smoke", at="center", n=10, blend="mix", colors=["#5a4a34cc", "#1a140c88"], size=[0.8, 1.4], life=0.9, emit="sphere",
         emit_r=0.7, speed=[1.5, 3], dir=[0, 1, 0], spread=50, y=0.2, scale="grow", erode=0.75),
]
S["gregor.E"] = [   # 活埋：土从天上倾下来，落地一团尘
    puff("smoke", at="center", n=18, blend="mix", colors=["#6a5038dd", "#2a1e14aa"], size=[1.0, 1.8], life=0.9, emit="sphere",
         emit_rk=0.5, speed=[1, 2], dir=[0, -1, 0], spread=20, gravity=[0, -10, 0], y=3.0, scale="grow", erode=0.7),
    puff("bone", at="center", n=8, blend="mix", colors=["#f0e8d8", "#a09078"], size=[0.25, 0.45], life=0.7, emit="sphere",
         emit_rk=0.5, speed=[1, 2], dir=[0, -1, 0], gravity=[0, -16, 0], spin=[-400, 400], y=3.0, scale="const", erode=0.2),
    smoke(at="center", n=14, colors=["#7a6048cc", "#2a1e1488"], size=[1.2, 2.0], speed=[3, 5], dir=[0, 0.1, 0], spread=90,
          damping=[3, 4], life=1.1, y=0.3, delay=0.25),
    decal("crack", at="center", size_rk=1.1, life=2.0, colors=["#140e08", "#4a3a24"], blend="mix", erode=0.9, delay=0.25),
]
S["gregor.R"] = [   # 万骨苏醒：一大片绿鬼火从地底窜起，骨头翻上来
    decal("crack", at="center", size=5.0, life=2.6, colors=["#081008", "#285a30"], blend="mix", erode=0.9, grow=[0.4, 1.0, 0.4]),
    puff("flame", at="center", n=30, colors=["#a0f0b0", "#40d060", "#00300800"], size=[0.5, 1.0], life=1.2, emit="sphere", emit_r=2.0,
         speed=[1.5, 3.5], dir=[0, 1, 0], spread=15, y=0.1, scale="shrink", erode=0.5),
    puff("bone", at="center", n=14, blend="mix", colors=["#f0e8d8", "#a09078"], size=[0.3, 0.55], life=1.0, emit="sphere", emit_r=1.8,
         speed=[4, 7], dir=[0, 1, 0], spread=30, gravity=[0, -14, 0], spin=[-500, 500], y=0.2, scale="const", erode=0.2),
    puff("wisp", at="center", n=12, colors=["#a0ffb0", "#103a18"], size=[1.2, 2.0], life=1.4, emit="sphere", emit_r=1.8,
         speed=[0.4, 1], dir=[0, 1, 0], spread=20, y=0.4, erode=0.85, intensity=0.5),
    light(at="center", energy=2.6, life=0.6, colors=["#60ff80"]),
]

# ========================================================================= 伊莎贝拉 isabeau
# 停摆：流沙、沙漏、钟面。金沙色。
S["isabeau.Q"] = [
    puff("grain", at="origin", n=10, colors=["#fff0c0", "#c89a40"], size=[0.1, 0.18], life=0.4, speed=[3, 6], dir=[0, 0.3, 1],
         spread=35, gravity=[0, -6, 0], y=1.0, scale="const", erode=0.0),
]
S["isabeau.Q.proj"] = [
    head("orb", size=0.6, colors=["#fff4d0", "#d0a040"], erode=0.5),
    trail("grain", n=40, life=0.7, size=(0.08, 0.16), colors=["#fff0c0", "#c89a40"], scale="const", erode=0.0, gravity=[0, -3, 0],
          speed=[0.2, 0.6]),
    trail("wisp", n=10, life=0.5, size=(0.4, 0.7), colors=["#e8c880", "#5a4010"], erode=0.85, intensity=0.5, hq=True),
]
S["isabeau.Q.hit"] = [
    puff("grain", at="center", n=24, colors=["#fff0c0", "#c89a40"], size=[0.1, 0.2], life=0.8, emit="sphere", emit_r=0.3,
         speed=[2, 5], dir=[0, 1, 0], spread=90, gravity=[0, -8, 0], y=1.0, scale="const", erode=0.0),
    puff("glint", at="center", n=1, colors=["#ffffff", "#ffe0a0"], size=[0.9, 0.9], life=0.2, speed=[0, 0], y=1.0, scale="pop", erode=0.0),
]
S["isabeau.W"] = [   # 回溯沙漏：地上留一个慢慢转的钟面，沙从上往下漏
    decal("clock", at="center", size=2.0, life=4.0, colors=["#3a2a0c", "#a08040"], spin=-0.6, grow=[0.4, 1.0, 0.4], erode=0.6, alpha=0.35),
    puff("grain", at="center", n=24, colors=["#fff0c0", "#c89a40"], size=[0.08, 0.14], life=1.0, emit="sphere", emit_r=0.3,
         speed=[0.2, 0.5], dir=[0, -1, 0], spread=5, gravity=[0, -4, 0], y=2.4, scale="const", erode=0.0, dur=1.2),
]
S["isabeau.W.回溯"] = [   # 回到锚点：沙子往回卷，钟面一闪
    puff("grain", at="from", n=26, colors=["#fff0c0", "#c89a40"], size=[0.1, 0.18], life=0.5, emit="sphere", emit_r=0.8,
         speed=[3, 5], dir=[0, 1, 0], spread=90, y=0.9, scale="shrink", erode=0.0),
    puff("grain", at="center", n=30, colors=["#fff0c0", "#c89a40"], size=[0.1, 0.18], life=0.6, emit="sphere", emit_rk=1.2,
         speed=[0.5, 1], radial=[-8, -6], y=0.9, scale="shrink", erode=0.0),
    puff("glint", at="center", n=1, colors=["#ffffff", "#ffe0a0"], size=[1.6, 1.6], life=0.3, speed=[0, 0], y=1.0, scale="pop", erode=0.0),
]
S["isabeau.E"] = [   # 凝滞时刻：一大面钟停住，沙粒悬在半空不动
    decal("smoke", at="center", size_rk=1.1, life=2.2, colors=["#2a1e08", "#8a6a30"], blend="mix", grow=[0.2, 1.0, 0.25], erode=0.7, alpha=0.35),
    puff("grain", at="center", n=40, colors=["#fff4d0", "#c89a40"], size=[0.08, 0.16], life=2.0, emit="sphere", emit_rk=0.9,
         speed=[0.02, 0.1], y=1.2, damping=[4, 6], scale="const", erode=0.0, fade=[0.1, 0.3]),
    wave(at="center", size_rk=1.0, life=0.4, colors=["#6a5018", "#c8a860"], alpha=0.45),
]
S["isabeau.R"] = [   # 终焉钟声：钟面上指针狂转，沙暴往外爆开
    decal("clock", at="center", size_rk=1.0, life=1.6, colors=["#3a2a0c", "#b89850"], spin=9.0, grow=[0.3, 1.0, 0.3], erode=0.6, alpha=0.5),
    wave(at="center", size_rk=1.1, life=0.55, colors=["#7a5a18", "#c8a860"], delay=0.4, alpha=0.45),
    wave(at="center", size_rk=1.4, life=0.6, colors=["#5a4010", "#a08040"], delay=0.52, alpha=0.4),
    puff("grain", at="center", n=60, colors=["#fff0c0", "#c89a40"], size=[0.1, 0.2], life=1.1, emit="sphere", emit_r=0.8,
         speed=[6, 11], dir=[0, 0.2, 0], spread=90, damping=[2, 3], y=0.6, scale="const", erode=0.0, delay=0.4),
    light(at="center", energy=3.0, life=0.5, colors=["#ffd080"], delay=0.4),
]

# ========================================================================= 米蕾尔 mirel
# 雾灯：灰白浓雾（"混合"）、橙色灯火、灯油。
S["mirel.Q"] = [
    puff("flame", at="origin", n=4, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.3, 0.5], life=0.2, speed=[1, 2],
         dir=[0, 0.4, 1], spread=20, y=1.0, scale="pop", erode=0.5),
]
S["mirel.Q.proj"] = [
    head("flame", size=0.55, colors=["#ffcf80", "#ff9a30"], erode=0.4, spin=[0, 0]),
    head("orb", size=1.2, colors=["#ffd890", "#a05010"], intensity=0.5, erode=0.7, amount=2),
    trail("wisp", n=18, life=0.8, size=(0.5, 0.9), colors=["#d8d8d0aa", "#6a6a6888"], blend="mix", scale="grow", erode=0.85),
]
S["mirel.Q.hit"] = [
    puff("flame", at="center", n=10, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.6, 1.1], life=0.35, emit="sphere",
         emit_r=0.4, speed=[1.5, 3], dir=[0, 1, 0], spread=80, y=0.6, scale="pop", erode=0.6),
    puff("shard", at="center", n=8, colors=["#fff0d0", "#c08040"], size=[0.2, 0.35], life=0.6, emit="sphere", emit_r=0.3,
         speed=[3, 6], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], y=0.8, scale="const", erode=0.3),
    puff("wisp", at="center", n=10, blend="mix", colors=["#e0e0d8cc", "#70707088"], size=[1.2, 2.0], life=1.2, emit="sphere",
         emit_r=0.8, speed=[0.5, 1.2], y=0.5, scale="grow", erode=0.85),
]
S["mirel.Q.tick"] = {"every": 0.5, "layers": [
    puff("smoke", at="center", n=4, blend="mix", colors=["#b8b8b088", "#5a5a5a55"], size=[1.4, 2.2], life=1.4, emit="sphere",
         emit_rk=0.8, speed=[0.2, 0.5], y=0.4, scale="grow", erode=0.88),
    puff("flame", at="center", n=3, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.15, 0.28], life=0.8, emit="sphere",
         emit_rk=0.6, speed=[0.4, 1], dir=[0, 1, 0], y=0.1, scale="shrink", erode=0.4, hq=True),
]}
S["mirel.W"] = [
    puff("smoke", at="center", n=24, blend="mix", colors=["#c0c0b8aa", "#60606077"], size=[1.6, 2.6], life=1.4, emit="sphere",
         emit_rk=0.5, speed=[2, 4], dir=[0, 0.1, 0], spread=90, damping=[2, 3], y=0.6, scale="grow", erode=0.85),
]
S["mirel.W.tick"] = {"every": 0.5, "layers": [
    puff("smoke", at="center", n=7, blend="mix", colors=["#b8b8b088", "#5a5a5a55"], size=[1.8, 2.8], life=1.4, emit="sphere",
         emit_rk=0.85, speed=[0.1, 0.4], tangent=[0.5, 1], y=0.6, scale="grow", erode=0.88),
]}
S["mirel.E"] = [   # 灯油引燃：一团灯油"呼"地烧起来
    puff("flame", at="center", n=20, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.7, 1.3], life=0.6, emit="sphere", emit_r=0.6,
         speed=[2, 4], dir=[0, 1, 0], spread=30, y=0.2, scale="pop", erode=0.6),
    sparks(at="center", n=14, speed=(3, 7), dir=(0, 1, 0), spread=60, colors=("#fff4d0", "#ff8a20"), y=0.5),
    smoke(at="center", n=8, colors=["#4a4038cc", "#14100c88"], size=[1.0, 1.6], speed=[1, 2], dir=[0, 1, 0], spread=30, life=1.2, y=1.0),
    decal("ink", at="center", size=2.2, life=1.6, colors=["#2a1408cc", "#ff8030"], blend="mix", erode=0.9),
    light(at="center", energy=2.4, life=0.5, colors=["#ff9040"]),
]
S["mirel.R"] = [
    puff("smoke", at="center", n=34, blend="mix", colors=["#c0c0b8bb", "#60606088"], size=[2.0, 3.4], life=1.6, emit="sphere",
         emit_rk=0.3, speed=[4, 7], dir=[0, 0.1, 0], spread=90, damping=[2, 3], y=0.6, scale="grow", erode=0.85),
    puff("flame", at="center", n=10, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.25, 0.45], life=1.4, emit="ring", emit_rk=0.9,
         inner=0.7, speed=[0.2, 0.5], dir=[0, 1, 0], y=1.0, scale="pop", erode=0.4),
]
S["mirel.R.tick"] = {"every": 0.5, "layers": [
    puff("smoke", at="center", n=9, blend="mix", colors=["#b8b8b088", "#5a5a5a55"], size=[2.2, 3.4], life=1.5, emit="sphere",
         emit_rk=0.85, speed=[0.1, 0.4], tangent=[0.5, 1], y=0.7, scale="grow", erode=0.88),
    puff("flame", at="center", n=3, colors=["#ffcf80", "#ff9a30", "#60200000"], size=[0.18, 0.3], life=1.0, emit="sphere",
         emit_rk=0.8, speed=[0.1, 0.3], y=1.2, scale="pop", erode=0.4, hq=True),
]}

# ========================================================================= 玛莉丝 maelis
# 镜纱：镜子碎片、反光、银白丝线。
S["maelis.Q"] = [
    puff("glint", at="origin", n=2, colors=["#ffffff", "#c0e0ff"], size=[0.6, 0.9], life=0.2, speed=[0, 0], y=1.1, scale="pop", erode=0.0),
]
S["maelis.Q.proj"] = [
    head("shard", size=0.6, colors=["#ffffff", "#a0c8f0"], spin=[-900, 900], erode=0.1),
    trail("glint", n=16, life=0.35, size=(0.15, 0.3), colors=["#ffffff", "#a0c8f0"], scale="pop", erode=0.0),
    trail("shard", n=10, life=0.5, size=(0.12, 0.22), colors=["#e8f4ff", "#6a90c0"], erode=0.3, gravity=[0, -4, 0], hq=True),
]
S["maelis.Q.hit"] = [
    puff("shard", at="center", n=14, colors=["#ffffff", "#a0c8f0"], size=[0.2, 0.4], life=0.6, emit="sphere", emit_r=0.3,
         speed=[3, 7], dir=[0, 0.6, 0], spread=100, gravity=[0, -10, 0], y=1.0, scale="shrink", erode=0.3),
    puff("glint", at="center", n=1, colors=["#ffffff", "#c0e0ff"], size=[1.0, 1.0], life=0.2, speed=[0, 0], y=1.0, scale="pop", erode=0.0),
]
S["maelis.W"] = [   # 镜中替身：一面竖起的镜光，碎片拼出替身
    beam(upright=True, at="center", width=1.4, life=0.5, colors=["#6a90c0", "#ffffff"], scroll=4.0, y=0.0, erode=0.6),
    puff("shard", at="center", n=16, colors=["#ffffff", "#a0c8f0"], size=[0.25, 0.45], life=0.6, emit="sphere", emit_r=1.4,
         speed=[0.5, 1], radial=[-6, -4], y=1.0, scale="shrink", erode=0.3),
    puff("glint", at="center", n=4, colors=["#ffffff", "#c0e0ff"], size=[0.4, 0.7], life=0.4, emit="sphere", emit_r=0.6,
         speed=[0, 0.2], y=1.2, scale="pop", erode=0.0),
]
S["maelis.E"] = [   # 镜中门：地上一圈镜面，碎光往上浮
    decal("crack", at="center", size_rk=0.9, life=4.0, colors=["#1a2a3a", "#5a7a9a"], grow=[0.3, 1.0, 0.3], erode=0.8, alpha=0.45),
    puff("shard", at="center", n=14, colors=["#ffffff", "#a0c8f0"], size=[0.2, 0.4], life=0.8, emit="ring", emit_rk=0.9, inner=0.6,
         speed=[1, 2], dir=[0, 1, 0], spread=15, y=0.1, scale="shrink", erode=0.3),
    wave(at="center", size_rk=1.0, life=0.4, colors=["#5a80b0", "#ffffff"], alpha=0.6),
]
S["maelis.E.再施放"] = [   # 穿过镜门：两头各碎一面镜子
    puff("shard", at="from", n=16, colors=["#ffffff", "#a0c8f0"], size=[0.3, 0.55], life=0.6, speed=[2, 5], dir=[0, 0.5, 0], spread=90,
         gravity=[0, -6, 0], y=1.0, scale="shrink", erode=0.3),
    puff("shard", at="to", n=16, colors=["#ffffff", "#a0c8f0"], size=[0.3, 0.55], life=0.6, emit="sphere", emit_r=1.4, speed=[0.5, 1],
         radial=[-8, -6], y=1.0, scale="shrink", erode=0.3),
    puff("glint", at="to", n=1, colors=["#ffffff", "#c0e0ff"], size=[1.6, 1.6], life=0.3, speed=[0, 0], y=1.0, scale="pop", erode=0.0),
]
S["maelis.R"] = [   # 万镜回廊：一圈镜片立起来绕着转
    puff("shard", at="center", n=24, colors=["#ffffff", "#a0c8f0"], size=[0.5, 0.9], life=1.4, emit="ring", emit_rk=1.0, inner=0.95,
         speed=[0.2, 0.5], dir=[0, 1, 0], tangent=[3, 4], y=0.8, scale="pop", erode=0.3, rot=False, spin=[0, 0]),
    puff("glint", at="center", n=8, colors=["#ffffff", "#c0e0ff"], size=[0.4, 0.8], life=0.6, emit="ring", emit_rk=1.0, inner=0.9,
         speed=[0, 0.3], y=1.2, scale="pop", erode=0.0),
]
S["maelis.R.tick"] = {"every": 0.5, "layers": [
    puff("shard", at="center", n=6, colors=["#ffffff", "#a0c8f0"], size=[0.4, 0.7], life=0.9, emit="ring", emit_rk=1.0, inner=0.92,
         speed=[0.1, 0.3], tangent=[3, 4], dir=[0, 1, 0], y=0.8, scale="pop", erode=0.3, rot=False, spin=[0, 0]),
    puff("glint", at="center", n=2, colors=["#ffffff", "#c0e0ff"], size=[0.3, 0.6], life=0.4, emit="ring", emit_rk=1.0, inner=0.9,
         speed=[0, 0.2], y=1.4, scale="pop", erode=0.0, hq=True),
]}

# ========================================================================= 布兰诺克 brannoch
# 潮契：浑浊的海水、气泡、被泡烂的契约纸。
S["brannoch.Q"] = [
    arc(arc=160, r_in=0.5, r_out=1.0, sweep=0.14, life=0.4, colors=["#1a5a60", "#90e0e0"], tilt=-6, intensity=0.8),
    puff("droplet", at="front", n=22, blend="mix", colors=["#4a8a88", "#1a3a3a"], size=[0.22, 0.45], life=0.8, emit="sphere",
         emit_rk=0.4, speed=[4, 8], dir=[0, 0.8, 1], spread=55, gravity=[0, -15, 0], scale="const", erode=0.3),
    decal("crack", at="front", size_rk=0.8, life=1.6, colors=["#0a1a1a", "#2a5a5a"], blend="mix", erode=0.9),
    wave(at="front", size_rk=0.8, life=0.45, colors=["#145a5e", "#6ab0b0"], alpha=0.45),
]
S["brannoch.W"] = [   # 沉锚：脚下浑水往下沉，气泡往上翻
    decal("ripple", at="center", size=2.6, life=4.5, colors=["#0a2a2a", "#60c0c0"], grow=[0.3, 1.0, 0.4], erode=0.75, alpha=0.5, spin=-0.5),
    puff("bubble", at="center", n=20, colors=["#d0f4f0", "#2a8a88"], size=[0.15, 0.35], life=1.2, emit="sphere", emit_r=0.9,
         speed=[0.5, 1.2], dir=[0, 1, 0], spread=20, gravity=[0, 1.5, 0], y=0.2, scale="const", erode=0.1),
    puff("wisp", at="center", n=10, blend="mix", colors=["#1a3a38cc", "#05100faa"], size=[1.0, 1.6], life=1.0, emit="sphere",
         emit_r=0.6, speed=[0.3, 0.8], y=0.6, erode=0.85),
]
S["brannoch.W.浮潮"] = [   # 浮潮：一圈浪掀起来，湿纸片被冲散
    puff("droplet", at="center", n=34, blend="mix", colors=["#5a9a98", "#1a3a3a"], size=[0.25, 0.5], life=0.9, emit="ring",
         emit_rk=0.6, inner=0.3, speed=[5, 9], dir=[0, 1, 0], spread=40, radial=[5, 8], gravity=[0, -15, 0], scale="const", erode=0.3),
    wave(at="center", size_rk=1.2, life=0.5, colors=["#145a5e", "#6ab0b0"], alpha=0.45),
    puff("paper", at="center", n=8, blend="mix", colors=["#d8d4b8", "#7a7660"], size=[0.3, 0.45], life=1.1, emit="sphere", emit_r=0.6,
         speed=[3, 5], dir=[0, 1, 0], spread=80, gravity=[0, -6, 0], spin=[-300, 300], y=0.6, scale="const", erode=0.5),
]
S["brannoch.E"] = [   # 潮涌号令：大圈地上翻起水纹，水汽往上冒
    decal("smoke", at="center", size_rk=1.0, life=1.4, colors=["#0a1a1acc", "#1a3a38"], blend="mix", grow=[0.2, 1.0, 0.6], erode=0.8),
    wave(at="center", size_rk=1.0, life=0.6, colors=["#145a5e", "#6ab0b0"], alpha=0.45),
    puff("droplet", at="center", n=30, blend="mix", colors=["#5a9a98", "#1a3a3a"], size=[0.2, 0.4], life=0.9, emit="ring", emit_rk=0.9,
         inner=0.8, speed=[3, 6], dir=[0, 1, 0], spread=20, gravity=[0, -14, 0], scale="const", erode=0.3),
]
S["brannoch.R"] = [   # 溺亡契约：契约纸在半空烧化成水，四周的水往里灌
    puff("paper", at="center", n=12, blend="mix", colors=["#e0dcc0", "#7a7660"], size=[0.4, 0.6], life=0.8, emit="ring", emit_rk=0.6,
         inner=0.4, speed=[0.5, 1], radial=[-4, -2], dir=[0, 1, 0], y=1.6, spin=[-200, 200], scale="shrink", erode=0.5),
    decal("ink", at="center", size_rk=1.1, life=1.4, colors=["#020c0ccc", "#0a2a28"], blend="mix", grow=[1.2, 0.3, 0.8], spin=-2.5, erode=0.85),
    puff("droplet", at="center", n=36, blend="mix", colors=["#5a9a98", "#1a3a3a"], size=[0.2, 0.42], life=0.9, emit="ring",
         emit_rk=1.0, inner=0.8, speed=[0.5, 1], radial=[-10, -7], tangent=[6, 9], y=0.5, scale="const", erode=0.3),
    puff("droplet", at="center", n=30, blend="mix", colors=["#6aaaa8", "#1a3a3a"], size=[0.3, 0.55], life=1.0, emit="sphere",
         emit_r=0.6, speed=[7, 12], dir=[0, 1, 0], spread=25, gravity=[0, -16, 0], scale="const", erode=0.3, delay=0.6),
    wave(at="center", size_rk=1.2, life=0.55, colors=["#145a5e", "#6ab0b0"], delay=0.6, alpha=0.45),
]

# ========================================================================= 霍利斯 hollis
# 窃骨者：腐绿雾、苍蝇、骨头和偷来的金光。
S["hollis.Q"] = [   # 嗅尸寻宝：身边飞起一群苍蝇，地上闪几点金光
    puff("fly", at="origin", n=22, blend="mix", colors=["#1a1a10", "#000000"], size=[0.22, 0.32], life=1.4, emit="sphere", emit_r=0.8,
         speed=[0.5, 1.5], tangent=[3, 5], y=1.2, scale="const", erode=0.0, spin=[-200, 200]),
    puff("glint", at="origin", n=5, colors=["#fff4c0", "#d0a020"], size=[0.45, 0.7], life=0.5, emit="ring", emit_r=2.0, inner=0.5,
         speed=[0, 0.1], y=0.15, scale="pop", erode=0.0),
]
S["hollis.W"] = [
    puff("wisp", at="center", n=12, blend="mix", colors=["#8a9a40cc", "#3a4410aa"], size=[1.0, 1.8], life=1.0, emit="sphere",
         emit_rk=0.6, speed=[0.5, 1.5], y=0.5, scale="grow", erode=0.85),
]
S["hollis.W.tick"] = {"every": 0.5, "layers": [
    puff("wisp", at="center", n=4, blend="mix", colors=["#8a9a4099", "#3a441066"], size=[1.2, 2.0], life=1.2, emit="ring", emit_rk=0.8,
         inner=0.3, speed=[0.2, 0.5], dir=[0, 1, 0], y=0.3, scale="grow", erode=0.88),
    puff("fly", at="center", n=3, blend="mix", colors=["#1a1a10", "#000000"], size=[0.2, 0.3], life=1.2, emit="sphere", emit_rk=0.6,
         speed=[0.5, 1], tangent=[3, 5], y=1.2, scale="const", erode=0.0, hq=True),
]}
S["hollis.E"] = [   # 窃取战利品：一爪抓过去，带回一颗金光
    arc(at="origin", arc=90, r_in_m=0.6, r_out_m=1.7, sweep=0.08, life=0.28, colors=["#6a7a20", "#e8f0a0"], tilt=-10, y=0.9),
    puff("glint", at="center", n=3, colors=["#ffffff", "#ffd040"], size=[0.5, 0.8], life=0.3, emit="sphere", emit_r=0.3, speed=[0, 0.2],
         y=1.0, scale="pop", erode=0.0),
    puff("bone", at="center", n=4, blend="mix", colors=["#e8e0c8", "#8a8060"], size=[0.2, 0.35], life=0.7, emit="sphere", emit_r=0.3,
         speed=[3, 5], dir=[0, 1, 0], spread=70, gravity=[0, -14, 0], spin=[-500, 500], y=1.0, scale="const", erode=0.2),
]
S["hollis.R"] = [   # 盗命：从目标身上拽出一团绿魂火，金光一闪
    puff("flame", at="center", n=20, colors=["#b0e880", "#80c030", "#10200000"], size=[0.5, 0.9], life=0.7, emit="sphere", emit_r=0.4,
         speed=[1, 2], dir=[0, 1, 0], spread=30, y=0.8, scale="pop", erode=0.5),
    puff("wisp", at="center", n=10, blend="mix", colors=["#7a8a34cc", "#2a340caa"], size=[1.0, 1.6], life=0.9, emit="sphere",
         emit_r=0.6, speed=[0.5, 1], y=0.6, erode=0.85),
    puff("glint", at="center", n=1, colors=["#ffffff", "#ffd040"], size=[1.6, 1.6], life=0.3, speed=[0, 0], y=1.2, scale="pop",
         erode=0.0, delay=0.3),
    puff("fly", at="center", n=24, blend="mix", colors=["#1a1a10", "#000000"], size=[0.22, 0.32], life=1.2, emit="sphere", emit_r=0.5,
         speed=[3, 5], dir=[0, 0.5, 0], spread=90, damping=[2, 3], y=1.0, scale="const", erode=0.0),
]
