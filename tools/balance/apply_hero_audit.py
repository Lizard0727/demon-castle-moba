#!/usr/bin/env python3
"""One-shot (idempotent) application of the hero-audit redesign (docs/hero-audit.md) to the roster JSON files.

Each entry replaces a skill's mechanic keys (everything except key / sfx / vfx / vfx_color / pfx* visuals) with the
new mechanic, and sets name / desc. Re-running it rewrites the same values. Usage: python3 tools/balance/apply_hero_audit.py
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VISUAL = {"key", "sfx", "vfx", "vfx_color", "pfx", "pfx_mode", "pfx_scale", "pfx_hit", "pfx_hit_scale", "pfx_out"}

# hero id -> {field: value} for hero-level changes
HERO = {
    "brannoch": {"name": "布兰诺克·潮契", "cls": "溺誓者", "tags": ["坦克", "战士", "形态", "推进"],
                 "passive": {"name": "破舱", "type": "nth_attack", "n": 4, "fx": {"damage": 40, "vs_structure": 2.0, "shred": {"flat": 6, "secs": 3.0}},
                             "pfx": "hit_blunt", "desc": "每第4次普攻额外造成40点伤害（对防御塔等建筑×2）并削减目标6点护甲持续3秒。"}},
    "hollis": {"name": "霍利斯·窃骨", "cls": "盗尸贼", "tags": ["战士", "刺客", "野区", "偷猎", "反治疗"]},
    "maelis": {"name": "玛莉丝·镜纱", "cls": "镜纱织女", "tags": ["法师", "镜像", "嘲讽", "反射"],
               "lore": "马车灯火熄灭的那一夜，玛莉丝在车窗的倒影里看见了另一个自己。从此她用镜纱织出替身与门扉，追她的人总是扑向一面镜子，而真正的她早已站在镜子的另一边。",
               "passive": {"name": "碎镜", "type": "low_hp", "below": 0.3, "cd": 45.0, "text": "碎镜!",
                           "self_fx": {"invuln": 1.0, "haste": {"pct": 0.35, "secs": 2.5}},
                           "desc": "生命低于30%时身体化作碎镜：无敌1秒并加速35%持续2.5秒（冷却45秒）。"}},
    "morwen": {"name": "莫薇恩·千针", "cls": "影线织针人", "tags": ["刺客", "缝合", "标记", "定身"]},
    "sevrin": {"tags": ["刺客", "换位", "放逐", "爆发"],
               "passive": {"name": "裂隙回响", "type": "on_kill", "assist": True, "cd_refund": 4, "speed": 0.25, "speed_secs": 2.0,
                           "desc": "参与击杀敌方英雄（击杀或助攻）后，所有技能冷却缩短4秒并加速25%持续2秒。"}},
}

# AI learn order (Unit.auto_learn): make sure each hero's new signature skill is among its first three picks
ORDERS = {"tamsin": ["Q", "W", "E"], "sevrin": ["Q", "W", "E"], "hollis": ["Q", "W", "E"], "maelis": ["Q", "W", "E"],
          "thorne": ["W", "E", "Q"], "mirel": ["W", "E", "Q"], "harold": ["Q", "E", "W"], "brannoch": ["Q", "E", "W"],
          "nyx": ["Q", "W", "E"], "lila": ["Q", "W", "E"]}
for _hid, _o in ORDERS.items():
    HERO.setdefault(_hid, {})["skill_order"] = _o

SK = {}


def put(hid, key, name, desc, mech):
    SK[(hid, key)] = {"name": name, "desc": desc, "mech": mech}


# ------------------------------------------------------------------ base roster
put("aldric", "Q", "引灯挑衅", "挥动提灯向前方110度扇形横扫，造成60点伤害，并以灯光挑衅命中的敌人1秒（被嘲讽者只能走向并攻击阿尔德里克），自身获得45点护盾。",
    {"cd": 7, "action": "burst", "at": "self", "radius": 4.0, "cone": 110, "fx": {"damage": 60, "taunt": 1.0}, "self_fx": {"shield": 45}})
put("selena", "Q", "裁罪锯斩", "向前方120度扇形锯齿横斩，造成65点伤害并使目标流血（每秒15点，持续4秒），同时烙下罪痕：4秒内其受到的治疗降低40%。",
    {"cd": 6, "action": "burst", "at": "self", "radius": 3.6, "cone": 120,
     "fx": {"damage": 65, "bleed": {"dps": 15, "secs": 4.0}, "wound": {"pct": 0.4, "secs": 4.0}}})
put("orrin", "Q", "深潜声呐", "向前方放出一道深潜声波，贯穿12米直线上的所有敌人：造成50点伤害并标记5秒（受到奥瑞恩的伤害提高15%），同时使其现形（驱散隐身，草丛中的英雄也会被照出）。",
    {"cd": 7, "action": "projectile", "at": "dir", "range": 12, "width": 1.4, "proj": {"speed": 30, "pierce": True},
     "fx": {"damage": 50, "mark": {"secs": 5.0, "bonus": 0.15}, "reveal": True}})
put("lila", "W", "噬语烙印", "对9米内的目标烙下噬语之印：造成40点伤害并夺走10点理智；6秒内友方英雄（含莉拉自己）每次普攻它都会引爆一次印记（共4次），每次额外造成18点伤害并夺走6点理智。",
    {"cd": 10, "action": "burst", "at": "target", "range": 9, "radius": 1.2,
     "fx": {"damage": 40, "sanity_enemy": 10, "brand": {"secs": 6.0, "charges": 4, "fx": {"damage": 18, "sanity_enemy": 6}}}})
put("gideon", "R", "终末鸦鸣", "召来渡鸦群处决目标：造成90点+100%攻击力的伤害，被标记的目标×1.3；命中后目标生命若低于15%则被直接处决。",
    {"cd": 45, "action": "burst", "at": "target", "range": 9, "radius": 1.6,
     "fx": {"damage": 90, "atk_ratio": 1.0, "vs_marked": 1.3, "cull": 0.15}})
put("mara", "R", "终章·墨军", "消耗15点理智写下终章：目标区域6.5米内的敌人受到120点伤害、沉默1.5秒并减速40%持续2秒；区域内的友方英雄和友方小兵获得120点护盾、造成的伤害提高20%并加速25%，持续6秒。",
    {"cd": 55, "action": "burst", "at": "point", "range": 9, "radius": 6.5, "sanity_cost": 15, "ally_minions": True,
     "fx": {"damage": 120, "silence": 1.5, "slow": {"pct": 0.4, "secs": 2.0}},
     "ally_fx": {"shield": 120, "dmg": {"mult": 1.2, "secs": 6.0}, "haste": {"pct": 0.25, "secs": 6.0}}, "ai": "zone"})
put("thorne", "W", "缄默圣域", "在目标区域降下3.5米的缄默圣域，持续4秒：敌人无法踏入圣域（已在其中的会被推到边缘），贴在圣域边缘的敌人被持续沉默并每0.5秒受到12点伤害；友方英雄在圣域中受到的伤害降低15%。",
    {"cd": 12, "action": "zone", "at": "point", "range": 6,
     "zone": {"radius": 3.5, "duration": 4.0, "tick": 0.5, "barrier": "out", "fx": {"damage": 12, "silence": 0.6},
              "ally_fx": {"reduce": {"pct": 0.15, "secs": 0.7}}, "pfx_every": 2.0}, "ai": "zone"})
put("thorne", "E", "苦修代罚", "消耗10点理智，与8米内的一名友方英雄立下代罚之誓：4秒内该友军受到的伤害有40%转由索恩承受（受索恩自身减伤影响），并获得40点护盾；索恩自身受到的伤害降低30%持续4秒。",
    {"cd": 14, "action": "burst", "at": "ally", "range": 8, "radius": 0.6, "sanity_cost": 10,
     "ally_fx": {"guard": {"pct": 0.4, "secs": 4.0}, "shield": 40}, "self_fx": {"reduce": {"pct": 0.3, "secs": 4.0}}, "ai": "shield"})
put("nyx", "W", "涨潮接引", "以潮水卷住9米内的一名友方英雄，将其向妮可丝拉近最多6米，并给予70点护盾与25%加速持续2秒。",
    {"cd": 12, "action": "burst", "at": "ally", "range": 9, "radius": 0.6,
     "ally_fx": {"pull_to": 6.0, "shield": 70, "haste": {"pct": 0.25, "secs": 2.0}}, "ai": "shield"})
put("jasper", "R", "失控巨像", "启动失控的机械巨像，持续14秒（生命650，护甲15，攻击力38）：巨像落地时嘲讽周围4米的敌人1.2秒，随后冲向敌人近身肉搏；自身获得60点护盾。",
    {"cd": 55, "action": "summon", "at": "point", "range": 4, "self_fx": {"shield": 60},
     "summon": {"count": 1, "hp": 650, "atk": 38, "range": 2.0, "atk_cd": 1.1, "speed": 4.5, "secs": 14.0, "style": "thrall", "ai": "melee",
                "armor": 15, "size": 1.6, "name": "失控巨像", "taunt": {"radius": 4.0, "secs": 1.2}}, "ai": "summon"})
put("harold", "E", "灯塔哨戒", "在前方4米处架设灯塔哨兵，持续12秒，自动射击射程内的敌人（生命230，攻击力30，攻击间隔0.8秒）；哨兵的灯光照亮周围6米并提供视野：其中的敌人无法隐身，躲在草丛里也会被照出。",
    {"cd": 14, "action": "summon", "at": "point", "range": 4,
     "summon": {"count": 1, "hp": 230, "atk": 30, "range": 8.0, "atk_cd": 0.8, "speed": 0.0, "secs": 12.0, "style": "turret", "ai": "turret",
                "armor": 6, "size": 1.0, "name": "灯塔哨兵", "zone": {"radius": 6.0, "duration": 12.0, "tick": 0.5, "fx": {"reveal": True}}}, "ai": "summon"})
put("ezra", "Q", "血链圣痕", "以十字架上的血链刺入5米内的目标，造成40点伤害；若目标是英雄则与其相连3秒，每0.5秒吸取12点生命并为自己回复10点；目标跑出6米时血链断裂，使其减速40%持续1.5秒。",
    {"cd": 8, "action": "burst", "at": "target", "range": 5, "radius": 1.0,
     "fx": {"damage": 40, "tether": {"secs": 3.0, "range": 6.0, "tick": 0.5, "color": "#c0303a", "tick_fx": {"damage": 12, "heal_self": 10},
                                     "snap": {"slow": {"pct": 0.4, "secs": 1.5}}}}})
# ------------------------------------------------------------------ ext a
put("isabeau", "Q", "回响沙弹", "射出一团流沙弹，命中或到达终点后在2米范围爆开：造成60点伤害并减速30%持续1.2秒。1.2秒后时间回响，沙弹从原处沿同一路线再射一次（伤害为60%）。",
    {"cd": 6, "action": "projectile", "at": "dir", "range": 9, "width": 1.1, "proj": {"speed": 24, "explode": 2.0, "explode_end": 2.0},
     "fx": {"damage": 60, "slow": {"pct": 0.3, "secs": 1.2}}, "echo": {"delay": 1.2, "mult": 0.6}, "ai": "damage"})
put("mirel", "E", "灯油引燃", "把灯油浇在8米内一名友方英雄身上：米蕾尔损失6%当前生命，使其获得90点护盾并恢复8点理智；3秒后护盾剩余的部分被点燃，按剩余量的80%对其周围3米的敌人造成伤害并减速30%持续1.5秒。",
    {"cd": 12, "action": "burst", "at": "ally", "range": 8, "radius": 0.6,
     "ally_fx": {"shield": 90, "sanity": 8, "shield_burst": {"secs": 3.0, "radius": 3.0, "ratio": 0.8, "fx": {"slow": {"pct": 0.3, "secs": 1.5}}}},
     "self_fx": {"hp_cost": 0.06}, "ai": "shield"})
# ------------------------------------------------------------------ ext b
put("lucan", "Q", "破甲魔弹", "射出一发魔弹，命中造成50点+目标4%最大生命的伤害并标记4秒（受到伤害+10%）；弹头随即炸裂，对周围2.2米的其他敌人造成30点伤害并削减6点护甲持续4秒。",
    {"cd": 6, "action": "projectile", "at": "dir", "range": 9, "width": 0.8,
     "proj": {"speed": 28, "explode": 2.2, "explode_fx": {"damage": 30, "shred": {"flat": 6, "secs": 4.0}}},
     "fx": {"damage": 50, "hp_ratio": 0.04, "mark": {"secs": 4.0, "bonus": 0.1}}})
put("maelis", "Q", "镜丝追魂", "向9米内的目标射出一缕会自动追踪的镜丝，命中造成60点伤害并沉默0.8秒。",
    {"cd": 6, "action": "projectile", "at": "target", "range": 9, "width": 1.0, "proj": {"speed": 22, "homing": True},
     "fx": {"damage": 60, "silence": 0.8}, "ai": "damage"})
put("maelis", "W", "镜中替身", "在6米内放出一面镜像替身，持续5秒（生命220）：替身现身时嘲讽周围3.5米的敌人1.2秒；玛莉丝自身隐身1.5秒。",
    {"cd": 13, "action": "summon", "at": "point", "range": 6, "self_fx": {"stealth": 1.5},
     "summon": {"count": 1, "hp": 220, "atk": 10, "range": 1.8, "atk_cd": 1.0, "speed": 5.0, "secs": 5.0, "style": "wisp", "ai": "melee",
                "armor": 0, "size": 1.0, "name": "镜像替身", "taunt": {"radius": 3.5, "secs": 1.2}}, "ai": "summon"})
put("maelis", "E", "镜中门", "在7米内立起一面镜子：周围2.2米的敌人受到45点伤害、减速35%持续1.5秒并现形。4秒内再次施放，玛莉丝穿过镜面瞬移到镜子处并加速25%持续1.5秒，落点2米内的敌人减速30%持续1秒（本英雄唯一位移）。",
    {"cd": 11, "action": "burst", "at": "point", "range": 7, "radius": 2.2, "fx": {"damage": 45, "slow": {"pct": 0.35, "secs": 1.5}, "reveal": True},
     "recast": {"window": 4.0, "skill": {"cd": 11, "action": "blink", "at": "point", "to": "mark", "range": 7, "radius": 2.0,
                                         "fx": {"slow": {"pct": 0.3, "secs": 1.0}}, "self_fx": {"haste": {"pct": 0.25, "secs": 1.5}}, "ai_escape": True}},
     "ai": "escape"})
put("maelis", "R", "万镜回廊", "消耗15点理智，在目标区域展开5.5米的万镜回廊，持续5秒：区域内的友方英雄把受到伤害的35%反射给攻击者（真实伤害）；敌人每0.5秒受到18点伤害、减速30%并现形。",
    {"cd": 55, "action": "zone", "at": "point", "range": 8, "sanity_cost": 15,
     "zone": {"radius": 5.5, "duration": 5.0, "tick": 0.5, "fx": {"damage": 18, "slow": {"pct": 0.3, "secs": 0.7}, "reveal": True},
              "ally_fx": {"reflect": {"pct": 0.35, "secs": 0.7}}, "pfx_every": 2.0}, "ai": "zone"})
put("brannoch", "Q", "破城锚击", "抡起巨锚横扫身前120度、3.8米的扇形，造成55点+35%攻击力的伤害并减速30%持续1.5秒；对防御塔等建筑的伤害×1.8。",
    {"cd": 6, "action": "burst", "at": "self", "radius": 3.8, "cone": 120,
     "fx": {"damage": 55, "atk_ratio": 0.35, "vs_structure": 1.8, "slow": {"pct": 0.3, "secs": 1.5}}, "ai": "damage"})
put("brannoch", "E", "潮涌号令", "吹响沉船号角：7米内的友方英雄与友方小兵获得60点护盾、加速30%并造成的伤害提高20%，持续5秒；周围7米的敌人减速30%持续1.5秒。适合带兵推进。",
    {"cd": 12, "action": "burst", "at": "self", "radius": 7, "ally_minions": True, "fx": {"slow": {"pct": 0.3, "secs": 1.5}},
     "ally_fx": {"shield": 60, "haste": {"pct": 0.3, "secs": 5.0}, "dmg": {"mult": 1.2, "secs": 5.0}}, "ai": "buff"})
put("brannoch", "R", "溺亡契约", "消耗12点理智并献祭15%当前生命，掀起滔天巨浪：4.5米内的敌人受到90点+60%攻击力的伤害、被击退3米并眩晕0.7秒；自己获得220点护盾与25%吸血，持续6秒。4秒后护盾剩余的部分化作回涌的潮水炸开，按剩余量的60%对周围4.5米的敌人造成伤害。",
    {"cd": 50, "action": "burst", "at": "self", "radius": 4.5, "sanity_cost": 12, "fx": {"damage": 90, "atk_ratio": 0.6, "knock": 3.0, "stun": 0.7},
     "self_fx": {"hp_cost": 0.15, "shield": 220, "lifesteal": {"pct": 0.25, "secs": 6.0}, "shield_burst": {"secs": 4.0, "radius": 4.5, "ratio": 0.6}}, "ai": "damage"})
put("hollis", "Q", "嗅尸寻宝", "嗅出腐尸与财宝的气味：6秒内对野怪、首领与防御塔等建筑造成的伤害提高35%，加速20%持续3秒，并强化接下来2次普攻：额外造成30点伤害（对野怪×1.5），并使目标受到的治疗降低40%持续3秒。",
    {"cd": 9, "action": "buff",
     "self_fx": {"objective": {"pct": 0.35, "secs": 6.0}, "haste": {"pct": 0.2, "secs": 3.0},
                 "next_attack": {"n": 2, "fx": {"damage": 30, "vs_monster": 1.5, "wound": {"pct": 0.4, "secs": 3.0}}}}, "ai": "buff"})
put("hollis", "W", "腐臭随身", "身上的尸臭化作3.2米的光环跟随自己5秒：每0.5秒对范围内的敌人造成10点伤害（对野怪×2），并使其受到的治疗降低50%。",
    {"cd": 12, "action": "zone", "at": "self",
     "zone": {"radius": 3.2, "duration": 5.0, "tick": 0.5, "follow": True, "fx": {"damage": 10, "vs_monster": 2.0, "wound": {"pct": 0.5, "secs": 0.8}},
              "pfx_every": 2.0}, "ai": "zone"})
put("hollis", "R", "盗命", "消耗15点理智，盗走6米内一名目标的生机：造成120点+80%攻击力的伤害，夺走其护盾（最多250点）与增益状态（加速、减伤、攻速、吸血、反射等）归自己所有，并使其受到的治疗降低60%持续5秒；随后自身加速30%持续2秒。",
    {"cd": 50, "action": "burst", "at": "target", "range": 6, "radius": 1.2, "sanity_cost": 15,
     "fx": {"damage": 120, "atk_ratio": 0.8, "steal": True, "wound": {"pct": 0.6, "secs": 5.0}}, "self_fx": {"haste": {"pct": 0.3, "secs": 2.0}}, "ai": "damage"})
# ------------------------------------------------------------------ ext c
put("sevrin", "Q", "裂隙切割", "向前方7米、50度的扇形撕开空间裂缝：造成60点伤害，并使命中的敌人4秒内受到的伤害提高15%（对所有来源生效，真实伤害除外）。",
    {"cd": 6, "action": "burst", "at": "self", "radius": 7.0, "cone": 50, "fx": {"damage": 60, "vulnerable": {"pct": 0.15, "secs": 4.0}}, "vfx": "slash", "ai": "damage"})
put("sevrin", "W", "裂隙换位", "与7米内的一名英雄（敌我皆可）通过裂隙互换位置（本英雄唯一位移）：可以把敌人拽进己方阵中，也可以把陷入包围的队友换出来；之后自身加速20%持续1.5秒。",
    {"cd": 12, "action": "blink", "at": "any", "to": "swap", "range": 7, "self_fx": {"haste": {"pct": 0.2, "secs": 1.5}}, "ai": "engage"})
put("sevrin", "R", "裂隙放逐", "消耗15点理智，把6米内的一名敌方英雄放逐进裂隙1.5秒（期间其无法行动，也无法被选取），归来时受到90点+130%攻击力的伤害，生命低于40%时伤害×1.6。",
    {"cd": 50, "action": "burst", "at": "target", "range": 6, "radius": 0.8, "sanity_cost": 15,
     "fx": {"banish": {"secs": 1.5, "fx": {"damage": 90, "atk_ratio": 1.3, "execute": {"below": 0.4, "mult": 1.6}}}}, "ai": "damage"})
put("morwen", "Q", "缝魂针", "向前方24度扇形射出3枚贯穿的缝魂针，每枚对路线上的敌人造成30点伤害并标记5秒（受其伤害提高15%）；被缝住的敌方英雄4秒内彼此相连：其中一人受到伤害时，其余被缝者各承受其中30%（真实伤害）。",
    {"cd": 6, "action": "projectile", "at": "dir", "range": 10, "width": 0.9, "proj": {"speed": 30, "pierce": True, "count": 3, "spread": 24},
     "fx": {"damage": 30, "mark": {"secs": 5.0, "bonus": 0.15}, "soul_link": {"secs": 4.0, "pct": 0.3}}, "ai": "damage"})
put("morwen", "W", "千丝罗网", "向前方8米甩出一张2.4米宽的影线罗网，直线上的敌人受到45点伤害（被标记的目标×1.5）并定身1秒。",
    {"cd": 12, "action": "line", "at": "dir", "range": 8, "width": 2.4, "fx": {"damage": 45, "vs_marked": 1.5, "root": 1.0}, "ai": "damage"})
put("tamsin", "Q", "勾魂锁链", "甩出锁链锁住前方第一个敌人，造成45点魔法伤害；若是英雄则与其相连3秒：目标跑出6.5米时锁链猛然收紧，将其拽回4米、造成30点伤害并眩晕1秒；3秒内未能挣脱则被定身0.8秒。",
    {"cd": 9, "action": "projectile", "at": "dir", "range": 9, "width": 1.2, "proj": {"speed": 28},
     "fx": {"damage": 45, "tether": {"secs": 3.0, "range": 6.5, "color": "#9aa0b4", "snap": {"pull": 4.0, "stun": 1.0, "damage": 30},
                                     "end": {"root": 0.8}}}, "ai": "engage"})
put("tamsin", "W", "铁笼禁闭", "在指定位置落下3米的铁笼，持续2.5秒：落笼时笼内的敌人无法走出铁笼，并每0.5秒受到12点魔法伤害、减速25%。",
    {"cd": 13, "action": "zone", "at": "point", "range": 6,
     "zone": {"radius": 3.0, "duration": 2.5, "tick": 0.5, "barrier": "in", "fx": {"damage": 12, "slow": {"pct": 0.25, "secs": 0.7}}, "pfx_every": 1.0},
     "ai": "zone"})

RENAME_ONLY = {("brannoch", "W"): ("溺契·沉浮", None)}


def main():
    files = ["hero_roster.json", "hero_roster_ext_a.json", "hero_roster_ext_b.json", "hero_roster_ext_c.json"]
    done = set()
    for fn in files:
        path = os.path.join(ROOT, "assets/data", fn)
        with open(path, encoding="utf-8") as fh:
            raw = fh.read()
        data = json.loads(raw)
        for h in data:
            hid = h["id"]
            for k, v in HERO.get(hid, {}).items():
                h[k] = v
            for i, s in enumerate(h["skills"]):
                key = "QWER"[i]
                if (hid, key) in RENAME_ONLY:
                    s["name"] = RENAME_ONLY[(hid, key)][0]
                    s["desc"] = s["desc"].replace("沉锚形态", "沉契形态").replace("浮潮形态", "浮契形态")
                if (hid, key) not in SK:
                    continue
                spec = SK[(hid, key)]
                new = {k: s[k] for k in ["key"]}
                new["name"] = spec["name"]
                new["desc"] = spec["desc"]
                for k, v in spec["mech"].items():
                    new[k] = v
                for k in VISUAL:
                    if k in s and k != "key" and k not in spec["mech"]:
                        new[k] = s[k]
                h["skills"][i] = new
                done.add((hid, key))
        out = json.dumps(data, ensure_ascii=False, indent=1)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(out + ("\n" if raw.endswith("\n") else ""))
    missing = set(SK) - done
    print("applied", len(done), "skills; missing", sorted(missing))


if __name__ == "__main__":
    main()
