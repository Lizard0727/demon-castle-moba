# 铭文徽记

Data: `assets/data/runes.json`. Code: `src/meta/runes.gd` (pure helpers), `src/meta/screens/rune_screen.gd` (大厅「铭文」页),
`ProfileStore` (`data["runes"]`, `rune_entry` / `rune_loadout` / `set_rune_gems` / `add_rune_xp` / `buy_rune_xp`),
`Arena.apply_rune` + `Unit.rune_bonus` / `Unit.rune_passive`. Test: `tests/integration/rune_test.gd`.

## Rules
- One rune per lane: 深渊路 战士铭文, 祭坛路 秘术铭文, 海潮路 射手铭文, 拾荒者 拾荒铭文, 守灯人 守灯铭文.
- A hero uses the rune of the lane it is assigned in the match (`brain.role`; re-applied after `AiRoles.apply_team`).
  Nothing is picked in hero select.
- Level 1..40. `main` stats grow linearly (value at level L = main × L / 40).
- Each rune holds 1 effect gem and 2 different stat gems; gems unlock at a rune level (`unlock`) and are free to swap.
- Effect gems are ItemPassives passives with ids `rune_*` (so they stack with item passives of other ids); stat gems and
  main stats are added to `item_bonus` like item stats (cdr still capped by `hero.cdr_cap`).
- XP: after a match the lane the player was assigned (`result.players[].role`) gets
  `match_base + win_bonus + per_minute × minutes` (× `rewards.mode_mult`, practice 0.5). Level n → n+1 needs `base + per_level × n`
  (1 → 40 ≈ 10 140 xp, ~90 matches). 1 精粹 = `essence_xp` rune xp.
- Bots: rune level from `bot_levels` by AI level, random unlocked gems (seeded by match seed + slot, `MatchBuilder.bot_runes`).
- v0.12.3 cap (all modes): a bot's rune level is at most the human's level for their hero's lane + `bot_over_player` (5);
  in rooms the highest human counts (`MatchBuilder.cap_bot_runes`, called by `finalize`, `MetaFlow._add_player_runes` and
  `NetSession.host_start`; gems re-legalised with `Runes.fix_choice`). Configs with no human loadout (sims, tests) are not capped.
- Online: clients send their loadout with `c_set_runes` after `c_hello`; the host keeps it on the roster entry and puts it in the
  MatchConfig. The host's own runes are added by `MetaFlow.start_match`.
- MatchConfig: player key `runes` = `{lane: {level, effect, stats: [id, id]}}`. No key = no rune (old configs, tests, sims by default).
  `"no_runes": true` in the config switches runes off for a whole match.

## Balance sims
`tools/balance/match_sim.gd -- --runes=none|bot|N --rune_side=both|0|1 --rune_lanes=top,mid`.
