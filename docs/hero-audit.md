# 英雄审计：名称、技能机制独特性与 5v5 团队职能

范围：`assets/data/hero_roster.json` + `hero_roster_ext_{a,b,c}.json` 全部 23 位英雄、92 个技能、23 个被动。
工具：`python3 tools/balance/hero_audit.py --scores | --md | --check`（本文的矩阵由 `--md` 生成；`--check` 在出现
跨英雄同签名技能、某英雄新颖度≥2 的技能少于 3 个、或英雄没有团队职能时退出码为 1）。
重做由 `tools/balance/apply_hero_audit.py` 一次性写入 JSON（幂等，可重跑）。

## 1. 方法

**机制签名**：把每个技能拆成记号集合——投放方式 `D:action@at`（burst/line/projectile/dash/blink/zone/channel/summon/buff ×
self/point/dir/target/ally/any）、修饰 `M:`（cone、delay、trap、follow、barrier、boomerang、pierce、homing、多发、爆炸、落地区域、
recast、echo、召唤嘲讽、召唤光环、ally_minions、换位…）以及效果键（敌方 `E:`、区域 `Z:`、友方 `A:`、自身 `S:`、强化普攻 `N:`、
落地 `L:`）。数值被忽略（damage/atk_ratio 合并为 dmg，各类 vs_* 条件合并为 vs_cond），所以“只改了数字”的技能签名完全相同。

**相似度**：两技能记号集合的 Jaccard 系数。**新颖度 0-3**：
0 = 另有英雄拥有完全相同的签名；1 = 与其他英雄某技能相似度 ≥ 0.6（近似重复）；
2 = 组合独特（最相似 < 0.6）；3 = 组合独特且含有全游戏仅此一位英雄使用的机制记号。

**团队职能**：按记号推导（例：带控制的位移=开团，钩子/换位/放逐/锁链=抓单，友方护盾/减伤/接引=保护，伤害+斩杀/标记=爆发，
hp_ratio/破甲/易伤=反坦，wound=反治疗，reveal/守卫=视野，vs_structure/ally_minions/召唤物=推进，vs_monster/objective=野区资源，
区域=区域控制…；R 计 2 权重）。启发式结果只作为覆盖率参考，§5 是逐英雄的人工定位。

## 2. 结论速览

| 指标 | 审计前 | 重做后 |
|---|---|---|
| 新颖度分布 0/1/2/3 | 0 / **40** / 24 / 28 | 0 / **0** / 37 / 55 |
| 新颖度 ≥2 技能少于 3 个的英雄 | **14**（sevrin 0 个；lila、nyx、mirel、maelis、hollis 各 1 个） | **0**（每位英雄 4 个） |
| 跨英雄完全相同签名 | 0（但 40 个近似重复） | 0（kit_test 现在会 FAIL 这种情况） |
| 姓氏/称号冲突 | 4 组 | 0 |
| 跨英雄重名技能 | 1 组（沉锚） | 0 |
| 无人覆盖的团队职能 | 抓单（0 位主职）、反治疗（0）、推进（几乎只有召唤物） | 全部有人覆盖 |

重做替换了 **27 个技能**，另有 5 个在原机制上叠加新原语（gideon R 处决线、thorne W 圣域屏障、jasper R 巨像嘲讽、harold E 灯塔照明、
brannoch R 护盾爆裂），1 个只改名（brannoch W）；改写 3 个被动，改名 4 位英雄（姓氏/称号），新增 23 个小型通用引擎原语（§6）。

## 3. 名称审计

| 问题 | 涉及 | 处理 |
|---|---|---|
| 同姓「沉锚」、名字同为「布…」开头、同为上路锚手 | bram 布拉姆·沉锚 / brannoch 布兰诺克·沉锚（溺亡锚手） | brannoch 改为 **布兰诺克·潮契**，称号 **溺誓者**；其 W「沉锚·浮潮」与 bram W「沉锚」重名 → 改为 **溺契·沉浮** |
| 同为打野「掘墓人」、姓氏「墓铲 / 掘墓」 | gregor 格雷戈尔·墓铲（掘墓人）/ hollis 霍利斯·掘墓（腐骨掘墓人） | hollis 改为 **霍利斯·窃骨**，称号 **盗尸贼**（他的玩法本就是偷野、偷增益） |
| 名字相近（米蕾尔/玛莉丝）、姓氏都带「雾」、两人都是迷雾隐身领域 | mirel 米蕾尔·雾灯 / maelis 玛莉丝·雾纱（迷雾织女） | maelis 改为 **玛莉丝·镜纱**，称号 **镜纱织女**，整套技能改为镜像/替身/反射（雾留给米蕾尔） |
| 称号同义「无声 / 默言」 | morwen 莫薇恩·无声（无声织针人）/ thorne 索恩·默言（缄默修士，大招「无声圣钟」） | morwen 改为 **莫薇恩·千针**，称号 **影线织针人** |
| 轻微：瑟琳娜 / 瑟维恩 首字相同 | selena / sevrin | 性别、路线、玩法差异大，不改名（记录在案） |
| 技能名近似：铁链钩锁 / 勾魂锁 | aldric W / tamsin Q | tamsin Q 改为锁链系留机制并改名 **勾魂锁链** |

kit_test 新增静态检查：英雄“·”后的姓氏/称号不得重复、技能名不得跨英雄重复、技能签名不得跨英雄重复。

## 4. 审计前的重复簇（新颖度 ≤1 的 40 个技能）

* **近战扇形 + 减速/流血**（7 个）：aldric Q、selena Q、ezra Q、brannoch Q、hollis Q（相似度 0.8）、gregor Q、bram Q。
* **钩子**：aldric W 与 tamsin Q（投射物 + 拉近）。
* **群体护盾减伤爆发**：aldric E、thorne E、mirel E（0.75-0.8）。
* **持续减速区域**：tamsin W、brannoch E、hollis W/R、nyx W、lucan E、maelis W/R、mirel W/R、mara R（十余个，几乎只差数值）。
* **隐形陷阱**：orrin E、lila W、jasper E。
* **隐身 + 强化下一击**：orrin W、morwen W。
* **定点延迟控制大招**：bram R、gregor E、isabeau R、lucan R、tamsin R、sevrin R。
* **指向斩杀**：gideon R、sevrin E/R、hollis E。
* **标记飞弹**：gideon Q、sevrin Q、morwen Q、lucan Q、orrin Q。
* **伤害型闪现**：maelis E、sevrin W；**迷雾隐身领域**：mirel W/R 与 maelis W/R 几乎同一套。
* 被动：brannoch「锚链缠身」与 tamsin「枷锁加身」完全相同（第 3 击减速+护盾）；maelis 与 mirel 的低血隐身被动相同。

无团队职能：没有英雄整套技能毫无团战用途，但 **sevrin**（4 个技能全部是 gideon 的近似重复，只有“单杀”）、**maelis**（与 mirel
重叠）、**hollis**（只有野区）在 5v5 里没有别人替代不了的工作；抓单（钩/换位/放逐）、反治疗、推塔辅助、救援类位移在全阵容里缺位。

## 5. 重做清单（旧 → 新）与团队定位

| 英雄 / 键 | 旧技能 | 新技能 | 新机制（引擎原语） | 服务的团队工作 | 图标 |
|---|---|---|---|---|---|
| aldric Q | 挥灯重击（扇形减速） | **引灯挑衅** | 扇形伤害 + 嘲讽1秒 + 护盾（`taunt`） | 前排：把刺客从后排拉走 | 合适 |
| selena Q | 锯刃斩 | **裁罪锯斩** | 扇形流血 + 罪痕（`wound` 治疗-40%） | 反治疗（对 ezra/viola） | 合适 |
| orrin Q | 钩刃标记（直线） | **深潜声呐** | 贯穿声波：标记 + 现形（`reveal` 现在也照出草丛） | 侦察/反隐 + 刺杀起手 | 图标为钩刃，**略不符** |
| lila W | 噬语之印（隐形陷阱） | **噬语烙印** | 指向烙印，友军普攻引爆 4 次（`brand`） | 团队爆发 + 理智压制 | 合适（印记） |
| gideon R | 终末鸦鸣（倍率斩杀） | 终末鸦鸣 | 命中后低于 15% 直接处决（`cull`），去掉倍率斩杀 | 切后排收割 | 合适 |
| mara R | 终章·墨潮（减速区） | **终章·墨军** | 敌人伤害沉默；友方英雄与**小兵**护盾/增伤/加速（`ally_minions`） | 推进/拆塔（配合塔防规则）+ 团战 | 合适 |
| thorne W | 缄默圣域 | 缄默圣域（增强） | 圣域屏障：敌人无法进入（`barrier: out`） | 保护/反突进 | 合适 |
| thorne E | 苦修戒律（群体护盾） | **苦修代罚** | 指向友军：40% 伤害转由索恩承担（`at: ally` + `guard`） | 保护核心 | 图标为盾，可接受 |
| nyx W | 涨潮领域（减速区） | **涨潮接引** | 把友军拉向自己 6 米 + 护盾（`pull_to`） | 救援/保护 | 图标为潮水，可接受 |
| jasper R | 失控巨像 | 失控巨像（增强） | 巨像落地嘲讽 4 米 1.2 秒（召唤 `taunt`） | 前排/开团 | 合适 |
| harold E | 灯塔哨戒 | 灯塔哨戒（增强） | 哨兵附带 6 米照明光环：反隐、照草丛（召唤 `zone`） | 视野 | 合适 |
| ezra Q | 十字重击（扇形流血） | **血链圣痕** | 血链系留：每0.5秒吸血，跑远断链减速（`tether` tick） | 黏人续航/追击 | 十字架图标，**略不符** |
| isabeau Q | 流沙飞弹 | **回响沙弹** | 1.2 秒后原路回响再射一次（`echo`） | 消耗 | 合适 |
| mirel E | 灯油献祭（群体护盾） | **灯油引燃** | 单体护盾，3 秒后剩余护盾点燃炸伤周围（`shield_burst`） | 保护 + 反突进 | 合适 |
| lucan Q | 炸裂魔弹（标记） | **破甲魔弹** | 最大生命伤害 + 溅射破甲（hp_ratio + shred） | 反坦 | 合适 |
| maelis Q | 迷雾弹 | **镜丝追魂** | 追踪弹 + 沉默（homing） | 抓单/打断 | 图标为雾团，**不符** |
| maelis W | 雾幕（隐身区） | **镜中替身** | 召唤替身，现身嘲讽 3.5 米（召唤 `taunt`）+ 自身隐身 | 保护/反开团 | 雾幕图标，**不符** |
| maelis E | 雾遁（闪现） | **镜中门** | 立镜（伤害/现形），再施放穿镜瞬移（recast + `to: mark`） | 机动/侦察 | 雾遁图标，可接受 |
| maelis R | 迷雾降临（隐身区） | **万镜回廊** | 区域内友军反射 35% 伤害（`reflect`） | 团战反制 | 雾漩涡图标，**不符** |
| brannoch Q | 抡锚横扫 | **破城锚击** | 扇形 + 对建筑×1.8（`vs_structure`） | 推塔 | 合适 |
| brannoch E | 抛锚镇地（减速区） | **潮涌号令** | 7 米内友方小兵/英雄护盾增伤加速（`ally_minions`） | 带线推进（小兵在场时塔伤不受 30% 限制） | 砸地图标，**略不符** |
| brannoch R | 溺亡契约 | 溺亡契约（增强） | 护盾 4 秒后剩余部分炸开（`shield_burst`） | 前排 | 合适 |
| hollis Q | 铁铲掘击（扇形流血） | **嗅尸寻宝** | 对野怪/首领/塔 +35%（`objective`）+ 两次带反治疗的普攻 | 资源控制 | 铲击图标，**略不符** |
| hollis W | 腐骨洼地（减速区） | **腐臭随身** | 跟随光环：反治疗 50%（follow + `wound`） | 反治疗 | 合适 |
| hollis R | 公墓扩张（减速区） | **盗命** | 夺走护盾与增益（`steal`）+ 重伤 | 反护盾/反增益 | 墓地图标，**不符** |
| sevrin Q | 裂隙飞刃（标记弹） | **裂隙切割** | 长扇形 + 易伤 15%（对全队生效，`vulnerable`） | 团队爆发 | 合适 |
| sevrin W | 缝隙闪现 | **裂隙换位** | 与任一英雄互换位置（`at: any` + `to: swap`） | 抓单 / 救队友 | 合适 |
| sevrin R | 终幕裂隙（延迟斩杀） | **裂隙放逐** | 放逐 1.5 秒（无法行动/选取）后受伤（`banish`） | 隔离敌方核心 | 合适 |
| morwen Q | 缚魂针（标记弹） | **缝魂针** | 3 枚贯穿针，被缝英雄互相分担 30% 伤害（`soul_link`） | 团战 AoE 放大 | 合适 |
| morwen W | 影幕（隐身+强化一击） | **千丝罗网** | 宽直线定身，对标记×1.5 | 抓单/控制 | 隐身图标，**不符** |
| tamsin Q | 勾魂锁（钩子） | **勾魂锁链** | 锁链系留 3 秒：跑出 6.5 米被拽回眩晕，否则定身（`tether` snap/end） | 抓单 | 合适 |
| tamsin W | 镣铐领域（减速区） | **铁笼禁闭** | 笼内敌人无法走出（`barrier: in`） | 区域控制/抓单 | 合适 |
| brannoch W | 沉锚·浮潮 | **溺契·沉浮**（仅改名） | — | — | — |

