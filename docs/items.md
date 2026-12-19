# 道具系统 (items)

数据：`assets/data/item_catalog.json`（89 件，只含 `tier 1-3`，暂无消耗品）。图标：`assets/art/item_<id>.png`（96x96）。
商店界面：`src/ui/shop_panel.gd`（`ShopPanel`）。平衡检查：`python3 tools/balance/item_efficiency.py [--md]`。
测试：`tests/integration/shop_panel_test.gd`。截图证据：`production/qa/evidence/items/`。

## 分类与定位

| cat | 名称 | 数量 (T1/T2/T3) | 定位 |
|---|---|---|---|
| attack | 锋刃 | 22 (5/4/13) | 物理伤害：攻击力、攻速、吸血、物穿；暴力战士/射手/刺客 |
| spell | 秘术 | 18 (4/5/9) | 法术伤害：技能伤害、冷却缩减、法穿、法术吸血、理智上限 |
| armor | 铁甲 | 12 (4/3/5) | 物理防御：生命、护甲、反伤、生命回复 |
| resist | 咒护 | 11 (3/3/5) | 法术防御：法抗、生命、韧性 |
| lamp | 守灯 | 11 (3/3/5) | 辅助装备：治疗强度、理智回复、冷却缩减、生命、双抗、移速（无金币收入效果） |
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

每项属性有一个“金币价值”（`tools/balance/item_efficiency.py` 的 `VALUE`，与 `ShopPanel.REC_WEIGHT` 一致）。v0.7 起装备属性是**平加**（不再随英雄等级放大，见 `Unit.recalc_stats`），所以每件装备给的数值大幅提高，价值表也随之重定：生命 1 金/点、攻击力 15 金/点、护甲/法抗 15 金/点、技能伤害 22 金/1%、攻速 17 金/1%、冷却缩减 40 金/1%、吸血 45 金/1%、物穿/法穿 30 金/1%、移速 600 金/点；特效按其 `passive.value` 计入。`效率 = 属性总价值 / 价格`，分阶目标：T1 约 100%（92%-106%）、T2 约 105%（98%-110%）、T3 约 112%（105%-120%）——合成品比散件略划算。
拾荒装备同时报告“对线效率”（不计打野属性），必须落在 40%-80%，保证打野装备去对线明显吃亏。
脚本同时检查：价格 300-3000、部件存在且阶数更低、配方差价 > 0、合成品价值不低于部件、名称与 id 唯一、特效类型合法。当前 89 件全部在区间内；T3 价格 1350-2450，中位 1650，五件中位 T3 约 8300 金，加鞋满六件约 9500-11000 金，按 v0.7 经济（被动 1.7 金/秒 + 补刀 + 击杀 200）机器人模拟中能出齐 6 件的多为领先的刺客/射手，中位约 14 分钟，落后方大多出不齐（见 docs/balance-v0.7.md）。

