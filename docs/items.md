# 道具系统 (items)

数据：`assets/data/item_catalog.json`（68 件，只含 `tier 1-3`，暂无消耗品）。图标：`assets/art/item_<id>.png`（96x96）。
商店界面：`src/ui/shop_panel.gd`（`ShopPanel`）。平衡检查：`python3 tools/balance/item_efficiency.py [--md]`。
测试：`tests/integration/shop_panel_test.gd`。截图证据：`production/qa/evidence/items/`。

## 分类与定位

| cat | 名称 | 数量 (T1/T2/T3) | 定位 |
|---|---|---|---|
| attack | 锋刃 | 13 (5/3/5) | 物理伤害：攻击力、攻速、吸血、物穿；暴力战士/射手/刺客 |
| spell | 秘术 | 12 (4/4/4) | 法术伤害：技能伤害、冷却缩减、法穿、法术吸血、理智上限 |
| armor | 铁甲 | 10 (4/3/3) | 物理防御：生命、护甲、反伤、生命回复 |
| resist | 咒护 | 9 (3/3/3) | 法术防御：法抗、生命、韧性 |
| lamp | 守灯 | 9 (3/3/3) | 辅助装备：治疗强度、理智回复、冷却缩减、生命、双抗、移速（无金币收入效果） |
| scavenger | 拾荒 | 7 (3/2/2) | 打野装备：打野伤害、野怪金币 + 少量生命/攻击/移速；对线效率只有约 50%-70% |
| move | 行装 | 8 (2/3/3) | 鞋靴：基础鞋、冷却鞋、韧性鞋、物穿鞋、法穿鞋、壁垒鞋（每双至少有一项独特属性） |
| consumable | 消耗品 | 0 | 引擎暂未实现消耗品效果，故暂不出现，商店不显示该页签 |

用到的属性键（均在 design/roadmap-v3.md 契约内）：`hp atk armor mr skill_dmg atk_speed cdr lifesteal spell_vamp hp_regen sanity_regen
sanity_max speed armor_pen magic_pen heal_power tenacity thorns jungle_dmg camp_gold`。

## 配方与折扣

* `build_from` 列出直接部件（T3 由 T2 + T1/T2 合成，T2 由 T1 合成）；`cost` 是成品的全价。
* 购买时，背包里每件直接部件会被消耗一次，其 `cost` 从价格中扣除：`price = max(0, cost - sum(owned components))`
  （引擎实现：`Unit.price_of(item)` / `Unit.buy_item`，商店面板的 `ShopPanel.discounted_price` 与之一致）。
* 被消耗的部件会腾出装备栏，所以装备栏已满时仍可购买“能吃掉部件”的合成品。
* 只计直接部件；孙级部件（例如买 T3 时拥有的 T1）不抵扣，需要先合成 T2。商店详情把它们以“需要先合成”缩进显示。
* 出售：退还 `cost * hero.sell_ratio`（match_balance.json，目前 0.7）全价，与折扣无关。

## 效率表

每项属性有一个“金币价值”（见 `tools/balance/item_efficiency.py` 的 `VALUE`，如 攻击力 25 金/点、生命 2 金/点、
技能伤害 38 金/1%、冷却缩减 40 金/1%、移速 600 金/点）。`效率 = 属性总价值 / 价格`，目标 85%-110%。
拾荒装备同时报告“对线效率”（不计打野属性），必须落在 40%-75%，保证打野装备去对线明显吃亏。
脚本同时检查：价格 300-3000、部件存在且阶数更低、配方差价（价格减部件总价）> 0。当前 68 件全部在区间内，
各分类平均效率 94%-97%；T3 价格 1600-2700，中位 2000，五件中位 T3 约 10150 金，加上鞋和 T1/T2 过渡件，满六件约
11000-13000 金，对应 25-30 分钟的经济（被动 2 金/秒 + 补刀 + 击杀）。