被动：brannoch「锚链缠身」→ **破舱**（第4击对建筑×2并破甲）；maelis「化雾遁走」→ **碎镜**（低血无敌1秒+加速）；
sevrin「缝隙之刃」→ **裂隙回响**（参与击杀英雄——含助攻——刷新 4 秒冷却，引擎新增 on_kill `assist`）。

保留未改（审计后新颖度均 ≥2）：其余 59 个技能。理由：它们要么是英雄的标志（aldric W 钩子、viola 全套、bram 全套、gideon Q
回旋渡鸦…），要么在近似对的另一方被替换后已经独特（例如 lila R 黑洞、mirel W 迷雾、nyx Q、lucan E、harold Q）。任务要求“≤1 的技能都替换”，
本次对每个近似重复对只替换了一方（保留更具标志性的那个），因为替换双方会无谓地丢掉原本独特的身份；结果同样是 0 个 ≤1 的技能。

### 每位英雄的团队工作（人工定位）

| 英雄 | 路线 | 5v5 中的工作 |
|---|---|---|
| aldric 阿尔德里克 | 上 | 前排开团：钩人 + 嘲讽 + 群体护盾，大招移动减伤光域 |
| selena 瑟琳娜 | 上 | 持续输出斗士 + 反治疗 |
| ezra 以斯拉 | 上 | 吸血斗士：血链黏人追击 |
| bram 布拉姆 | 上 | 坦克：锚拖拽 + 落锚 %生命伤害（反坦） |
| brannoch 布兰诺克 | 上 | 推进/分推：建筑伤害 + 小兵号令，前排大招 |
| tamsin 塔姆辛 | 上 | 抓单控制：锁链系留、铁笼、牢门大招 |
| orrin 奥瑞恩 | 野 | 刺客 + 侦察：声呐反隐、陷阱视野、跃击 |
| gideon 吉迪恩 | 野 | 收割：标记→处决线 |
| gregor 格雷戈尔 | 野 | 资源与推进：墓触守卫、食尸鬼 |
| hollis 霍利斯 | 野 | 资源控制 + 反治疗 + 偷护盾/增益 |
| lila 莉拉 | 中 | 理智压制，烙印让全队普攻爆发，黑洞团控 |
| mara 玛拉 | 中 | 召唤与推进：墨军大招护送兵线 |
| isabeau 伊莎贝拉 | 中 | 消耗与控制：回响沙弹、回溯、定格 |
| maelis 玛莉丝 | 中 | 反开团法师：替身嘲讽、镜门、反射回廊 |
| sevrin 瑟维恩 | 中 | 抓单/隔离：易伤、换位拉人、放逐核心 |
| harold 哈罗德 | 下 | 远程消耗 + 视野（灯塔哨兵） |
| jasper 贾斯珀 | 下 | 陷阱与召唤前排（巨像嘲讽） |
| lucan 卢坎 | 下 | 反坦射手：%生命 + 破甲，赌局斩杀 |
| morwen 莫薇恩 | 下 | 缝合放大团战伤害 + 罗网定身 |
| viola 维奥拉 | 辅 | 治疗/净化 |
| thorne 索恩 | 辅 | 保护：代罚分担伤害、圣域屏障 |
| nyx 妮可丝 | 辅 | 救援与恐惧：接引队友、退潮牵引 |
| mirel 米蕾尔 | 辅 | 护盾与迷雾视野：灯油引燃反突进 |

## 6. 新引擎原语（详见 docs/skill-schema.md「v3 原语」）

`at: ally|any`、`echo`、blink `to: swap`、summon `taunt`/`zone`、zone `barrier: in|out`、敌方 fx `taunt` `tether` `soul_link`
`brand` `wound` `cull` `steal` `banish` `vs_structure`、友方 fx `guard` `pull_to` `shield_burst` `reflect` `objective`、技能标志
`ally_minions`、被动 on_kill `assist`、`reveal` 照出草丛。全部在 `src/gameplay/skills.gd` / `skill_zone.gd` / 新文件
`skill_link.gd`；`unit.gd` 只有 8 处一两行的钩子（on_hurt、wound、brand、taunt、objective、on_kill assist 参数、净化/无敌状态表），
`arena.gd` 1 行（助攻回调）。
联网：所有新视觉都走 `SkillVfx` / `PixelFx` / `Arena.spawn_beam`（已由 net_tap 镜像），玩法只在主机运行，**未改 src/net**。

## 7. 风险与 AI 提示缺口（src/ai 由其他人负责，未改）

* AI 只有 damage/engage/escape/heal/shield/buff/summon/zone 八种提示。缺口：
  ① `banish`（sevrin R）应优先对敌方核心使用——现按 damage 大招逻辑（多人或可击杀时）释放；
  ② `swap`（sevrin W）不会主动用来救队友，只按 engage 换敌人；
  ③ `ally_minions`（mara R、brannoch E）应在己方兵线附近释放——现按 zone/buff 在敌人附近释放；
  ④ `brand`（lila W）最好在有队友普攻时使用；⑤ recast 第二段（maelis E）的时机由通用逻辑决定；
  ⑥ `guard`/`pull_to`/`shield_burst`（thorne E、nyx W、mirel E）用 shield 提示，AI 会给最需要的友军使用——可用。
* 数值：沿用被替换技能的伤害/冷却档（Q/W/E 4-14 秒，R 40-60 秒，1 级数值，按技能等级缩放）；新机制（嘲讽、放逐、换位、处决线）
  的强度未做大规模对局平衡，只做了探针对局与 1v1 假人测试。
* 图标：标“不符”的 7 个图标（maelis Q/W/R、morwen W、hollis R 等）按要求未重绘，建议后续重绘。

## 7b. 批次 D：廷达罗斯 / 哈斯塔（docs/heroes_ext_d.md）

两位新英雄全部 8 个技能新颖度 3（见下表），独有机制来自 v4 原语（docs/skill-schema.md「v4 原语」，`src/gameplay/skill_ext.gd`）。
为让审计识别新机制，`hero_audit.py` 增加了令牌：`M:wall_phase`、`M:leave_summon`、`M:zone_once`/`M:zone_prism`、`M:blink_edge|behind|puppet`、
`M:target_status_*`/`M:target_kind_*`、`M:prey_sense`、`M:twin` + `E:twin.*`、嵌套 `confuse/barrage/ambush` 令牌，以及被动 `P:meter P:forms P:active P:full_attack`。
* 团队职能：廷达罗斯 = 下路射手（持续输出、区域控制、抓位移）；哈斯塔 = 打野刺客/战士（爆发、切后排、视野欺骗）。
* 套件规则例外：`lockon: true` 的位移（只能落到锁定目标身上：廷达罗斯 E、哈斯塔 E）不计入“每英雄至多一个位移”。两人各自只有一个自由位移（Q）。
* 风险：伪装（千面剧场）对人类敌人只是视觉欺骗，人类仍可点选；电脑英雄/塔/兵通过 `Unit.visible_to` 被骗。认知错乱只反转被诅咒者自己屏幕上的头顶血条和 HUD 血球。

## 7c. 批次 E：司空曜 / 墨渊（docs/heroes_ext_e.md）

