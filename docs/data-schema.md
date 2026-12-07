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

## assets/data/unit_models.json

Primitive-mesh model specs, keyed by hero id (`aldric`, `selena`, ...) or unit kind
(`minion`, `ranged_minion`, `tower`, `throne`, `camp`, `boss`). Built by `ModelBuilder`.

| Key | Meaning |
|---|---|
| `h` | Native model height in metres; the unit scales the model to its configured size. |
| `humanoid` | Optional body template: `b` bulk multiplier, `skin`/`cloth`/`accent`/`eye` hex colours, `cloth_team`/`skin_team` use the team colour. |
| `groups` | Extra pivots `{name: [x,y,z]}`. `arm_l/arm_r/leg_l/leg_r` swing while walking/attacking; names starting `spin` rotate; `flame` flickers. |
| `sprite`, `height`, `light` | Preferred look: painted cut-out `res://assets/art/sprite_<id>.png` shown as a billboard `height` metres tall; optional `light` `{c, energy, range, y}` adds an OmniLight. The primitive `humanoid`/`parts` model is the fallback when `sprite` is absent. |
| `parts[]` | `s` shape (box, sphere, cyl, cone, light), `size`, `pos`, `rot` (degrees), `c` hex colour, `emit` glow strength (capped at 1.3), `team` use team colour, `g` group name, `energy`/`range` for lights. |

Other art: `assets/art/portrait_<hero id>.png` (256x256 HUD/menu portrait) and `concept_<id>.png`
(full concept art); `assets/shaders/fx_sanity_post.gdshader` (sanity screen distortion).

Terrain textures `assets/art/tex_ground.png` / `tex_lane.png` are world-space triplanar tiles used by `Atmosphere`.

### Sprite animation profile (`anim`) and bars
Each `unit_models.json` entry may carry `anim` (uniforms of `assets/shaders/fx_sprite_anim.gdshader`:
`bob`, `sway`, `sway_speed`, `wave`, `wave_speed`, `breath`, `float_amp`, `lean_move`, `atk_lunge`, `atk_lean`,
`atk_squash`, `cast_rise`, `pulse`; negative lunge/lean = recoil) and `bar_width` (world width of the shader-drawn
health bar, `assets/shaders/fx_unit_bar.gdshader`). Skill icons: `assets/art/skill_<hero id>_<Q|W|E|R>.png`.
HUD shaders/classes: `ui_orb.gdshader` + `Orb`, `SkillSlot`, `Minimap`.