| 类别 | 道具 | 阶 | 价格 | 主要属性 | 特效 | 效率 | 配方差价 |
|---|---|---|---|---|---|---|---|
| attack | 锈蚀短刃 rusted_blade | 1 | 300 | atk 20 |  | 100% | - |
| attack | 吸血腺体 leech_gland | 1 | 325 | lifesteal 7% |  | 97% | - |
| attack | 骨戒 bone_ring | 1 | 400 | hp 200 atk 13 |  | 99% | - |
| attack | 碎骨针 needle_shard | 1 | 400 | atk 8 armor_pen 9% |  | 98% | - |
| attack | 黑手套 black_gloves | 1 | 450 | atk_speed 26% |  | 98% | - |
| attack | 诅咒弯刀 cursed_cutlass | 2 | 775 | atk 27 lifesteal 9% |  | 105% | 150 |
| attack | 倒刺钩 thorn_hook | 2 | 800 | atk 34 armor_pen 6% | on_hit | 105% | 100 |
| attack | 骨匕首 bone_dagger | 2 | 850 | atk 25 atk_speed 30% |  | 104% | 100 |
| attack | 锯齿刃 serrated_edge | 2 | 900 | hp 120 atk 37 armor_pen 9% |  | 105% | 200 |
| attack | 猩红圣杯 sanguine_chalice | 3 | 1350 | hp 520 atk 14 lifesteal 12% hp_regen 5.3 |  | 112% | 200 |
| attack | 深渊之核 abyss_core | 3 | 1425 | hp 600 atk 43 lifesteal 5% speed 0.2 |  | 112% | 250 |
| attack | 血潮战斧 bloodtide_axe | 3 | 1475 | hp 400 atk 40 lifesteal 8% | low_hp | 113% | 400 |
| attack | 虚空透镜 void_lens | 3 | 1550 | atk 60 cdr 12% sanity_regen 0.5 armor_pen 9% |  | 113% | 250 |
| attack | 墓穴骨锯 tomb_saw | 3 | 1550 | hp 200 atk 45 armor_pen 15% | on_hit | 111% | 250 |
| attack | 破障骨锥 ward_piercer | 3 | 1550 | atk 45 atk_speed 30% armor_pen 8% | shield_break | 111% | 300 |
| attack | 哀恸鱼叉 grief_harpoon | 3 | 1575 | atk 50 atk_speed 25% armor_pen 10% | on_hit | 113% | 325 |
| attack | 屠巨长弓 giant_killer | 3 | 1575 | atk 56 atk_speed 33% | giant_slayer | 111% | 225 |
| attack | 影噬之牙 shadow_fang | 3 | 1600 | atk 55 speed 0.3 armor_pen 15% | on_takedown | 113% | 300 |
| attack | 暗潮短剑 undertow_dirk | 3 | 1600 | atk 45 cdr 12% armor_pen 10% | on_spell | 113% | 350 |
| attack | 潮汐连弩 tide_repeater | 3 | 1650 | atk 40 atk_speed 40% lifesteal 5% | on_hit | 112% | 350 |
| attack | 深潜者之牙 deep_one_fang | 3 | 1825 | atk 59 atk_speed 36% lifesteal 12% |  | 112% | 200 |
| attack | 收割镰刀 reaper_scythe | 3 | 2100 | atk 75 atk_speed 32% armor_pen 14% | on_takedown | 111% | 350 |
| spell | 裂纹水晶球 cracked_orb | 1 | 375 | skill_dmg 10% sanity_max 20 |  | 101% | - |
| spell | 低语铃铛 whisper_bell | 1 | 400 | cdr 7% sanity_regen 0.6 |  | 100% | - |
| spell | 墨瓶 ink_vial | 1 | 450 | skill_dmg 21% |  | 103% | - |
| spell | 邪典残页 occult_page | 1 | 450 | skill_dmg 9% sanity_regen 0.5 magic_pen 5% |  | 100% | - |
| spell | 吮魂之书 soul_leech_tome | 2 | 925 | hp 160 skill_dmg 21% spell_vamp 10% |  | 106% | 150 |
| spell | 仪式典籍 ritual_tome | 2 | 975 | skill_dmg 28% cdr 8% sanity_regen 0.4 |  | 104% | 125 |
| spell | 窥视之眼 seer_lens | 2 | 1000 | skill_dmg 34% sanity_regen 0.4 magic_pen 7% |  | 104% | 100 |
| spell | 腐蚀书页 rot_page | 2 | 1000 | skill_dmg 34% magic_pen 5% | on_spell | 105% | 100 |
| spell | 咒蚀魔杖 hex_wand | 2 | 1025 | skill_dmg 31% sanity_max 15 magic_pen 9% |  | 105% | 200 |
| spell | 霜潮权杖 rimetide_scepter | 3 | 1525 | hp 350 skill_dmg 48% | on_spell | 112% | 200 |
| spell | 古印 elder_sign | 3 | 1600 | skill_dmg 45% cdr 10% sanity_regen 1.0 magic_pen 7% |  | 112% | 200 |
| spell | 坠星法杖 starfall_staff | 3 | 1750 | skill_dmg 66% cdr 8% sanity_regen 1.0 |  | 113% | 325 |
| spell | 渊鸣法球 abyssal_orb | 3 | 1800 | skill_dmg 52% sanity_max 20 magic_pen 12% | on_spell | 112% | 425 |
| spell | 枯萎法典 blight_codex | 3 | 1825 | hp 250 skill_dmg 57% magic_pen 8% | on_spell | 112% | 450 |
| spell | 缚魂锁链 soulbind_chain | 3 | 1825 | hp 250 mr 20 skill_dmg 34% cdr 10% | on_spell | 112% | 500 |
| spell | 拆咒之杖 unweaving_staff | 3 | 1925 | skill_dmg 55% cdr 5% magic_pen 15% | shield_break | 112% | 450 |
| spell | 古神王冠 elder_crown | 3 | 2000 | hp 700 skill_dmg 52% cdr 10% |  | 112% | 250 |
| spell | 虚空凝视 void_gaze | 3 | 2300 | skill_dmg 66% sanity_regen 0.6 magic_pen 23% | on_spell | 111% | 275 |
| armor | 铁护符 iron_charm | 1 | 300 | hp 300 |  | 100% | - |
| armor | 银质圆盾 silver_buckler | 1 | 300 | hp 105 armor 13 |  | 100% | - |
| armor | 荆棘护腕 thorn_bracer | 1 | 300 | armor 13 thorns 12% |  | 97% | - |
| armor | 锁链残片 chain_scrap | 1 | 300 | hp 30 armor 18 |  | 100% | - |
| armor | 珊瑚头盔 coral_helm | 2 | 725 | hp 440 armor 21 |  | 104% | 125 |
| armor | 重甲片 heavy_plate | 2 | 775 | hp 660 armor 11 |  | 106% | 175 |
| armor | 荆棘重铠 thorn_mail | 2 | 775 | hp 160 armor 32 thorns 22% |  | 105% | 175 |
| armor | 锚链连枷 anchor_flail | 3 | 1500 | hp 450 atk 30 armor 35 | on_hit | 112% | 375 |
| armor | 不沉之锚 unsinking_anchor | 3 | 1600 | hp 550 armor 28 mr 28 | low_hp | 112% | 525 |
| armor | 泰坦骨甲 titan_bone | 3 | 1700 | hp 830 armor 53 hp_regen 2.7 thorns 19% |  | 112% | 200 |
| armor | 深渊壁垒 bulwark_of_deep | 3 | 1925 | hp 900 armor 48 thorns 31% | aura | 113% | 375 |
| armor | 石之心 stone_heart | 3 | 2025 | hp 1300 armor 45 | low_hp | 112% | 525 |
| resist | 海盐护符 salt_amulet | 1 | 300 | mr 20 |  | 100% | - |
| resist | 迷雾斗篷 mist_cloak | 1 | 350 | hp 160 mr 13 |  | 101% | - |
| resist | 苍白面纱 pale_veil | 1 | 375 | mr 11 hp_regen 2.7 sanity_regen 0.4 |  | 98% | - |
| resist | 破咒链 hexbreaker | 2 | 725 | hp 170 armor 14 mr 25 |  | 104% | 125 |
| resist | 潮汐披风 tide_mantle | 2 | 750 | hp 250 mr 36 |  | 105% | 100 |
| resist | 辟邪蜡烛 warding_candle | 2 | 850 | hp 240 mr 24 hp_regen 2.7 sanity_regen 0.8 |  | 104% | 125 |
| resist | 水银圣徽 quicksilver_relic | 3 | 1400 | hp 200 atk 30 mr 35 | on_cc | 112% | 350 |
| resist | 断链护符 chainbreak_charm | 3 | 1475 | hp 350 mr 50 tenacity 20% | cc_ward | 112% | 400 |
| resist | 虚空结界 void_ward | 3 | 1775 | hp 800 mr 59 hp_regen 6.7 |  | 112% | 200 |
| resist | 女妖寿衣 banshee_shroud | 3 | 1825 | hp 730 mr 63 sanity_regen 1.0 tenacity 18% |  | 113% | 225 |
| resist | 巫噬 witchbane | 3 | 1900 | hp 500 armor 24 mr 64 | cc_ward | 112% | 425 |
| lamp | 油灯 oil_lantern | 1 | 325 | sanity_regen 1.6 |  | 98% | - |
| lamp | 瘟疫面具 plague_mask | 1 | 375 | hp_regen 4.0 sanity_regen 1.0 |  | 101% | - |
| lamp | 祈祷念珠 prayer_beads | 1 | 375 | hp 80 sanity_regen 0.6 heal_power 15% |  | 97% | - |
| lamp | 灯塔透镜 lighthouse_lens | 2 | 800 | hp 210 sanity_regen 2.4 heal_power 13% |  | 104% | 100 |
| lamp | 信标披风 beacon_cloak | 2 | 875 | hp 200 cdr 6% sanity_regen 1.2 speed 0.4 |  | 105% | 150 |
| lamp | 守护香炉 guardian_censer | 2 | 950 | hp 300 hp_regen 4.7 sanity_regen 1.0 heal_power 25% |  | 104% | 200 |
| lamp | 守夜誓约 keepers_oath | 3 | 1400 | hp 350 armor 25 mr 25 speed 0.3 | aura | 113% | 225 |
| lamp | 灯语圣铃 lamp_chime | 3 | 1500 | hp 300 cdr 10% sanity_regen 1.5 heal_power 25% | aura | 112% | 325 |
| lamp | 灯火神盾 lantern_aegis | 3 | 1600 | hp 720 armor 27 mr 16 sanity_regen 1.4 heal_power 13% |  | 112% | 500 |
| lamp | 点灯人之杖 lamplighter_staff | 3 | 2200 | hp 600 cdr 15% hp_regen 4.0 sanity_regen 3.0 heal_power 45% |  | 112% | 450 |
| lamp | 黎明圣杯 dawn_chalice | 3 | 2450 | hp 600 mr 40 cdr 10% sanity_regen 1.5 speed 0.3 heal_power 38% | aura | 112% | 625 |
| scavenger | 骨哨 bone_whistle | 1 | 325 | hp 80 speed 0.2 jungle_dmg 20% |  | 98% (野外98% / 对线62%) | - |
| scavenger | 拾荒短刀 scav_knife | 1 | 375 | hp 120 atk 7 jungle_dmg 25% |  | 100% (野外100% / 对线60%) | - |
| scavenger | 鼠皮背囊 rat_pelt | 1 | 375 | hp 200 jungle_dmg 10% camp_gold 15% |  | 101% (野外101% / 对线53%) | - |
| scavenger | 拾荒战斧 scav_hatchet | 2 | 825 | hp 240 atk 13 speed 0.3 jungle_dmg 40% |  | 104% (野外104% / 对线75%) | 125 |
| scavenger | 拾荒背囊 gutter_satchel | 2 | 900 | hp 500 atk 7 jungle_dmg 25% camp_gold 25% |  | 106% (野外106% / 对线67%) | 150 |
| scavenger | 屠首长矛 boss_hunter_lance | 3 | 1825 | hp 420 atk 45 atk_speed 20% jungle_dmg 1.0 |  | 112% (野外112% / 对线79%) | 225 |
| scavenger | 拾荒者之颚 reaver_maw | 3 | 2100 | hp 700 atk 27 lifesteal 7% speed 0.3 jungle_dmg 70% camp_gold 30% |  | 108% (野外108% / 对线76%) | 375 |
| move | 雾行靴 fog_boots | 1 | 350 | speed 0.6 |  | 103% | - |
| move | 猎人斗篷 hunters_cloak | 1 | 400 | hp 160 speed 0.4 |  | 100% | - |
| move | 深渊战靴 abyss_boots | 2 | 750 | hp 300 speed 0.8 |  | 104% | 100 |
| move | 学者软靴 scholar_slippers | 2 | 800 | cdr 10% sanity_regen 0.4 speed 0.6 |  | 105% | 50 |
| move | 坚毅胫甲 ironwill_greaves | 2 | 875 | hp 100 armor 11 speed 0.6 tenacity 30% |  | 106% | 225 |
| move | 破甲战靴 piercing_treads | 3 | 1350 | hp 200 atk 20 speed 0.9 armor_pen 16% |  | 113% | 200 |
| move | 巫步靴 witchstep_boots | 3 | 1525 | skill_dmg 10% cdr 10% sanity_regen 0.6 speed 0.9 magic_pen 14% |  | 111% | 275 |
| move | 壁垒铁靴 sabaton_of_wall | 3 | 1825 | hp 370 armor 28 mr 28 speed 0.7 tenacity 42% |  | 112% | 200 |

