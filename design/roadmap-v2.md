# Roadmap v2 (5v5 / meta game) and module contracts

Owners: gameplay core (arena, skills, AI, map, in-match HUD, PixelFX) = main session.
Meta UI (lobby, hero collection/shop, queue, draft, loading, results, profile) = `src/meta/`.
Announcer voice + sound = `assets/audio`, `assets/data/audio_cues.json` (see "Events").

## Contracts

### MatchConfig (meta -> gameplay)
`Arena.start(config)` where config is a Dictionary:
```
{ "mode": "5v5" | "practice",
  "player_slot": 0,                       # index into players
  "players": [                            # 10 entries (5 per team), team 0 = defenders (left), 1 = invaders
    {"slot": 0, "team": 0, "name": "你", "hero": "aldric", "is_player": true, "ai_level": "",   "spells": ["flash","ignite"]},
    {"slot": 1, "team": 0, "name": "迷雾旅人", "hero": "viola", "is_player": false, "ai_level": "normal", "spells": [...]} , ... ],
  "seed": 12345 }
```
AI levels: ids in `assets/data/ai_levels.json` (afk, noob, pig, normal, good, strong, expert, terrifying, pro).
Pick AI levels with the `weight` field (weighted random); `name` is the Chinese display name.

### MatchResult (gameplay -> meta)
Emitted as `arena.match_ended(result)` (Dictionary):
```
{ "winner": 0|1, "duration": seconds, "player_team": 0|1,
  "players": [ {"slot","team","name","hero","ai_level","level","kills","deaths","assists","gold_earned",
                "damage_dealt","damage_taken","healing","minions","monsters","towers","items":[item ids],"score":float} ],
  "team_kills": [k0,k1], "team_towers": [t0,t1], "dragons": [d0,d1], "bosses": [b0,b1],
  "mvp_slot": int, "first_blood_slot": int }
```
`score` is 0..10 rating computed by gameplay; the result screen derives grade (S+/S/A/B/C/D) from it.

### Events (gameplay -> HUD / announcer)
`arena.game_event(type: String, data: Dictionary)`; types: `kill` {killer_slot, victim_slot, assists:[slots], streak, multikill, first_blood, shutdown, ace},
`tower_destroyed` {team, lane, tier}, `inhibitor_destroyed`, `dragon_slain` {team}, `boss_slain` {team}, `match_start`, `minions_spawn`,
`dragon_spawn_soon`, `dragon_spawned`, `boss_spawned`, `nexus_destroyed` {team}, `player_died`, `player_revived`.

### Profile (meta persistence)
`user://profile.json` via `ProfileStore` (src/meta/profile_store.gd): account level/xp, gold ("旧印"), essence, owned heroes, hero mastery,
match history (last 30), settings (volume, etc). Free rotation of 6 heroes; others bought with gold.

## Stages
1. PixelFX integration (assets/vfx, assets/data/vfx_pixel.json) - main
2. 5v5 three-lane map, jungle, dragon/boss objectives, new mechanics - main
3. Skill system v2 + unique kits for all heroes (+6 new) - main
4. Hero AI v2 (9 skill levels, commands, chat) + minimap overlay/pings/chat - main
5. Meta game screens - subagent
6. Announcer + voice - subagent
7. Tower collapse / nexus explosion / results polish, new items + stats - main
