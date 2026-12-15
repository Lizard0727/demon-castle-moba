# AI lane / role system

AI heroes play a lane (深渊路 top, 祭坛路 mid, 海潮路 bot), the jungle (拾荒者) or support (守灯人). Every number is in
`assets/data/ai_roles.json`; the code is in `src/ai/`.

| File | Job |
|---|---|
| `ai_roles.gd` | JSON access, class -> lane scoring, conflict-free team assignment, tier lookup, bot draft weight |
| `team_brain.gd` | One "director" per team (arena meta `ai_tb_<team>`): what was seen of the enemy, who may leave a lane, the beast / boss call and its members, support openers, history log and counters |
| `role_ai.gd` | The plan of one hero for its role: `plan(u, tb)` returns `{mode, goal, target?, why}` or `{}` |
| `push_ai.gd` | Push / siege layer: per-lane tower evaluation, group push plan, defence calls, siege / wait / dive / retreat orders (section 4) |
| `fight_ai.gd` | Teamfight / map-awareness layer: fight tracking, power balance, help requests, join / retreat decisions, group fight calls, focus fire, post-fight conversion (section 5) |
| `hero_ai.gd` | Brain (fight, recall, shop, skills, orders); asks `RoleAI.plan` after its fight / recall / player-order checks |

`ai_roles.gd`, `team_brain.gd`, `role_ai.gd`, `push_ai.gd`, `fight_ai.gd` have no `class_name` (no class cache entry); other files `preload` them.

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

## 4. Push and siege (`push_ai.gd`, json `push`)

Rule it plays around: heroes deal only `no_minion_hero_dmg_mult` (30 %) of their damage to a tower while no friendly minion is in the
tower's range, towers hit heroes hard and shoot minions first. The AI therefore pushes **with** the wave
(`Arena.tower_has_friendly_minion`, local fallback `PushAI.minions_at`).

**Team level** (`TeamBrain.tick` -> `PushAI.update`, every `tick` s, stored in `tb.push_lanes / push_plan / defend / push_state`):
* Per lane the first attackable enemy structure is found (outer tower, inner tower, seal, then - lane open - the nexus towers and the
  throne) and scored: `tier_value` + low hp + own minions at it - enemy minions + share of enemy heroes dead (respawn timers) - enemy heroes
  seen near it + allies near + fight won (recent enemy hero deaths minus own, `win_window`) + boss blessing / beast stacks + shadow lord on
  that lane + level lead + stall relief (nothing destroyed for `stall.grace` s -> braver, so matches end).
