#!/usr/bin/env python3
"""Upserts the crossover heroes 司空曜 (sikong_yao) and 墨渊 (moyuan) into assets/data/hero_roster_ext_e.json and their models
into unit_models_ext_e.json (docs/heroes_ext_e.md). The ext_e files are shared with another hero (烬, jin): this script only
replaces / appends its own ids and keeps every other entry as it is. Idempotent; rerun after editing the numbers below.
Distances: 1 码 (spec) ~ 0.0105 m here, so 600-700 码 = 6.5 m, 750 码 = 7.5-8 m (docs/heroes_ext_e.md)."""
import json, os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
D = os.path.join(ROOT, "assets", "data")

SIKONG = {
    "id": "sikong_yao", "name": "司空曜·星瞳", "cls": "观星阁少主", "role": "法师/刺客", "lane": "mid",
    "color": [0.42, 0.78, 1.0], "hp": 640, "speed": 5.8, "atk": 47, "range": 6.5, "atk_cd": 1.05, "armor": 9, "mr": 13,
    "dmg_type": "magic", "skill_order": ["Q", "W", "E"], "crossover": "太古异闻录",
    "lore": "观星阁的继承人司空曜生来便有一双“天衍星瞳”，能看见万物运行的星轨。为了不被漫天星辰的低语逼疯，他终日以玄色星纱覆眼，"
            "只在镇压“太古裂隙”时才会扯下。阁中长老说他天赋绝伦却玩世不恭——他嗜甜如命，袖中永远藏着一包桂花糖。"
            "裂隙那头的东西想要他的眼睛；他笑着说，那得先排队。",
    "quotes": ["星轨已定，你逃不掉的。", "苍为引，赫为斥——合则虚无。", "别碰我，你的箭停在半空中了哦。", "领域展开——万象归寂。", "……再来一块桂花糖就好了。"],
    "tags": ["法师", "刺客", "连招", "控制"], "difficulty": 3,
    "ai_build": {"skill_dmg": 1.0, "magic_pen": 0.6, "cdr": 0.5, "hp": 0.3, "speed": 0.2},
    "core_items": ["abyssal_orb", "starfall_staff", "void_gaze", "stasis_hourglass", "unweaving_staff"],
    "passive": {
        "name": "天衍星瞳", "type": "starsight", "cost_mult": 0.4,
        "barrier": {"ooc": 4.0, "blocks": 4, "stall": 0.5},
        "hud": {"kind": "ext", "color": "#6fd8ff", "label": "星轨屏障"},
        "desc": "技能消耗极低（理智消耗降低60%）。脱离战斗4秒后获得1层「星轨屏障」：屏障存在时免疫远程飞行物的直接命中——技能飞弹、远程普攻与防御塔的射击在身前停滞0.5秒后消散（最多拦下4次）。近战普攻或任何范围/非飞弹技能命中会击破屏障；屏障破碎后需再次脱战4秒才会重新凝聚。"
    },
    "skills": [
        {"key": "Q", "name": "星引·苍", "cd": 8, "sanity_cost": 10, "action": "zone", "at": "point", "range": 8.0,
         "zone": {"radius": 3.2, "duration": 2.0, "tick": 0.5, "fx": {"damage": 18}, "gravity": {"pull": 5.5},
                  "collapse": {"fx": {"damage": 70, "slow": {"pct": 0.3, "secs": 1.0}}}, "color": "#5fd0ff", "pfx": "hole_lila", "pfx_every": 1.0, "pfx_scale": 0.9},
         "desc": "在8米内指定位置制造坍缩的青色星核，持续2秒：将3.2米内的敌人持续牵引向核心正中（越靠外拉力越强），每0.5秒造成18点法术伤害；结束时星核坍缩，再造成70点法术伤害并减速30%（1秒）。",
         "ai": "zone", "sfx": "cast_abyss", "vfx": "nova", "vfx_color": "#5fd0ff"},
        {"key": "W", "name": "星斥·赫", "cd": 9, "sanity_cost": 10, "action": "line", "at": "dir", "range": 7.5, "width": 2.6,
         "fx": {"damage": 105, "knock": 3.5, "wall_stun": {"stun": 1.0, "fx": {"damage": 45}, "color": "#ff4048"}},
         "desc": "向前释放7.5米的赤红斥力冲击波，对路径上的敌人造成105点法术伤害并击退3.5米；被击退的敌人若撞上地形墙体、防御塔或石碑，额外眩晕1秒并受到45点法术伤害。",
         "ai": "damage", "sfx": "cast_light", "vfx": "star_repulse", "vfx_color": "#ff3a44", "pfx_hit": "hit_spark"},
        {"key": "E", "name": "太极·虚式湮灭", "cd": 8, "sanity_cost": 14, "action": "line", "at": "dir", "range": 11.0, "width": 2.0,
         "unlock": {"after": ["Q", "W"], "within": 3.0, "lit": 3.0},
         "fx": {"damage": 135, "mix": {"pen": 0.35, "true_ratio": 0.3}},
         "desc": "融合技：3秒内先后释放过星引·苍与星斥·赫后解锁，仅亮起3秒。青赤两颗星核对撞，向前轰出11米的紫金色光炮，对路径上所有敌人造成135点混合伤害——其中30%为真实伤害，其余为无视35%法术防御的法术伤害。",
         "ai": "damage", "sfx": "beam", "vfx": "hollow_purple", "vfx_color": "#b070ff", "pfx_hit": "crit"},
        {"key": "R", "name": "领域·万象归寂", "cd": 55, "sanity_cost": 20, "action": "zone", "at": "self", "radius": 6.5,
         "zone": {"radius": 6.5, "duration": 3.0, "tick": 0.5, "fx": {"damage": 14}, "domain": {"lock": 1.5, "cd_mult": 0.5}, "bare": True, "color": "#8a6cff"},
         "desc": "扯下黑纱，以自身为中心展开持续3秒、半径6.5米的「星海法界」：法界内（及3秒内踏入）的敌方英雄陷入1.5秒「思维停滞」——无法移动、攻击或施放技能，只有净化可以解除；法界每0.5秒造成14点法术伤害。展开时星引·苍、星斥·赫、虚式湮灭的剩余冷却减半，法界持续期间释放它们的冷却也减半。",
         "ai": "damage", "sfx": "cast_abyss", "vfx": "dome", "vfx_color": "#8a6cff"},
    ],
}

