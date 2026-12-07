# 英雄扩展 B 批 (4 位)

数据：`assets/data/hero_roster_ext_b.json`、`assets/data/unit_models_ext_b.json`；美术 `assets/art/{sprite,portrait,concept,skill}_<id>*.png`
（Figma gpt-image 生成概念图 + PIL 抠图/裁切）。测试：`kit_test.gd --hero=<id>` 全部 PASS（0 fail / 0 warn），
`tests/integration/hero_probe_b_test.gd` 60 秒模拟对局无英雄相关脚本错误。截图见 `production/qa/evidence/heroes_b/`。
所有技能数值为 1 级数值；每位英雄至多一个位移技能（仅 maelis E）。

| id | 名称 / 职业 | 路线 | 伤害 | 标志机制 | 被动类型 | 技能概要 | 希望的引擎功能 |
|---|---|---|---|---|---|---|---|
| lucan | 卢坎·六弹 / 轮盘枪手 (射手/标记) | bot | phys | 六发轮盘 + 标记引爆 + 自损换攻速（弹药/赌命） | nth_attack (n=6，对被标记目标 ×1.3) | Q 炸裂魔弹(爆裂+标记) / W 赌命一搏(8%当前生命换攻速吸血+3次强化普攻) / E 赌桌领域(减速+标记+友军攻速) / R 终局裁决(1秒延迟爆破，标记×1.35，处决×1.6) | 真正的弹仓层数（可见 6 格、技能消耗/补充弹仓）；`delay` 爆破在被击杀施法者时的行为 |
| maelis | 玛莉丝·雾纱 / 迷雾织女 (法师/控制) | mid | magic | 迷雾领域与视野控制（友军隐匿、敌人现形） | low_hp (化雾：隐身+护盾+加速) | Q 迷雾弹(直击+现形雾团) / W 雾幕(友军隐匿加速，敌人减速失理智) / E 雾遁(唯一位移，落点伤害减速现形，抵达隐身) / R 迷雾降临(5.5米大雾 6 秒) | 区域内“敌方视野遮蔽/友方真正隐形”（现在只是反复刷新隐身）；留下雾影替身 + 换位 |
| brannoch | 布兰诺克·沉锚 / 溺亡锚手 (坦克/战士) | top | phys | 沉锚/浮潮形态切换(recast) + 血契自损 + 锚地区域 | nth_attack (n=3，缠绕减速+护盾) | Q 抡锚横扫(120°扇形减速) / W 沉锚·浮潮(第一次减伤+减速移速，再按转爆发击退+增伤) / E 抛锚镇地(减速削甲区域) / R 溺亡契约(献祭15%生命→击退眩晕+220护盾+吸血) | 形态被动/可见的形态图标；沉锚期间吸收的伤害转化为浮潮伤害 |
| hollis | 霍利斯·掘墓 / 腐骨掘墓人 (战士/刺客) | jungle | phys | 野区续航 + 偷野处决 + 区域封锁（吸血墓地） | nth_attack (n=3，对野怪×2.2，回血+流血) | Q 铁铲掘击(对野怪×1.6，流血) / W 腐骨洼地(对野怪×2，减速削甲) / E 窃取战利品(目标<35%生命伤害×2，回血，加速；对野怪×2.2) / R 公墓扩张(7秒墓地，减速、每次命中回血) | 每清一波野怪的永久成长层数；击杀野怪触发 `on_kill`（目前只有击杀英雄触发） |

## 设计要点

* lucan：不是“直线射手”——第 6 发必定为强化弹，Q/E 持续给目标上标记，被动与 R 都吃标记；W 是用生命换输出的赌注。
* maelis：以“雾”为核心，Q/W/R 都生成区域，对友军给 stealth/加速（ally_fx stealth 每 tick 刷新），对敌人给 reveal/减速/夺理智。
* brannoch：W 使用 `recast`（引擎已有但此前无英雄使用）。第一段只给减伤与减速，因此即使 0.3 秒冷却被连点也不会叠加收益；第二段释放后才进入真实冷却。
* hollis：不依赖位移，依靠 vs_monster 倍率、execute 偷怪、吸血区域；拾荒者定位（猎杀由引擎自动携带）。

## 发现的引擎问题

1. `src/gameplay/summoner_spells.gd:47`：`out.insert(0, "smite") if out.size() == 0 else out.append("smite")` 把返回 void 的方法放进三元表达式，
   每次有打野英雄(含 hollis)入场都会报 `SCRIPT ERROR: Trying to get a return value of a method that returns "void"`（`fix_choice` 之后猎杀的补全可能失效）。
2. `recast` 技能若在窗口内没有二次施放，`cd_left` 停留在 0.3 秒，窗口过期后不会启动真实冷却（可无限重复第一段）。
   brannoch W 第一段因此被设计为“无叠加收益”，但建议在 `Unit._process` 窗口过期时把 `cd_left` 置为 `data.cd`。
3. 召唤物风格仍受 kit_test 限制为 wisp/turret/raven/tentacle/ink/thrall，无法新增 `summon_<name>` 风格（未使用）。
