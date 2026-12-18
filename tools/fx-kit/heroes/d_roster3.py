# ========================================================================= 瑟维恩 sevrin
# 裂隙：黑色的空间裂口（"混合"）中间夹一条亮白的缝，碎石被吸进去。
S["sevrin.Q"] = [
    arc(at="origin", arc=55, r_in=0.12, r_out=1.0, sweep=0.1, life=0.4, blend="mix", colors=["#000000", "#2a1a40"], y=1.0, tilt=-4),
    arc(at="origin", arc=50, r_in=0.14, r_out=0.98, sweep=0.1, life=0.22, colors=["#c0a0ff", "#ffffff"], y=1.02, tilt=-4,
        intensity=1.3, delay=0.02),
    puff("shard", at="mid", n=18, emit="line", line_w=1.2, colors=["#d8c8ff", "#5a3a90"], size=[0.2, 0.4], life=0.6,
         speed=[1, 3], dir=[0, 1, 0], spread=60, gravity=[0, -8, 0], y=0.6, scale="shrink", erode=0.3),
]
S["sevrin.W"] = [   # 裂隙换位：原地裂开一道缝，人从另一头的缝里钻出来
    beam(upright=True, at="from", width=0.5, life=0.45, blend="mix", colors=["#000000", "#2a1a40"], scroll=0.0, y=0.0, erode=0.4),
    beam(upright=True, at="from", width=0.14, life=0.3, colors=["#c0a0ff", "#ffffff"], scroll=6.0, y=0.0, erode=0.2, intensity=1.4),
    beam(upright=True, at="to", width=0.5, life=0.45, blend="mix", colors=["#000000", "#2a1a40"], scroll=0.0, y=0.0, erode=0.4),
    beam(upright=True, at="to", width=0.14, life=0.3, colors=["#c0a0ff", "#ffffff"], scroll=6.0, y=0.0, erode=0.2, intensity=1.4),
    puff("shard", at="to", n=12, colors=["#d8c8ff", "#5a3a90"], size=[0.2, 0.4], life=0.5, emit="sphere", emit_r=0.4, speed=[2, 5],
         dir=[0, 0.5, 0], spread=90, gravity=[0, -8, 0], y=1.0, scale="shrink", erode=0.3),
]
S["sevrin.E"] = [   # 断罪一击：从上往下劈开一道缝
    beam(upright=True, at="center", width=0.8, life=0.5, blend="mix", colors=["#000000", "#2a1a40"], scroll=0.0, y=0.0, erode=0.45),
    beam(upright=True, at="center", width=0.2, life=0.28, colors=["#c0a0ff", "#ffffff"], scroll=10.0, y=0.0, erode=0.2, intensity=1.6),
    puff("shard", at="center", n=16, colors=["#d8c8ff", "#5a3a90"], size=[0.25, 0.45], life=0.6, emit="sphere", emit_r=0.3,
         speed=[4, 7], dir=[0, 0.4, 0], spread=90, gravity=[0, -10, 0], y=1.0, scale="shrink", erode=0.3),
    decal("crack", at="center", size=2.4, life=1.6, colors=["#000000", "#3a2a6a"], blend="mix", erode=0.9),
]
S["sevrin.R"] = [   # 裂隙放逐：目标脚下张开一个黑洞把人吞进去，再"啪"地合上
    decal("smoke", at="center", size=3.0, life=1.4, colors=["#000000ee", "#1a0a30"], blend="mix", spin=1.5, grow=[0.2, 1.0, 0.3],
          erode=0.5, y=0.05),
    puff("shard", at="center", n=20, colors=["#d8c8ff", "#5a3a90"], size=[0.25, 0.45], life=0.7, emit="ring", emit_r=2.4, inner=0.6,
         speed=[0.5, 1], radial=[-9, -6], tangent=[5, 7], y=0.6, scale="shrink", erode=0.3),
    beam(sky=True, at="center", height=6.0, width=0.3, colors=["#c0a0ff", "#ffffff"], scroll=-10.0, life=0.3, erode=0.3, y=0.0,
         delay=0.5, intensity=1.5),
    puff("orb", at="center", n=1, blend="mix", colors=["#000000ee", "#1a0a30cc"], size=[1.8, 1.8], life=0.5, speed=[0, 0], y=1.0,
         scale="shrink", erode=0.6, rot=False),
]

