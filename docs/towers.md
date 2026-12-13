# Towers

Data: `assets/data/match_balance.json` (`tower`, `nexus_tower`, `fountain`). Code: `Arena.tower_shot_damage`,
`Arena.tower_has_friendly_minion`, `Arena.tower_hero_dmg_mult`, `Unit.take_damage` (backdoor rule), `TowerRings` (hint / tint).
Test: `tests/integration/tower_test.gd` (`-- --table` prints the table below).

## Targeting (unchanged)

A tower shoots the nearest enemy within `range + 1`, minions get a `ai.prefer_bonus` (4 m) head start over heroes, so a hero
only draws fire when no minion is about (or is clearly closer). Seals do not shoot. `tower_target` drives the ring colour.

## Damage to heroes

Per shot, raw damage before armor (then the usual `100/(100+armor)`):

    raw = (flat_base + flat_per_min * min(minutes, flat_cap_min) + pct_max_hp * target.max_hp) * tier_mult

| key (`tower.hero_dmg`) | value | meaning |
|---|---|---|
| `flat_base` | 125 | flat damage at 0:00 |
| `flat_per_min` | 14 | flat growth per match minute |
| `flat_cap_min` | 20 | growth stops at this minute |
| `pct_max_hp` | 0.02 | share of the victim's max hp (keeps up with level / hp items) |
| `tier_mult` | [1.0, 1.1] | outer / inner tower; nexus towers use `nexus_tower.hero_dmg_mult` (1.2) |

Anything that is not a hero (minions, ranged minions, cannons, super minions, summons, shadow lord) takes
`tower.atk x minion_dmg_mult` (95 / 110 x 1.0, unchanged), so waves still push: a 300 hp minion still dies in 4 shots and
minions kill a tower at the same speed as before. The fountain (`fountain` section) is unchanged: enemies in range take
`max(55 % max hp, 350)` every 0.8 s.