MOYUAN = {
    "id": "moyuan", "name": "墨渊·影兽", "cls": "暗影异变 · 驭墨者", "role": "刺客/控制", "lane": "jungle",
    "color": [0.62, 0.62, 0.7], "hp": 670, "speed": 6.3, "atk": 60, "range": 2.2, "atk_cd": 0.85, "armor": 11, "mr": 11,
    "dmg_type": "phys", "skill_order": ["Q", "W", "E"], "crossover": "太古异闻录",
    "lore": "长安城地下，“暗影异变”家族世代与自己的影子签订契约。墨渊的影子是一池化不开的墨——他以墨为笔，唤出古卷里沉睡的太古影兽：踏岳的夔牛、"
            "衔碑的墨鸦，乃至无首而战的刑天。他冷静寡言，总是第一个走进敌阵，把刀光引到自己身上，让队友在墨色里全身而退。",
    "quotes": ["墨落成渊。", "……退后，交给我。", "夔牛，踏。", "石碑已立，无路可退。", "古卷开，刑天出。"],
    "tags": ["刺客", "控制", "召唤", "地形"], "difficulty": 3,
    "ai_build": {"atk": 1.0, "hp": 0.5, "armor_pen": 0.5, "cdr": 0.45, "armor": 0.3, "speed": 0.3},
    "core_items": ["shadow_fang", "undertow_dirk", "tomb_saw", "quicksilver_relic", "reaper_scythe"],
    "passive": {
        "name": "泼墨成渊", "type": "ink",
        "pool": {"radius": 2.2, "secs": 5.0, "haste": 0.25, "on_hit": {"damage": 36, "dmg_type": "magic"}},
        "souls": {"max": 3},
        "hud": {"kind": "ext", "color": "#c8c8d4", "label": "墨魂", "max": 3},
        "desc": "每次施放技能都会在脚下留下存在5秒、半径2.2米的「松烟墨池」。墨渊踏入自己的墨池时获得隐匿（半透明，3米外的敌方英雄、小兵和技能都选不中他，防御塔不受影响）、25%移速，且普攻附带36点法术伤害；受到敌方伤害后1.5秒内不能进入隐匿，进入隐匿时附近的敌人会听到一声墨水声。每让敌方英雄「撞壁眩晕」一次或参与击杀一名敌方英雄，积攒1层【墨魂】（上限3）；满3层时禁卷·万象墨海进化为「镇魂禁术·刑天降世」。"
    },
    "skills": [
        {"key": "Q", "name": "墨兽·夔牛踏岳", "cd": 9, "sanity_cost": 8, "action": "projectile", "at": "dir", "range": 7.5, "width": 2.4,
         "proj": {"speed": 15.0, "pierce": True, "shove": True, "ghost": True, "ghost_vfx": "kui_charge"},
         "fx": {"damage": 80, "atk_ratio": 0.8, "dmg_type": "phys", "wall_stun": {"stun": 1.25, "fx": {"damage": 60, "atk_ratio": 0.6, "dmg_type": "phys"}, "color": "#e8e8f0"}},
         "desc": "唤出水墨夔牛向前猛冲7.5米，对路径上的敌人造成80点+80%攻击力的物理伤害，并把他们推挤在牛角前一路前行；被推挤的敌人撞到自然墙体、防御塔、墨山碑或墨海边缘的岩壁时，眩晕1.25秒并额外受到60点+60%攻击力的物理伤害。",
         "ai": "damage", "sfx": "hit_heavy", "vfx": "ink_veil", "vfx_color": "#2a2a32", "pfx_hit": "hit_blunt"},
        {"key": "W", "name": "墨阵·移山填海", "cd": 11, "sanity_cost": 8, "action": "summon", "at": "point", "range": 7.0,
         "summon": {"count": 1, "hp": 1, "atk": 0, "range": 0.1, "atk_cd": 1.0, "speed": 0, "secs": 3.5, "style": "stele", "ai": "none", "name": "墨山碑", "wall": {"radius": 1.0}},
         "recast": {"window": 3.5, "skill": {"action": "burst", "at": "point", "center": "anchor", "range": 30.0, "radius": 3.2,
                    "fx": {"damage": 75, "atk_ratio": 0.7, "dmg_type": "phys", "slow": {"pct": 0.4, "secs": 1.5}},
                    "self_fx": {"shatter": True}, "vfx": "crows", "vfx_color": "#e8e8ee", "sfx": "hit_heavy", "pfx_hit": "hit_spark"}},
         "desc": "一段·立壁：在7米内指定位置竖起水墨山峰石碑，持续3.5秒，视为实体墙体阻挡所有单位通行（专供夔牛踏岳触发撞壁眩晕）。二段·墨鸦袭：3.5秒内再次施放，石碑崩碎化作群鸦向四周飞散，对3.2米内的敌人造成75点+70%攻击力的物理伤害并减速40%（1.5秒）。",
         "ai": "zone", "sfx": "cast_dark", "vfx": "ink_veil", "vfx_color": "#3a3a44"},
        {"key": "E", "name": "遁影·咫尺天涯", "cd": 12, "sanity_cost": 6, "action": "buff", "at": "self",
         "self_fx": {"dive": {"secs": 1.0, "haste": 0.6, "step": {"secs": 4.0, "range": 6.0, "fx": {"damage": 70, "atk_ratio": 0.7, "dmg_type": "phys"}}}},
         "desc": "沉入影子：1秒内不可选中并加速60%（高速穿梭）。4秒内的下一次普攻可在6米外发动——墨渊瞬移至目标身后再出手，额外造成70点+70%攻击力的物理伤害。",
         "ai": "engage", "sfx": "cast_dark", "vfx": "ink_veil", "vfx_color": "#1e1e26"},
        {"key": "R", "name": "禁卷·万象墨海", "cd": 60, "sanity_cost": 15, "action": "zone", "at": "self", "radius": 7.5,
         "zone": {"radius": 7.5, "duration": 6.0, "tick": 0.5, "fx": {"damage": 16, "slow": {"pct": 0.55, "secs": 0.6}}, "ink_sea": {"cd_mult": 0.5, "keys": ["Q", "W"]},
                  "bare": True, "color": "#2a2a34"},
         "evolve": {"souls": 3, "skill": {
             "name": "镇魂禁术·刑天降世", "cd": 60, "action": "summon", "at": "point", "range": 3.0,
             "summon": {"count": 1, "hp": 1300, "atk": 70, "range": 3.0, "atk_cd": 1.3, "speed": 6.2, "secs": 8.0, "style": "xingtian", "ai": "melee", "name": "刑天",
                        "size": 1.9, "armor": 45, "cc_immune": True, "share": 0.15, "threat": True,
                        "cleave": {"every": 2.0, "first": 0.8, "radius": 3.6, "fx": {"damage": 95, "atk_ratio": 0.6, "true": True, "airborne": 0.75}}},
             "self_fx": {"hp_cost": 0.15, "free_cast": 8.0},
             "desc": "满3层墨魂时，禁卷·万象墨海进化为此技能（独立冷却60秒）。消耗自身当前15%生命值献祭古卷，从墨海深处唤出持斧水墨战神【刑天】，存在8秒：免疫一切控制，自动追击威胁最大的敌方核心，每2秒挥舞巨斧劈砍3.6米范围（击飞0.75秒并造成95点+60%攻击力的真实伤害），并为墨渊分担15%所受伤害；期间墨渊所有技能无消耗。",
             "ai": "summon", "sfx": "cast_abyss", "vfx": "xingtian_rise", "vfx_color": "#d8d8e0"}},
         "desc": "展开古卷，将方圆7.5米染成沸腾墨海，持续6秒：海内敌人移速大幅降低（55%），每0.5秒受到16点物理伤害；墨渊身处墨海时夔牛踏岳与墨阵·移山填海的冷却缩短50%，且墨海边缘自动升起水墨岩壁——被推挤或击退撞上岩壁的敌人同样会撞壁眩晕。满3层墨魂时进化为「镇魂禁术·刑天降世」。",
         "ai": "zone", "sfx": "cast_abyss", "vfx": "ink_soul", "vfx_color": "#2a2a34"},
    ],
}