# ========================================================================= 莫薇恩 morwen
# 千针：缝衣针、白丝线、蛛网。苍白和暗红。
S["morwen.Q"] = [
    puff("needle", at="origin", n=3, colors=["#ffffff", "#e0c0c8"], size=[0.4, 0.6], life=0.2, speed=[6, 8], dir=[0, 0, 1], spread=10,
         y=1.0, align="velocity", rot=False, spin=[0, 0], scale="const", erode=0.0),
]
S["morwen.Q.proj"] = [
    head("needle", size=0.8, colors=["#ffffff", "#e0c0c8"], align="velocity", rot=False, spin=[0, 0], erode=0.0, amount=2),
    trail("glint", n=10, life=0.25, size=(0.1, 0.2), colors=["#ffffff", "#c08090"], scale="pop", erode=0.0),
    trail("droplet", n=6, life=0.4, size=(0.06, 0.12), colors=["#a01828", "#4a0810"], blend="mix", scale="const", erode=0.2,
          gravity=[0, -10, 0], hq=True),
]
S["morwen.Q.hit"] = [
    puff("needle", at="center", n=6, colors=["#ffffff", "#e0c0c8"], size=[0.3, 0.45], life=0.5, emit="sphere", emit_r=0.2,
         speed=[3, 5], dir=[0, 0.5, 0], spread=100, gravity=[0, -10, 0], y=1.0, align="velocity", rot=False, spin=[0, 0],
         scale="const", erode=0.0),
    puff("droplet", at="center", n=8, blend="mix", colors=["#a01828", "#4a0810"], size=[0.12, 0.22], life=0.5, emit="sphere",
         emit_r=0.2, speed=[2, 4], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.2),
]
S["morwen.W"] = [   # 千丝罗网：一张蛛网在地上铺开，白丝从头拉到尾
    decal("web", at="mid", size=4.0, life=2.6, colors=["#2a1e22", "#a0949a"], grow=[0.3, 1.0, 0.35], erode=0.55, alpha=0.45),
    beam(tex="thread", width=0.16, life=0.6, colors=["#c0a0a8", "#ffffff"], scroll=0.0, y=0.3, erode=0.3, tile=3.0),
    puff("glint", at="mid", n=10, emit="line", line_w=1.0, colors=["#ffffff", "#e0c0c8"], size=[0.2, 0.4], life=0.5, speed=[0, 0.2],
         y=0.3, scale="pop", erode=0.0),
]
S["morwen.E"] = [
    beam(tex="thread", width=0.2, life=0.4, colors=["#c0a0a8", "#ffffff"], scroll=-18.0, y=1.0, erode=0.3, tile=4.0),
]
S["morwen.E.land"] = [   # 锁链绞杀：落地时丝线一圈绞紧
    decal("web", at="center", size=3.0, life=1.4, colors=["#2a1e22", "#a0949a"], grow=[1.4, 0.9, 0.3], erode=0.55, alpha=0.5, spin=2.0),
    puff("needle", at="center", n=12, colors=["#ffffff", "#e0c0c8"], size=[0.35, 0.5], life=0.4, emit="ring", emit_r=1.8, inner=0.8,
         speed=[0.5, 1], radial=[-10, -8], y=1.0, align="velocity", rot=False, spin=[0, 0], scale="const", erode=0.0),
    puff("droplet", at="center", n=10, blend="mix", colors=["#a01828", "#4a0810"], size=[0.14, 0.26], life=0.6, emit="sphere",
         emit_r=0.4, speed=[2, 4], dir=[0, 1, 0], spread=80, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.2),
]
S["morwen.R"] = [   # 千针归寂：一圈针悬在空中，然后一齐扎向地面
    puff("needle", at="center", n=40, colors=["#ffffff", "#e0c0c8"], size=[0.45, 0.7], life=0.7, emit="ring", emit_rk=0.9, inner=0.1,
         speed=[0.1, 0.2], dir=[0, 1, 0], y=3.0, damping=[6, 8], align="velocity", rot=False, spin=[0, 0], scale="const", erode=0.0),
    puff("needle", at="center", n=40, colors=["#ffffff", "#e0c0c8"], size=[0.45, 0.7], life=0.3, emit="ring", emit_rk=0.9, inner=0.1,
         speed=[12, 16], dir=[0, -1, 0], spread=4, y=3.0, align="velocity", rot=False, spin=[0, 0], scale="const", erode=0.0, delay=0.55),
    decal("web", at="center", size_rk=1.4, life=2.0, colors=["#2a1e22", "#a0949a"], grow=[0.3, 1.0, 0.3], erode=0.55, alpha=0.45,
          delay=0.75),
    puff("droplet", at="center", n=24, blend="mix", colors=["#a01828", "#4a0810"], size=[0.14, 0.26], life=0.6, emit="sphere",
         emit_rk=0.8, speed=[1.5, 3], dir=[0, 1, 0], spread=60, gravity=[0, -14, 0], y=0.4, scale="const", erode=0.2, delay=0.8),
]