两位联动英雄 8 个技能新颖度均 ≥2（司空曜 W 与 harold.Q 同为击退直线，Jaccard 0.50，其余全部 3），独有机制来自「E 原语」（docs/skill-schema.md「E 原语」，`src/gameplay/skill_ext_e.gd`）。
新增审计令牌：`M:proj_shove`、`M:zone_gravity|domain|ink_sea|collapse` + `C:*`（坍缩效果）、`M:summon_wall|cleave|share|cc_immune|threat`、`M:fusion_unlock`、`M:evolve` + `3*`（进化变体签名）；
职能规则：`wall_stun` → 抓单，引力/领域 → 区域控制+开团，融合/混伤 → 爆发+切后排，墙体召唤 → 保护+区域，`S:dive` → 开团+切后排，进化顺劈召唤 → 前排+开团。
* 团队职能：司空曜 = 中路法刺（区域控制、开团、抓单、爆发）；墨渊 = 打野控制刺客（地形制造、保护、开团；满魂后前排）。
* 套件规则：司空曜 E 只能在 Q、W 均于 3 秒内命中/施放后点亮 3 秒；墨渊 R 的进化变体有独立冷却（`x_cd2`），不与普通 R 共用。
* 风险：墨山碑是临时地形（MapTerrain.add_dynamic），会短暂改变寻路；刑天无视控制，只能被击杀或等 8 秒结束。静态 TTK 不计墙撞追加伤害、墨池普攻附伤和刑天顺劈，墨渊实战爆发约高 15-20%。

