# Roadmap v3 — contracts (recall / inspect / items / skill points / buffs / more heroes)

Shared decisions so parallel workers do not collide. Engine owner: main session (src/gameplay/*, src/ui/hud*.gd, src/core/settings.gd).

## Data extension files
`GameData.heroes()`, `GameData.items()` and `GameData.models()` merge `hero_roster_ext_*.json`, `item_catalog_ext_*.json`
(JSON arrays) and `unit_models_ext_*.json` (JSON object) found in `assets/data/`. New content goes in your OWN ext file;
do not edit files you do not own.

## Role names (assets/data/role_names.json)
Lane ids stay `top mid bot jungle support`. Display names: 深渊路 / 祭坛路 / 海潮路 / 拾荒者 (jungle) / 守灯人 (support).
Item categories (field `cat`): `attack` 锋刃 (物伤), `spell` 秘术 (法伤), `armor` 铁甲 (物防), `resist` 咒护 (法防),
`lamp` 守灯 (support gear), `scavenger` 拾荒 (jungle gear), `move` 行装 (boots), `consumable` 消耗品.
Hero `role` text should keep the class word the meta UI keys on (坦克 战士 刺客 法师 控制 射手 辅助 治疗) — the UI shows
辅助 as 守灯人 and the jungle lane as 拾荒者 itself; do not write "打野" or "辅助" as a lane name in new data.

## Damage types (engine, main session)
- Basic attacks are physical. Hero field `dmg_type`: `"phys"` | `"magic"` = default type of that hero's skills; a skill
  may override with its own `dmg_type` (also `"true"`). Physical damage is reduced by armor, magic by `mr`.
- `Unit.mr` base = hero field `mr` (default 12) + 1.2/level + item `mr`.
- Damage reduction formula: `100/(100+resist_after_pen)`; `armor_pen` / `magic_pen` are fractions (0.3 = ignore 30%).

## Item stat keys (all additive; item JSON puts them directly on the item)
`hp atk armor mr skill_dmg(fraction, 法术强度) atk_speed(fraction) cdr(fraction, total cap 0.4) lifesteal(fraction)
spell_vamp(fraction of skill damage healed) hp_regen(/s) sanity_regen(/s) sanity_max speed(flat, move speed)
armor_pen magic_pen (fractions) heal_power(fraction extra healing/shield you give) tenacity(fraction shorter CC on you)
thorns(fraction of physical damage taken reflected) jungle_dmg(fraction extra damage to neutral camps/beast/boss)
camp_gold(fraction extra gold from neutral kills)`.
Item fields: `id name cat cost tier(1-3) desc` + stats + optional `build_from: [ids]` (recipe; cost is the full price,
the engine gives the cost of owned components as a discount) and `unique: "text"` (shown in the tooltip; only
use `unique` for flavour/clarification of the stats above — the engine does not run free-form effects).
Max 6 items. Icons `assets/art/item_<id>.png` 96x96.

## Skill points (engine, main session)
- Hero level cap 15; 1 skill point per level. Q W E max level 4; R max 3 (learnable at hero level 4, upgrade at 8 and 12).
  Unlearned skills cannot be cast. AI heroes auto-learn by hero field `skill_order` (array of keys, max-first priority,
  e.g. `["Q","W","E"]`; default Q,W,E) while keeping R first when available.
- Scaling per extra skill level (applied to `damage heal shield` numbers in fx/ally_fx/self_fx and zone ticks):
  normal `+18%`, ult `+30%`; cooldown `-6%` per extra level (normal) / `-8%` (ult). Skill data numbers are LEVEL-1 values.
  A skill may override with `"scale": {"per_level": 0.2, "cd_per_level": 0.05}`.

## Neutral buffs (engine)
Camp buffs, beast and boss buffs are shown in the HUD (small icon strip beside the health orb; click opens details).
Data lives in `assets/data/match_balance.json` — do not edit.

## Hero art checklist (every new hero id `<id>`)
`assets/art/sprite_<id>.png` (RGBA cut-out, ~304x396, same style as sprite_gideon.png), `portrait_<id>.png` 256x256,
`concept_<id>.png` 480x640, `skill_<id>_<Q|W|E|R>.png` 128x128; then run `godot --headless --path . --import`.
A `unit_models_ext_*.json` entry with `sprite`, `height`, `anim`, `bar_width` (copy a similar hero) for the unit.

---
## Status (end of session 1 of v3)
DONE (engine + data): ext-file loader; damage types + mr/pen/new item stats; recipes (price_of / consumed components) + sell;
skill points (cap 15, Q/W/E max 4, R max 3, Ctrl+key to learn, `auto_learn` setting default ON), per-level scaling and cooldown;
recall (B, 6 s channel, cancelled by move/attack/cast/damage; AI recalls too); 10 summoner spells (D/F, data in
assets/data/summoner_spells.json, jungle heroes always carry 猎杀); tower range rings + red/green/amber threat colours + HUD warning
(`Settings.tower_range`); AI shopping with new stats; 68-item catalog with icons; shop moved to P and re-centred (scrollable, category-sorted).
NOT DONE: see the hand-off list in the chat summary (HUD for skill levels/spells/recall bar, inspect-other-players' items panel,
skill-info panel K, neutral-buff strip, ShopPanel (categories/recipe tree/sell UI), 8 new heroes (art partly generated), role renames in UI,
hero dmg_type/skill_order data for existing 12 heroes, draft screen spell picker, docs).

## Music (session 2)
Five situations, one director (`AudioFx.set_music_state`): lobby (menus) / prep (queue, match found, draft, loading) / battle
(in match; calm bed + battle layer + heartbeat, adaptive) / boss interlude (cuts in on a boss kill; returns to battle when the
blessing expires or the shadow lord dies) / result. Tracks: `assets/audio/music_{lobby,prep,boss,result}.ogg` made by
`tools/asset-pipeline/gen_music.py`; levels/fades in `assets/data/audio_cues.json` ("music"."tracks"). MetaFlow maps its
state to a track; the arena runs the battle state and `set_boss_alert`. Test: tests/integration/music_test.gd.

## HUD additions (session 2)
Top-right recommended-item strip (`HudRecommend`, keys 1/2/3 buy, setting `show_recommend`); minimap corner choice
(`minimap_corner` setting, key N cycles, Settings > Game).