# ========================================================================= 塔姆辛 tamsin
# 锁魂：铁链、铁笼、青白魂火。
S["tamsin.Q"] = [
    sparks(at="origin", n=8, speed=(4, 7), dir=(0, 0.3, 1), spread=30, colors=("#e0f0ff", "#6a8aa0"), y=1.0),
]
S["tamsin.Q.proj"] = [
    head("flame", size=0.5, colors=["#a0f0f8", "#40c0d0"], erode=0.4, spin=[0, 0]),
    head("shard", size=0.45, colors=["#c8d0d8", "#4a5058"], blend="mix", spin=[-500, 500], erode=0.1, amount=2),
    trail("spark", n=18, life=0.25, size=(0.07, 0.13), colors=["#e0f0ff", "#6a8aa0"], align="velocity", erode=0.0),
    trail("flame", n=10, life=0.4, size=(0.15, 0.3), colors=["#c0ffff", "#106070"], erode=0.5, hq=True),
]
S["tamsin.Q.hit"] = [
    puff("flame", at="center", n=10, colors=["#a0f0f8", "#40c0d0", "#00202800"], size=[0.4, 0.7], life=0.5, emit="sphere", emit_r=0.3,
         speed=[1, 2], dir=[0, 1, 0], spread=50, y=1.0, scale="pop", erode=0.5),
    sparks(at="center", n=12, speed=(4, 8), dir=(0, 0.5, 0), spread=100, colors=("#e0f0ff", "#6a8aa0"), y=1.0),
]
S["tamsin.W"] = [   # 铁笼禁闭：地上落下一个笼子的影子，铁栏从地里升起
    decal("smoke", at="center", size_rk=1.0, life=2.6, colors=["#05080acc", "#1a2a30"], blend="mix", grow=[1.4, 1.0, 0.25], erode=0.8, alpha=0.6),
    puff("shard", at="center", n=16, blend="mix", colors=["#c8d0d8", "#3a4048"], size=[0.2, 0.3], life=0.6, emit="ring", emit_rk=1.0,
         inner=0.95, speed=[3, 5], dir=[0, 1, 0], spread=5, gravity=[0, -8, 0], y=0.0, scale="const", erode=0.2),
    sparks(at="center", n=16, emit="ring", emit_rk=1.0, inner=0.95, speed=(2, 4), dir=(0, 1, 0), spread=40,
           colors=("#e0f0ff", "#6a8aa0"), y=0.1),
]
S["tamsin.W.tick"] = {"every": 0.5, "layers": [
    puff("flame", at="center", n=6, colors=["#c0ffff", "#2a90a0", "#00202800"], size=[0.15, 0.28], life=0.9, emit="ring", emit_rk=1.0,
         inner=0.9, speed=[0.4, 1], dir=[0, 1, 0], y=0.1, scale="shrink", erode=0.4),
]}
S["tamsin.E"] = [   # 囚笼：一圈魂火锁链往里一收
    puff("flame", at="center", n=20, colors=["#a0f0f8", "#40c0d0", "#00202800"], size=[0.3, 0.5], life=0.6, emit="ring", emit_rk=1.0,
         inner=0.9, speed=[0.5, 1], radial=[-8, -6], y=0.8, scale="shrink", erode=0.5),
    sparks(at="center", n=14, speed=(3, 6), dir=(0, 1, 0), spread=60, colors=("#e0f0ff", "#6a8aa0"), y=0.6, delay=0.3),
]
S["tamsin.R"] = [   # 终身监禁：天上落下一座大笼，地面一震，魂火一圈圈往上烧
    beam(sky=True, at="center", height=9.0, width=0.6, tex="chainrow", blend="mix", colors=["#30383e", "#a0aab0"], scroll=-24.0,
         life=0.4, erode=0.2, tile=8.0, y=0.0),
    decal("cage", at="center", size_rk=1.1, life=2.4, colors=["#10161c", "#5a6a78"], grow=[2.0, 1.0, 0.3], erode=0.5, alpha=0.55, delay=0.15),
    wave(at="center", size_rk=1.1, life=0.5, colors=["#1a5060", "#7ab8c8"], delay=0.15, alpha=0.45),
    puff("flame", at="center", n=30, colors=["#a0f0f8", "#40c0d0", "#00202800"], size=[0.3, 0.6], life=1.2, emit="ring", emit_rk=1.0,
         inner=0.85, speed=[1, 2.5], dir=[0, 1, 0], spread=10, y=0.1, scale="shrink", erode=0.5, delay=0.15),
    smoke(at="center", n=12, colors=["#5a6870", "#1a2028cc"], size=[1.2, 2.0], speed=[3, 5], dir=[0, 0.1, 0], spread=90,
          damping=[3, 4], life=1.0, y=0.3, delay=0.15),
]

