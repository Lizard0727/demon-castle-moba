# Maps

Two maps ship. The match picks one through `MatchConfig.map` (`"classic"` default, or `"canyon"`); the lobby has a
经典 / 峡谷 selector on the practice and the queue screens (last choice stored in the profile as `last_map`).

| id | name | file | layout |
|---|---|---|---|
| `classic` | 经典 | `assets/data/match_balance.json` -> `map` | horizontal, bases left (team 0) / right (team 1), river at x = 0 |
| `canyon` | 峡谷 | `assets/data/map_canyon.json` | diagonal, team 0 bottom-left, team 1 top-right, river across the middle |

Coordinates are world `(x, z)`. The fixed camera looks down with `+x` to the right and `+z` towards the bottom of the
screen, so "bottom-left" is `(-x, +z)` and "top-right" is `(+x, -z)`. There is no rotated camera: the diagonal is just coordinates.

## Code map

| piece | file | role |
|---|---|---|
| `MapData` | `src/gameplay/map_data.gd` | loads classic (from `match_balance.json`) or canyon, merges the map JSON over `balance["map"]`, exposes accessors: `throne_pos`, `nexus_positions`, `structure_pos`, `spawn_point`, `fountain_pos`, `camps`, `beast_pos`, `boss_pos`, `river`, `scenery`, `lane_for_role`, `half` |
| `MapGeo` | `src/gameplay/map_geo.gd` | lane polylines: `sample`, `project`, `dist_to_lane(s)`, `path_for(team, lane)` (unchanged API) |
| `Arena.map` | `src/gameplay/arena.gd` | created in `start()`; `balance["map"] = map.cfg`, so every legacy `balance["map"][...]` reader (lane_width, shop_radius, light_radius, boss_aura, half_size ...) sees the selected map. Structures, spawns, camps, pits and lane roles come from `map.*` |
| `Atmosphere` | `src/gameplay/atmosphere.gd` | ground tiles, lane strips (cut into 10 u pieces on the canyon so torches light them locally), courtyards, torches. Delegates the canyon river/jungle to `MapScenery` |
| `MapScenery` | `src/gameplay/map_scenery.gd` | diagonal river strips, bridges (shallows + posts) at lane crossings, objective pit discs, camp rings, irregular jungle walls from the existing prop sprites, batched in `MultiMesh`es per 28 u cell (about 620 sprites) |
| `Minimap` | `src/ui/minimap.gd` | world -> minimap uses `arena._half()` and fits the world rectangle (square panel for the canyon); the river is drawn from `map.river` |
| generator | `tools/gen_map_canyon.py` | writes `map_canyon.json` from a few control points so the symmetry is exact |
| test | `tests/integration/map_test.gd` | validates every map (bounds, symmetry, lanes base-to-base, camps off lanes, fountain behind throne ...) |

AI needs no map-specific code: heroes use `arena.base_point(team)`, `arena.geo` lane samples / projections, `arena.slots`
(camp / beast / boss positions) and `arena.fountain_point(team)`; minions walk `geo.path_for(team, lane)`.

## Data schema (`map_canyon.json`)

The file has the same shape as the classic `map` object (it is merged key by key over it), plus these optional keys. A
key missing from the file falls back to the classic value, so a new map only lists what differs.

```text
id, name, desc              identifiers (display name shown in the lobby comes from MapData.MAPS)
half_size [hx, hz]          playfield half extents; clamp_point, fog planes, minimap use it
lane_width                  stone strip width, also the "lane" test for darkness (lane_dark_margin)
lanes [{name, points:[[x,z]...]}]   index 0 = 上路, 1 = 中路, 2 = 下路; points run team 0 base -> team 1 base
tower_s [outer, inner], seal_s      lane fractions (team 0; team 1 uses 1 - s) when `structures` is absent
minion_s                    spawn fraction on the lane (team 1: 1 - s)
structures {"0":{throne:[x,z], nexus_towers:[[x,z],[x,z]], lanes:[{t1,t2,seal}x3}}, "1":{...}}
                            explicit structure positions per team (t1 outer tower, t2 inner tower, seal = inhibitor)
spawn_points {"0":[[x,z]x5], "1":[...]}   hero spawn / respawn slots (index 2 = base_point, the recall target)
fountain {"0":[x,z],"1":[x,z]}, fountain_radius   healing pad behind each throne (read by Arena.fountain_point)
camps [{pos:[x,z], type: small|buff_light|buff_fury, side: 0|1}]
beast_pos, boss_pos, pit_radius     objective pits (深渊巨兽 / 魔王)
shop_radius, light_radius, boss_aura, lane_dark_margin, vision, camera_height, camera_back   as classic
river {width, points:[[x,z]...], bridge_lanes:[lane idx]}   canyon only; absent = classic straight river
torch_spacing               one torch every N units along a lane (absent = classic 9 per lane)
scenery {seed, wall_inner, wall_outer, wall_spacing, gap_noise_freq, gap_threshold, camp_clear, pit_clear,
         base_clear, corridor_width, interior_spacing, max_props, cliff_chance}   MapScenery tuning
```

Not map-specific and therefore global: minion / tower / camp / boss stats, wave timing, dark tide.

### How to add a map

1. Copy `tools/gen_map_canyon.py`, change the control points, run it to write `assets/data/map_<id>.json`.
2. Register the id in `MapData.MAPS` (`name`, `path`). The lobby selector and `MatchBuilder` pick it up automatically.
3. Add the id to nothing else: run `tests/integration/map_test.gd` (it iterates `MapData.MAPS`) and
   `tests/integration/smoke_test.gd -- --map=<id> --seconds=600`.
