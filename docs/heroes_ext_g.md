# 英雄扩展 G 批：PROJECT: NEXUS 联动 — 凯恩·沃克（AEGIS）/ 伊森·雷克（RIFT）/ 薇拉·陈（ECHO）

设计来源：用户提供的《PROJECT: NEXUS 角色设计与 Blender 制作说明书 V3.0》（项目共享文件夹 魔王城活动_NEXUS/设计说明书_V3.0.md）。
数据：`assets/data/hero_roster_ext_g.json`、`assets/data/unit_models_ext_g.json`，由 `tools/balance/heroes_g_data.py` 生成（改数值改脚本再重跑）。
引擎：`src/gameplay/skill_ext_g.gd`（`SkillExtG`，「G 原语」），特效 `src/gameplay/vfx_ext_g.gd`（`VfxExtG`，25 种 g_* 样式，经 SkillVfx.play 镜像到联机客户端）。
其余文件只有单行钩子：skills（can_cast / variant / aim / after_cast / 韧性 / 免击退 / 命中 / 敌我效果键）、unit（冷却速度、tick、抗性、受伤、错误停顿缴械、普攻命中）、
summoner_spells（重力干扰禁闪现）、skill_projectile（生成 / 拦截 / 回程倍率 / 命中 / 结束）、attack_bolt（穹顶挡远程普攻）、skill_zone（_xg）、hero_ai、meta_data（short_name）。
测试：`tests/integration/hero_probe_g_test.gd`（每个机制断言 + 5v5 机器人对局），`kit_test.gd` 认识 G 的效果键。
美术：Blender 低多边形 3D 模型（`tools/blender_anim/nexus/`），动作图 `assets/art/anim/<id>_sheet.*`，立绘/头像/概念图/15 个技能图标。

三位都 `uses_sanity: false`（理智锁满、不发狂、不显示理智条）。显示名为真名加代号，`short_name` 用在记分板和击杀播报。

| id | 显示名 / 称号 | 路线 | 标志机制 |
|---|---|---|---|
| aegis | 凯恩·沃克（AEGIS）/ 零界壁垒 | support | 量子载荷 → 超频强化下一个技能；盾牌挡投射物；重力矩阵禁位移；冲到队友身前；穹顶挡外来弹道 |
| rift | 伊森·雷克（RIFT）/ 裂隙行者 | jungle | 技能留裂痕（≤3，5 秒）自动连线切割；和裂痕换位；突进引爆连线；大招坍缩全部裂痕（三角形加伤） |
| echo | 薇拉·陈（ECHO）/ 规则改写者 | mid | 资料碎片；W 轮流切换 向量/范围/回返 改写下一次 Q；数据残影错误停顿；大招两种规则组合 |

数值见 `tools/balance/heroes_g_data.py`（技能 desc 里写的是 1 级数值）。

## 和说明书不同的地方
- ECHO 的「选择规则」只有一个键：按 W 轮流切换，放 Q 时才扣碎片；没有碎片时规则先保留。
- AEGIS 平常收盾给吸收量 30% 的护盾（说明书只有超频反击）。
- RIFT 大招只引爆 14 米内的裂痕；没有裂痕时 W、R 不能用。
- 错误停顿 = 打断读条 + 0.75 秒不能普攻/放技能（可移动），同一英雄 4 秒一次。

## 已知限制
- 新状态（超频、重力干扰、错误停顿、已装填规则）只有特效提示，没有 HUD 图标；ECHO 头顶会显示当前规则的符号。
- 特效固定在施放点，不跟随英雄（护盾每 0.5 秒重新画一次）。