## 8. 重做后矩阵（tools/balance/hero_audit.py --md）
| 英雄 | 键 | 技能 | 投放 | 修饰 | 效果签名 | 冷却档 | 射程 | 新颖度 | 最相似 (Jaccard) | 独有机制 | 团队职能 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| aldric | Q | 引灯挑衅 | burst@self | cone | E:dmg E:taunt S:shield | short | 4.0 | 3 | sevrin.Q 0.50 | E:taunt | 前排 保护 |
| aldric | W | 铁链钩锁 | projectile@dir | proj_pull_to_caster | E:dmg E:pull E:slow | mid | 9 | 3 | nyx.Q 0.50 | M:proj_pull_to_caster | 抓单 消耗 |
| aldric | E | 光幕守护 | burst@self |  | A:reduce A:sanity A:shield | long | 5 | 2 | viola.R 0.38 | - | 保护 治疗/护盾 |
| aldric | R | 点亮领域 | zone@self | zone_follow | Z:dmg Z:slow ZA:reduce ZA:sanity | ult |  | 2 | hollis.W 0.38 | - | 保护 治疗/护盾 区域控制 |
| selena | Q | 裁罪锯斩 | burst@self | cone | E:bleed E:dmg E:wound | short | 3.6 | 2 | sevrin.Q 0.50 | - | 反治疗 持续输出 |
| selena | W | 血誓 | buff@self |  | N:bleed N:dmg N:heal_self S:lifesteal S:next_attack S:speed | long |  | 3 | orrin.W 0.44 | N:bleed N:heal_self | 持续输出 |
| selena | E | 追猎突刺 | dash@dir |  | E:dmg E:slow E:vs_cond | mid | 1.8 | 2 | bram.E 0.43 | - | 爆发 |
| selena | R | 圣裁狂舞 | channel@self | zone_movable | S:lifesteal Z:dmg Z:execute | ult |  | 3 | bram.W 0.22 | M:zone_movable Z:execute | 切后排 爆发 持续输出 区域控制 |
| orrin | Q | 深潜声呐 | projectile@dir | proj_pierce | E:dmg E:mark E:reveal | short | 12 | 2 | morwen.Q 0.57 | - | 切后排 爆发 消耗 视野/侦察 |
| orrin | W | 潜入深渊 | buff@self |  | N:dmg N:vs_cond S:next_attack S:speed S:stealth | long |  | 3 | jasper.W 0.50 | N:vs_cond | 爆发 持续输出 |
| orrin | E | 暗潮陷阱 | zone@point | zone_trap | Z:dmg Z:mark Z:reveal Z:slow | mid | 7 | 2 | lucan.E 0.57 | - | 切后排 爆发 抓单 视野/侦察 区域控制 |
| orrin | R | 深渊猎杀 | dash@target | land untargetable | E:dmg E:execute E:vs_cond L:dmg L:slow | ult | 9 | 3 | sevrin.E 0.30 | L:slow M:untargetable | 切后排 爆发 开团 |
| lila | Q | 低语 | projectile@dir |  | E:dmg E:sanity_enemy E:vs_cond | short | 11 | 2 | viola.Q 0.43 | - | 爆发 消耗 |
| lila | W | 噬语烙印 | burst@target |  | E:brand E:brand.dmg E:brand.sanity_enemy E:dmg E:sanity_enemy | mid | 9 | 3 | gideon.R 0.25 | E:brand E:brand.dmg E:brand.sanity_enemy | 爆发 持续输出 |
| lila | E | 虚步 | blink@dir | blink_point | S:haste | mid | 5 | 3 | sevrin.W 0.20 | M:blink_point |  |
| lila | R | 疯狂降临 | zone@point |  | Z:dmg Z:pull Z:sanity_enemy Z:slow | ult | 9 | 3 | tamsin.W 0.50 | Z:pull | 区域控制 |
| harold | Q | 聚光射线 | line@dir |  | E:dmg | short | 12 | 2 | morwen.W 0.50 | - | 消耗 |
| harold | W | 信号照明弹 | projectile@dir | end_zone explode | E:dmg E:slow Z:slow ZA:sanity | mid | 9 | 2 | mara.Q 0.50 | - | 消耗 治疗/护盾 区域控制 |
| harold | E | 灯塔哨戒 | summon@point | summon_zone | S:turret/turret Z:reveal | long | 4 | 3 | gregor.W 0.20 | M:summon_zone S:turret/turret | 推进/拆塔 视野/侦察 区域控制 |
| harold | R | 灯塔光束 | line@dir |  | E:dmg E:reveal E:slow | ult | 18 | 2 | selena.E 0.33 | - | 消耗 视野/侦察 |
| viola | Q | 针剂飞弹 | projectile@dir | proj_hit_allies | A:heal A:sanity E:dmg E:sanity_enemy | short | 9 | 3 | lila.Q 0.43 | A:heal | 消耗 治疗/护盾 |
| viola | W | 愈合力场 | zone@point |  | ZA:heal ZA:sanity | mid | 8 | 3 | jasper.E 0.17 | ZA:heal | 治疗/护盾 |
| viola | E | 镇静注射 | burst@point |  | A:cleanse A:haste A:sanity | long | 8 | 3 | mara.R 0.20 | A:cleanse | 保护 治疗/护盾 |
| viola | R | 复苏手术 | burst@self |  | A:cleanse A:heal A:heal_pct A:invuln A:sanity A:shield | ult | 7 | 3 | aldric.E 0.38 | A:cleanse A:heal A:heal_pct A:invuln | 保护 治疗/护盾 |
| gideon | Q | 渡鸦俯冲 | projectile@dir | proj_boomerang | E:dmg E:mark | short | 9 | 3 | orrin.Q 0.50 | M:proj_boomerang | 切后排 爆发 消耗 |
| gideon | W | 鸦群盘旋 | summon@point | multi | S:raven/follow | long | 3 | 3 | mara.W 0.50 | S:raven/follow | 推进/拆塔 |
| gideon | E | 乌羽突进 | dash@dir |  | E:dmg E:mark | mid | 1.6 | 2 | jin.Q 0.50 | - | 切后排 爆发 |
| gideon | R | 终末鸦鸣 | burst@target |  | E:cull E:dmg E:vs_cond | ult | 9 | 3 | sevrin.E 0.50 | E:cull | 切后排 爆发 抓单 |
| mara | Q | 墨线书写 | projectile@dir | end_zone | E:dmg Z:dmg Z:slow | short | 10 | 2 | harold.W 0.50 | - | 消耗 区域控制 |
| mara | W | 墨渍成形 | summon@point | multi | S:ink/melee | long | 4 | 3 | gideon.W 0.50 | S:ink/melee | 推进/拆塔 |
| mara | E | 擦除 | burst@point |  | E:dmg E:shred E:silence | mid | 7 | 2 | bram.R 0.43 | - | 反坦 |
| mara | R | 终章·墨军 | burst@point | ally_minions | A:dmg A:haste A:shield E:dmg E:silence E:slow | ult | 9 | 2 | brannoch.E 0.56 | - | 保护 推进/拆塔 治疗/护盾 |
| thorne | Q | 唤钟牵引 | burst@self |  | E:dmg E:pull E:silence | mid | 5 | 2 | tamsin.R 0.43 | - | 保护 |
| thorne | W | 缄默圣域 | zone@point | zone_barrier_out | Z:dmg Z:silence ZA:reduce | long | 6 | 3 | jasper.E 0.29 | M:zone_barrier_out Z:silence | 保护 区域控制 |
| thorne | E | 苦修代罚 | burst@ally |  | A:guard A:shield S:reduce | long | 8 | 3 | nyx.W 0.33 | A:guard | 前排 保护 治疗/护盾 |
| thorne | R | 无声圣钟 | burst@self | delay | A:reduce A:shield E:dmg E:sanity_enemy E:silence E:slow | ult | 6.5 | 2 | nyx.R 0.50 | - | 保护 治疗/护盾 |
| nyx | Q | 潮汐浪涌 | projectile@dir | proj_pierce | E:dmg E:slow | short | 10 | 2 | aldric.W 0.50 | - | 消耗 |
| nyx | W | 涨潮接引 | burst@ally |  | A:haste A:pull_to A:shield | long | 9 | 3 | thorne.E 0.33 | A:pull_to | 保护 治疗/护盾 |
| nyx | E | 退潮牵引 | burst@point |  | E:dmg E:pull E:root | mid | 8 | 2 | gregor.E 0.50 | - |  |
| nyx | R | 深海恐惧 | burst@self | delay | E:dmg E:fear E:sanity_enemy E:slow S:shield | ult | 5.5 | 3 | thorne.R 0.50 | E:fear | 保护 |
| jasper | Q | 霰弹齿轮 | projectile@dir | multi | E:dmg | short | 7 | 2 | morwen.Q 0.50 | - |  |
| jasper | W | 超频过载 | buff@self |  | N:dmg N:slow S:atk_speed S:next_attack S:speed | long |  | 3 | orrin.W 0.50 | N:slow | 持续输出 保护 |
| jasper | E | 弹簧夹陷阱 | zone@point | zone_trap | Z:dmg Z:root | mid | 6 | 3 | orrin.E 0.43 | Z:root | 抓单 视野/侦察 区域控制 |
| jasper | R | 失控巨像 | summon@point | summon_taunt | S:shield S:thrall/melee | ult | 4 | 2 | gregor.R 0.40 | - | 前排 保护 推进/拆塔 |
| ezra | Q | 血链圣痕 | burst@target |  | E:dmg E:tether E:tether.slow | mid | 5 | 3 | gideon.R 0.33 | E:tether.slow | 切后排 抓单 |
| ezra | W | 血之献祭 | buff@self |  | S:dmg S:hp_cost S:sanity | mid |  | 3 | lucan.W 0.22 | S:dmg S:sanity | 持续输出 |
| ezra | E | 忏悔祷言 | burst@self |  | E:bleed E:dmg E:slow S:heal S:lifesteal | long | 3.5 | 3 | selena.Q 0.38 | S:heal | 持续输出 保护 |
| ezra | R | 血色圣餐 | burst@self |  | E:bleed E:dmg E:heal_self E:vs_cond S:lifesteal S:shield | ult | 4.5 | 2 | brannoch.R 0.36 | - | 爆发 持续输出 前排 |
| gregor | Q | 骨铲重拍 | burst@dir | cone | E:dmg E:heal_self E:shred E:vs_monster | short | 3.6 | 2 | hollis.E 0.33 | - | 反坦 野区/资源 |
| gregor | W | 墓中之手 | summon@point |  | S:tentacle/turret | long | 6 | 3 | gideon.W 0.25 | S:tentacle/turret | 推进/拆塔 |
| gregor | E | 活埋 | burst@point | delay | E:dmg E:root E:vs_monster | mid | 7 | 2 | nyx.E 0.50 | - | 野区/资源 |
| gregor | R | 万骨苏醒 | summon@point | multi | S:thrall/melee | ult | 4 | 2 | gideon.W 0.50 | - | 推进/拆塔 |
| bram | Q | 钟摆锚击 | burst@dir | cone recast | E:dmg E:slow | short | 3.8 | 3 | isabeau.W 0.29 | 2S:shield |  |
| bram | W | 沉锚 | channel@self | zone_suction | Z:dmg Z:slow ZA:reduce ZA:shield | long | 4.5 | 3 | aldric.R 0.33 | M:zone_suction | 保护 治疗/护盾 区域控制 |
| bram | E | 拖锚冲撞 | dash@dir | land | E:dmg E:slow L:dmg L:stun | mid | 1.8 | 3 | selena.E 0.43 | L:stun | 开团 |
| bram | R | 沉船之锚 | burst@point | delay | E:dmg E:hp_ratio E:shred E:stun | ult | 7.5 | 2 | lucan.R 0.50 | - | 反坦 |
| isabeau | Q | 回响沙弹 | projectile@dir | echo explode | E:dmg E:slow | short | 9 | 3 | harold.W 0.50 | M:echo | 消耗 |
| isabeau | W | 回溯沙漏 | burst@point | recast | E:dmg E:slow | long | 9 | 3 | maelis.E 0.38 | 2E:stun 2S:heal_pct |  |
| isabeau | E | 凝滞时刻 | burst@self |  | E:dmg E:slow E:stun S:invuln | long | 4.6 | 3 | brannoch.Q 0.43 | S:invuln | 保护 |
| isabeau | R | 终焉钟声 | burst@point | delay | E:dmg E:execute E:silence S:cd_refund | ult | 9 | 2 | lucan.R 0.50 | - | 切后排 爆发 |
| mirel | Q | 雾灯投掷 | projectile@dir | end_zone proj_hit_allies | A:sanity A:shield E:dmg E:reveal Z:dmg Z:reveal Z:slow ZA:shield | short | 8.5 | 2 | mara.Q 0.45 | - | 保护 治疗/护盾 视野/侦察 区域控制 |
| mirel | W | 浓雾 | zone@point |  | Z:dmg Z:slow ZA:haste ZA:stealth | long | 7 | 3 | tamsin.W 0.50 | ZA:haste ZA:stealth | 区域控制 |
| mirel | E | 灯油引燃 | burst@ally |  | A:sanity A:shield A:shield_burst S:hp_cost | long | 8 | 3 | aldric.E 0.29 | A:shield_burst | 保护 治疗/护盾 |
| mirel | R | 大雾封城 | zone@point |  | Z:dmg Z:reveal Z:sanity_enemy Z:slow ZA:haste ZA:shield ZA:stealth | ult | 8 | 3 | lila.R 0.44 | ZA:haste ZA:stealth | 治疗/护盾 视野/侦察 区域控制 |
| lucan | Q | 破甲魔弹 | projectile@dir | explode | E:dmg E:hp_ratio E:mark E:shred | short | 9 | 2 | gideon.Q 0.43 | - | 切后排 反坦 爆发 消耗 |
| lucan | W | 赌命一搏 | buff@self |  | N:dmg N:mark S:atk_speed S:hp_cost S:lifesteal S:next_attack | mid |  | 3 | jasper.W 0.44 | N:mark | 切后排 爆发 持续输出 |
| lucan | E | 赌桌领域 | zone@point |  | Z:dmg Z:mark Z:slow ZA:atk_speed | long | 6 | 3 | orrin.E 0.57 | ZA:atk_speed | 切后排 爆发 区域控制 |
| lucan | R | 终局裁决 | burst@point | delay | E:dmg E:execute E:stun E:vs_cond | ult | 9 | 2 | bram.R 0.50 | - | 切后排 爆发 |
| maelis | Q | 镜丝追魂 | projectile@target | proj_homing | E:dmg E:silence | short | 9 | 3 | mara.E 0.33 | M:proj_homing | 消耗 |
| maelis | W | 镜中替身 | summon@point | summon_taunt | S:stealth S:wisp/melee | long | 6 | 3 | jasper.R 0.33 | S:wisp/melee | 前排 保护 推进/拆塔 |
| maelis | E | 镜中门 | burst@point | recast | E:dmg E:reveal E:slow | mid | 7 | 2 | isabeau.W 0.38 | - | 视野/侦察 |
| maelis | R | 万镜回廊 | zone@point |  | Z:dmg Z:reveal Z:slow ZA:reflect | ult | 8 | 3 | orrin.E 0.57 | ZA:reflect | 视野/侦察 区域控制 |
| brannoch | Q | 破城锚击 | burst@self | cone | E:dmg E:slow E:vs_structure | short | 3.8 | 3 | sevrin.Q 0.50 | E:vs_structure | 保护 推进/拆塔 |
| brannoch | W | 溺契·沉浮 | buff@self | recast | S:reduce S:speed | mid |  | 3 | bram.Q 0.29 | 2S:dmg | 前排 保护 |
| brannoch | E | 潮涌号令 | burst@self | ally_minions | A:dmg A:haste A:shield E:slow | long | 7 | 2 | mara.R 0.56 | - | 保护 推进/拆塔 治疗/护盾 |
| brannoch | R | 溺亡契约 | burst@self |  | E:dmg E:knock E:stun S:hp_cost S:lifesteal S:shield S:shield_burst | ult | 4.5 | 3 | ezra.R 0.36 | S:shield_burst | 持续输出 前排 保护 |
| hollis | Q | 嗅尸寻宝 | buff@self |  | N:dmg N:vs_monster N:wound S:haste S:next_attack S:objective | mid |  | 3 | orrin.W 0.30 | N:vs_monster N:wound S:objective | 反治疗 持续输出 野区/资源 |
| hollis | W | 腐臭随身 | zone@self | zone_follow | Z:dmg Z:vs_monster Z:wound | long |  | 3 | aldric.R 0.38 | Z:vs_monster Z:wound | 反治疗 野区/资源 区域控制 |
| hollis | E | 窃取战利品 | burst@target |  | E:dmg E:execute E:heal_self E:vs_monster S:haste | mid | 3.2 | 2 | sevrin.E 0.38 | - | 切后排 爆发 野区/资源 |
| hollis | R | 盗命 | burst@target |  | E:dmg E:steal E:wound S:haste | ult | 6 | 3 | gideon.R 0.29 | E:steal | 反治疗 |
| sevrin | Q | 裂隙切割 | burst@self | cone | E:dmg E:vulnerable | short | 7.0 | 3 | aldric.Q 0.50 | E:vulnerable | 反坦 爆发 |
| sevrin | W | 裂隙换位 | blink@any | blink_swap | S:haste | long | 7 | 3 | lila.E 0.20 | M:blink_swap | 切后排 抓单 |
| sevrin | E | 断罪一击 | burst@target |  | E:dmg E:execute E:vs_cond S:cd_refund | mid | 3.4 | 2 | gideon.R 0.50 | - | 切后排 爆发 |
| sevrin | R | 裂隙放逐 | burst@target |  | E:banish | ult | 6 | 3 | gideon.R 0.20 | E:banish | 切后排 抓单 |
| morwen | Q | 缝魂针 | projectile@dir | multi proj_pierce | E:dmg E:mark E:soul_link | short | 10 | 3 | orrin.Q 0.57 | E:soul_link | 切后排 爆发 消耗 |
| morwen | W | 千丝罗网 | line@dir |  | E:dmg E:root E:vs_cond | long | 8 | 2 | harold.Q 0.50 | - | 爆发 抓单 |
| morwen | E | 锁链绞杀 | dash@target |  | E:dmg E:mark E:root E:vs_cond | mid | 7 | 2 | gideon.E 0.33 | - | 切后排 爆发 开团 |
| morwen | R | 千针归寂 | burst@self |  | E:dmg E:reveal E:vs_cond S:cd_refund S:stealth | ult | 6.0 | 2 | sevrin.E 0.38 | - | 爆发 视野/侦察 |
| tamsin | Q | 勾魂锁链 | projectile@dir |  | E:dmg E:tether E:tether.dmg E:tether.pull E:tether.root E:tether.stun | mid | 9 | 3 | jasper.Q 0.25 | E:tether.dmg E:tether.pull E:tether.root E:tether.stun | 切后排 抓单 消耗 |
| tamsin | W | 铁笼禁闭 | zone@point | zone_barrier_in | Z:dmg Z:slow | long | 6 | 3 | lila.R 0.50 | M:zone_barrier_in | 保护 区域控制 |
| tamsin | E | 囚笼 | burst@self | delay | E:dmg E:root S:shield | long | 3.4 | 2 | nyx.R 0.50 | - | 前排 保护 |
| tamsin | R | 终身监禁 | burst@point | delay | E:dmg E:pull E:silence E:stun | ult | 7 | 2 | bram.R 0.50 | - |  |
| tindalos | Q | 折光步 | dash@dir | wall_phase | S:meter | mid |  | 3 | gideon.E 0.20 | M:wall_phase | 开团 |
| tindalos | W | 空间夹角 | zone@point | zone_once zone_prism | Z:dmg Z:slow | mid | 8 | 3 | tamsin.W 0.50 | M:zone_once M:zone_prism | 区域控制 |
| tindalos | E | 猎犬嗅觉 | blink@target | blink_edge lockon prey_sense target_status_prey | S:meter S:reset_cd | long | 14 | 3 | jin.R 0.18 | M:blink_edge M:prey_sense M:target_status_prey S:reset_cd | 切后排 抓单 |
| tindalos | R | 阿撒托斯之笛 | burst@self |  | E:confuse E:confuse.slow E:dmg S:barrage S:barrage.dmg S:speed | ult | 7.0 | 3 | thorne.Q 0.22 | E:confuse E:confuse.slow S:barrage S:barrage.dmg | 持续输出 保护 区域控制 |
| hastur | Q | 黄衣残影 | dash@dir | leave_summon recast | E:dmg S:puppet/turret | mid | 1.3 | 3 | gideon.E 0.22 | 2M:blink_puppet M:leave_summon S:puppet/turret |  |
| hastur | W | 不可名状之舞 | burst@self | twin | E:dmg E:slow E:twin.shred E:twin.stun | mid | 3.2 | 3 | isabeau.E 0.38 | E:twin.shred E:twin.stun M:twin | 反坦 爆发 保护 抓单 |
| hastur | E | 终幕·剧场谢幕 | blink@target | blink_behind lockon recast target_kind_hero | E:curse E:dmg | long | 6.5 | 3 | jin.R 0.25 | 2S:detonate E:curse M:blink_behind | 切后排 爆发 |
| hastur | R | 剧本改写 | buff@self |  | S:ambush S:ambush.summon S:decoys S:haste S:stealth | ult |  | 3 | orrin.W 0.20 | S:ambush S:ambush.summon S:decoys | 切后排 爆发 视野/侦察 |
| jin | Q | 崩山重拳 | dash@dir |  | E:dmg E:knockup | mid | 1.1 | 3 | gideon.E 0.50 | E:knockup |  |
| jin | W | 不动金刚身 | buff@self |  | S:brace | long | 3.5 | 3 | moyuan.E 0.33 | S:brace |  |
| jin | E | 傩面反转 | buff@self |  | S:form_swap | short |  | 3 | moyuan.E 0.33 | S:form_swap |  |
| jin | R | 舍身·业火焚心 | dash@target | lockon target_kind_hero | E:dmg S:hp_cost S:meter | ult | 6.5 | 2 | hastur.E 0.25 | - | 开团 |
| sikong_yao | Q | 星引·苍 | zone@point | zone_collapse zone_gravity | C:dmg C:slow Z:dmg | mid | 8.0 | 3 | jasper.E 0.25 | C:dmg C:slow M:zone_collapse M:zone_gravity | 开团 区域控制 |
| sikong_yao | W | 星斥·赫 | line@dir |  | E:dmg E:knock E:wall_stun | mid | 7.5 | 2 | harold.Q 0.50 | - | 抓单 |
| sikong_yao | E | 太极·虚式湮灭 | line@dir | fusion_unlock | E:dmg E:mix | mid | 11.0 | 3 | harold.Q 0.50 | E:mix M:fusion_unlock | 切后排 爆发 消耗 |
| sikong_yao | R | 领域·万象归寂 | zone@self | zone_domain | Z:dmg | ult | 6.5 | 3 | hollis.W 0.33 | M:zone_domain | 开团 区域控制 |
| moyuan | Q | 墨兽·夔牛踏岳 | projectile@dir | proj_pierce proj_shove | E:dmg E:wall_stun | mid | 7.5 | 3 | nyx.Q 0.50 | M:proj_shove | 抓单 |
| moyuan | W | 墨阵·移山填海 | summon@point | recast summon_wall ward | S:stele/none | mid | 7.0 | 3 | bram.Q 0.12 | 2S:shatter M:summon_wall M:ward S:stele/none | 保护 视野/侦察 区域控制 |
| moyuan | E | 遁影·咫尺天涯 | buff@self |  | S:dive | long |  | 3 | jin.W 0.33 | S:dive | 切后排 开团 |
| moyuan | R | 禁卷·万象墨海 | zone@self | evolve zone_ink_sea | 3D:summon@point 3M:summon_cc_immune 3M:summon_cleave 3M:summon_share 3M:summon_threat 3S:free_cast 3S:hp_cost 3S:xingtian/melee Z:dmg Z:slow | ult | 7.5 | 3 | aldric.R 0.19 | 3D:summon@point 3M:summon_cc_immune 3M:summon_cleave 3M:summon_share 3M:summon_threat 3S:free_cast 3S:hp_cost 3S:xingtian/melee M:evolve M:zone_ink_sea | 开团 前排 保护 区域控制 |