per category (avg eff / avg cost / count):
  attack     eff 108%  cost 1183  n=22  (T1 5 / T2 4 / T3 13)
  spell      eff 108%  cost 1286  n=18  (T1 4 / T2 5 / T3 9)
  armor      eff 106%  cost 1019  n=12  (T1 4 / T2 3 / T3 5)
  resist     eff 107%  cost 1066  n=11  (T1 3 / T2 3 / T3 5)
  lamp       eff 106%  cost 1168  n=11  (T1 3 / T2 3 / T3 5)
  scavenger  eff 104%  cost 961  n=7  (T1 3 / T2 2 / T3 2)
  move       eff 107%  cost 984  n=8  (T1 2 / T2 3 / T3 3)
tier-3 cost min 1350 / median 1650 / max 2450; 5 median T3 = 8300, 5 priciest T3 = 11150
total items: 89

all items within band


## 道具特效 (item passives, v0.7)

引擎：`src/gameplay/item_passives.gd`（`ItemPassives`），测试：`tests/integration/item_passive_test.gd`。
道具可带一个 `"passive": {"id", "type", "value", ...}` 和给玩家看的 `"unique"` 文本（商店详情 / 悬浮提示显示为“特效：…”）。
`Unit.rebuild_item_bonus` 收集背包里的特效，**同一 `id` 只生效一次**（例如倒刺钩与哀恸鱼叉的重创不叠加）。
效果复用技能 fx 原语（`Skills.apply_enemy_fx` / `apply_self_fx`：减速、重创 wound、破甲 shred、易伤 vulnerable、流血、
护盾、减伤 reduce、加速 haste、吸血、攻速、净化、冷却返还、隐身）；道具造成的伤害走 `deal_damage(from_skill = false)`，
不会再次触发 `on_spell`。`value` 是该特效的金币估值，只给效率表和推荐出装用。