# ========================================================================= 廷达罗斯 tindalos
# 锐角：折线的青色光、玻璃般的碎角，没有圆的东西。
S["tindalos.Q"] = [
    beam(tex="zigzag", width=0.5, life=0.3, colors=["#0a5a64", "#40b8c4"], scroll=12.0, y=1.0, erode=0.55, intensity=0.8),
    puff("shard", at="mid", n=14, emit="line", line_w=0.3, colors=["#e0ffff", "#20a0b0"], size=[0.2, 0.4], life=0.5,
         speed=[0.5, 1.5], spread=180, y=1.0, scale="shrink", erode=0.3),
]
S["tindalos.Q.land"] = [
    puff("shard", at="center", n=12, colors=["#e0ffff", "#20a0b0"], size=[0.25, 0.45], life=0.5, emit="sphere", emit_r=0.3,
         speed=[4, 7], dir=[0, 0.4, 0], spread=90, gravity=[0, -8, 0], y=0.8, scale="shrink", erode=0.3),
    decal("crack", at="center", size=2.0, life=1.2, colors=["#04181c", "#1c5a64"], blend="mix", erode=0.9),
]
S["tindalos.W"] = {"overlay": True, "layers": [   # 保留原来的棱镜，只在落点加几片碎角
    puff("shard", at="center", n=12, colors=["#e0ffff", "#20a0b0"], size=[0.25, 0.45], life=0.6, emit="ring", emit_rk=1.0, inner=0.8,
         speed=[0.5, 1], dir=[0, 1, 0], spread=20, y=0.2, scale="shrink", erode=0.3),
]}
S["tindalos.E"] = [   # 猎犬嗅觉：一道折线光从角落里窜过去
    bolt(width=0.2, life=0.3, jag=0.9, segs=6, flicker=1, colors=["#106a78", "#80e0e8"], y=1.0),
    puff("shard", at="from", n=10, colors=["#e0ffff", "#20a0b0"], size=[0.25, 0.45], life=0.5, speed=[2, 4], dir=[0, 0.5, 0],
         spread=90, y=1.0, scale="shrink", erode=0.3),
    puff("shard", at="to", n=12, colors=["#e0ffff", "#20a0b0"], size=[0.25, 0.45], life=0.5, emit="sphere", emit_r=1.2,
         speed=[0.5, 1], radial=[-6, -4], y=1.0, scale="shrink", erode=0.3),
    puff("glint", at="to", n=1, colors=["#ffffff", "#a0f8ff"], size=[1.4, 1.4], life=0.25, speed=[0, 0], y=1.0, scale="pop", erode=0.0),
]
S["tindalos.R"] = [   # 阿撒托斯之笛：地上划出折线裂纹，四周的空间碎角一齐往外弹
    decal("crack", at="center", size_rk=1.2, life=2.0, colors=["#04181c", "#1c5a64"], blend="mix", erode=0.85, grow=[0.2, 1.0, 0.3]),
    puff("shard", at="center", n=40, colors=["#e0ffff", "#20a0b0"], size=[0.3, 0.6], life=0.8, emit="sphere", emit_r=0.8,
         speed=[8, 14], dir=[0, 0.2, 0], spread=90, damping=[2, 3], y=0.8, scale="shrink", erode=0.3),
    bolt(sky=7.0, at="center", width=0.25, life=0.35, jag=0.9, segs=6, flicker=3, colors=["#106a78", "#80e0e8"]),
    wave(at="center", size_rk=1.0, life=0.5, colors=["#0a4a54", "#5ab0bc"], alpha=0.45),
    light(at="center", energy=1.8, life=0.4, colors=["#60f0ff"]),
]

