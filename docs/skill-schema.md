# Skill schema v2 (assets/data/hero_roster.json)

Engine: `src/gameplay/skills.gd` (+ `skill_projectile.gd`, `skill_zone.gd`, statuses in `unit.gd`).
All numbers are data; JSON numbers are floats. Damage numbers are multiplied by `power`
(level scaling `1 + 0.08*(level-1)` and item skill_dmg).

## Hero entry
```
{ "id", "name", "cls", "role", "lane": "top|mid|bot|jungle|support", "color":[r,g,b], "hp","speed","atk","range","atk_cd",
  "armor": 0, "lore": "...", "tags": ["坦克","控制"], "difficulty": 1..3,
  "ai_build": {"atk":1.0,"hp":0.4,...},        # item stat preferences for AI shopping
  "passive": {...}, "skills": [Q,W,E,R] }
```
## Passive (hero_data["passive"], optional, has "name","desc","type")
- `nth_attack`: {n, fx: <enemy fx>, self_fx?, pfx?} every n-th basic attack applies fx to the target.
- `stacks`: {max, per_stack (damage mult per stack), secs} stacks on consecutive hits on one target.
- `sanity_power`: {per_missing} damage +per_missing*missing sanity.
- `on_kill`: {heal?, sanity?, cd_refund?, shield?, speed?, speed_secs?}
- `aura`: {radius, ally_sanity?, ally_reduce?, self_reduce?, enemy_sanity?} per second values, ticks every 0.5 s.
- `low_hp`: {below (hp ratio), cd, self_fx, text} automatic self effect.
- `low_sanity_armor`: {pct} damage reduction while sanity is low.

## Skill
```
{ "key":"Q","name","desc","cd", "sanity_cost"?, "sfx","vfx","vfx_color", "pfx"?, "pfx_mode"?: center|origin|line|dir, "pfx_scale"?,
  "pfx_hit"?, "pfx_hit_scale"?, "ai"?: "damage|engage|escape|heal|shield|buff|summon|zone",
  "action": burst|line|projectile|dash|blink|zone|channel|summon|buff,
  "at": self|point|dir|target,   "range", "radius", "cone"? (degrees, burst only), "width"?, "delay"? (burst telegraph secs),
  "fx": <enemy fx>, "ally_fx": <ally fx>, "self_fx": <self fx>,
  "proj"?: {speed, count?, spread? (deg), pierce?, boomerang?, homing? (needs at:target), explode? (radius on hit), explode_end? (radius at range end),
            explode_fx?, end_zone? (zone dict created at the end/hit point), zone_on_hit?, hit_allies? (ally_fx on allies it touches)},
  "dash"?: {dist (negative = backward), speed?, untargetable?, land?: {radius, fx, vfx?, pfx?}},   # at:target = leap to the target
  "zone"?: {radius, duration, tick, fx, ally_fx, follow?, trap?, pull?, color?, pfx?, pfx_every?, trigger_vfx?, trigger_pfx?, movable? (channel)},
  "summon"?: {count, hp, atk, range, atk_cd, speed, secs, style: wisp|turret|raven|tentacle|ink|thrall, ai: melee|turret|follow, name, armor?, size?},
  "blink" uses "to": point|origin|mark ,
  "recast"?: {window, skill: {...full skill dict used on the 2nd press...}}  # first cast makes cd 0.3s; recast then starts the real cd
}
```
Actions: `burst` instant area (at self/point/target, optional cone); `line` instant beam along dir; `projectile` travelling skillshot
(see proj); `dash` displace the caster (hits along the path if `radius`); `blink` instant teleport; `zone` lingering area at self/point
(trap = hidden until an enemy steps in); `channel` follow-zone rooting the caster for zone.duration (cancelled by stun/silence);
`summon` creates allied units; `buff` only self_fx/ally_fx.

## Enemy fx (applied to enemies hit; any subset)
`damage` flat, `atk_ratio` (x caster atk), `hp_ratio` (x target max hp, capped at 2000), `true` (ignores armor),
`low_sanity_bonus` (x vs low-sanity hero), `execute:{below,mult}`, `vs_marked` (x if target marked), `vs_low_hp` (+ per missing hp ratio),
`vs_monster`, `vs_minion` (multipliers), `stun` secs, `slow:{pct,secs}`, `root` secs, `silence` secs, `fear` secs, `knock` dist (away from origin),
`pull` dist (toward origin), `mark:{secs,bonus}` (extra damage taken from the caster), `bleed:{dps,secs}`, `shred:{flat,secs}` (armor),
`vulnerable:{pct,secs}`, `sanity_enemy`, `reveal`, `heal_self`. Bosses/beasts take 30% CC duration and cannot be knocked/pulled; structures are immune.

## Ally / self fx (apply_self_fx, also used for allies)
`heal`, `heal_pct`, `shield`, `sanity` (+/-), `dmg:{mult,secs}`, `speed:{mult,secs}`, `haste:{pct,secs}`, `reduce:{pct,secs}` (damage taken),
`atk_speed:{pct,secs}`, `lifesteal:{pct,secs}`, `stealth` secs, `invuln` secs, `cleanse` bool, `cd_refund` secs, `hp_cost` ratio,
`next_attack:{n, fx:<enemy fx>}` empowered basic attacks.
`ally_fx` is applied to allied heroes inside the area (including the caster for self-centred bursts); `self_fx` always applies to the caster.

## Statuses (Unit.add_status): slow, root, silence, fear, stealth, invuln, mark, bleed, shred, vulnerable, haste, reduce, atk_speed, lifesteal, clarity, fury.
## Items: stats `hp, atk, speed, sanity_regen, skill_dmg, lifesteal, armor, cdr, atk_speed, hp_regen` (+ optional "max": n for stackable).