| type | 触发 | 字段 |
|---|---|---|
| `on_hit` | 普攻命中 | `fx` `self_fx` `damage` `atk_ratio` `pct_hp`（目标最大生命百分比，对非英雄最多 `monster_cap`，对建筑无效）`dmg_type` `n`（每第 n 击）`cd` `heroes_only` |
| `on_spell` | 技能对敌方英雄造成伤害 | 同上（建议带 `cd`） |
| `low_hp` | 生命低于 `below` | `cd` `self_fx` `text` |
| `on_cc` | 身上有眩晕/定身/恐惧/嘲讽/沉默（剩余 > 0.25 秒） | `cd` `self_fx`（通常 `cleanse`）`text` |
| `on_takedown` | 击杀或助攻敌方英雄 | `self_fx` `cd` |
| `aura` | 每 0.5 秒 | `radius` `ally_status` / `enemy_status`（状态名 → 数据，持续 0.7 秒） |
| `shield_break` | 伤害打在护盾上时 | `pct`：对护盾的伤害 ×(1+pct)，溢出部分按原值扣血；召唤物继承主人 |
| `giant_slayer` | 对英雄造成伤害 | `max` `span`：目标最大生命比自己多 `span` 时加成到 `max` |
| `cc_ward` | 技能将对持有者施加硬控时 | `cd`：抵挡这一次（眩晕/定身/沉默/恐惧/嘲讽/击飞/拉拽），之后冷却 |