| 类别 | 道具 | 阶 | 价格 | 效率 | 配方差价 |
|---|---|---|---|---|---|
| attack | 锈蚀短刃 rusted_blade | 1 | 300 | 100% | - |
| attack | 吸血腺体 leech_gland | 1 | 350 | 94% | - |
| attack | 骨戒 bone_ring | 1 | 400 | 100% | - |
| attack | 碎骨针 needle_shard | 1 | 400 | 101% | - |
| attack | 黑手套 black_gloves | 1 | 450 | 98% | - |
| attack | 诅咒弯刀 cursed_cutlass | 2 | 850 | 92% | 200 |
| attack | 骨匕首 bone_dagger | 2 | 900 | 93% | 150 |
| attack | 锯齿刃 serrated_edge | 2 | 1000 | 95% | 300 |
| attack | 猩红圣杯 sanguine_chalice | 3 | 1600 | 93% | 350 |
| attack | 深渊之核 abyss_core | 3 | 1750 | 93% | 500 |
| attack | 虚空透镜 void_lens | 3 | 1900 | 93% | 500 |
| attack | 深潜者之牙 deep_one_fang | 3 | 2150 | 93% | 400 |
| attack | 收割镰刀 reaper_scythe | 3 | 2250 | 93% | 350 |
| spell | 低语铃铛 whisper_bell | 1 | 400 | 100% | - |
| spell | 裂纹水晶球 cracked_orb | 1 | 400 | 97% | - |
| spell | 墨瓶 ink_vial | 1 | 450 | 101% | - |
| spell | 邪典残页 occult_page | 1 | 450 | 96% | - |
| spell | 窥视之眼 seer_lens | 2 | 1000 | 94% | 100 |
| spell | 仪式典籍 ritual_tome | 2 | 1050 | 96% | 200 |
| spell | 吮魂之书 soul_leech_tome | 2 | 1050 | 93% | 250 |
| spell | 咒蚀魔杖 hex_wand | 2 | 1150 | 94% | 300 |
| spell | 古印 elder_sign | 3 | 1950 | 92% | 550 |
| spell | 坠星法杖 starfall_staff | 3 | 2100 | 94% | 600 |
| spell | 古神王冠 elder_crown | 3 | 2400 | 93% | 500 |
| spell | 虚空凝视 void_gaze | 3 | 2450 | 92% | 300 |
| armor | 铁护符 iron_charm | 1 | 300 | 100% | - |
| armor | 荆棘护腕 thorn_bracer | 1 | 300 | 100% | - |
| armor | 锁链残片 chain_scrap | 1 | 300 | 100% | - |
| armor | 银质圆盾 silver_buckler | 1 | 400 | 100% | - |
| armor | 珊瑚头盔 coral_helm | 2 | 800 | 95% | 200 |
| armor | 重甲片 heavy_plate | 2 | 850 | 96% | 150 |
| armor | 荆棘重铠 thorn_mail | 2 | 850 | 96% | 250 |
| armor | 泰坦骨甲 titan_bone | 3 | 1950 | 94% | 300 |
| armor | 深渊壁垒 bulwark_of_deep | 3 | 2000 | 94% | 300 |
| armor | 石之心 stone_heart | 3 | 2150 | 92% | 500 |
| resist | 海盐护符 salt_amulet | 1 | 300 | 100% | - |
| resist | 迷雾斗篷 mist_cloak | 1 | 350 | 103% | - |
| resist | 苍白面纱 pale_veil | 1 | 350 | 103% | - |
| resist | 破咒链 hexbreaker | 2 | 750 | 96% | 150 |
| resist | 潮汐披风 tide_mantle | 2 | 800 | 95% | 150 |
| resist | 辟邪蜡烛 warding_candle | 2 | 950 | 93% | 250 |
| resist | 女妖寿衣 banshee_shroud | 3 | 1900 | 94% | 150 |
| resist | 巫噬 witchbane | 3 | 1950 | 93% | 400 |
| resist | 虚空结界 void_ward | 3 | 2150 | 92% | 450 |
| lamp | 油灯 oil_lantern | 1 | 350 | 91% | - |
| lamp | 瘟疫面具 plague_mask | 1 | 400 | 95% | - |
| lamp | 祈祷念珠 prayer_beads | 1 | 400 | 92% | - |
| lamp | 灯塔透镜 lighthouse_lens | 2 | 850 | 96% | 100 |
| lamp | 信标披风 beacon_cloak | 2 | 950 | 94% | 200 |
| lamp | 守护香炉 guardian_censer | 2 | 1050 | 94% | 250 |
| lamp | 灯火神盾 lantern_aegis | 3 | 1900 | 94% | 650 |
| lamp | 点灯人之杖 lamplighter_staff | 3 | 2650 | 93% | 750 |
| lamp | 黎明圣杯 dawn_chalice | 3 | 2700 | 93% | 700 |
| scavenger | 骨哨 bone_whistle | 1 | 350 | 100% (野外100% / 对线66%) | - |
| scavenger | 拾荒短刀 scav_knife | 1 | 400 | 92% (野外92% / 对线55%) | - |
| scavenger | 鼠皮背囊 rat_pelt | 1 | 400 | 95% (野外95% / 对线50%) | - |
| scavenger | 拾荒战斧 scav_hatchet | 2 | 900 | 96% (野外96% / 对线69%) | 150 |
| scavenger | 拾荒背囊 gutter_satchel | 2 | 1000 | 95% (野外95% / 对线60%) | 200 |
| scavenger | 屠首长矛 boss_hunter_lance | 3 | 2150 | 92% (野外92% / 对线64%) | 400 |
| scavenger | 拾荒者之颚 reaver_maw | 3 | 2550 | 93% (野外93% / 对线67%) | 650 |
| move | 雾行靴 fog_boots | 1 | 350 | 103% | - |
| move | 猎人斗篷 hunters_cloak | 1 | 400 | 100% | - |
| move | 深渊战靴 abyss_boots | 2 | 850 | 95% | 200 |
| move | 学者软靴 scholar_slippers | 2 | 900 | 97% | 150 |
| move | 坚毅胫甲 ironwill_greaves | 2 | 950 | 97% | 200 |
| move | 破甲战靴 piercing_treads | 3 | 1650 | 93% | 400 |
| move | 巫步靴 witchstep_boots | 3 | 1850 | 92% | 500 |
| move | 壁垒铁靴 sabaton_of_wall | 3 | 1900 | 94% | 150 |