| 英雄 | 被动 | 被动签名 |
|---|---|---|
| aldric | 守夜灯火 | P:ally_reduce P:ally_sanity P:aura P:hud P:radius P:self_reduce |
| selena | 血誓之躯 | P:hud P:per_missing P:sanity_power |
| orrin | 深潜追猎 | P:cd_refund P:heal P:hud P:on_kill P:speed P:speed_secs |
| lila | 耳语侵蚀 | P:hud P:n P:nth_attack Pfx:dmg Pfx:sanity_enemy |
| harold | 灯塔聚能 | P:hud P:max P:per_stack P:secs P:stacks |
| viola | 保命针剂 | P:below P:cd P:hud P:low_hp Pself_fx:cleanse Pself_fx:haste Pself_fx:shield |
| gideon | 猎魔本能 | P:hud P:n P:nth_attack Pfx:dmg Pfx:mark Pfx:vs_cond |
| mara | 残页 | P:cd_refund P:hud P:on_kill P:sanity P:shield |
| thorne | 缄默誓言 | P:hud P:low_sanity_armor P:pct |
| nyx | 潮声低鸣 | P:aura P:enemy_sanity P:hud P:radius |
| jasper | 磁化弹 | P:hud P:n P:nth_attack Pfx:dmg Pfx:slow |
| ezra | 殉道者 | P:below P:cd P:hud P:low_hp Pself_fx:lifesteal Pself_fx:shield |
| gregor | 拾骨 | P:heal P:hud P:on_kill P:sanity P:shield |
| bram | 锚钩 | P:hud P:n P:nth_attack Pfx:dmg Pfx:pull Pfx:slow Pself_fx:shield |
| isabeau | 秒针 | P:hud P:n P:nth_attack Pfx:dmg Pfx:slow Pself_fx:cd_refund |
| mirel | 雾中归途 | P:below P:cd P:hud P:low_hp Pself_fx:haste Pself_fx:shield Pself_fx:stealth |
| lucan | 六发轮盘 | P:hud P:n P:nth_attack Pfx:dmg Pfx:vs_cond |
| maelis | 碎镜 | P:below P:cd P:hud P:low_hp Pself_fx:haste Pself_fx:invuln |
| brannoch | 破舱 | P:hud P:n P:nth_attack Pfx:dmg Pfx:shred Pfx:vs_structure |
| hollis | 食腐者 | P:hud P:n P:nth_attack Pfx:bleed Pfx:dmg Pfx:heal_self Pfx:vs_monster |
| sevrin | 裂隙回响 | P:assist P:cd_refund P:hud P:on_kill P:speed P:speed_secs |
| morwen | 缝影 | P:hud P:n P:nth_attack Pfx:bleed Pfx:dmg Pfx:mark |
| tamsin | 枷锁加身 | P:hud P:n P:nth_attack Pfx:dmg Pfx:slow Pself_fx:shield |
| tindalos | 盲目痴愚 | P:forms P:hud P:meter |
| hastur | 千面剧场 | P:active P:full_attack P:hud P:meter |
| jin | 一心同体 | P:dual P:hud P:meter |
| sikong_yao | 天衍星瞳 | P:barrier P:cost_mult P:hud P:starsight |
| moyuan | 泼墨成渊 | P:hud P:ink P:pool P:souls |