4. Keep the contract the engine relies on: lane 0/1/2 = top/mid/bot, polylines start at team 0, structures symmetric by lane
   fraction (`s0 + s1 = 1`), `spawn_points[team][2]` close to the throne, fountain at least 8 u behind the throne.

## Canyon layout

```text
   (-84,-84)                         TOP lane (上路)                        (84,-84)
      +--+-------------------------------------------------------------+
      |  \~~river~~  /                                       T jungle  |
      |   \~~~\    /  (-61,-61) bridge                     (team 1)  B1|  B1 = team 1 base (70,-70)
      | W  \ [魔]                                           ________.-'|
      | jungle \~~~\          mid lane (中路)       _.-----'     E     |
      | (team 0)  \~~~\   _.-----------------------'        jungle    |
  上  |           ____\~~~(0,0) bridge~~~~~~~~~                (team 1)  |  下
  路  |    _.-----'     \~~~\                                           |  路
      |  B0              \~~~\  [兽]                                    |
      | S jungle           \~~~\ (34,34)   (61,61) bridge             |
      | (team 0)             \~~river~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~ |
      +--+-------------------------------------------------------------+
   (-84,84)                          BOT lane (下路)                        (84,84)
   B0 = team 0 base (-70,70);  [魔] = 魔王 pit (-34,-34);  [兽] = 深渊巨兽 pit (34,34)
   top lane: B0 -> up the left edge -> across the top edge -> B1
   bot lane: B0 -> along the bottom edge -> up the right edge -> B1
   mid lane: B0 -> straight diagonal through (0,0) -> B1       river: NW corner -> SE corner (other diagonal)
```

* Bases sit in opposite corners; both are 198 u apart in a straight line (37 s for a hero).
* Three lanes: top (left edge, then the top edge, 232 u), mid (the diagonal, 164 u), bot (bottom edge, then the right edge, 232 u).
  Top and bot are mirror images across the main diagonal; the whole map is also point-symmetric (team 0 <-> team 1).
* The river is perpendicular to the mid diagonal (the other diagonal, with a gentle meander, 11 u wide). The three lanes
  cross it on bridges: mid in the centre `(0,0)`, top at the north-west corner `(-61,-61)`, bot at the south-east corner `(61,61)`.
* Objective pits sit in the river 48 u from the centre on either side: **魔王 (boss) north-west `(-34,-34)`**,
  **深渊巨兽 (beast) south-east `(34,34)`** — each is 107 u from either base, so neither team owns one.
* Four jungle wedges (each with 3 small camps and 1 buff): W (team 0, top-lane side), S (team 0, bot-lane side),
  T (team 1, top-lane side), E (team 1, bot-lane side). Team 0 has `buff_light` in W and `buff_fury` in S; team 1 the
  point-reflection (`buff_light` in E, `buff_fury` in T).
* Towers per lane: outer at 28 % of the lane, inner at 19 %, seal at 10.5 %; two nexus towers beside the throne; the
  fountain pad is 11 u behind the throne towards the corner (r 4.4).

## Distances and travel times

Minion speed 3.2 u/s (`match_balance.json -> minion.speed`), hero 5.4 u/s. Waves spawn at 3 % of the lane
(`minion_s`) and walk towards each other, so they meet at the middle of every lane (the map is symmetric).

| lane | length classic | length canyon | wave full walk (classic / canyon) | waves meet after | hero full lane (classic / canyon) |
|---|---|---|---|---|---|
| 上路 top | 131 u | 232 u | 38 s / 68 s | 19 s / 34 s | 24 s / 43 s |
| 中路 mid | 104 u | 164 u | 30 s / 48 s | 15 s / 24 s | 19 s / 30 s |
| 下路 bot | 131 u | 232 u | 38 s / 68 s | 19 s / 34 s | 24 s / 43 s |

Mid lane is 1.58x the classic one, the side lanes 1.77x. Side lanes meet at 1/2 and mid at 1/2 of their lengths.

Return / recall (`base_point` -> outer tower of the lane, hero 5.4 u/s):

| lane | classic | canyon | ratio |
|---|---|---|---|
| 上路 | 42 u = 7.8 s | 81 u = 15.0 s | 1.9x |
| 中路 | 36 u = 6.7 s | 60 u = 11.1 s | 1.7x |
| 下路 | 42 u = 7.8 s | 81 u = 15.0 s | 1.9x |

The river is 11 u wide: a hero crosses it in 2.0 s; a wave in 3.4 s. A hero walking from a base to either pit covers 107 u
(20 s). Crossing the whole map base-to-base in a straight line takes 37 s.

## Notes

* Nothing collides with the jungle props (the game has no unit collision); walls are visual and gaps are kept at every camp
  corridor, lane exit and base.
* The fog / vision radius is global (`vision`, 15 u) and works unchanged on the larger map; the Compatibility renderer
  allows 8 lights per mesh, so ground tiles and lane strips are short (10 u) and props are batched per 28 u cell.

## Verification (headless AI-vs-AI, `smoke_test.gd -- --map=<id> --ai-player`)

| map | match length | kills | towers lost (team 0 / team 1) | neutrals |
|---|---|---|---|---|
| classic | 801 s (13.4 min) | 29 : 47 | 3 / 5 | 1 beast, boss spawned |
| canyon | 1326 s (22.1 min) | 47 : 30 | 6 / 4 | 2 beasts + 1 boss slain, 16 camps cycling |

On the canyon all three lanes see waves meet and fight (progress per lane reaches 0.3 / 0.5 / 0.7 of the lane), heroes reach
all lanes and the jungle, and the match ends by nexus destruction. Evidence screenshots: `production/qa/evidence/map_canyon/`.
Run the data validation with `godot --headless --path . --script res://tests/integration/map_test.gd`.