钩子：`Unit.try_attack → on_attack`，`Unit.deal_damage → damage_mult / on_spell`，`Unit.take_damage → shield_factor`，
`Unit.on_scored_kill → on_takedown`，`Unit._process → tick`（冷却、low_hp、on_cc、aura），`Skills.apply_enemy_fx → ward_blocks`。
主动装备：本版没有需要按键的主动道具；“主动”效果都做成了条件自动触发（low_hp / on_cc / cc_ward），AI 与玩家同等受益。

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

### 赛前出装编辑器 (`MetaBuildEditor`)

* 入口：英雄页“出装顺序”、选人界面“出装顺序”、加载界面“出装顺序”（打开时暂停进入对局）。详见 `docs/hero-screen.md`。
* 存档：`ProfileStore.set_build/get_build`（`builds`）+ 3 个方案（`build_presets`，`select_build_preset`）。最多存 8 件，超过 6 件只警告（物品栏 6 格）；未知/重复 id 自动丢弃。
* 局内右上推荐条（`HudRecommend.compute_next`）与商店“我的出装”都读取当前方案：按保存顺序给出接下来 3 件，配方装先拆缺少的部件，部件齐了显示“合成”。钱够买其中一件时，推荐条下方弹出快速购买卡片（名称、价格、属性与特效简介，点击或按键购买，见 docs/controls.md）。
* “恢复推荐”清空当前方案，回到系统推荐。