# ========================================================================= 哈斯塔 hastur
# 无面：黄色的长绸带、碎裂的白面具。
S["hastur.Q"] = [
    puff("ribbon", at="mid", n=16, emit="line", line_w=0.4, colors=["#f0d040", "#7a5a08"], size=[0.6, 1.1], life=0.9, speed=[0.5, 1.2],
         dir=[0, 1, 0], spread=50, y=1.0, spin=[-120, 120], scale="const", erode=0.6),
    puff("mask", at="from", n=1, blend="mix", colors=["#f4f0e4", "#a09a88"], size=[0.8, 0.8], life=0.8, speed=[0.3, 0.3], dir=[0, 1, 0],
         spread=0, y=1.4, rot=False, spin=[0, 0], scale="const", erode=0.7),
]
S["hastur.Q.再施放"] = [   # 回到残影：绸带一甩，人从面具后面出来
    puff("ribbon", at="to", n=14, colors=["#f0d040", "#7a5a08"], size=[0.6, 1.0], life=0.7, emit="sphere", emit_r=1.2, speed=[0.5, 1],
         radial=[-5, -3], tangent=[3, 5], y=1.0, spin=[-200, 200], scale="shrink", erode=0.6),
    puff("mask", at="to", n=4, blend="mix", colors=["#f4f0e4", "#a09a88"], size=[0.3, 0.5], life=0.6, emit="sphere", emit_r=0.4,
         speed=[3, 5], dir=[0, 0.5, 0], spread=90, gravity=[0, -10, 0], y=1.3, spin=[-400, 400], scale="const", erode=0.3),
]
S["hastur.W"] = [   # 不可名状之舞：一圈黄绸转起来
    puff("ribbon", at="center", n=22, colors=["#f0d040", "#7a5a08"], size=[0.7, 1.2], life=0.8, emit="ring", emit_rk=0.8, inner=0.6,
         speed=[0.2, 0.5], tangent=[8, 11], dir=[0, 1, 0], y=0.9, spin=[-200, 200], scale="shrink", erode=0.6),
    arc(at="center", arc=320, r_in=0.5, r_out=0.95, sweep=0.25, life=0.5, colors=["#a07a10", "#fff0a0"], y=0.8, intensity=0.8),
    puff("mask", at="center", n=6, blend="mix", colors=["#f4f0e4", "#a09a88"], size=[0.25, 0.4], life=0.8, emit="ring", emit_rk=0.8,
         inner=0.6, speed=[2, 3], dir=[0, 1, 0], spread=50, gravity=[0, -8, 0], y=1.2, spin=[-400, 400], scale="const", erode=0.3),
]
S["hastur.E"] = {"overlay": True, "layers": [   # 保留原来的黄幕，加几条飘带
    puff("ribbon", at="to", n=10, colors=["#f0d040", "#7a5a08"], size=[0.6, 1.0], life=0.9, emit="sphere", emit_r=0.8, speed=[0.4, 1],
         dir=[0, 1, 0], spread=40, y=1.0, spin=[-150, 150], scale="const", erode=0.6),
]}
S["hastur.E.再施放"] = [   # 谢幕：面具"啪"地裂开，黄光往上冲
    puff("mask", at="center", n=8, blend="mix", colors=["#f4f0e4", "#a09a88"], size=[0.35, 0.6], life=0.9, emit="sphere", emit_r=0.4,
         speed=[4, 7], dir=[0, 0.6, 0], spread=90, gravity=[0, -12, 0], y=1.3, spin=[-500, 500], scale="const", erode=0.3),
    beam(sky=True, at="center", height=8.0, width=1.2, colors=["#a07808", "#e8c060"], scroll=-12.0, life=0.5, erode=0.55, y=0.0),
    puff("ribbon", at="center", n=16, colors=["#f0d040", "#7a5a08"], size=[0.7, 1.2], life=1.0, emit="ring", emit_r=1.0, inner=0.4,
         speed=[2, 4], dir=[0, 1, 0], spread=20, y=0.4, spin=[-200, 200], scale="const", erode=0.6),
    light(at="center", energy=1.8, life=0.4, colors=["#ffe060"]),
]