| 英雄 | 路线 | 新颖度≥2 技能数 | 主要团队职能 (权重) |
|---|---|---|---|
| aldric 阿尔德里克·沃恩 | top | 4 | 保护 4, 治疗/护盾 3, 前排 2, 区域控制 2, 抓单 1 |
| selena 瑟琳娜·马洛 | top | 4 | 持续输出 4, 爆发 3, 切后排 2, 区域控制 2, 反治疗 1 |
| orrin 奥瑞恩·塔德 | jungle | 4 | 爆发 5, 切后排 4, 视野/侦察 2, 开团 2, 消耗 1 |
| lila 莉拉·艾什 | mid | 4 | 爆发 2, 区域控制 2, 消耗 1, 持续输出 1 |
| harold 哈罗德·皮克 | bot | 4 | 消耗 4, 视野/侦察 3, 区域控制 2, 治疗/护盾 1, 推进/拆塔 1 |
| viola 维奥拉·斯通 | support | 4 | 治疗/护盾 5, 保护 3, 消耗 1 |
| gideon 吉迪恩·克罗 | jungle | 4 | 切后排 4, 爆发 4, 抓单 2, 消耗 1, 推进/拆塔 1 |
| mara 玛拉·墨痕 | mid | 4 | 推进/拆塔 3, 保护 2, 治疗/护盾 2, 区域控制 1, 消耗 1 |
| thorne 索恩·默言 | support | 4 | 保护 5, 治疗/护盾 3, 前排 2, 区域控制 1 |
| nyx 妮可丝·潮语 | support | 4 | 保护 3, 消耗 1, 治疗/护盾 1 |
| jasper 贾斯珀·齿轮 | bot | 4 | 保护 3, 前排 2, 推进/拆塔 2, 持续输出 1, 抓单 1 |
| ezra 以斯拉·赤诫 | top | 4 | 持续输出 4, 前排 3, 爆发 2, 抓单 1, 切后排 1 |
| gregor 格雷戈尔·墓铲 | jungle | 4 | 推进/拆塔 3, 野区/资源 2, 反坦 1, 前排 1 |
| bram 布拉姆·沉锚 | top | 4 | 反坦 2, 保护 1, 治疗/护盾 1, 区域控制 1, 开团 1 |
| isabeau 伊莎贝拉·停摆 | mid | 4 | 切后排 2, 爆发 2, 消耗 1, 保护 1 |
| mirel 米蕾尔·雾灯 | support | 4 | 治疗/护盾 4, 区域控制 4, 视野/侦察 3, 保护 2 |
| lucan 卢坎·六弹 | bot | 4 | 切后排 5, 爆发 5, 反坦 1, 消耗 1, 持续输出 1 |
| maelis 玛莉丝·镜纱 | mid | 4 | 视野/侦察 3, 区域控制 2, 消耗 1, 保护 1, 前排 1 |
| brannoch 布兰诺克·潮契 | top | 4 | 保护 5, 前排 4, 推进/拆塔 2, 持续输出 2, 治疗/护盾 1 |
| hollis 霍利斯·窃骨 | jungle | 4 | 反治疗 4, 野区/资源 3, 持续输出 1, 区域控制 1, 切后排 1 |
| sevrin 瑟维恩·裂隙 | mid | 4 | 切后排 4, 抓单 3, 爆发 2, 反坦 1 |
| morwen 莫薇恩·千针 | bot | 4 | 爆发 5, 切后排 2, 视野/侦察 2, 消耗 1, 抓单 1 |
| tamsin 塔姆辛·锁魂 | top | 4 | 保护 2, 前排 2, 抓单 1, 切后排 1, 消耗 1 |
| tindalos 廷达罗斯·锐角 | bot | 4 | 区域控制 3, 保护 2, 持续输出 2, 开团 1, 抓单 1 |
| hastur 哈斯塔·无面 | jungle | 4 | 爆发 4, 切后排 3, 视野/侦察 2, 保护 1, 反坦 1 |
| jin 傩面武僧·烬 | jungle | 4 | 开团 2 |
| sikong_yao 司空曜·星瞳 | mid | 4 | 开团 3, 区域控制 3, 抓单 1, 爆发 1, 切后排 1 |
| moyuan 墨渊·影兽 | jungle | 4 | 保护 3, 区域控制 3, 开团 3, 前排 2, 抓单 1 |

| 职能 | top | jungle | mid | bot | support | 合计 |
|---|---|---|---|---|---|---|
| 前排 | 4 | 1 | 0 | 1 | 1 | 7 |
| 开团 | 0 | 3 | 1 | 0 | 0 | 4 |
| 保护 | 3 | 1 | 1 | 2 | 4 | 11 |
| 爆发 | 2 | 3 | 3 | 2 | 0 | 10 |
| 持续输出 | 3 | 0 | 0 | 1 | 0 | 4 |
| 消耗 | 0 | 0 | 0 | 1 | 0 | 1 |
| 抓单 | 0 | 1 | 1 | 0 | 0 | 2 |
| 区域控制 | 2 | 1 | 3 | 2 | 1 | 9 |
| 治疗/护盾 | 1 | 0 | 1 | 0 | 3 | 5 |
| 视野/侦察 | 0 | 2 | 1 | 2 | 1 | 6 |
| 推进/拆塔 | 1 | 1 | 1 | 1 | 0 | 4 |
| 野区/资源 | 0 | 2 | 0 | 0 | 0 | 2 |
| 反坦 | 1 | 0 | 0 | 0 | 0 | 1 |
| 切后排 | 1 | 3 | 2 | 2 | 0 | 8 |
| 反治疗 | 0 | 1 | 0 | 0 | 0 | 1 |

新颖度分布 (0/1/2/3): [0, 0, 40, 72]；问题数：0

## 附录 A. 审计前矩阵（同一工具，HERO_AUDIT_DATA=提交 d705de8 的 JSON）