### 系统推荐 (`recommended_build`)

* 英雄数据里有 `core_items`（5 件 T3，v0.7 每个英雄都有）时走**策划出装**：五件核心按顺序，第二位插入鞋；每件带一句理由
  （首件核心 / 进阶 / 保命 + 主要属性）。
* 没有 `core_items` 时走自动推荐：起手件 → 鞋 → 三件核心 → 一件保命装；第一件强制是带本英雄职业标签（`classes`）的招牌装。
  排序 = `ai_build` 权重 × 道具属性价值（含特效 `value`）÷ 价格，职业标签匹配的道具 ×1.3。
* `dmg_type`（v0.7 起 23 名英雄全部显式标注）决定走物伤或法伤装备。

### 招牌装与克制装 (v0.7)

每个职业至少 2 件带 `classes` 标签的 T3 招牌装（`shop_panel_test` 检查）。克制装：
* 破坦：屠巨长弓 giant_killer（对生命更高的英雄增伤）、墓穴骨锯 tomb_saw（普攻追加最大生命伤害）、虚空凝视 void_gaze / 渊鸣法球 abyssal_orb（技能追加最大生命伤害）；
* 重创（降低治疗）：倒刺钩 / 哀恸鱼叉（物理普攻）、腐蚀书页 / 枯萎法典（技能）；
* 破盾：破障骨锥 ward_piercer、拆咒之杖 unweaving_staff（对护盾伤害提高）；
* 反控：断链护符 chainbreak_charm / 巫噬 witchbane（定期抵挡一次硬控）、水银圣徽 quicksilver_relic（被控时自动净化）。

### 机器人购物

`HeroAI._shop`（shop.anywhere 开启时每 2 秒）按 `recommended_build` 的计划购买：买得起目标就买，否则买该路线上最贵的
买得起的部件（攒钱期间不乱买）；装备栏满时卖掉不在计划里的最便宜装备。低“出装质量”难度会有小概率改走旧的贪心购买。

### 替换

装备栏已满时，主按钮变为“替换已选装备”：必须先点下方装备栏选中要卖掉的装备，否则提示。按钮会计算
`金币 + 卖出价 >= 合成价`（引擎 `Unit.replace_item` 同样先卖后买）。若要买的是配方且部件在背包里，装备栏满了也可以直接购买（部件被消耗腾出位置）。

### 随处购买 (shop.anywhere)

`match_balance.json` 的 `shop.anywhere: true`（默认开启）：任何位置、存活或阵亡都能买卖装备（`Arena.can_shop`、`request_buy` / `request_sell`；
联机客户端 `ClientArena` 与主机 `net_host` 走同一套判定）。置为 `false` 恢复旧规则：只有泉水 / 基地内或阵亡时可买卖，否则返回 `"far"`。
回城（B）与泉水回复不变；机器人开启后原地购买，不再为买装备而回城。