# ========================================================================= 傩面武僧·烬 jin
# 傩面：业火、金刚金光、傩面碎片。阿修罗形态是血红色的火。
S["jin.Q"] = [
    puff("flame", at="mid", n=16, emit="line", line_w=0.4, colors=["#ffcf80", "#ff8020", "#60100000"], size=[0.4, 0.8], life=0.4,
         speed=[0.5, 1.5], dir=[0, 1, 0], spread=40, y=0.6, scale="shrink", erode=0.55),
]
S["jin.Q.land"] = [   # 崩山重拳：拳落地，地面裂开喷火
    puff("flame", at="center", n=18, colors=["#ffcf80", "#ff8020", "#60100000"], size=[0.7, 1.3], life=0.5, emit="sphere", emit_r=0.4,
         speed=[3, 6], dir=[0, 1, 0], spread=60, y=0.3, scale="pop", erode=0.6),
    smoke(at="center", n=12, colors=["#6a5040cc", "#20141088"], size=[1.0, 1.8], speed=[3, 5], dir=[0, 0.1, 0], spread=90,
          damping=[3, 4], life=1.0, y=0.3),
    decal("crack", at="center", size=3.0, life=1.8, colors=["#1a0a04", "#6a3416"], blend="mix", erode=0.9),
    wave(at="center", size=3.2, life=0.4, colors=["#8a3a10", "#d89a50"], alpha=0.45),
]
S["jin.W"] = [   # 不动金刚身：一圈金光罩住，金粉往下落
    wave(at="center", size_rk=1.0, life=0.5, colors=["#7a5410", "#d0a860"], alpha=0.45),
    puff("wisp", at="center", n=10, colors=["#c89a40", "#6a4a10"], size=[0.6, 1.0], life=1.0, emit="ring", emit_rk=0.9, inner=0.8,
         speed=[0.6, 1.2], dir=[0, 1, 0], spread=10, y=0.3, erode=0.85, intensity=0.4),
    puff("grain", at="center", n=24, colors=["#fff4c0", "#d0a020"], size=[0.08, 0.14], life=1.2, emit="sphere", emit_rk=0.7,
         speed=[0.2, 0.5], dir=[0, -1, 0], spread=10, gravity=[0, -2, 0], y=2.4, scale="const", erode=0.0),
    light(at="center", energy=1.2, life=0.5, colors=["#ffd060"]),
]
S["jin.E"] = [   # 傩面反转：面具碎片绕一圈，一阵火风
    puff("mask", at="center", n=6, blend="mix", colors=["#f0e0c8", "#9a7050"], size=[0.4, 0.6], life=0.8, emit="ring", emit_r=1.0,
         inner=0.8, speed=[0.2, 0.5], tangent=[6, 8], dir=[0, 1, 0], y=1.4, spin=[-300, 300], scale="shrink", erode=0.4),
    puff("flame", at="center", n=14, colors=["#ffcf80", "#ff6020", "#60100000"], size=[0.5, 0.9], life=0.6, emit="ring", emit_r=0.8,
         inner=0.4, speed=[1, 2], tangent=[4, 6], dir=[0, 1, 0], y=0.4, scale="shrink", erode=0.55),
]
S["jin.R"] = [
    puff("flame", at="mid", n=24, emit="line", line_w=0.6, colors=["#ffcf80", "#ff5010", "#60100000"], size=[0.6, 1.1], life=0.5,
         speed=[1, 2], dir=[0, 1, 0], spread=30, y=0.5, scale="shrink", erode=0.55),
]
S["jin.R.land"] = [   # 舍身·业火焚心：落地炸起一根火柱
    beam(sky=True, at="center", height=7.0, width=1.8, colors=["#a02808", "#ffb060"], scroll=-16.0, life=0.55, erode=0.6, y=0.0),
    puff("flame", at="center", n=30, colors=["#ffcf80", "#ff5010", "#60100000"], size=[0.9, 1.7], life=0.7, emit="sphere", emit_r=0.8,
         speed=[3, 7], dir=[0, 1, 0], spread=50, y=0.3, scale="pop", erode=0.6),
    sparks(at="center", n=30, speed=(6, 12), dir=(0, 1, 0), spread=70, colors=("#fff4d0", "#ff6020"), y=0.5),
    decal("crack", at="center", size=3.6, life=2.0, colors=["#1a0604", "#6a2410"], blend="mix", erode=0.9),
    light(at="center", energy=2.4, life=0.5, colors=["#ff7030"]),
]
S["jin.Q.解·瞬身裂空"] = [   # 阿修罗形态：血火残影一闪
    puff("flame", at="from", n=14, colors=["#ff9a8a", "#e01020", "#40000400"], size=[0.6, 1.0], life=0.45, speed=[1, 3], dir=[0, 1, 0],
         spread=60, y=0.8, scale="shrink", erode=0.6),
    puff("wisp", at="mid", n=12, emit="line", line_w=0.3, colors=["#ff4040", "#3a0004"], size=[0.5, 0.9], life=0.4, speed=[0.1, 0.4],
         y=1.0, erode=0.85, intensity=0.8),
    puff("flame", at="to", n=14, colors=["#ff9a8a", "#e01020", "#40000400"], size=[0.6, 1.0], life=0.45, emit="sphere", emit_r=1.0,
         speed=[1, 2], radial=[-5, -3], y=0.8, scale="shrink", erode=0.6),
]
S["jin.W.捌·万刃绞杀"] = [
    arc(at="origin", arc=70, r_in=0.2, r_out=1.0, sweep=0.06, life=0.25, colors=["#a00010", "#ffb0a0"], y=1.0, tilt=-8, intensity=1.1),
    arc(at="origin", arc=70, r_in=0.25, r_out=0.95, sweep=0.06, life=0.25, colors=["#a00010", "#ffb0a0"], y=1.1, tilt=8, flip=True,
        delay=0.1, intensity=1.1),
    arc(at="origin", arc=70, r_in=0.2, r_out=1.0, sweep=0.06, life=0.25, colors=["#a00010", "#ffb0a0"], y=0.9, tilt=-2, delay=0.2,
        intensity=1.1),
    sparks(at="front", n=20, speed=(5, 9), dir=(0, 0.3, 1), spread=50, colors=("#ffe0d0", "#e01020")),
]
S["jin.R.伏魔·血月屠场"] = [
    decal("ink", at="center", size_rk=1.6, life=2.2, colors=["#3a0004ee", "#a01020"], blend="mix", grow=[0.2, 1.0, 0.4], erode=0.85),
    puff("orb", at="center", n=1, colors=["#e07060", "#8a0010"], size=[3.0, 3.0], life=1.6, speed=[0, 0], y=7.0, scale="pop",
         erode=0.5, rot=False, intensity=0.8),
    puff("flame", at="center", n=30, colors=["#ff9a8a", "#e01020", "#40000400"], size=[0.4, 0.8], life=1.2, emit="ring", emit_rk=1.0,
         inner=0.85, speed=[1, 2.5], dir=[0, 1, 0], spread=10, y=0.1, scale="shrink", erode=0.5),
    wave(at="center", size_rk=1.0, life=0.6, colors=["#6a0010", "#c06060"], alpha=0.45),
]