| 英雄 | 键 | 技能 | 投放 | 修饰 | 效果签名 | 冷却档 | 射程 | 新颖度 | 最相似 (Jaccard) | 独有机制 | 团队职能 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| aldric | Q | 挥灯重击 | burst@self | cone | E:dmg E:slow S:shield | short | 4.0 | 1 | brannoch.Q 0.80 | - | 前排 保护 |
| aldric | W | 铁链钩锁 | projectile@dir | proj_pull_to_caster | E:dmg E:pull E:slow | mid | 9 | 3 | nyx.Q 0.50 | M:proj_pull_to_caster | 抓单 消耗 |
| aldric | E | 光幕守护 | burst@self |  | A:reduce A:sanity A:shield | long | 5 | 1 | mirel.E 0.80 | - | 保护 治疗/护盾 |
| aldric | R | 点亮领域 | zone@self | zone_follow | Z:dmg Z:slow ZA:reduce ZA:sanity | ult |  | 3 | bram.W 0.33 | M:zone_follow | 保护 治疗/护盾 区域控制 |
| selena | Q | 锯刃斩 | burst@self | cone | E:bleed E:dmg | short | 3.6 | 1 | ezra.Q 0.80 | - | 持续输出 |
| selena | W | 血誓 | buff@self |  | N:bleed N:dmg N:heal_self S:lifesteal S:next_attack S:speed | long |  | 3 | orrin.W 0.44 | N:bleed N:heal_self | 持续输出 |
| selena | E | 追猎突刺 | dash@dir |  | E:dmg E:slow E:vs_cond | mid | 1.8 | 2 | bram.E 0.43 | - | 爆发 |
| selena | R | 圣裁狂舞 | channel@self | zone_movable | S:lifesteal Z:dmg Z:execute | ult |  | 3 | bram.W 0.22 | M:zone_movable Z:execute | 切后排 爆发 持续输出 区域控制 |
| orrin | Q | 钩刃标记 | line@dir |  | E:dmg E:mark | short | 7 | 1 | harold.Q 0.67 | - | 切后排 爆发 |
| orrin | W | 潜入深渊 | buff@self |  | N:dmg N:vs_cond S:next_attack S:speed S:stealth | long |  | 1 | morwen.W 0.62 | - | 爆发 持续输出 |
| orrin | E | 暗潮陷阱 | zone@point | zone_trap | Z:dmg Z:mark Z:reveal Z:slow | mid | 7 | 2 | lila.W 0.57 | - | 切后排 爆发 抓单 视野/侦察 区域控制 |
| orrin | R | 深渊猎杀 | dash@target | land untargetable | E:dmg E:execute E:vs_cond L:dmg L:slow | ult | 9 | 3 | gideon.R 0.33 | L:slow M:untargetable | 切后排 爆发 开团 |
| lila | Q | 低语 | projectile@dir |  | E:dmg E:sanity_enemy E:vs_cond | short | 11 | 2 | viola.Q 0.43 | - | 爆发 消耗 |
| lila | W | 噬语之印 | zone@point | zone_trap | Z:dmg Z:sanity_enemy Z:slow | mid | 9 | 1 | mara.R 0.80 | - | 抓单 视野/侦察 区域控制 |
| lila | E | 虚步 | blink@dir | blink_point | S:haste | mid | 5 | 1 | sevrin.W 0.60 | - |  |
| lila | R | 疯狂降临 | zone@point |  | Z:dmg Z:pull Z:sanity_enemy Z:slow | ult | 9 | 1 | mara.R 0.80 | Z:pull | 区域控制 |
| harold | Q | 聚光射线 | line@dir |  | E:dmg | short | 12 | 1 | orrin.Q 0.67 | - | 消耗 |
| harold | W | 信号照明弹 | projectile@dir | end_zone explode | E:dmg E:slow Z:slow ZA:sanity | mid | 9 | 2 | isabeau.Q 0.57 | - | 消耗 治疗/护盾 区域控制 |
| harold | E | 灯塔哨戒 | summon@point |  | S:turret/turret | long | 4 | 3 | gregor.W 0.33 | S:turret/turret | 推进/拆塔 |
| harold | R | 灯塔光束 | line@dir |  | E:dmg E:reveal E:slow | ult | 18 | 2 | maelis.E 0.43 | - | 消耗 视野/侦察 |
| viola | Q | 针剂飞弹 | projectile@dir | proj_hit_allies | A:heal A:sanity E:dmg E:sanity_enemy | short | 9 | 3 | lila.Q 0.43 | A:heal | 消耗 治疗/护盾 |
| viola | W | 愈合力场 | zone@point |  | ZA:heal ZA:sanity | mid | 8 | 3 | tamsin.W 0.20 | ZA:heal | 治疗/护盾 |
| viola | E | 镇静注射 | burst@point |  | A:cleanse A:haste A:sanity | long | 8 | 3 | aldric.E 0.14 | A:cleanse A:haste | 保护 治疗/护盾 |
| viola | R | 复苏手术 | burst@self |  | A:cleanse A:heal A:heal_pct A:invuln A:sanity A:shield | ult | 7 | 3 | aldric.E 0.38 | A:cleanse A:heal A:heal_pct A:invuln | 保护 治疗/护盾 |
| gideon | Q | 渡鸦俯冲 | projectile@dir | proj_boomerang | E:dmg E:mark | short | 9 | 1 | sevrin.Q 0.75 | M:proj_boomerang | 切后排 爆发 消耗 |
| gideon | W | 鸦群盘旋 | summon@point | multi | S:raven/follow | long | 3 | 3 | mara.W 0.50 | S:raven/follow | 推进/拆塔 |
| gideon | E | 乌羽突进 | dash@dir |  | E:dmg E:mark | mid | 1.6 | 2 | orrin.Q 0.50 | - | 切后排 爆发 |
| gideon | R | 终末鸦鸣 | burst@target |  | E:dmg E:execute E:vs_cond | ult | 9 | 1 | sevrin.E 0.80 | - | 切后排 爆发 |
| mara | Q | 墨线书写 | projectile@dir | end_zone | E:dmg Z:dmg Z:slow | short | 10 | 1 | maelis.Q 0.83 | - | 消耗 区域控制 |
| mara | W | 墨渍成形 | summon@point | multi | S:ink/melee | long | 4 | 3 | gideon.W 0.50 | S:ink/melee | 推进/拆塔 |
| mara | E | 擦除 | burst@point |  | E:dmg E:shred E:silence | mid | 7 | 2 | bram.R 0.43 | - | 反坦 |
| mara | R | 终章·墨潮 | zone@point |  | Z:dmg Z:sanity_enemy Z:slow | ult | 9 | 1 | lila.W 0.80 | - | 区域控制 |
| thorne | Q | 唤钟牵引 | burst@self |  | E:dmg E:pull E:silence | mid | 5 | 2 | tamsin.R 0.43 | - | 保护 |
| thorne | W | 缄默圣域 | zone@point |  | Z:dmg Z:silence ZA:reduce | long | 6 | 3 | tamsin.W 0.40 | Z:silence | 区域控制 |
| thorne | E | 苦修戒律 | burst@self |  | A:reduce A:shield | long | 5 | 1 | aldric.E 0.75 | - | 保护 治疗/护盾 |
| thorne | R | 无声圣钟 | burst@self | delay | A:reduce A:shield E:dmg E:sanity_enemy E:silence E:slow | ult | 6.5 | 2 | nyx.R 0.50 | - | 保护 治疗/护盾 |
| nyx | Q | 潮汐浪涌 | projectile@dir | proj_pierce | E:dmg E:slow | short | 10 | 1 | isabeau.Q 0.60 | M:proj_pierce | 消耗 |
| nyx | W | 涨潮领域 | zone@point |  | Z:dmg Z:slow ZA:haste | mid | 8 | 1 | mirel.W 0.80 | - | 区域控制 |
| nyx | E | 退潮牵引 | burst@point |  | E:dmg E:pull E:root | mid | 8 | 1 | tamsin.Q 0.60 | - |  |
| nyx | R | 深海恐惧 | burst@self | delay | E:dmg E:fear E:sanity_enemy E:slow S:shield | ult | 5.5 | 3 | aldric.Q 0.50 | E:fear | 保护 |
| jasper | Q | 霰弹齿轮 | projectile@dir | multi | E:dmg | short | 7 | 2 | sevrin.Q 0.50 | - |  |
| jasper | W | 超频过载 | buff@self |  | N:dmg N:slow S:atk_speed S:next_attack S:speed | long |  | 3 | orrin.W 0.50 | N:slow | 持续输出 保护 |
| jasper | E | 弹簧夹陷阱 | zone@point | zone_trap | Z:dmg Z:root | mid | 6 | 3 | lila.W 0.50 | Z:root | 抓单 视野/侦察 区域控制 |
| jasper | R | 失控巨像 | summon@point |  | S:shield S:thrall/melee | ult | 4 | 2 | gregor.R 0.50 | - | 推进/拆塔 |
| ezra | Q | 十字重击 | burst@self | cone | E:bleed E:dmg E:heal_self | short | 3.2 | 1 | selena.Q 0.80 | - | 持续输出 |
| ezra | W | 血之献祭 | buff@self |  | S:dmg S:hp_cost S:sanity | mid |  | 3 | lucan.W 0.22 | S:dmg S:sanity | 持续输出 |
| ezra | E | 忏悔祷言 | burst@self |  | E:bleed E:dmg E:slow S:heal S:lifesteal | long | 3.5 | 3 | selena.Q 0.43 | S:heal | 持续输出 保护 |
| ezra | R | 血色圣餐 | burst@self |  | E:bleed E:dmg E:heal_self E:vs_cond S:lifesteal S:shield | ult | 4.5 | 2 | brannoch.R 0.40 | - | 爆发 持续输出 前排 |
| gregor | Q | 骨铲重拍 | burst@dir | cone | E:dmg E:heal_self E:shred E:vs_monster | short | 3.6 | 2 | ezra.Q 0.38 | - | 反坦 野区/资源 |
| gregor | W | 墓中之手 | summon@point |  | S:tentacle/turret | long | 6 | 3 | harold.E 0.33 | S:tentacle/turret | 推进/拆塔 |
| gregor | E | 活埋 | burst@point | delay | E:dmg E:root E:vs_monster | mid | 7 | 2 | nyx.E 0.50 | - | 野区/资源 |
| gregor | R | 万骨苏醒 | summon@point | multi | S:thrall/melee | ult | 4 | 2 | gideon.W 0.50 | - | 推进/拆塔 |
| bram | Q | 钟摆锚击 | burst@dir | cone recast | E:dmg E:slow | short | 3.8 | 3 | brannoch.Q 0.30 | 2S:shield |  |
| bram | W | 沉锚 | channel@self | zone_suction | Z:dmg Z:slow ZA:reduce ZA:shield | long | 4.5 | 3 | aldric.R 0.33 | M:zone_suction | 保护 治疗/护盾 区域控制 |
| bram | E | 拖锚冲撞 | dash@dir | land | E:dmg E:slow L:dmg L:stun | mid | 1.8 | 3 | selena.E 0.43 | L:stun | 开团 |
| bram | R | 沉船之锚 | burst@point | delay | E:dmg E:hp_ratio E:shred E:stun | ult | 7.5 | 3 | lucan.R 0.50 | E:hp_ratio | 反坦 |
| isabeau | Q | 流沙飞弹 | projectile@dir | explode | E:dmg E:slow | short | 9 | 1 | nyx.Q 0.60 | - | 消耗 |
| isabeau | W | 回溯沙漏 | burst@self | recast | E:dmg E:slow | long | 3.2 | 3 | brannoch.Q 0.30 | 2E:stun 2M:blink_origin 2S:heal_pct | 保护 |
| isabeau | E | 凝滞时刻 | burst@self |  | E:dmg E:slow E:stun S:invuln | long | 3.4 | 3 | brannoch.Q 0.50 | S:invuln | 保护 |
| isabeau | R | 终焉钟声 | burst@point | delay | E:dmg E:execute E:silence S:cd_refund | ult | 9 | 2 | lucan.R 0.50 | - | 切后排 爆发 |
| mirel | Q | 雾灯投掷 | projectile@dir | end_zone proj_hit_allies | A:sanity A:shield E:dmg E:reveal Z:dmg Z:reveal Z:slow ZA:shield | short | 8.5 | 2 | maelis.Q 0.55 | - | 保护 治疗/护盾 视野/侦察 区域控制 |
| mirel | W | 浓雾 | zone@point |  | Z:dmg Z:slow ZA:haste ZA:stealth | long | 7 | 1 | maelis.W 0.83 | - | 区域控制 |
| mirel | E | 灯油献祭 | burst@self |  | A:reduce A:sanity A:shield S:hp_cost | long | 6 | 1 | aldric.E 0.80 | - | 保护 治疗/护盾 |
| mirel | R | 大雾封城 | zone@point |  | Z:dmg Z:reveal Z:sanity_enemy Z:slow ZA:haste ZA:shield ZA:stealth | ult | 8 | 1 | maelis.W 0.75 | - | 治疗/护盾 视野/侦察 区域控制 |
| lucan | Q | 炸裂魔弹 | projectile@dir | explode | E:dmg E:mark | short | 9 | 1 | sevrin.Q 0.75 | - | 切后排 爆发 消耗 |
| lucan | W | 赌命一搏 | buff@self |  | N:dmg N:mark S:atk_speed S:hp_cost S:lifesteal S:next_attack | mid |  | 3 | jasper.W 0.44 | N:mark | 切后排 爆发 持续输出 |
| lucan | E | 赌桌领域 | zone@point |  | Z:dmg Z:mark Z:slow ZA:atk_speed | long | 6 | 1 | tamsin.W 0.60 | ZA:atk_speed | 切后排 爆发 区域控制 |
| lucan | R | 终局裁决 | burst@point | delay | E:dmg E:execute E:stun E:vs_cond | ult | 9 | 2 | sevrin.R 0.57 | - | 切后排 爆发 |
| maelis | Q | 迷雾弹 | projectile@dir | end_zone | E:dmg Z:dmg Z:reveal Z:slow | short | 9 | 1 | mara.Q 0.83 | - | 消耗 视野/侦察 区域控制 |
| maelis | W | 雾幕 | zone@point |  | Z:dmg Z:sanity_enemy Z:slow ZA:haste ZA:stealth | long | 7 | 1 | mirel.W 0.83 | - | 区域控制 |
| maelis | E | 雾遁 | blink@dir | blink_point | E:dmg E:reveal E:slow S:stealth | mid | 5.5 | 2 | sevrin.W 0.57 | - | 视野/侦察 |
| maelis | R | 迷雾降临 | zone@point |  | Z:dmg Z:sanity_enemy Z:slow ZA:haste ZA:reduce ZA:stealth | ult | 8 | 1 | mirel.W 0.71 | - | 区域控制 |
| brannoch | Q | 抡锚横扫 | burst@self | cone | E:dmg E:slow | short | 3.6 | 1 | aldric.Q 0.80 | - | 保护 |
| brannoch | W | 沉锚·浮潮 | buff@self | recast | S:reduce S:speed | mid |  | 3 | bram.Q 0.29 | 2S:dmg 2S:haste S:reduce | 前排 保护 |
| brannoch | E | 抛锚镇地 | zone@point |  | Z:dmg Z:shred Z:slow | long | 5 | 1 | hollis.W 0.80 | - | 反坦 区域控制 |
| brannoch | R | 溺亡契约 | burst@self |  | E:dmg E:knock E:stun S:hp_cost S:lifesteal S:shield | ult | 4.5 | 3 | ezra.R 0.40 | E:knock | 持续输出 前排 保护 |
| hollis | Q | 铁铲掘击 | burst@self | cone | E:bleed E:dmg E:vs_monster | short | 3.6 | 1 | selena.Q 0.80 | - | 持续输出 野区/资源 |
| hollis | W | 腐骨洼地 | zone@point |  | Z:dmg Z:shred Z:slow Z:vs_monster | long | 6 | 1 | brannoch.E 0.80 | Z:vs_monster | 反坦 野区/资源 区域控制 |
| hollis | E | 窃取战利品 | burst@target |  | E:dmg E:execute E:heal_self E:vs_monster S:haste | mid | 3.2 | 2 | gideon.R 0.43 | - | 切后排 爆发 野区/资源 |
| hollis | R | 公墓扩张 | zone@point |  | Z:dmg Z:heal_self Z:slow Z:vs_monster | ult | 7 | 1 | tamsin.W 0.60 | Z:heal_self Z:vs_monster | 野区/资源 区域控制 |
| sevrin | Q | 裂隙飞刃 | projectile@dir |  | E:dmg E:mark | short | 9 | 1 | gideon.Q 0.75 | - | 切后排 爆发 消耗 |
| sevrin | W | 缝隙闪现 | blink@dir | blink_point | E:dmg E:slow S:haste | mid | 5.5 | 1 | lila.E 0.60 | - |  |
| sevrin | E | 断罪一击 | burst@target |  | E:dmg E:execute E:vs_cond S:cd_refund | mid | 3.4 | 1 | gideon.R 0.80 | - | 切后排 爆发 |
| sevrin | R | 终幕裂隙 | burst@target | delay | E:dmg E:execute E:vs_cond | ult | 5.0 | 1 | gideon.R 0.80 | - | 切后排 爆发 |
| morwen | Q | 缚魂针 | projectile@dir |  | E:dmg E:mark E:slow | short | 10 | 1 | sevrin.Q 0.75 | - | 切后排 爆发 消耗 |
| morwen | W | 影幕 | buff@self |  | N:dmg N:silence N:vs_cond S:haste S:next_attack S:stealth | long |  | 1 | orrin.W 0.62 | N:silence | 爆发 持续输出 |
| morwen | E | 锁链绞杀 | dash@target |  | E:dmg E:mark E:root E:vs_cond | mid | 7 | 2 | orrin.Q 0.33 | - | 切后排 爆发 开团 |
| morwen | R | 千针归寂 | burst@self |  | E:dmg E:reveal E:vs_cond S:cd_refund S:stealth | ult | 6.0 | 2 | sevrin.E 0.38 | - | 爆发 视野/侦察 |
| tamsin | Q | 勾魂锁 | projectile@dir |  | E:dmg E:pull E:root | mid | 9 | 1 | nyx.E 0.60 | - | 抓单 消耗 |
| tamsin | W | 镣铐领域 | zone@point |  | Z:dmg Z:slow | long | 6 | 1 | mara.R 0.75 | - | 区域控制 |
| tamsin | E | 囚笼 | burst@self | delay | E:dmg E:root S:shield | long | 3.4 | 2 | nyx.R 0.50 | - | 前排 保护 |
| tamsin | R | 终身监禁 | burst@point | delay | E:dmg E:pull E:silence E:stun | ult | 7 | 2 | bram.R 0.50 | - |  |

