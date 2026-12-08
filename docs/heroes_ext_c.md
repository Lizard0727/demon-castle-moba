# 英雄扩展 C 批 (3 位)

数据：`assets/data/hero_roster_ext_c.json`、`assets/data/unit_models_ext_c.json`、`unit_anim.json`(units 追加)；美术 `assets/art/{sprite,portrait,concept,skill}_<id>*.png`
（Figma gpt-image-2.5-flare 生成概念图/立绘/头像/技能图标 + PIL 抠图与缩放，风格与 A/B 批一致；立绘白底泛洪抠为真 alpha 304x396，技能图标圆形 alpha 128x128）。
测试：`kit_test.gd` fails=0 warns=0；`tests/integration/hero_probe_c_test.gd`（`--seconds=N --hero=<id> --shots=<dir>`）90 秒对局无脚本错误。截图见 `production/qa/evidence/heroes_c/`。

| id | 名称 / 职业 | 路线 | 伤害 | 标志机制 | 被动 | 技能概要 |
|---|---|---|---|---|---|---|
| sevrin | 瑟维恩·裂隙 / 刺客(突袭) | mid | phys | 闪现 + 标记 + 斩杀爆发 | nth_attack n=3：+28，越残血越高 | Q 裂隙飞刃(标记) / W 缝隙闪现(唯一位移，落点伤害减速) / E 断罪一击(标记×1.4，<30%×1.6，缩短冷却2秒) / R 终幕裂隙(0.6秒延迟，<40%×2) |
| morwen | 莫薇恩·无声 / 刺客(潜行) | bot | phys | 潜行 + 标记连锁，从暗处收割 | nth_attack n=3：标记+流血 | Q 缚魂针(标记减速) / W 影幕(隐身加速，下一击沉默，标记×1.5) / E 锁链绞杀(唯一位移，扑向标记目标定身) / R 千针归寂(全场照出，标记×2，自身隐身并缩短冷却) |
| tamsin | 塔姆辛·锁魂 / 控制(战士) | top | magic | 锁链拖拽 + 定身 + 区域封锁，联盟里缺少的硬控职业 | nth_attack n=3：减速+护盾 | Q 勾魂锁(拖近3米+定身) / W 镣铐领域(持续减速区) / E 囚笼(延迟定身1.5秒+护盾) / R 终身监禁(延迟，拖向中心+眩晕1.8秒+沉默) |

## 与现有刺客的区别

* orrin（深渊跃击+陷阱）、gideon（乌鸦召唤+突进）、hollis（野区偷怪）：sevrin 靠“闪现进场→定点斩杀”，morwen 靠“隐身→标记→锁链扑杀”并用大招刷新冷却，二者皆无召唤物。
* 每位英雄至多一个位移（sevrin W blink、morwen E dash），tamsin 无位移。

## 说明 / 缺口

* 全部为现有引擎功能：无需新增引擎代码。`cd_refund` 对全部技能生效（非指定技能）。
* 美术已替换为 AI 生成图（原 PIL 占位已废弃）；三位立绘整体偏暗，游戏内偏小，`unit_models_ext_c.json` 的 light/height 与批次 B 相同。