（括号中的 `野外` 为含打野属性的总效率，`对线` 为不含打野属性的效率。）

## 商店界面 (ShopPanel)

* `ShopPanel.new()` 加到 HUD 的 Control/CanvasLayer 下即可；自身全屏（半透明背景拦截点击），内部面板用 PRESET_CENTER 锚点
  按视口大小居中（最大 1240x780），1280x720 与 1920x1080 均已截图验证。
* 页签（名称取自 role_names.json）：我的出装 | 推荐 | 全部 | 物伤 | 法伤 | 物防 | 法防 | 守灯 | 拾荒 | 行装（消耗品暂无道具时不显示）。
  搜索框跨分类搜索名称/属性/描述。
* 信号：`buy_requested(item_id)`、`sell_requested(slot_index)`、`replace_requested(slot_index, item_id)`、
  `build_changed(hero_id, ids)`、`opened`、`closed`。
* 方法：`open() close() toggle() is_open()`、`refresh(player, items_data, gold = null, owned_items = null)`（缺省读 `player.gold` / `player.items`）、
  `set_build(hero_id, ids)`、`get_build()`、`set_notice(text)`、`select_item(id)`、`purchase_action(item)`、`build_states(ids)`、`next_purchase()`。
* 静态工具：`stat_lines`、`item_summary`、`item_tooltip(item, items_data)`、`discounted_price`、`recommended_build(hero, items)`、
  `recommended_build_plan(hero, items)`（含每件的一句理由）、`recommendation_text(hero, items)`、`hero_dmg_type`、`hero_roles`。
* 面板不持有游戏状态：HUD 连接信号后调用 `arena.request_buy(hero, item, replace_idx = -1)` / `arena.request_sell(hero, idx)`，
  并用 `ProfileStore` 保存/读取出装。

### 我的出装

* 每个英雄一份有序出装（最多 6 件）。没有保存的出装时，默认就是系统推荐。
* 详情页有“加入出装/移出出装”；出装列表每行有上移、下移、移除；“清空”、“恢复系统推荐”。
* 出装中第一件尚未拥有的道具高亮为“▶ 下一件”（显示已有部件与差价）；已拥有的标绿；若某条目已被合成进更高级装备（例如已有收割镰刀，则骨匕首视为完成）标为“已合成进更高级装备”。
* “购买下一件”按钮：金币足够则买该装备；不够时改买其最贵且买得起的缺少部件；装备栏满时需先选中要替换的装备栏位。
* `set_build(hero_id, [])` 表示没有保存的出装（使用系统推荐）；用户在界面里“清空”会发出 `build_changed(hero_id, [])`。

### 系统推荐 (`recommended_build`)

顺序为：起手件 → 鞋 → 三件核心 → 一件保命装，共约 6 件，不重复、鞋至多一双。依据：

* `dmg_type`（缺省时由 `ai_build` 的 skill_dmg 与 atk 权重推断）决定走物伤或法伤装备；
* 路线/定位：拾荒者先出拾荒装（至少一件拾荒 T2/T3），守灯人至少一件守灯 T3，坦克（生命+护甲+法抗权重明显高于输出权重）出铁甲/咒护；
* `ai_build` 权重 × 道具属性价值 ÷ 价格（即属性效率）排序，并给角色隐含权重（物穿/法穿/韧性/治疗强度/打野伤害）；
* 保命装：核心里没有护甲时补铁甲，否则补咒护；核心之间避开同一条合成线。

### 替换

装备栏已满时，主按钮变为“替换已选装备”：必须先点下方装备栏选中要卖掉的装备，否则提示。按钮会计算
`金币 + 卖出价 >= 合成价`（引擎 `Unit.replace_item` 同样先卖后买）。若要买的是配方且部件在背包里，装备栏满了也可以直接购买（部件被消耗腾出位置）。

### 随处购买 (shop.anywhere)

`match_balance.json` 的 `shop.anywhere: true`（默认开启）：任何位置、存活或阵亡都能买卖装备（`Arena.can_shop`、`request_buy` / `request_sell`；
联机客户端 `ClientArena` 与主机 `net_host` 走同一套判定）。置为 `false` 恢复旧规则：只有泉水 / 基地内或阵亡时可买卖，否则返回 `"far"`。
回城（B）与泉水回复不变；机器人开启后原地购买，不再为买装备而回城。