| 英雄 | 被动 | 被动签名 |
|---|---|---|
| aldric | 守夜灯火 | P:ally_reduce P:ally_sanity P:aura P:radius P:self_reduce |
| selena | 血誓之躯 | P:per_missing P:sanity_power |
| orrin | 深潜追猎 | P:cd_refund P:heal P:on_kill P:speed P:speed_secs |
| lila | 耳语侵蚀 | P:n P:nth_attack Pfx:dmg Pfx:sanity_enemy |
| harold | 灯塔聚能 | P:max P:per_stack P:secs P:stacks |
| viola | 保命针剂 | P:below P:cd P:low_hp Pself_fx:cleanse Pself_fx:haste Pself_fx:shield |
| gideon | 猎魔本能 | P:n P:nth_attack Pfx:dmg Pfx:mark Pfx:vs_cond |
| mara | 残页 | P:cd_refund P:on_kill P:sanity P:shield |
| thorne | 缄默誓言 | P:low_sanity_armor P:pct |
| nyx | 潮声低鸣 | P:aura P:enemy_sanity P:radius |
| jasper | 磁化弹 | P:n P:nth_attack Pfx:dmg Pfx:slow |
| ezra | 殉道者 | P:below P:cd P:low_hp Pself_fx:lifesteal Pself_fx:shield |
| gregor | 拾骨 | P:heal P:on_kill P:sanity P:shield |
| bram | 锚钩 | P:n P:nth_attack Pfx:dmg Pfx:pull Pfx:slow Pself_fx:shield |
| isabeau | 秒针 | P:n P:nth_attack Pfx:dmg Pfx:slow Pself_fx:cd_refund |
| mirel | 雾中归途 | P:below P:cd P:low_hp Pself_fx:haste Pself_fx:shield Pself_fx:stealth |
| lucan | 六发轮盘 | P:n P:nth_attack Pfx:dmg Pfx:vs_cond |
| maelis | 化雾遁走 | P:below P:cd P:low_hp Pself_fx:haste Pself_fx:shield Pself_fx:stealth |
| brannoch | 锚链缠身 | P:n P:nth_attack Pfx:dmg Pfx:slow Pself_fx:shield |
| hollis | 食腐者 | P:n P:nth_attack Pfx:bleed Pfx:dmg Pfx:heal_self Pfx:vs_monster |
| sevrin | 缝隙之刃 | P:n P:nth_attack Pfx:dmg Pfx:vs_cond |
| morwen | 缝影 | P:n P:nth_attack Pfx:bleed Pfx:dmg Pfx:mark |
| tamsin | 枷锁加身 | P:n P:nth_attack Pfx:dmg Pfx:slow Pself_fx:shield |

| 英雄 | 路线 | 新颖度≥2 技能数 | 主要团队职能 (权重) |
|---|---|---|---|
| aldric 阿尔德里克·沃恩 | top | 2 | 保护 4, 治疗/护盾 3, 前排 2, 区域控制 2, 消耗 1 |
| selena 瑟琳娜·马洛 | top | 3 | 持续输出 4, 爆发 3, 切后排 2, 区域控制 2 |
| orrin 奥瑞恩·塔德 | jungle | 2 | 爆发 5, 切后排 4, 开团 2, 持续输出 1, 区域控制 1 |
| lila 莉拉·艾什 | mid | 1 | 区域控制 3, 消耗 1, 爆发 1, 抓单 1, 视野/侦察 1 |
| harold 哈罗德·皮克 | bot | 3 | 消耗 4, 视野/侦察 2, 区域控制 1, 治疗/护盾 1, 推进/拆塔 1 |
| viola 维奥拉·斯通 | support | 4 | 治疗/护盾 5, 保护 3, 消耗 1 |
| gideon 吉迪恩·克罗 | jungle | 2 | 爆发 4, 切后排 4, 消耗 1, 推进/拆塔 1 |
| mara 玛拉·墨痕 | mid | 2 | 区域控制 3, 消耗 1, 推进/拆塔 1, 反坦 1 |
| thorne 索恩·默言 | support | 3 | 保护 4, 治疗/护盾 3, 区域控制 1, 前排 1 |
| nyx 妮可丝·潮语 | support | 1 | 保护 2, 消耗 1, 区域控制 1 |
| jasper 贾斯珀·齿轮 | bot | 4 | 推进/拆塔 2, 持续输出 1, 保护 1, 抓单 1, 区域控制 1 |
| ezra 以斯拉·赤诫 | top | 3 | 持续输出 5, 爆发 2, 前排 2, 保护 1 |
| gregor 格雷戈尔·墓铲 | jungle | 4 | 推进/拆塔 3, 野区/资源 2, 反坦 1, 前排 1 |
| bram 布拉姆·沉锚 | top | 4 | 反坦 2, 保护 1, 区域控制 1, 治疗/护盾 1, 开团 1 |
| isabeau 伊莎贝拉·停摆 | mid | 3 | 保护 2, 爆发 2, 切后排 2, 消耗 1 |
| mirel 米蕾尔·雾灯 | support | 1 | 区域控制 4, 治疗/护盾 4, 视野/侦察 3, 保护 2 |
| lucan 卢坎·六弹 | bot | 2 | 爆发 5, 切后排 5, 消耗 1, 持续输出 1, 区域控制 1 |
| maelis 玛莉丝·雾纱 | mid | 1 | 区域控制 4, 视野/侦察 2, 消耗 1 |
| brannoch 布兰诺克·沉锚 | top | 2 | 保护 4, 前排 4, 持续输出 2, 区域控制 1, 反坦 1 |
| hollis 霍利斯·掘墓 | jungle | 1 | 野区/资源 5, 区域控制 3, 持续输出 1, 反坦 1, 爆发 1 |
| sevrin 瑟维恩·裂隙 | mid | 0 | 爆发 4, 切后排 4, 消耗 1 |
| morwen 莫薇恩·无声 | bot | 2 | 爆发 5, 切后排 2, 视野/侦察 2, 消耗 1, 持续输出 1 |
| tamsin 塔姆辛·锁魂 | top | 2 | 消耗 1, 抓单 1, 区域控制 1, 保护 1, 前排 1 |

| 职能 | top | jungle | mid | bot | support | 合计 |
|---|---|---|---|---|---|---|
| 前排 | 3 | 0 | 0 | 0 | 0 | 3 |
| 开团 | 0 | 1 | 0 | 0 | 0 | 1 |
| 保护 | 2 | 0 | 1 | 0 | 4 | 7 |
| 爆发 | 2 | 2 | 2 | 2 | 0 | 8 |
| 持续输出 | 3 | 0 | 0 | 0 | 0 | 3 |
| 消耗 | 0 | 0 | 0 | 1 | 0 | 1 |
| 抓单 | 0 | 0 | 0 | 0 | 0 | 0 |
| 区域控制 | 2 | 1 | 3 | 0 | 1 | 7 |
| 治疗/护盾 | 1 | 0 | 0 | 0 | 3 | 4 |
| 视野/侦察 | 0 | 0 | 1 | 2 | 1 | 4 |
| 推进/拆塔 | 0 | 1 | 0 | 1 | 0 | 2 |
| 野区/资源 | 0 | 2 | 0 | 0 | 0 | 2 |
| 反坦 | 1 | 0 | 0 | 0 | 0 | 1 |
| 切后排 | 1 | 2 | 2 | 2 | 0 | 7 |
| 反治疗 | 0 | 0 | 0 | 0 | 0 | 0 |

新颖度分布 (0/1/2/3): [0, 40, 24, 28]；问题数：14
* aldric: only 2 skills with novelty>=2
* orrin: only 2 skills with novelty>=2
* lila: only 1 skills with novelty>=2
* gideon: only 2 skills with novelty>=2
* mara: only 2 skills with novelty>=2
* nyx: only 1 skills with novelty>=2
* mirel: only 1 skills with novelty>=2
* lucan: only 2 skills with novelty>=2
* maelis: only 1 skills with novelty>=2
* brannoch: only 2 skills with novelty>=2
* hollis: only 1 skills with novelty>=2
* sevrin: only 0 skills with novelty>=2
* morwen: only 2 skills with novelty>=2
* tamsin: only 2 skills with novelty>=2
