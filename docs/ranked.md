# Ranked mode (排位赛)

Local 5v5 ranked ladder against bots. Logic: `src/meta/ranked.gd` (class `Ranked`, pure, unit tested). All numbers:
`assets/data/ranked_config.json`. Screens: `src/meta/screens/ranked_*.gd`. Tests: `tests/integration/ranked_test.gd`.
Screenshots: `production/qa/evidence/ranked/`.

**Online status:** ranked is local only (you + 9 bots). There is no matchmaking server, so ranks are per save file and
the netplay lobby (联机对战) is unranked. A future online version needs a server-side rating; `Ranked.apply_result` is
pure and could run there unchanged.

## Flow
Main menu 排位赛 -> `MetaFlow.start_ranked()` -> `MetaRankedQueueScreen` (rank card, 保星卡 toggle; shows the hero
requirement instead when the gate fails) -> match found (2-4 s, no 「接受」 popup when queueing alone; `meta_config.json` `queue`) -> `MetaRankedDraftScreen` (ban phase, then snake pick) ->
loading -> match (`mode = "ranked"`, config carries `ranked` and `bans`) -> `ProfileStore.add_rewards` applies the
rank change -> result screen (`MetaRankResultCard` animation) -> history entry gets `rank`.

## Entry requirement
Account level first (检讨会改革 P24): 排位赛 opens at Lv.`entry.min_level` (5). Below it the main menu button says
"Lv.5 开放", the card line says 账号 Lv.5 开放（当前 Lv.N）, the dialog explains it (`entry.level_message` /
`entry.level_hint`, button 开始匹配) and the queue screen shows the same panel without the 前往英雄页 button.
`Ranked.gate(owned, level)` returns `kind` = "level" / "heroes" / "". Party members are gated the same way.

Then own at least `entry.min_owned` (4) heroes. Ownership is `ProfileStore.owns()`: the free rotation (`meta_config.json`
`free_rotation.count`, default 6) plus bought heroes, so a default save already qualifies; the gate bites when the free
rotation is shrunk or the roster rules change. Heroes granted by the mailbox 英雄任选箱 (`docs/mailbox.md`) are stored in the same hero list and count. Below the limit the main menu button says "需 4 位英雄" and opens a
dialog (需要拥有至少 4 位英雄才能进入排位赛 + how to get more, 前往英雄页); the queue screen shows the same panel.

## Tiers
9 major tiers, divisions listed IV -> I (lowest first), stars per division, top tier = points ladder.

| # | Tier | Divisions x stars | Colour | Protection | Bans / team | Reward x | AI mix (main levels) |
|---|------|-------------------|--------|------------|-------------|----------|----------------------|
| 0 | 迷雾旅人 | 4 x 2 | `#8d96a3` | no star loss, no demotion | 3 | 1.00 | 菜鸟 / 普通 |
| 1 | 守夜学徒 | 4 x 3 | `#b87a3d` | no star loss, no demotion | 3 | 1.00 | 普通 / 不错 |
| 2 | 提灯守夜人 | 4 x 3 | `#e0b04a` | tier floor (cannot fall out of the tier) | 3 | 1.10 | 普通 / 不错 |
| 3 | 古印持有者 | 4 x 4 | `#a9bccd` | - | 3 | 1.15 | 不错 / 普通 |
| 4 | 低语听者 | 4 x 4 | `#6fb7e8` | - | 3 | 1.20 | 不错 / 有实力 |
| 5 | 深潜祭司 | 4 x 5 | `#38b8a0` | - | 3 | 1.30 | 有实力 / 不错 |
| 6 | 坠星预言者 | 3 x 5 | `#a070e8` | - | 3 | 1.40 | 有实力 / 高手 |
| 7 | 不眠之眼 | 3 x 5 | `#e05a6a` | - | 4 | 1.50 | 高手 / 有实力 |
| 8 | 深渊之主 | points ladder | `#f2d676` | - | 4 | 1.60 | 高手 / 可怕 / 职业 |

Climbing from the bottom to 深渊之主 takes `Ranked.total_stars_to_top()` stars (114 with the shipped numbers).
Ladder tier: win +25 points, loss -20, shown with a pseudo leaderboard place (`ladder_rank`, config `top.ladder_*`).

## Star rules (`ranked_config.json` -> `stars`, `top`)
- Win: +1 star. Win streak >= 3 (from tier 2): +1 extra. Winning MVP (tier <= 6): +1 extra. Max +3 per game.
- Stars above the division cap promote; the overflow carries into the new division. The top division of a tier
  promotes into the next tier.
- Loss: -1 star unless protected, in this order (free protections first): lowest tiers (`protect`); best loser (the best
  scorer of the losing team with score >= 6, tier >= 2); first loss after a promotion (`fresh`); an armed 保星卡
  (consumed only when it actually saves a star). Ladder: best loser pays half the points.
- Loss at 0 stars: demotion to the previous division (cap-1 stars), or the previous tier. Not below a `floor` tier, and a
  tier promotion grants one demotion-guard game that absorbs the first demotion.
- Win and loss streaks are stored (`win_streak`, `loss_streak`). A loss streak of 3 eases the AI one tier
  (`ai.loss_streak_relief`).