# ========================================================================= 司空曜 sikong_yao
# 星瞳：星点和星尘。W、E 保留原来的专属样式，只加一点星尘。
S["sikong_yao.Q"] = [   # 星引·苍：一团星尘往中心旋进去
    puff("star", at="center", n=18, colors=["#b0c4ff", "#4a68c0"], size=[0.14, 0.26], life=1.0, emit="ring", emit_rk=1.0, inner=0.6,
         speed=[0.3, 0.6], radial=[-1.6, -0.8], tangent=[5, 7], y=0.8, scale="pop", erode=0.0, intensity=0.6),
    puff("wisp", at="center", n=6, colors=["#5a70c0", "#101a50"], size=[0.6, 1.0], life=0.8, emit="ring", emit_rk=0.6, inner=0.4,
         speed=[0.2, 0.4], radial=[-3, -2], tangent=[4, 6], y=0.8, erode=0.85, intensity=0.5),
]
S["sikong_yao.Q.tick"] = {"every": 0.5, "layers": [
    puff("star", at="center", n=6, colors=["#b0c4ff", "#4a68c0"], size=[0.12, 0.22], life=0.8, emit="ring", emit_rk=1.0, inner=0.7,
         speed=[0.2, 0.4], radial=[-1.6, -0.8], tangent=[5, 7], y=0.8, scale="pop", erode=0.0, intensity=0.6),
]}
S["sikong_yao.W"] = {"overlay": True, "layers": [
    puff("star", at="mid", n=16, emit="line", line_w=1.0, colors=["#ffffff", "#ff8aa0"], size=[0.12, 0.24], life=0.6, speed=[1, 2],
         spread=180, y=1.0, scale="pop", erode=0.0),
]}
S["sikong_yao.E"] = {"overlay": True, "layers": [
    puff("star", at="mid", n=24, emit="line", line_w=0.8, colors=["#ffffff", "#c090ff"], size=[0.12, 0.24], life=0.8, speed=[0.3, 1],
         spread=180, y=1.0, scale="pop", erode=0.0, delay=0.2),
]}
S["sikong_yao.R"] = [   # 领域·万象归寂：地上一圈星空慢慢转，星点从地里浮起
    decal("smoke", at="center", size_rk=1.0, life=3.0, colors=["#04021aaa", "#1a1450"], blend="mix", spin=0.3, grow=[0.2, 1.0, 0.5], erode=0.8),
    puff("star", at="center", n=40, colors=["#ffffff", "#a090ff"], size=[0.12, 0.26], life=1.6, emit="sphere", emit_rk=0.9,
         speed=[0.1, 0.4], dir=[0, 1, 0], y=0.5, scale="pop", erode=0.0),
    wave(at="center", size_rk=1.0, life=0.6, colors=["#4a3ab0", "#e0d8ff"], alpha=0.6),
]
S["sikong_yao.R.tick"] = {"every": 0.5, "layers": [
    puff("star", at="center", n=8, colors=["#ffffff", "#a090ff"], size=[0.1, 0.22], life=1.2, emit="sphere", emit_rk=0.9,
         speed=[0.2, 0.5], dir=[0, 1, 0], y=0.3, scale="pop", erode=0.0),
]}

