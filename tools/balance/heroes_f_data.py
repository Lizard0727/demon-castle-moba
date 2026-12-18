#!/usr/bin/env python3
"""Batch F heroes (docs/heroes_ext_f.md): 深渊引路人·达贡 (dagon) and 无面蜕壳者·奈亚 (nyar).

Writes assets/data/hero_roster_ext_f.json and assets/data/unit_models_ext_f.json. Numbers live here so balance passes
re-run this script instead of hand-editing JSON. Engine rules for the custom keys are in src/gameplay/skill_ext_f.gd.
Run from the repo root:  python3 tools/balance/heroes_f_data.py
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

DAGON = {
    "id": "dagon",
    "name": "深渊引路人·达贡",
    "cls": "深潜者祭司 / 潮汐引路人",
    "role": "辅助/坦克",
    "lane": "support",
    "color": [0.16, 0.52, 0.56],
    "hp": 1000, "speed": 5.3, "atk": 44, "range": 2.4, "atk_cd": 1.1, "armor": 17, "mr": 16,
    "dmg_type": "magic",
    "skill_order": ["W", "Q", "E"],
    "lore": "达贡原是沿海渔村的守灯人。一场没有尽头的大潮把整座村子拖进了海底，他在水下睁开眼，发现自己还能呼吸。"
            "深潜者给了他一副鳞甲和一个职责：替被选中的人引路。他把深渊印记烙在同伴身上，用触手替他们挡下刀剑，"
            "用潮水把敌人拖回他们身边。人们说被他引路的人不会死在今天——只是要把今天欠下的，全部还给大海。",
    "quotes": ["跟紧我，潮水会替你开路。", "今天还不是你沉下去的日子。", "拉莱耶在下面看着。", "欠大海的，迟早要还。"],
    "tags": ["辅助", "坦克", "印记", "牵引", "保命"],
    "difficulty": 3,
    "ai_build": {"hp": 1.0, "armor": 0.8, "mr": 0.6, "cdr": 0.6, "sanity_regen": 0.3, "skill_dmg": 0.3},
    "core_items": ["lantern_aegis", "soulbind_chain", "stone_heart", "bulwark_of_deep", "witchbane"],
    "passive": {
        "name": "深潜者之契",
        "type": "meter",
        "meter": {"id": "tide", "label": "潮汐", "max": 100, "color": "#3ac0c8"},
        "hud": {"kind": "meter", "max": 100, "color": "#3ac0c8", "label": "潮汐"},
        "active": {"kind": "mark", "ooc": 3.0, "cd": 4.0, "range": 12.0, "verb": "印记"},
        "mark": {"range": 7.0, "rate_hero": 0.12, "rate_other": 0.04, "cap_hit": 9.0},
        "slam": {"radius": 2.8, "fx": {"damage": 40, "hp_ratio": 0.0, "slow": {"pct": 0.3, "secs": 1.5}},
                 "self_hp": 0.05, "heal": 28, "heal_hp": 0.03},
        "desc": "达贡没有理智消耗。随时给一名友方英雄挂上深渊印记（脱战3秒后可按T换人，对准想标记的队友；没有印记时自动标记最近的队友）。"
                "印记队友在达贡7米内造成或承受伤害时积攒潮汐值（英雄之间的伤害积攒更快）。潮汐满100后，达贡下一次普攻召唤深海触手拍击目标周围2.8米："
                "造成40点+达贡5%最大生命值的魔法伤害并减速30%持续1.5秒，同时达贡与印记队友各回复28点+3%最大生命值。",
    },
    "skills": [
        {"key": "Q", "name": "浊浪·溺水之拥", "cd": 8, "action": "projectile", "at": "dir", "range": 9.0, "width": 1.4,
         "proj": {"speed": 17}, "fx": {"damage": 75, "choke": {"secs": 1.5, "slow": 0.45, "stun": 1.0}},
         "desc": "向指定方向推出一道暗流，命中第一个敌人造成75点魔法伤害并使其窒息1.5秒：移速降低45%、无法回复生命。"
                 "窒息期间目标若使用位移技能或闪现，气泡破裂，眩晕1秒。",
         "ai": "damage", "sfx": "hit_wet", "vfx": "trail", "vfx_color": "#2a8a96", "pfx_hit": "hit_spark", "icon": "Q"},
        {"key": "W", "name": "潮汐回响·骨肉相连", "cd": 14, "action": "burst", "at": "ally", "range": 9.0, "radius": 0.6,
         "to_mark": "ally",
         "ally_fx": {"guard": {"pct": 0.35, "secs": 4.0}, "atk_speed": {"pct": 0.45, "secs": 4.0}, "frenzy": {"secs": 4.0, "scale": 1.2}},
         "desc": "向9米内的印记队友射出精神连结光束，持续4秒：队友受到的伤害有35%转由达贡承受；"
                 "队友进入深海狂热——体型变大、长出暗影触手，攻击速度提高45%并获得霸体（免疫控制）。",
         "ai": "buff", "sfx": "cast_abyss", "vfx": "aura", "vfx_color": "#36b0b8", "pfx": "soul_rise", "pfx_mode": "center",
         "pfx_scale": 0.8, "icon": "W"},
        {"key": "E", "name": "深海呼唤·涡流聚拢", "cd": 13, "action": "zone", "at": "point", "range": 8.0, "radius": 3.2,
         "zone": {"radius": 3.2, "duration": 3.0, "tick": 0.5, "fx": {"damage": 10, "slow": {"pct": 0.2, "secs": 0.6}},
                  "gravity": {"pull": 3.2},
                  "eject": {"dist": 4.0, "seek": 12.0, "fx": {"damage": 60, "knock": 0.0}}},
         "desc": "在8米内指定区域掀起持续3秒的漩涡（半径3.2米），持续把敌人拉向中心，每0.5秒造成10点魔法伤害并减速20%。"
                 "漩涡结束时向内塌陷，对范围内敌人造成60点魔法伤害，并把他们朝最近的一名友方射手/法师（12米内没有则朝达贡自己）的方向喷出4米。",
         "ai": "zone", "sfx": "cast_abyss", "vfx": "vortex", "vfx_color": "#1e7080", "icon": "E"},
        {"key": "R", "name": "拉莱耶的恩赐·拒绝死亡", "cd": 60, "action": "burst", "at": "ally", "range": 9.0, "radius": 0.3,
         "to_mark": "or_self",
         "ally_fx": {"rlyeh": {"secs": 4.0, "dmg": 0.25, "max_stacks": 3, "heal": 0.4, "gap": 0.6}},
         "desc": "锁定9米内带印记的队友（或达贡自己）4秒：期间其生命值不会低于1。每承受一次本该致死的伤害，其Q/W/E冷却立刻重置，伤害提高25%（最多叠3层）。"
                 "4秒结束后一次性结算期间透支的伤害（真实伤害）；若期间完成击杀或助攻，透支全部抵消，并回复40%最大生命值。",
         "ai": "buff", "sfx": "shield", "vfx": "pillar", "vfx_color": "#2ad0c0", "pfx": "shield_block", "pfx_mode": "center",
         "pfx_scale": 1.0, "icon": "R"},
    ],
}

NYAR = {
    "id": "nyar",
    "name": "无面蜕壳者·奈亚",
    "cls": "千面之神的蜕壳 / 不定形血肉",
    "role": "战士/刺客",
    "lane": "top",
    "color": [0.42, 0.18, 0.5],
    "hp": 920, "speed": 5.7, "atk": 51, "range": 2.3, "atk_cd": 0.95, "armor": 13, "mr": 14,
    "dmg_type": "phys",
    "skill_order": ["Q", "E", "W"],
    "lore": "没有人见过奈亚的脸——它也许根本没有脸。它是千面之神褪下的一层壳，被遗弃在人间后学会了自己长出血肉。"
            "它的身体从不固定：受伤时流下的黏液会自己爬向敌人，被打碎的空壳还会继续挥拳。它吞下的每一个强者都会成为它的一部分，"
            "所以它越战越庞大。等到它彻底聚变成万象母体，旁人才明白，它一直在等的就是被逼到绝路的那一刻。",
    "quotes": ["你打中的，只是我脱下来的那一层。", "再多给我一点血肉。", "形状？我早就不需要了。", "吞下去，就是我的了。"],
    "tags": ["战士", "刺客", "回复", "假身", "成长"],
    "difficulty": 3,
    "ai_build": {"hp": 1.0, "atk": 0.8, "armor": 0.5, "lifesteal": 0.4, "cdr": 0.4, "mr": 0.3},
    "core_items": ["anchor_flail", "titan_bone", "bloodtide_axe", "stone_heart", "chainbreak_charm"],
    "passive": {
        "name": "不定形血肉",
        "type": "meter",
        "meter": {"id": "stability", "label": "稳定度", "max": 100, "on_attack": 5, "color": "#9a4ad0"},
        "hud": {"kind": "meter", "max": 100, "color": "#9a4ad0", "label": "稳定度"},
        "stability": {"start": 100, "regen": 3.0},
        "slime": {"step": 0.1, "icd": 0.35, "seek": 8.0, "speed": 9.0, "width": 1.2,
                  "fx": {"damage": 20, "atk_ratio": 0.12, "slow": {"pct": 0.25, "secs": 1.2}},
                  "puddle": {"secs": 5.0, "radius": 1.2, "heal_missing": 0.06, "heal": 12}},
        "desc": "奈亚没有理智消耗，改用稳定度（0~100，开局满值，每秒回复3点，普攻+5）施放技能。"
                "奈亚每损失10%最大生命值，身上就掉落一团暗影黏液，自动爬向8米内最近的敌人并自爆：造成20点+12%攻击力的物理伤害并减速25%，"
                "原地留下持续5秒的暗影痕迹；奈亚走过痕迹会吸收它，立刻回复12点+6%已损生命值。附近没有敌人时黏液直接落在脚下变成痕迹。",
    },
    "skills": [
        {"key": "Q", "name": "千手鞭笞", "cd": 7, "action": "burst", "at": "dir", "radius": 4.0, "cone": 150, "meter_cost": 20,
         "fx": {"damage": 55, "atk_ratio": 0.5, "slow": {"pct": 0.3, "secs": 2.0}},
         "recast": {"window": 3.0, "skill": {"key": "Q", "name": "千手鞭笞·穿刺", "cd": 7, "action": "line", "at": "dir", "range": 9.0,
                    "width": 1.3, "fx": {"damage": 60, "atk_ratio": 0.6, "if_slowed": {"pull": 3.0}},
                    "desc": "化出一根超长触手直线穿刺9米，造成60点+60%攻击力的物理伤害；命中正被减速的敌人时把其拉向自己3米。",
                    "sfx": "hit_heavy", "vfx": "beam", "vfx_color": "#7a2aa0", "pfx_hit": "hit_blunt"}},
         "desc": "消耗20稳定度。一段：触手向前方150度横扫4米，造成55点+50%攻击力的物理伤害并减速30%持续2秒。"
                 "3秒内再次施放：触手直线穿刺9米，造成60点+60%攻击力的物理伤害；命中正被减速的敌人时把其拉向自己3米。",
         "ai": "damage", "sfx": "swing", "vfx": "slash", "vfx_color": "#8a3ab0", "pfx_hit": "hit_blunt", "icon": "Q"},
        {"key": "W", "name": "蜕壳·虚假肉躯", "cd": 13, "action": "buff", "at": "self", "meter_cost": 25,
         "self_fx": {"hp_cost": 0.2, "stealth": 0.8, "haste": {"pct": 0.6, "secs": 1.3},
                     "husk": {"secs": 3.0, "hp": 120, "shift": 2.6, "slimes": 3, "reset": "Q", "taunt": {"radius": 3.5, "secs": 0.8}}},
         "desc": "消耗25稳定度。剥落20%当前生命值，原地留下一具会原地挥拳的空壳假身（存在3秒，现身时嘲讽周围3.5米的敌人0.8秒）；"
                 "本体隐匿0.8秒、移速提高60%，出现在假身侧后方。假身一旦受到攻击就立刻爆炸，生成3团暗影黏液扑向敌人，并重置千手鞭笞的冷却。",
         "ai": "buff", "sfx": "cast_dark", "vfx": "veil", "vfx_color": "#5a2a80", "pfx": "poof", "pfx_mode": "origin",
         "pfx_scale": 0.9, "icon": "W"},
        {"key": "E", "name": "血肉狂宴·巨颚吞噬", "cd": 11, "action": "burst", "at": "target", "target_kind": "hero",
         "range": 4.5, "radius": 0.6, "meter_cost": 30,
         "fx": {"damage": 50, "atk_ratio": 0.45, "true": True, "suppress": 1.0,
                "devour": {"below": 0.25, "hp": 15, "max": 12}},
         "desc": "消耗30稳定度。张开巨颚咬住4.5米内一名敌方英雄，造成50点+45%攻击力的真实伤害并压制1秒。"
                 "若咬死目标或咬合后目标生命低于25%，奈亚永久增加15点最大生命值（最多12层），并立刻回满稳定度。",
         "ai": "damage", "sfx": "hit_heavy", "vfx": "slash", "vfx_color": "#a0205a", "pfx_hit": "hit_blunt", "icon": "E"},
        {"key": "R", "name": "混沌聚变·万象母体", "cd": 60, "action": "buff", "at": "self",
         "self_fx": {"shoggoth": {"secs": 7.0, "shield": 120, "shield_hp": 0.2, "speed": 0.85, "scale": 1.45,
                                  "cleave": {"radius": 3.0, "ratio": 0.7},
                                  "spray": {"count": 3, "icd": 0.3},
                                  "blast": {"radius": 4.5, "damage": 100, "ratio": 0.25, "cap": 350}}},
         "desc": "聚变成巨兽7秒：获得120点+20%最大生命值的护盾和霸体（免疫控制），移速降低15%；普攻变为全方向重击，对周围3米其他敌人造成70%攻击力的伤害。"
                 "巨兽形态不再掉落单团黏液，改为每受到一次攻击向四周喷射3枚黏液飞弹。结束时按变身期间承受的总伤害炸开：对周围4.5米敌人造成100点+承受伤害25%的魔法伤害（最多350）。",
         "ai": "buff", "sfx": "cast_abyss", "vfx": "aura", "vfx_color": "#6a1a90", "pfx": "explosion_big", "pfx_mode": "origin",
         "pfx_scale": 1.0, "icon": "R"},
    ],
}

MODELS = {
    "dagon": {"h": 1.9, "humanoid": {"b": 1.05, "skin": "#4a8a8a", "cloth": "#1e4a56", "accent": "#3ac0c8", "eye": "#c0fff0"},
              "parts": [], "sprite": "res://assets/art/sprite_dagon.png", "height": 2.3, "bar_width": 1.8,
              "anim": {"archetype": "humanoid_heavy", "pulse": 0.2}, "light": {"c": "#3ac0c8", "energy": 0.5, "range": 4.5, "y": 1.3}},
    "nyar": {"h": 1.85, "humanoid": {"b": 1.0, "skin": "#2a1a34", "cloth": "#4a1a60", "accent": "#9a4ad0", "eye": "#ff60c0"},
             "parts": [], "sprite": "res://assets/art/sprite_nyar.png", "height": 2.2, "bar_width": 1.7,
             "anim": {"archetype": "brute", "pulse": 0.3}, "light": {"c": "#9a4ad0", "energy": 0.5, "range": 4.5, "y": 1.2}},
    "summon_nyar_husk": {"sprite": "res://assets/art/sprite_nyar_husk.png", "height": 2.1, "bar_width": 1.2,
                         "anim": {"archetype": "brute", "pulse": 0.1}},
}


def main():
    for d in (DAGON, NYAR):
        for s in d["skills"]:
            s.setdefault("icon", s["key"])
    with open(os.path.join(ROOT, "assets/data/hero_roster_ext_f.json"), "w", encoding="utf-8") as f:
        json.dump([DAGON, NYAR], f, ensure_ascii=False, indent=1)
        f.write("\n")
    with open(os.path.join(ROOT, "assets/data/unit_models_ext_f.json"), "w", encoding="utf-8") as f:
        json.dump(MODELS, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("wrote hero_roster_ext_f.json and unit_models_ext_f.json")


if __name__ == "__main__":
    main()
