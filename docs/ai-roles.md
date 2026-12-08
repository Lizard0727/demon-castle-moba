# AI lane / role system

AI heroes play a lane (深渊路 top, 祭坛路 mid, 海潮路 bot), the jungle (拾荒者) or support (守灯人). Every number is in
`assets/data/ai_roles.json`; the code is in `src/ai/`.

| File | Job |
|---|---|
| `ai_roles.gd` | JSON access, class -> lane scoring, conflict-free team assignment, tier lookup, bot draft weight |
| `team_brain.gd` | One "director" per team (arena meta `ai_tb_<team>`): what was seen of the enemy, who may leave a lane, the beast / boss call and its members, support openers, history log and counters |
| `role_ai.gd` | The plan of one hero for its role: `plan(u, tb)` returns `{mode, goal, target?, why}` or `{}` |
| `hero_ai.gd` | Unchanged brain (fight, recall, shop, skills, orders); asks `RoleAI.plan` after its fight / recall / player-order checks |

`ai_roles.gd`, `team_brain.gd`, `role_ai.gd` have no `class_name` (no class cache entry); other files `preload` them.

## 1. Lane assignment

* Score of a hero for a lane = sum over the tokens of its `role` string (`法师/控制`) of `pos_weights[i] * class_lanes[token][lane]`,
  plus `roster_lane_bonus` when the roster's own `lane` equals the lane. Class mapping: 战士/坦克 -> top, 法师 -> mid, 射手 -> bot,
  刺客/拾荒 -> jungle, 辅助/治疗/守灯/护盾/控制 -> support.
* `AiRoles.assign` tries every permutation for the team's AI heroes and keeps the best total, so a team always has exactly one
  hero per lane. Humans (`is_player`, `remote_human`) keep the lane Arena gave them; the AI heroes fill the rest.
* `TeamBrain.of` applies it at the first AI tick (arena time < 5 s): sets `brain.role`, meta `ai_role` (survives `Unit.revive`, which
  clears the brain), `unit.lane`, `spawn_index` and the spawn position. Arena itself is unchanged.
* Draft: `MatchBuilder.pick_bot_hero(rng, taken)` now weights the pool with `AiRoles.draft_weight`: heroes that fit a lane the team
  still lacks are strongly preferred (`draft_fit_floor`, `draft_fit_power`). Signature unchanged, so draft screen, quick start and
  net lobby get it for free.

## 2. In-match behaviour

Decision order inside `HeroAI._think`: mistakes -> recall (low hp / gold) -> player orders -> fight (laners decline fights further
than `lane_leash` from their lane) -> **role plan** -> default lane farming.

**Calls and groups (`TeamBrain`)** - the jungler (else support, else mid) is the caller. `lead_min..lead_max` seconds (scaled by the
caller's tier `call_lead`) before a beast / boss spawns, a call starts: ping `objective` (only for the human's team), members are
picked by `group_priority` + closeness, laners only when their lane allows (`leave_ok`: hp, wave cleared, own tower safe, no enemy
hero near, and not more than `max_off_lane` of their time spent off the lane). Members walk to the staging point (`stage_dist`
toward their base); jungle / support go at once, laners when `eta <= travel + laner_margin`. State `go` (enough members present) =
attack the objective. Calls are dropped when the enemy outnumbers the team at the pit, or after `call_life_after_spawn`. A team
only commits to the fight with probability `0.3 + 0.7 * objective` (ai_levels.json) per spawn; otherwise the call expires after
`no_commit_life`.

**Laners** - farm / trade / push in the lane (existing farming code). They push when the lane opponent is dead. Mid (and tiers with
`roam_mid`) roams to a side lane whose ally laner has enemies close or a weak enemy laner, after its wave is cleared, for
`roam_return_secs`. Calls are answered only when `leave_ok`.

**Jungle** - route over own-side camps (cost = travel + respawn wait, buff camps first). After `gank_min_time`, level and
`camps_before_gank` cleared camps it picks a gank lane: low enemy hp, pushed / overextended enemy, ally laner near, enemy skill and
summoner cooldowns (`cd_aware` tiers), minus distance, unseen and recently-ganked penalties; quality blends with randomness by
`gank_skill`. Gank = walk to the target, fight, give up after `gank_timeout`. Tiers with `steal` attack a beast / boss the enemy is
fighting once it is below `steal_hp_ratio`; tiers with `counter_jungle` raid enemy camps when the enemy jungler was last seen in a
lane. "Seen" = within vision of any ally unit (no omniscience).

**Support** - opener chosen per match from the hero's kit (`kit_weights`, or arena meta `ai_force_opener` for tests):
* `jungle_help`: for `secs` (90) follow the jungler, hit its camps with it (shared XP), then walk to mid and stay with the mid laner.
* `protect_adc`: stay `follow_dist` from the bot laner (heal / shield / poke through the normal skill code), recall together
  with it (`recall_with_adc`).
After the opener: cycles anchors mid -> bot -> top every `swap_secs`, peels (fights an enemy next to a hurt carry), heals / shields,
and joins calls. The game has no ward system, so "vision play" is the pre-spawn staging at the pit.

## 3. Tiers

`tiers` in `ai_roles.json`, keyed by the ids of `ai_levels.json`:

| key | meaning |
|---|---|
| `discipline` | chance a think follows the role plan; the rest drifts (noob / pig play their role loosely) |
| `call_lead` | 0 = only react to a live objective; 1 = full `lead_max` early calls |
| `gank_skill` | 0 = random gank lane, 1 = scored |
| `counter_jungle`, `steal`, `cd_aware`, `roam_mid` | feature switches |
| `opener` | loyalty to the support opener (re-rolled every 12 s) |

## 4. Debugging

`TeamBrain.history` (array of `{t, kind, ...}`) logs openers, calls, call state changes, ganks, roams, steals; `TeamBrain.stats`
counts them. `brain["why"]` of a hero holds the reason of its current mode. Both are printed by the test with `--report`.

## 5. Test

`tests/integration/ai_roles_test.gd` (headless, accelerated): `godot --headless --path . --script res://tests/integration/ai_roles_test.gd -- [--seconds=480] [--level=normal|noob|pro|mixed] [--opener=jungle_help|protect_adc] [--map=canyon] [--report] [--trace=<slot>] [--full]`.

Asserts: static assignment and draft fit, one hero per lane per team, >= 60 % lane (jungler: jungle, support: next to an ally or in
its lane) share per hero, the support performs its opener (>= 50 % of the first 90 s next to the target), the jungler is at the
beast / boss pit in the window around the spawn (or the team backed off because it was outnumbered), calls and ganks happen, nobody
is stuck, no SCRIPT ERROR (via `OS.add_logger`). `--full` plays a whole match and prints averages.
