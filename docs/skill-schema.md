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
  "cast_time"?: secs (0.1-0.8)   # v0.12: hero rooted + telegraph for secs, then the skill fires (see below)
}
```
**`cast_time`** (v0.12, `Unit.cast_skill` / `_begin_cast_wait`): pressing the skill checks it can be cast, roots the caster
(`channel_root`), plays a `tele` telegraph of the skill's shape (from `SkillPreview.describe`; visible to everyone, mirrored
online) and fires the skill after `cast_time` s. No cooldown or sanity is spent before it fires. Stun / silence / fear /
stasis / taunt / knock-up / banish / displacement interrupt it; the cooldown is then `(1 - hero.cast_time_cancel_refund)`
of the full cd (match_balance.json, default 1.0 = no cooldown). `at: target` skills lock their target at the press and
follow it. Unlike burst `delay` (the caster is free, the area resolves later), the caster waits and the skill resolves
normally. Used on 5 ultimates: 玛拉 终章·墨军 0.5, 哈罗德 灯塔光束 0.45, 以斯拉 血色圣餐 0.3, 吉迪恩 终末鸦鸣 0.3,
瑟维恩 裂隙放逐 0.25.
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

## v3 primitives (hero audit, docs/hero-audit.md)
Small generic additions; all numbers are data, damage/heal/shield inside them scale with `power` like any fx.
Tests: `tests/integration/hero_audit_test.gd` (1v1 dummy proof per skill), `kit_test.gd` (schema + signatures).

**Targeting** `at: "ally"` = the allied hero (not the caster) nearest the aim point within `range`; `at: "any"` = any hero
(ally or visible enemy). The cast fails when nobody is in range. Works with burst / zone / blink (centre = that hero).
**Skill flags** `echo: {delay, mult}` — the action replays from the original origin/aim after `delay` s at `mult` power
(dash/blink are not replayed; no cost or cooldown). `ally_minions: true` — the skill's `ally_fx` also lands on allied
lane minions in the area (wave pushing; heroes still receive it).
**Blink** `to: "swap"` (needs at target|ally|any): caster and target trade places (bosses/beasts never move).
**Summon** `taunt: {radius, secs}` — on spawn enemies near the summon are taunted by it; `zone: {...zone dict}` — an
aura zone that follows the summon and ends with it (e.g. a lantern that reveals: `fx: {reveal: true}`).
**Zone** `barrier: "in"` — enemies inside at spawn cannot walk out (a cell); `"out"` — enemies cannot enter (pushed to
the edge; units on the edge still count as inside for ticks). Neutral monsters and structures ignore barriers.
Zones and projectiles whose fx has `reveal` also hit units that are stealthed or hidden in a bush.

**Enemy fx**
- `taunt` secs — the unit walks to / basic-attacks the taunter and cannot act otherwise (Unit._process → Skills.taunt_update).
- `tether: {secs, range, tick?, tick_fx?, snap?, end?, color?}` (heroes) — a chain (SkillLink node, drawn with
  Arena.spawn_beam). `tick_fx` every `tick` s while linked; if the target gets farther than `range` from the caster the
  chain snaps and `snap` fx land (a `pull` in it drags toward the caster); if it lasts `secs`, `end` fx land.
- `soul_link: {secs, pct}` (heroes) — all heroes linked by the same caster share pain: when one takes (non-secondary)
  damage, each other linked hero takes `pct` of it as true damage.
- `brand: {secs, charges, fx, ally_fx?}` — each basic attack by an allied hero of the caster's team on the branded unit
  consumes a charge and applies `fx` (from the caster, at cast power) and `ally_fx` to the attacker.
- `wound: {pct, secs}` — healing received reduced by pct (max 80%).
- `cull` ratio — a hero left below this hp ratio after the hit is executed.
- `steal` true — takes the target's shield (max 250) and its positive statuses (haste, reduce, atk_speed, lifesteal,
  reflect, objective, clarity, fury, damage buff) for the caster.
- `banish: {secs, fx}` (heroes) — stunned and untargetable for secs, then `fx` lands.
- `vs_structure` mult — damage multiplier vs towers/seals/throne (tower damage rules in Unit.take_damage still apply).

**Ally / self fx**
- `guard: {pct, secs}` (on an ally, from the giver) — pct of the ally's damage taken is redirected to the giver
  (true damage, reduced by the giver's own `reduce`).
- `pull_to` dist — the ally is pulled up to dist toward the giver.
- `shield_burst: {secs, radius, ratio, fx?}` (needs `shield` in the same block) — after secs the rest of that shield is
  consumed and dealt (x ratio, plus `fx`) to enemies around the holder.
- `reflect: {pct, secs}` — pct of damage taken is returned to the attacker as true damage (not to structures).
- `objective: {pct, secs}` — damage vs neutral monsters/boss and structures +pct.
**Passive** `on_kill` with `"assist": true` also triggers on hero takedown assists (Arena calls on_scored_kill(victim, true)).
New statuses: taunt, tether, soul_link, brand, wound, banished, guard, reflect, objective (cleanse removes the harmful ones).

**Visuals of the v3 primitives (for VFX polish)** — gameplay is host-only; every visual below already goes through a
mirrored path (SkillVfx.play / PixelFx.play / Arena.spawn_beam → net_tap), so no src/net change was needed:
tether & guard = SkillLink redraws `Arena.spawn_beam(a, b, color)` every 0.15 s (tether colour = fx.tether.color);
soul_link share = a one-frame beam between the two linked heroes; steal = beam target→caster; swap = beam + `poof` at
both ends; banish = `poof` on vanish + `vortex` SkillVfx on return; shield_burst = `nova` SkillVfx at the holder;
summon taunt = `nova` around the summon; brand pop = `hit_spark` PixelFx. Barrier zones / reveal auras use the normal
SkillZone disc (zone discs are not mirrored to clients; use `pfx_every` for a client-visible pulse). Statuses with no
dedicated visual yet (candidates for icons/overlays): taunt, tether, soul_link, brand, wound, banished, guard, reflect, objective.

## v4 primitives (batch D heroes, docs/heroes_ext_d.md)
All in `src/gameplay/skill_ext.gd` (class `SkillExt`, header lists every hook site). Data-driven, host-only gameplay;
cosmetic helpers (`bar_ratio`, `shown_hp`, `look_hero`, `on_event`, `apply_net`) also run on online clients.
Tests: `tests/integration/hero_probe_d_test.gd` (1v1 proof per mechanic + `--match=N` AI match), `kit_test.gd` (schema).

**Passive `type: "meter"`** — `meter: {max, on_attack?, on_hit?, on_hit_hero?, decay?, decay_delay?, label, color}` (state in
`passive_state.x_meter`, drawn as the hero's resource label). `forms: [{at, name, range_mult?, atk_speed?, sight_mult?, attack_pen?,
split?: {count, range, speed, width, fx}}]` — the highest form whose `at` ≤ meter is active (`split` = extra homing bolts per basic
attack; `sight_mult` scales the hero's own vision radius in Arena.update_vision; `attack_pen` = armour ignored by basic attacks).
`full_attack: {fx}` — at a full meter the next basic attack also lands fx and resets the meter.
`active: {kind: "disguise", ooc, secs, cd, absorb_mult, absorb_min, break_meter, refresh: [keys]}` — a passive key
(`passive_skill`, default T; `Unit.cast_passive`) appears after `ooc` s out of combat: the hero looks like a random enemy hero
that the enemy team cannot see (or is dead) for `secs`; towers, minions and AI heroes ignore it (Unit.visible_to). Attacking or
casting breaks it (+`break_meter`). Enemy ally-fx (heals/shields) aimed at a disguised hero are absorbed into a shield
(heal×absorb_mult, ≥ absorb_min), break it and reset the `refresh` cooldowns.

**Skill keys** — `target_status: "<status>"` (only targets carrying that status from the caster), `target_kind: "hero"`,
`prey_sense: {radius, secs}` (enemy heroes in radius using a dash/blink/flash get status `prey`), `lockon: true` (movement that
can only land on a locked target; exempt from the kit's one-dash/blink rule), `twin: {both_fx}` (burst replayed at each own
puppet; enemies hit by both get both_fx).
**Dash** `phase: {extra, look, haste?}` — if a wall is on the path or within `look` m past the end, the dash is extended up to
`extra` m to come out the far side (map_terrain obstacles); `leave: {summon}` — a summon (puppet) is left at the start point.
**Blink** `to: "edge"` (caster's max attack range from the target, on the caster's side), `"behind"` (just past the target; fx
land on the target only), `"puppet"` (swap places with the caster's newest puppet).
**Zone** `prism: {reach, mult, max}` — basic-attack bolts (`proj.prism`) entering the zone bounce to the next enemy hero within
reach, ×mult per bounce, at most max bounces.
**Enemy fx** `missing_hp` (+ratio of the target's missing hp, capped at 2000), `confuse: {secs, then?}` (movement direction
reversed; `then` fx land when it ends), `curse: {secs, ratio, illusion?}` (damage by the caster and its puppets is recorded and
detonates for ratio× at expiry or on `detonate`; `illusion` mirrors the cursed player's and the caster's hp bars on the cursed
player's own screen).
**Self fx** `meter: {add|set}`, `reset_cd: [keys]`, `barrage: {secs, rate, range, speed?, fx, on_hit?}` (auto missiles at enemies,
heroes first, round-robin; `on_hit` triggers item on-attack passives), `decoys: {count, secs, hp, spread, style}` (fake copies run
in different directions, die to any hit), `ambush: {secs, summon?}` (the first hit on an enemy hero within secs lands the passive
`full_attack` and spawns the summon), `detonate` (the caster's curses explode now).
New statuses: confuse, curse, prey, phasing, disguise, ambush (confuse/curse count as CC for invuln/cleanse).

## E primitives (crossover heroes 司空曜 / 墨渊, docs/heroes_ext_e.md)
All in `src/gameplay/skill_ext_e.gd` (class `SkillExtE`; header lists every hook site) + cosmetic styles in `src/gameplay/vfx_ext_e.gd`.
Host-only gameplay; `net_state/apply_net`, `slot_view`, `hud_read`, `preview_*` also run on clients. Tests: `hero_probe_e_test.gd`.

**Passive `type: "starsight"`** — `cost_mult` (× sanity cost), `barrier: {ooc, blocks, stall}`: after `ooc` s out of combat the hero gets
status `star_barrier {blocks}`; enemy projectiles stall `stall` s then vanish, ranged basic attacks (range > 3) and tower shots are
blocked; melee attacks or any non-projectile skill fx break it. **`type: "ink"`** — `pool: {radius, secs, haste, on_hit}` (every cast
leaves a pool; inside an own pool: stealth, haste, basic attacks add `on_hit` fx), `souls: {max}` (wall-stun on a hero or takedown +1).
**Skill keys** — `unlock: {after: [keys], within, lit}`: castable only for `lit` s once every `after` key was cast within `within` s
(HUD slot sealed / glowing). `evolve: {souls, skill}`: with full souls the slot casts `skill` instead, with its own cooldown
(`slot.x_cd2`) and icon `skill_<hero>_<key>2.png`; souls reset. Burst `center: "anchor"` — a recast burst lands at the first cast's point.
**Enemy fx** — `wall_stun: {stun, fx, color}` with `knock` or `proj.shove`: if the pushed unit hits terrain, a tower, a wall summon or
the rim of the caster's `ink_sea`, it is stunned and takes fx. `mix: {pen, true_ratio}` (part true, rest magic with % magic pen).
`stasis: secs` (heroes: no move/attack/cast; only cleanse removes it). `airborne: secs` (knock-up = stun + status).
**Self fx** — `dive: {secs, haste, step: {secs, range, fx}}` (untargetable, then the next attack blinks behind a target up to range),
`free_cast: secs` (no costs), `shatter: true` (destroys the caster's wall summons), `hp_cost: ratio` (of current hp).
**Projectile** `proj.shove` (carry hit enemies along), `proj.ghost` + `ghost_vfx` (no mesh; a mirrored SkillVfx sprite travels instead).
**Zone** `gravity: {pull}` (pull to centre, stronger near the edge), `collapse: {fx}` (fx once at expiry), `domain: {lock, cd_mult}`
(stasis once per enemy hero entering; caster status `domain` halves non-R cooldowns), `ink_sea: {cd_mult, keys}` (own keys' cd cut
while inside; rim counts as a wall), `bare: true` (no zone mesh; the VFX style draws it).
**Summon** `wall: {radius}` (invulnerable solid obstacle via `MapTerrain.add_dynamic/remove_dynamic`, `ai: "none"`), `cc_immune`,
`share: ratio` (caster status guard: that share of the caster's damage goes to the summon), `threat` (chases the most threatening
enemy hero), `cleave: {every, first, radius, fx}` (periodic swing around the summon/target).
**MapTerrain** `add_dynamic(pos, r) -> idx` / `remove_dynamic(idx)`: temporary circular obstacle (blocks `is_blocked`, slides and nav cells).

## v5 primitives (dual-form hero 烬, docs/heroes_ext_e_jin.md)
All in `src/gameplay/skill_form.gd` (class `SkillForm`); one-line hooks in skills.gd / unit.gd / skill_ext.gd / hud.gd.
**Passive `dual: {default, forms: {<form>: {...}}, switch: {shield, secs}, lines: {<form>: [..]}}`** + hero key `skills_by_form.<form>`
(Q/W/R replacement kits; E is shared). A form may set `armor, mr, regen, at` (> 0 = PassiveInfo active), `range_mult, attack_pen,
atk_speed, speed_mult` (read through `SkillExt.form_at`), `model` / `portrait` (sprite + HUD swap), `black_flash: {window, crit,
heal_missing, meter}` (a basic attack within `window` s after one of the hero's skill fx hit crits and heals % missing HP),
`drain: {attack, attack_missing, skill, skill_missing}` (meter drain per attack / skill hit, plus % missing HP heal).
Slots keep their level; `data` + `cd_left` swap with a stash (`passive_state.x_fstash`) whose cooldowns keep ticking.
Net: `pz.fm` (form), `pz.fc` (stashed cds). Icons: `skill_<hero>_<icon or key>.png` (`SkillForm.icon_path`).
**Skill keys** — `innate: true` (castable at level 0), `meter_cost` (needs and spends passive meter), `hero_refund` (cd share refunded
on a hero hit, charge dashes).
**Self fx** — `form_swap: true`, `brace: {secs, reduce, cc_immune, radius, fx}` (shockwave + `empower` when it ends / is first hit),
`empower: {secs, fx}`, `blade_fan: {secs, tick, fast, radius, cone, fx, on_hit}` (channel; interval shrinks with low HP),
`altar: {secs, radius, rate, fx, vs_structure}` (enemy heroes inside at cast are leashed; falling slashes round-robin).
**Dash** `charge: {first_hit}` stops at the first enemy; `grapple: {suppress, fx}` with `target_kind: hero, lockon`.
**Blink** `waves: {count, delay, gap, width, fx}` (after-image line hits). **Enemy fx** `knockup: secs`, `suppress: secs` (ignores cc_immune).
