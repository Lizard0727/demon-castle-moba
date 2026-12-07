# Data schema (assets/data)

All gameplay numbers live here, never in code. Keys are snake_case. JSON numbers load as floats in Godot.

## hero_roster.json — array of heroes
| key | meaning |
|---|---|
| id, name, cls, role | identifier, personal name, class (职业), role label |
| color | [r, g, b] placeholder body colour, 0–1 |
| hp, speed (units/s), atk, range (units), atk_cd (s) | base stats at level 1 |
| skills[4] | Q W E R, see below |

Skill: `key`, `name`, `shape` (`self` | `circle` at cursor | `line` skillshot | `dash`), `cd` (s),
`range`, `radius`, `width`, `dash` (units; negative = backwards), and effects:
`damage`, `heal`, `shield`, `sanity_enemy` (sanity removed from enemy heroes), `sanity_ally`
(restored to allied heroes), `sanity_self` (added to caster, negative costs sanity), `stun` (s),
`buff` {`dmg_mult`, `speed_mult`, `secs`}, `low_sanity_bonus` (damage multiplier vs low-sanity heroes).
Enemy effects hit every enemy in the shape; ally effects hit allied heroes (caster included).

## item_catalog.json — array of items
`id`, `name`, `cost` (gold), optional additive stats: `hp`, `atk`, `speed`, `sanity_regen` (per s),
`skill_dmg` (fraction), `lifesteal` (fraction). Max 6 items per hero.

## match_balance.json
- `match`: start gold, wave interval/size, respawn time.
- `minion`, `ranged_minion`, `tower`, `throne`, `camp`, `boss`: hp/atk/range/atk_cd/speed, `gold` and `xp` rewards, `respawn` (s) for neutrals, boss team buff.
- `hero`: level cap, xp per level, stat growth per level, kill rewards, passive gold/s, `xp_range`.
- `sanity`: max, low threshold, madness/frenzy durations, regen and drain rates per second, aim error at low sanity.
- `map`: half size, lane width, tower/throne/spawn x, camp and boss positions, shop/light/boss radii, camera.
- `ai`: aggro radius, retreat threshold, support thresholds, click-pick radius.