* The best lane becomes the **group push** (`push_plan`) when score >= `levels.<tier>.start - 0.3 * aggression` (and after `min_time`);
  it drops below `start - hysteresis`, another lane replaces it only by `switch_margin`. Members (`group_max` 2-4, +1 for the shadow
  lord's lane): the lane owner first, then mid / jungle / support by `role_weight` and closeness; hp >= `member_hp`, not in an objective
  "go". State `gather` (walk to the staging point) -> `siege` (enough present, or `gather_timeout`).
* **Defence** (`tb.defend`): enemy heroes (or the enemy shadow lord) at an own structure with enough threat (heroes, minions, recent hits,
  low hp) call defenders by tier priority (`defend_tier_value`: throne > nexus > seal > inner > outer); nearest allies by ETA, each tier
  answers with chance `levels.<tier>.defend`; group members finish a tower that is nearly down (unless seal / nexus / throne).

**Hero level** (`RoleAI.plan` -> `PushAI.plan_priority`, then `PushAI.plan` after the discipline roll):
1. `tower_retreat`: inside an enemy tower's range with no friendly minion (and no dive) -> walk back to the staging point; with minions but
   targeted at hp < `retreat.siege_hp` -> back as well. `RoleAI.allow_fight` refuses trades under such a tower; `HeroAI._safe_progress` keeps
   default lane play just outside tower range.
2. defence member -> stand between the tower and the attackers (`defend`).
3. group member -> `siege` (mode `objective`, target = the structure) while >= `siege_min` friendly minions (the shadow lord counts) are in
   range (seals and the throne need none), else `siege_wait` at the staging point: `stage_gap` outside the tower range, `wave_back` behind the front
   minion (escort the wave), and `siege_hold` when enemy heroes near the tower outnumber the allies. Supports escort the lead.
4. `dive`: only for tiers with `dive`, no enemy hero near the tower, >= `dive.min_dead` enemies dead and the estimated time to kill the tower
   at 30 % damage <= the shortest respawn timer + `slack`.
5. Solo siege (`solo`): a laner whose own wave (>= `solo_min` minions) is at its lane's tower and no enemy hero near, after `solo_time`;
   `split` tiers keep doing it while the group pushes elsewhere.

Tiers: `push.levels` (aggression, start, group_min / group_max, solo, split, defend, dive, lord, siege_min); `afk` has `aggression 0`.
Debug: `tb.stats` has `pushes, defends, dives, siege_ticks, tower_kills`; `tb.history` logs `push`, `push_state`, `push_end`, `defend`, `defend_end`, `dive`.

## 5. Teamfights and assists (`fight_ai.gd`, json `teamfight`)

`FightAI.update(tb)` runs every director tick (0.4 s); `FightAI.plan(u, tb)` is called from `RoleAI.plan` right after the push layer's tower
retreat / defend orders and before objective calls; `RoleAI.allow_fight` asks `FightAI.avoid`.

1. **Fights.** Allies that were hit by a hero / tower / boss / beast / shadow lord in the last `combat_secs`, or see an enemy hero within
   `engage_radius`, are clustered (`cluster_radius`) into fights. Fight ids persist across ticks (`match_radius`) and are resolved
   `settle` seconds after they end as won / lost by the team-kill difference. Player "danger" pings (`ping_types`, `ping_life`) become requests too.
2. **Power balance.** `AiRoles.power(hero)` = hp share x level / item growth x ult-ready / cc bonuses (`power`). A fight's balance is
   allied / enemy power, plus tower bonus (`tower_bonus`: enemy tower bare / escorted, own tower), objective power (boss / lord) and seen
   reinforcements nearby (`reinf_*`). Urgency and value make the request: how bad it is, and what is at stake.
3. **Help decision** (`_plan_help`, only after `help.min_time`, never for heroes holding an objective call): after the tier's `react` delay,
   a hero joins when ETA <= `max_eta` and the balance it sees (with `misread` noise) is above `min_balance + far_penalty * eta/max_eta -
   urgency_relief * urgency + lane duty` divided by the role weight (`help.role`: support / jungle join most, top least). Laners keep
   `lane_duty` when their tower is under pressure. Tiers add `late` arrivals and `overcommit`.
4. **Avoid / retreat.** If the balance is below `lost_balance` (or the hero is low) the hero stops fighting (`avoid`) and walks to the
   nearest own tower (`fight_retreat`, sticky `retreat_until`); tiers with `disengage` do it earlier. Nobody joins a fight judged lost.
5. **Group fight call** (wipe, `wipe`): from `wipe.min_time`, when >= `min` enemies are seen within reach and our power is >= `adv` x theirs,
   the director picks members by ETA, stages them (`stage_dist`), then releases them with a stance-dependent delay (`stance_delay`:
   front 0, peel, back, flank around the enemy). Focus fire (`pick_focus`) picks one target per call, ults are staggered (`combo_delay`, hero
   brain key `fight_ult`). Ends on no members / win / lost / target lost / `max_life`, `cooldown` before the next call.
6. **Conversion.** After a won fight with >= `convert_min_dead` enemies dead (after `convert_min_time`) `PushAI.convert` forces a push plan at
   the closest enemy tower for `convert_secs`, so the respawn window is spent on towers.
7. **Tiers.** `teamfight.levels` (`help`, `react`, `late`, `late_secs`, `overcommit`, `misread`, `disengage`, `focus`, `combo`, `wipe`,
   `convert`); `afk` has `help 0`. Nothing about tiers is shown in the UI.

Debug: `tb.stats` has `fights, fights_won, fights_lost, helps, retreats, wipes, wipe_wins, conversions`; `tb.history` logs `fight`, `assist`,
`wipe_call`, `wipe_go`, `wipe_end`, `convert`.

Skill learning: bots (`Unit.auto_learn`) take R when unlocked, then one point in every basic skill (hint order `skill_order`, else Q W E)
before maxing any, so E exists by level 3 - 4.

## 6. Debugging

`TeamBrain.history` (array of `{t, kind, ...}`) logs openers, calls, call state changes, ganks, roams, steals; `TeamBrain.stats`
counts them. `brain["why"]` of a hero holds the reason of its current mode. Both are printed by the test with `--report`.

## 7. Test

`tests/integration/ai_roles_test.gd` (headless, accelerated): `godot --headless --path . --script res://tests/integration/ai_roles_test.gd -- [--seconds=480] [--level=normal|noob|pro|mixed] [--opener=jungle_help|protect_adc] [--map=canyon] [--report] [--trace=<slot>] [--full]`.

Asserts: static assignment and draft fit, one hero per lane per team, >= 60 % lane (jungler: jungle, support: next to an ally or in
its lane) share per hero, the support performs its opener (>= 50 % of the first 90 s next to the target), the jungler is at the
beast / boss pit in the window around the spawn (or the team backed off because it was outnumbered), calls and ganks happen, nobody
is stuck, no SCRIPT ERROR (via `OS.add_logger`). `--full` plays a whole match and prints averages, tower kills per team per minute,
the game length and whether the nexus decided it. `--push` runs the staged push scenarios: `won_fight` (4 enemies dead, own wave at the enemy
mid tower: it must be taken), `no_suicide` (heroes inside an unescorted tower's range leave and take almost no damage), `defend` (enemy at an
own tower: >= 2 allies rotate). Push / defend time counts as "in zone" for the lane-share check.

`--fight` runs the staged teamfight scenarios: `assist` (2v3 at a lane: the jungler arrives within 15 s, a far support within 35 s),
`lost_fight` (outnumbered allies retreat, <= 3 deaths), `wipe_convert` (4 enemies dead: a group fight call happens and a tower falls within
45 s). The `--full` report also prints per-team teamfight counts (won / lost), helps, retreats, group fights, conversions, deaths per hero
and assists per kill. The default run also checks that every bot with level >= 4 has learned E.

## Jungle assist pacing (v0.9.2, `support.jungle_assist`)

Supports (and mids if listed in `roles`) ASSIST the jungler, they no longer free-hit camps. `RoleAI._jungle_assist`: a helper visit starts only
while the jungler's `jungle` mode target is a camp within `camp_radius` (9 m) of the jungler; at most `max_helpers` (1) helper per camp; a visit ends
when the camp dies, the jungler moves on, or after `visit_secs` (16 s), then `cooldown` (22 s) before the next one (40 % of it if the camp simply died).
Outside a visit `neutral_ok` stays false, so the helper never auto-targets camps (never solo-farms, also not before 120 s); it keeps following the
jungler at the opener distance instead. Mid helpers additionally need `tb.leave_ok` (own wave cleared). The jungler's own camp clearing is untouched.
Reward side: `jungle.assist` in match_balance (see docs/jungle.md) transfers a helper's last hit to the jungler during the first 120 s.
Test: `ai_roles_test` prints `camps: ...` and checks non-junglers are credited with <= 1 camp before 120 s and the jungler >= 6.