Targets (outer tower, mid game): squishy heroes (hp 520-620 base) die in about 4 shots, tanks (hp 860-950 base) in about 8;
with the two base armor items below tanks take ~10, squishies ~6. Real in-match levels: the AI 5v5 matches reach level 6
around 3-4 min, level 11 around 9 min, level 15 around 13-14 min (the table's time assumption).

### Shots to kill (outer tower)

Assumptions: hero at the level shown, the match time shown in `LEVEL_MIN` of the test (L1 = 1:00, L6 = 3:30, L11 = 9:00,
L15 = 14:00), armor `base + 1.5 x level`, hp `base x (1 + 0.08 (level - 1))`. "+armor" adds silver_buckler + chain_scrap
(+31 armor, +135 hp; v0.7 flat item stats, not level-scaled). Values are fractional shots (hp / damage per shot); a hero dies on the next whole shot. Inner towers hit
10 % harder, nexus towers 20 %.

| hero | role | L1 | L1+armor | L6 | L6+armor | L11 | L11+armor | L15 | L15+armor |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| aldric | 坦克/发起 | 7.0 | 10.0 | 8.2 | 11.2 | 7.9 | 10.4 | 7.7 | 9.9 |
| selena | 战士/近战 | 5.5 | 8.1 | 6.5 | 9.1 | 6.2 | 8.4 | 6.0 | 8.0 |
| orrin | 刺客 | 4.7 | 7.2 | 5.6 | 8.0 | 5.4 | 7.4 | 5.2 | 7.0 |
| lila | 法师/控制 | 4.2 | 6.5 | 5.0 | 7.2 | 4.7 | 6.6 | 4.6 | 6.3 |
| harold | 远程射手 | 3.9 | 6.1 | 4.6 | 6.8 | 4.4 | 6.2 | 4.3 | 5.9 |
| viola | 治疗/守灯 | 4.2 | 6.6 | 5.0 | 7.3 | 4.8 | 6.7 | 4.7 | 6.4 |
| gideon | 刺客/拾荒 | 4.8 | 7.3 | 5.7 | 8.1 | 5.4 | 7.5 | 5.3 | 7.1 |
| mara | 法师/召唤 | 4.2 | 6.5 | 5.0 | 7.2 | 4.7 | 6.6 | 4.6 | 6.3 |
| thorne | 坦克/守灯 | 7.0 | 9.9 | 8.2 | 11.1 | 7.8 | 10.3 | 7.6 | 9.9 |
| nyx | 法师/控制 | 4.2 | 6.5 | 5.0 | 7.2 | 4.7 | 6.6 | 4.6 | 6.3 |
| jasper | 射手/召唤 | 3.9 | 6.1 | 4.6 | 6.8 | 4.4 | 6.2 | 4.3 | 5.9 |
| ezra | 战士/吸血 | 5.9 | 8.6 | 6.9 | 9.6 | 6.6 | 8.9 | 6.4 | 8.5 |
| gregor | 坦克/召唤 | 6.5 | 9.3 | 7.6 | 10.4 | 7.3 | 9.7 | 7.1 | 9.2 |
| bram | 战士/坦克 | 7.0 | 9.9 | 8.2 | 11.1 | 7.8 | 10.3 | 7.6 | 9.8 |
| isabeau | 法师/控制 | 4.2 | 6.5 | 5.0 | 7.2 | 4.7 | 6.6 | 4.6 | 6.3 |
| mirel | 守灯/护盾 | 4.2 | 6.5 | 5.0 | 7.3 | 4.8 | 6.7 | 4.6 | 6.3 |
| lucan | 射手/标记 | 4.0 | 6.3 | 4.8 | 7.0 | 4.6 | 6.4 | 4.4 | 6.1 |
| maelis | 法师/控制 | 4.2 | 6.5 | 5.0 | 7.2 | 4.7 | 6.6 | 4.6 | 6.3 |
| brannoch | 坦克/战士 | 6.7 | 9.6 | 7.9 | 10.8 | 7.6 | 10.0 | 7.4 | 9.6 |
| hollis | 战士/刺客 | 5.2 | 7.7 | 6.1 | 8.6 | 5.9 | 8.0 | 5.7 | 7.6 |
| sevrin | 刺客/突袭 | 4.6 | 7.1 | 5.5 | 7.8 | 5.2 | 7.2 | 5.1 | 6.9 |
| morwen | 刺客/潜行 | 4.4 | 6.8 | 5.2 | 7.5 | 5.0 | 6.9 | 4.8 | 6.5 |
| tamsin | 控制/战士 | 5.8 | 8.5 | 6.9 | 9.5 | 6.6 | 8.8 | 6.4 | 8.4 |
| tindalos | 射手/游走 | 4.0 | 6.3 | 4.8 | 7.0 | 4.6 | 6.4 | 4.4 | 6.1 |
| hastur | 刺客/战士 | 5.1 | 7.6 | 6.0 | 8.4 | 5.7 | 7.8 | 5.5 | 7.4 |

## Backdoor rule: no friendly minion, -70 % hero damage

`tower.no_minion_hero_dmg_mult` (default 0.3). While **no living friendly minion** (`tower.minion_kinds`: minion, ranged
minion, cannon, super minion, of the attacker's team, including the shadow lord) is inside the tower's attack range
(`range + tower radius`, i.e. the drawn ring), damage that a hero deals to that tower is multiplied by the value.

* Applied in `Unit.take_damage` when the victim is a tower, so it covers basic attacks, skills, DoT ticks, zones, summoner
  spells and thorns without touching each skill.
* Hero-side = the hero itself or a summon owned by a hero (summon damage counts as the owner's). Minions, super minions,
  the shadow lord, towers, neutrals and DoTs without a source are never reduced.
* An enemy minion near the tower, a friendly minion outside the range, or a dead one does not count.
* Seals and the throne are not affected (only `kind == "tower"`: lane and nexus towers).
* AI helper: `Arena.tower_has_friendly_minion(tower, team)` (cheap loop over `units`, same test on host and client).

Player feedback (host and online clients, `TowerRings`, only needs `arena.units`): the ring of an enemy tower with no
friendly minion turns violet, its health bar gets a full shield strip, and while you are attacking it a floating hint
`护盾：附近没有己方小兵，对防御塔伤害 -70%` appears over the tower (at most every 4 s). Gameplay stays on the host; the
clients only draw the hint from their replicated minions.