# ========================================================================= 墨渊 moyuan
# 墨渊本来就有一整套水墨专属样式，保留，只在出手时加一点墨点飞溅。
S["moyuan.Q"] = {"overlay": True, "layers": [
    puff("droplet", at="origin", n=12, blend="mix", colors=["#0a0a0c", "#2a2a30"], size=[0.15, 0.3], life=0.6, speed=[3, 6],
         dir=[0, 0.5, 1], spread=50, gravity=[0, -14, 0], y=1.0, scale="const", erode=0.3),
]}
S["moyuan.W"] = {"overlay": True, "layers": [
    puff("droplet", at="center", n=14, blend="mix", colors=["#0a0a0c", "#2a2a30"], size=[0.15, 0.3], life=0.6, emit="sphere", emit_r=0.6,
         speed=[3, 5], dir=[0, 1, 0], spread=60, gravity=[0, -14, 0], y=0.3, scale="const", erode=0.3),
]}
S["moyuan.R"] = {"overlay": True, "layers": [
    puff("droplet", at="center", n=24, blend="mix", colors=["#0a0a0c", "#2a2a30"], size=[0.2, 0.4], life=0.8, emit="ring", emit_rk=0.6,
         inner=0.2, speed=[4, 7], dir=[0, 1, 0], spread=40, gravity=[0, -14, 0], y=0.2, scale="const", erode=0.3),
]}