MODELS = {
    "sikong_yao": {"h": 1.8, "humanoid": {"b": 0.9, "skin": "#f0dcc8", "cloth": "#1a1c34", "accent": "#6fd8ff", "eye": "#c0f0ff"}, "parts": [],
                   "sprite": "res://assets/art/sprite_sikong_yao.png", "height": 2.1, "bar_width": 1.7,
                   "anim": {"archetype": "caster", "pulse": 0.3}, "light": {"c": "#6fd8ff", "energy": 0.5, "range": 4.5, "y": 1.2}},
    "moyuan": {"h": 1.8, "humanoid": {"b": 0.95, "skin": "#d8d0c8", "cloth": "#16161c", "accent": "#c8c8d4", "eye": "#e8e8f0"}, "parts": [],
               "sprite": "res://assets/art/sprite_moyuan.png", "height": 2.15, "bar_width": 1.7,
               "anim": {"archetype": "assassin", "pulse": 0.25}, "light": {"c": "#b0b0c0", "energy": 0.35, "range": 4.0, "y": 1.2}},
    "summon_stele": {"sprite": "res://assets/art/sprite_summon_stele.png", "height": 2.8, "bar_width": 0.01, "anim": {"archetype": "turret"}},
    "summon_xingtian": {"sprite": "res://assets/art/sprite_summon_xingtian.png", "height": 4.2, "bar_width": 2.2, "anim": {"archetype": "colossus"}},
}


def upsert_list(path, entries):
    data = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else []
    ids = [e["id"] for e in entries]
    out, done = [], set()
    for h in data:
        if h.get("id") in ids:
            if h["id"] not in done:
                out.append(next(e for e in entries if e["id"] == h["id"]))
                done.add(h["id"])
        else:
            out.append(h)
    for e in entries:
        if e["id"] not in done:
            out.append(e)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
        f.write("\n")


def upsert_dict(path, entries):
    data = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
    data.update(entries)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")


if __name__ == "__main__":
    upsert_list(os.path.join(D, "hero_roster_ext_e.json"), [SIKONG, MOYUAN])
    upsert_dict(os.path.join(D, "unit_models_ext_e.json"), MODELS)
    print("upserted sikong_yao, moyuan")
