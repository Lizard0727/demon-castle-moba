#!/usr/bin/env python3
"""Batch G heroes (docs/heroes_ext_g.md): the PROJECT: NEXUS crossover — 凯恩·沃克（AEGIS） (aegis), 伊森·雷克（RIFT） (rift),
薇拉·陈（ECHO） (echo). Design source: the user's 《PROJECT: NEXUS 角色设计与 Blender 制作说明书 V3.0》.

Writes assets/data/hero_roster_ext_g.json and assets/data/unit_models_ext_g.json. Numbers live here so balance passes
re-run this script instead of hand-editing JSON. Engine rules for the g_* keys are in src/gameplay/skill_ext_g.gd.
Run from the repo root:  python3 tools/balance/heroes_g_data.py
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BLUE, RED, VIOLET = "#38c8ff", "#ff3030", "#a050ff"

AEGIS = {
    "id": "aegis",
    "name": "凯恩·沃克（AEGIS）",
    "short_name": "凯恩（AEGIS）",
    "cls": "零界壁垒",
    "role": "坦克/辅助",
    "lane": "support",
    "crossover": "PROJECT: NEXUS",
    "uses_sanity": False,
    "color": [0.13, 0.55, 0.85],
    "hp": 1060, "speed": 3.9, "atk": 48, "range": 2.4, "atk_cd": 1.1, "armor": 19, "mr": 18,
    "dmg_type": "magic",
    "skill_order": ["Q", "E", "W"],
    "lore": "凯恩·沃克（Kane Walker）曾是 NEXUS 计划的战术指挥官，负责研究设施的防御系统和能源安全。零界事故那天，核心能源失控，"
            "设施的防御全部瘫痪。为了保护研究人员，他把量子能源导进自己的装甲和防御装置，从此和量子防御矩阵融为一体。"
            "事故把他和另外两人抛到了魔王城的海岸。他相信能源必须被限制和管理，维持系统稳定永远是第一位。",
    "quotes": ["Containment protocol. Initiated.", "站到我身后。", "你在把事情弄得更糟。", "到此为止。"],
    "tags": ["坦克", "辅助", "护盾", "控制", "联动"],
    "difficulty": 2,
    "ai_build": {"hp": 1.0, "armor": 0.8, "mr": 0.7, "cdr": 0.6, "skill_dmg": 0.2},
    "core_items": ["lantern_aegis", "soulbind_chain", "stone_heart", "bulwark_of_deep", "warden_plate"],
    "passive": {
        "name": "量子防御 QUANTUM GUARD",
        "type": "meter",
        "meter": {"id": "quantum", "label": "量子载荷", "max": 100, "color": BLUE},
        "hud": {"kind": "meter", "max": 100, "color": BLUE, "label": "量子载荷"},
        "quantum": {"per_pct": 2.0, "block": 8, "shield": 50, "shield_hp": 0.05, "decay": 0.1, "ooc": 3.0},
        "desc": "AEGIS 不用理智。受到敌方英雄伤害时累积量子载荷（每损失1%最大生命+2点），用盾牌挡下一个投射物+8点，"
                "战术拦截落地+30点。载荷满100点进入超频：立刻获得50点+5%最大生命值的护盾（脱战3秒后每秒衰减10%），"
                "下一次施放技能时消耗超频并强化该技能。",
    },
    "skills": [
        {"key": "Q", "name": "脉冲屏障 PULSE BARRIER", "cd": 10, "action": "buff", "at": "self", "radius": 2.0,
         "self_fx": {"g_brace": {"secs": 2.5, "slow": 0.2, "reduce": 0.4, "keep": 0.3, "keep_cap": 120, "arc": 120,
                                 "pulse": {"range": 5.0, "cone": 100, "ratio": 0.35, "cap": 260,
                                           "fx": {"damage": 60, "knock": 2.5, "stun": 0.75}}}},
         "desc": "举起量子盾牌2.5秒：移速降低20%，不会被击退或拉动，受到的伤害降低40%，正面飞来的敌方投射物会被挡下。"
                 "收盾时得到期间吸收量30%的护盾（最多120）。超频时改为向前方5米发射宽幅脉冲波：造成60点+吸收量35%"
                 "（最多再加260）的魔法伤害，击退并眩晕0.75秒。",
         "ai": "buff", "sfx": "shield", "vfx": "aura", "vfx_color": BLUE},
        {"key": "W", "name": "重力锁定 GRAVITY LOCK", "cd": 13, "action": "zone", "at": "point", "range": 8.0, "radius": 3.2,
         "zone": {"radius": 3.2, "duration": 3.0, "tick": 0.5, "bare": True, "fx": {"slow": {"pct": 0.4, "secs": 0.6}},
                  "g_grav": {"at": 1.5, "ground": 0.6, "oc_radius": 1.25, "fx": {"damage": 70, "stun": 0.5},
                             "oc_fx": {"g_defdown": {"pct": 0.2, "secs": 2.0}}}},
         "desc": "在8米内指定区域建立3秒的重力矩阵（半径3.2米）：范围内敌人移速降低40%，并受到重力干扰，不能使用位移技能和闪现。"
                 "1.5秒后矩阵向中心收缩，把范围内的敌人拉向中心，造成70点魔法伤害并眩晕0.5秒。"
                 "超频时范围扩大25%，收缩时让敌人的护甲和魔抗降低20%，持续2秒。",
         "ai": "zone", "sfx": "cast_dark", "vfx": "vortex", "vfx_color": BLUE},
        {"key": "E", "name": "战术拦截 INTERCEPT", "cd": 12, "action": "dash", "at": "point", "range": 7.0, "g_reach": 9.0,
         "dash": {"dist": 7.0, "speed": 26.0, "land": {"radius": 2.6, "vfx": "nova",
                                                       "fx": {"damage": 55, "slow": {"pct": 0.3, "secs": 1.5}}}},
         "g_intercept": {"ally_r": 2.2, "shield": 50, "shield_hp": 0.03, "radius": 2.6, "ally_radius": 4.0, "meter": 30},
         "desc": "启动背部推进器向指定方向重装冲锋（最远7米）；对准一名友方英雄时，改为冲到这名队友和最近敌人之间。"
                 "落地造成55点魔法伤害并减速30%持续1.5秒，自己和4米内的队友获得50点+3%AEGIS最大生命值的护盾，"
                 "并立刻获得30点量子载荷。超频时护盾提高60%。",
         "ai": "engage", "sfx": "dash", "vfx": "trail", "vfx_color": BLUE},
        {"key": "R", "name": "零界防线 ZERO FRONTIER", "cd": 60, "action": "zone", "at": "self", "radius": 5.0,
         "zone": {"radius": 5.0, "duration": 4.5, "tick": 0.5, "bare": True,
                  "fx": {"damage": 15, "true": True, "slow": {"pct": 0.3, "secs": 0.6}},
                  "ally_fx": {"reduce": {"pct": 0.25, "secs": 0.6}},
                  "g_dome": {"tenacity": 0.3}},
         "desc": "展开背后四个悬浮模块，建立半径5米、持续4.5秒的六角形量子穹顶：从外面飞进来的敌方投射物和远程普攻会被挡下；"
                 "穹顶内的队友受到的伤害降低25%，受到控制的时间缩短30%；进入穹顶的敌人被减速30%，每0.5秒受到15点真实伤害。"
                 "超频时展开瞬间把穹顶边缘附近的敌人向外推开。",
         "ai": "buff", "sfx": "shield", "vfx": "dome", "vfx_color": BLUE},
    ],
}

RIFT = {
    "id": "rift",
    "name": "伊森·雷克（RIFT）",
    "short_name": "伊森（RIFT）",
    "cls": "裂隙行者",
    "role": "刺客/战士",
    "lane": "jungle",
    "crossover": "PROJECT: NEXUS",
    "uses_sanity": False,
    "color": [0.85, 0.12, 0.1],
    "hp": 790, "speed": 4.2, "atk": 64, "range": 2.2, "atk_cd": 0.85, "armor": 15, "mr": 13,
    "dmg_type": "phys",
    "skill_order": ["Q", "E", "W"],
    "lore": "伊森·雷克（Ethan Rake）曾是 NEXUS 武装部门的高级测试员，专门测试高能武器和空间移动技术。他一直觉得传统武装把人限制得太死。"
            "零界事故时，他想阻止失控的裂变能源扩散，结果身体和裂变能源融合，能在短时间内撕开空间、留下裂痕。"
            "他不想毁掉 NEXUS，只想让人类真正掌握这股力量——哪怕要先在魔王城试一试。",
    "quotes": ["Still hiding behind that shield?", "那就别拦着我。", "空间只是一道门。", "跟上我的速度。"],
    "tags": ["刺客", "战士", "位移", "爆发", "联动"],
    "difficulty": 3,
    "ai_build": {"atk": 1.0, "armor_pen": 0.6, "cdr": 0.5, "hp": 0.3, "lifesteal": 0.3},
    "core_items": ["shadow_fang", "cursed_cutlass", "reaper_scythe", "undertow_dirk", "witchstep_boots"],
    "passive": {
        "name": "裂变协定 RIFT PROTOCOL",
        "type": "meter",
        "meter": {"id": "rifts", "label": "裂痕", "max": 3, "color": RED},
        "hud": {"kind": "meter", "max": 3, "color": RED, "label": "裂痕"},
        "rifts": {"max": 3, "secs": 5.0, "reach": 14.0,
                  "line": {"width": 0.6, "icd": 1.5, "reveal": 2.0, "fx": {"damage": 40, "atk_ratio": 0.3, "reveal": True},
                           "mark": {"secs": 3.0, "bonus": 0.15}}},
        "desc": "RIFT 不用理智。施放技能会在战场留下红色空间裂痕（最多3个，每个持续5秒，超过3个时最早的消失）。"
                "有2个以上裂痕时自动互相连线；敌人碰到连线受到40点+30%攻击力的物理伤害并暴露位置，同时被施加裂变易伤："
                "受到 RIFT 的伤害提高15%，持续3秒（同一条连线对同一个敌人1.5秒内只触发一次）。",
    },
    "skills": [
        {"key": "Q", "name": "裂空斩 RIFT SLASH", "cd": 7, "action": "projectile", "at": "dir", "range": 7.0, "width": 1.6,
         "dmg_type": "phys",
         "proj": {"speed": 22, "pierce": True, "ghost": True, "ghost_vfx": "g_crescent", "g_rift": {"behind": 1.5, "cd_cut": 1.5}},
         "fx": {"damage": 65, "atk_ratio": 0.75, "vs_monster": 1.4},
         "desc": "挥动双刃释放7米的红黑色半月斩，对路径上的敌人造成65点+75%攻击力的物理伤害（对野怪×1.4），在终点留下空间裂痕；"
                 "命中第一名敌方英雄时，裂痕改为出现在他身后1.5米。命中带裂变易伤的目标时，本技能冷却减少1.5秒。",
         "ai": "damage", "sfx": "slash_hit", "vfx": "slash", "vfx_color": RED},
        {"key": "W", "name": "相位交换 PHASE EXCHANGE", "cd": 13, "action": "blink", "at": "point", "to": "point", "range": 16.0,
         "g_phase": True, "lockon": True,
         "self_fx": {"next_attack": {"n": 1, "fx": {"damage": 40, "atk_ratio": 0.5, "slow": {"pct": 0.3, "secs": 1.0}}}},
         "recast": {"window": 2.0, "skill": {"action": "blink", "at": "self", "to": "origin", "range": 30.0,
                                             "sfx": "dash", "vfx": "slash", "vfx_color": RED}},
         "desc": "和16米内离指针最近的一个裂痕交换位置（可以穿过墙），原来的位置变成新的裂痕。"
                 "交换后下一次普攻变成相位突刺：额外造成40点+50%攻击力的物理伤害并减速30%。2秒内再按一次可以回到原位。"
                 "场上没有裂痕时不能使用。",
         "ai": "engage", "sfx": "dash", "vfx": "slash", "vfx_color": RED},
        {"key": "E", "name": "碎空连闪 SHATTER STEP", "cd": 10, "action": "dash", "at": "dir", "range": 6.0, "radius": 1.2,
         "dash": {"dist": 6.0, "speed": 30.0},
         "fx": {"damage": 60, "atk_ratio": 0.6, "vs_monster": 1.4, "slow": {"pct": 0.25, "secs": 1.0}},
         "g_step": {"radius": 2.5, "burst": {"damage": 60, "atk_ratio": 0.6}},
         "desc": "化为红色光带向前突进6米，对路径上的敌人造成60点+60%攻击力的物理伤害（对野怪×1.4）并减速25%，起点留下空间裂痕。"
                 "穿过裂痕连线时引爆这条连线（每次最多一条）：对附近2.5米的敌人额外造成60点+60%攻击力的物理伤害，"
                 "并立刻重置普攻。",
         "ai": "engage", "sfx": "dash", "vfx": "trail", "vfx_color": RED},
        {"key": "R", "name": "虚空崩坏 VOID COLLAPSE", "cd": 55, "action": "buff", "at": "self", "radius": 4.0, "dmg_type": "phys",
         "self_fx": {"g_collapse": {"delay": 0.6, "radius": 2.8, "line_width": 1.0, "multi": 0.25, "multi_cap": 0.75, "tri": 0.3,
                                    "rift_fx": {"damage": 125, "atk_ratio": 0.95}, "line_fx": {"damage": 60, "atk_ratio": 0.5}}},
         "desc": "引爆自己14米内的所有裂痕和连线，0.6秒后同时坍缩：裂痕周围2.8米的敌人受到125点+95%攻击力的物理伤害，"
                 "只碰到连线的敌人受到60点+50%攻击力。被多个裂痕或连线覆盖时，每多一处伤害+25%（最多+75%）；"
                 "三个裂痕围成三角形时，三角形内的敌人成为坍缩目标，伤害再+30%。用大招击杀敌方英雄时立刻重置裂空斩和相位交换。"
                 "引爆后所有裂痕消失。场上没有裂痕时不能使用。",
         "ai": "damage", "sfx": "impact_big", "vfx": "nova", "vfx_color": RED},
    ],
}

ECHO = {
    "id": "echo",
    "name": "薇拉·陈（ECHO）",
    "short_name": "薇拉（ECHO）",
    "cls": "规则改写者",
    "role": "法师/控制",
    "lane": "mid",
    "crossover": "PROJECT: NEXUS",
    "uses_sanity": False,
    "color": [0.62, 0.3, 1.0],
    "hp": 690, "speed": 3.98, "atk": 48, "range": 7.5, "atk_cd": 1.05, "armor": 11, "mr": 16,
    "dmg_type": "magic",
    "skill_order": ["Q", "E", "W"],
    "lore": "薇拉·陈（Vera Chen）曾负责 NEXUS 系统的底层架构和生命工程研究。她认为任何规则都可以被理解、分析，然后重新编写。"
            "零界事故时，她发现 NEXUS 正在执行一套没有人授权的新程序；她试着修改核心程序，却和底层运算架构融合在了一起。"
            "她不能随意改写现实，只能改写 NEXUS 能源影响范围内的技能和系统。在她看来，真正的问题从来不只是系统失控，而是系统本身的规则。",
    "quotes": ["But nobody's questioning the rules.", "Rule number one... there are no rules.", "你们都在和系统对抗。", "改写完成。"],
    "tags": ["法师", "控制", "技能改写", "联动"],
    "difficulty": 3,
    "ai_build": {"skill_dmg": 1.0, "cdr": 0.7, "magic_pen": 0.5, "hp": 0.3, "mr": 0.2},
    "core_items": ["starfall_staff", "void_lens", "rimetide_scepter", "elder_crown", "scholar_slippers"],
    "passive": {
        "name": "资料碎片 DATA FRAGMENT",
        "type": "meter",
        "meter": {"id": "data", "label": "数据碎片", "max": 3, "color": VIOLET},
        "hud": {"kind": "meter", "max": 3, "color": VIOLET, "label": "数据碎片"},
        "data": {"cd_per": 0.1, "icd": 0.8},
        "desc": "ECHO 不用理智。技能或普攻命中敌方英雄时获得1层数据碎片（最多3层，0.8秒内最多1层）。"
                "每层碎片让原始程式、规则改写和异常偏移的冷却快10%。规则改写在放出原始程式时消耗1层碎片；系统崩解期间不消耗。",
    },
    "skills": [
        {"key": "Q", "name": "原始程式 PRIMAL CODE", "cd": 5, "action": "projectile", "at": "dir", "range": 9.0, "width": 1.2,
         "proj": {"speed": 20, "pierce": True, "g_code": True},
         "fx": {"damage": 100, "slow": {"pct": 0.15, "secs": 1.0}},
         "g_rules": {"vector": {"seek": 10.0, "range": 11.0, "mult": 1.1},
                     "area": {"zone": {"radius": 2.4, "duration": 2.0, "tick": 0.5, "fx": {"damage": 26}},
                              "spawn_fx": {"root": 1.0, "g_defdown": {"pct": 0.2, "secs": 3.0}}},
                     "return": {"mult": 1.5, "pull": 0.8}},
         "desc": "向指定方向发射9米的紫色几何脉冲，对直线上的敌人造成100点魔法伤害并减速15%。会被规则改写改变：向量——追踪10米内"
                 "血量最低的敌方英雄（优先后排），伤害+10%；范围——飞到指定位置展开2秒的数据力场，每0.5秒26点魔法伤害，"
                 "展开时定身1秒并降低20%护甲和魔抗3秒；回返——飞到尽头后折返，回程伤害×1.5并把敌人拉近0.8米。",
         "ai": "damage", "sfx": "cast_light", "vfx": "trail", "vfx_color": VIOLET},
        {"key": "W", "name": "规则改写 RULE REWRITE", "cd": 0.4, "action": "buff", "at": "self",
         "self_fx": {"g_rule": True},
         "desc": "按一次切换下一次原始程式的规则：向量 → 范围 → 回返 → 取消，没有施法前摇。切换不花碎片，放出原始程式时才消耗1层；"
                 "没有碎片时规则会先保留，等有碎片再生效。系统崩解期间改为切换两种规则的组合：向量+范围、范围+回返、向量+回返。",
         "ai": "buff", "sfx": "cast_light", "vfx": "aura", "vfx_color": VIOLET},
        {"key": "E", "name": "异常偏移 GLITCH SHIFT", "cd": 12, "action": "blink", "at": "point", "to": "point", "range": 5.0,
         "self_fx": {"invuln": 0.5},
         "g_ghost": {"delay": 0.6, "radius": 2.5, "fx": {"damage": 100, "g_pause": {"secs": 0.75, "immune": 4.0}}},
         "desc": "化为数据向指定方向偏移5米，0.5秒内不可被选中。原位置留下错误代码残影，0.6秒后爆开："
                 "对2.5米内的敌人造成100点魔法伤害并造成0.75秒错误停顿（打断正在读条的技能，期间不能普攻和放技能；同一名英雄4秒内只会停顿一次）。",
         "ai": "escape", "sfx": "dash", "vfx": "veil", "vfx_color": VIOLET},
        {"key": "R", "name": "系统崩解 SYSTEM OVERRIDE", "cd": 60, "action": "buff", "at": "self", "radius": 6.5,
         "self_fx": {"g_override": {"secs": 5.0, "radius": 6.5, "q_cd": 1.0, "burst": {"damage": 180}}},
         "desc": "展开背后三个几何环，在脚下半径6.5米建立5秒的异常空间：原始程式冷却缩短到1秒，规则改写不消耗碎片，"
                 "并可以同时选择两种规则组合。结束时异常空间爆开，对范围内的敌人造成180点魔法伤害。",
         "ai": "buff", "sfx": "cast_abyss", "vfx": "veil", "vfx_color": VIOLET},
    ],
}

MODELS = {
    "aegis": {"h": 2.0, "humanoid": {"b": 1.1, "skin": "#1c3a6a", "cloth": "#22406e", "accent": BLUE, "eye": "#a8f0ff"},
              "parts": [], "sprite": "res://assets/art/sprite_aegis.png", "height": 2.45, "bar_width": 1.9,
              "anim": {"archetype": "humanoid_heavy", "pulse": 0.2}, "light": {"c": BLUE, "energy": 0.55, "range": 4.5, "y": 1.3}},
    "rift": {"h": 1.85, "humanoid": {"b": 0.95, "skin": "#141418", "cloth": "#1c1c22", "accent": RED, "eye": "#ff7a2a"},
             "parts": [], "sprite": "res://assets/art/sprite_rift.png", "height": 2.25, "bar_width": 1.7,
             "anim": {"archetype": "humanoid", "pulse": 0.3}, "light": {"c": RED, "energy": 0.5, "range": 4.5, "y": 1.2}},
    "echo": {"h": 1.8, "humanoid": {"b": 0.9, "skin": "#e8e8f0", "cloth": "#c8c8d8", "accent": VIOLET, "eye": "#e0c0ff"},
             "parts": [], "sprite": "res://assets/art/sprite_echo.png", "height": 2.2, "bar_width": 1.7,
             "anim": {"archetype": "caster", "pulse": 0.3}, "light": {"c": VIOLET, "energy": 0.55, "range": 4.5, "y": 1.2}},
}


def main():
    for d in (AEGIS, RIFT, ECHO):
        for s in d["skills"]:
            s.setdefault("icon", s["key"])
    with open(os.path.join(ROOT, "assets/data/hero_roster_ext_g.json"), "w", encoding="utf-8") as f:
        json.dump([AEGIS, RIFT, ECHO], f, ensure_ascii=False, indent=1)
        f.write("\n")
    with open(os.path.join(ROOT, "assets/data/unit_models_ext_g.json"), "w", encoding="utf-8") as f:
        json.dump(MODELS, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("wrote hero_roster_ext_g.json and unit_models_ext_g.json")


if __name__ == "__main__":
    main()