- Leaving the ranked draft after the match was found counts as a loss (`draft.dodge_penalty`).
- 保星卡: start 1, max 5, earned from first-reach and season rewards; toggled on the queue screen per match.

## Rewards and seasons
- Match rewards (gold 旧印, xp, essence, mastery) are multiplied by `reward_mult[tier]` (tier at queue time).
- First reach of a tier pays `first_reach[tier]` (旧印, 精粹, 经验, 保星卡) once, ever (`reached` list).
- Seasons: `season.start` + `season.days` (91) define consecutive season ids; names cycle through `season.names`.
  When the profile's season is behind, `ProfileStore.ranked_sync_season()` runs a soft reset (drop 2 divisions, stars,
  points, streaks cleared; `mode: "tier"` drops a whole tier instead), pays `season_end[best_tier]` and +1 保星卡, and
  keeps a summary the main menu shows once.

## Draft (`draft.*`, `bans.*`)
- Low and mid tiers (迷雾旅人 to 深潜祭司) have no ban phase (检讨会, user 2026-12-20: 中低段位不设禁用). 坠星预言者 has 3 bans per team, the top two tiers 不眠之眼 / 深渊之主 4 per team
  (`bans.per_team`; was 5 until the 检讨会 — with 30 heroes, 10 bans + 10 picks left only 10 heroes unused). Bans alternate (a random team starts). The human makes
  `bans.player_share` of their team's bans, an AI teammate the rest.
- Picks follow the snake `draft.pick_pattern` 1-2-2-2-2-1 (first team random), each team's order shuffled; ban timer 15 s,
  pick timer 30 s, a timed-out pick is played by the system. A timed-out ban turn bans nothing (since v0.12.1): a hero
  that was only selected, without pressing 「禁用」, is not banned; the last 5 s of the player's own ban turn show the
  hint 倒数结束前要按「禁用」才算数 (`MetaRankedDraftScreen.BAN_WARN_*`, also in the party lobby). Banned heroes are crossed out and cannot be selected; the
  human can only pick owned heroes minus bans minus teammates' picks; the ban rules never leave the human without a
  usable hero (`bans.protect_pool_min`, bots never take the human's last usable hero).
- Shared hero pool (`draft.shared_hero_pool`, default true; ranked only, casual / practice keep mirror picks): a hero
  picked by either side cannot be picked by the other. The draft is strictly turn-based (bans alternate, picks follow the
  1-2-2-2-2-1 snake, one actor at a time), so no simultaneous conflicts exist; the first-pick team is random. Taken heroes
  are greyed in the grid for both teams with the label 已被我方选择 / 已被敌方选择 (bans keep the red cross). Bots
  (`Ranked.ai_pick` with `shared_pool`) never take a taken hero. A pick is final after confirming (lock). Timeout auto-picks
  the human's most mastered owned hero that is still free. Config check: roster size >= 10 + 2 x bans per team.
- Small-pool fallback: enemy bots (like ally bots) never take the human's last usable owned hero while the human has not
  locked. If bans + enemy picks still leave no owned hero, the ownership check is dropped and the human may pick any free
  hero. The ranked queue shows a warning when the player owns fewer than 4 + 2 x bans heroes.
- AI bans (`Ranked.ban_ranking`): hero power (`Ranked.hero_power`: measured win rate from `power.winrate` when the hero is listed, v0.10.3+; else roster hp / atk) + popularity in the match history + (smartness by tier)
  the human's most mastered heroes and role counters (`role_counters`). Ally AI bans counters to the human's likely pick.
- AI picks (`Ranked.ai_pick`): lane coverage from `hero.lane`, power, counters to the enemy's picks; careless levels
  (noob, pig) are noisy.
- Summoner spell picker (all draft screens): 猎杀 (`only_lanes: ["jungle"]`, `only_roles: ["刺客"]` in summoner_spells.json) is
  selectable for jungle heroes and for every hero whose `role` contains 刺客 (any lane); it is forced on jungle heroes.
  Bots get a legal pair; `fix_choice(..., bot=true)` gives assassin bots 斩杀 (`prefer_roles`, `prefer_chance`) most of the time.
- 斩杀 (execute) is data-driven: `damage + per_level*(lv-1) + missing_pct*target missing HP`, x`mult` below `below` HP, a
  `dash` lunge, `kill_reset` cooldown refund and `kill_haste` on a kill. Test: `tests/integration/summoner_test.gd`.

## Data written to the profile (`profile.json`, key `ranked`, defaults when missing)
`season, tier, div, stars, points, win_streak, loss_streak, best_tier, best_ever, games, wins, shields, shield_armed,
demote_guard, fresh, reached[], pending_season{}`. History entries gain `rank` (the change summary) and mode `ranked`.

## Debug
`godot --path . -- --meta-demo=ranked_queue|ranked_draft|ranked_result|ranked_promo|ranked_lose|ranked_demote`.
Tests: `godot --headless --path . --script res://tests/integration/ranked_test.gd`; screenshots: add
`-- --shots=production/qa/evidence/ranked` and run under `xvfb-run` with `--rendering-driver opengl3`.
