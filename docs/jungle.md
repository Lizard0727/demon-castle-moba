# 打野机制 (jungle rule)

Data: `assets/data/match_balance.json` -> `jungle`. Code: `Arena.has_smite`, `Arena.jungle_dmg_mult`, `Unit.take_damage`
(damage taken), `Unit.deal_damage` (damage dealt), `TowerRings._jungle_hint` (hint).

| key | default | meaning |
|---|---|---|
| `camp_dmg_mult_no_smite` | 0.7 | hero-owned damage to a camp (`kind == "camp"`: small camps, 清明 / 狂怒 buff camps) when the hero has no 猎杀 |
| `boss_dmg_taken_mult_no_smite` | 0.6 | same, vs the two abyss bosses: 深渊巨兽 (`beast`) and 魔王 (`boss`) |
| `boss_dmg_dealt_mult` | 1.4 | damage dealt by `beast` / `boss` to anything on the other team (+40 %) |

* "Has 猎杀" = `smite` is in the hero's `spells` (D / F slots; jungle heroes and assassins can equip it). Heroes with it deal normal damage.
* Applied centrally in `Unit.take_damage` (victim kind camp / boss / beast), so basic attacks, skills, zones, DoTs, thorns,
  item on-hit / true damage and summons (counted as their owner) are all covered. Minions, towers and other neutrals' damage to camps is unchanged. The 魔王之影 (shadow lord) is a lane pusher, not a boss: unchanged.
* Other targets (heroes, minions, towers) are never affected by the no-smite rule.
* AI bots obey the same rules (their spells come from `SummonerSpells.fix_choice`: junglers always carry 猎杀).
* Feedback: a floating `无猎杀 -30%` / `无猎杀 -40%` over the target while the viewed hero attacks it, at most every 4 s
  (host and online clients: only needs replicated `spells` / `attack_target`); also in the buff codex lines of 巨兽 / 魔王 and the news "游戏规则" text.
* Test: `tests/integration/jungle_test.gd`.

## Boss reach gate (`boss_reach_margin`, default 1.5 m)

A hit on 魔王 or 深渊巨兽 is accepted only while the attacking hero (or the owner of the summon / zone / projectile; the
owner's position at the moment of damage) stands within `boss.atk_range + boss.radius + boss_reach_margin` (flat distance).
Otherwise `Unit.take_damage` returns 0 (skills still spend their cooldown) and a throttled (4 s per hero) popup
`需进入魔王攻击范围` is shown (popups are replicated to online clients; the gate is host-side). A blocked hit still sets
`last_attacker`, so the boss aggroes and chases (leash 12 m from its pit; displacement skills ignore bosses). 猎杀 (6 m) is
exempt via `Arena.reach_exempt`. Sourceless / non-hero damage and the shadow lord are unaffected. Bots: `hero_ai` walks into
boss reach before attacking or casting (`Arena.boss_reach_ok`).

## Kill heal (`kill_heal_pct_camp` 0.25, `kill_heal_pct_buff` 0.10, `kill_heal_pct_boss` 0)

`Arena._jungle_kill_heal` (called from `_on_unit_died`): the hero credited with the final blow (a summon's owner) heals that
share of its MAX HP: plain camps 25 %, buff camps (清明 / 狂怒) and the 深渊巨兽 10 %, 魔王 and the shadow lord nothing.
Only the killer heals (assists and teammates do not); a dead killer or a full-hp hero gets nothing extra. A green `+N` popup
(replicated to online clients) and a small green soul VFX mark it. Bots benefit automatically.

## Early-game jungle assist (`jungle.assist`)

Root cause of "supports eat the camps" (investigated v0.9.2): camp rewards were all-or-nothing by LAST HIT. `Arena._on_unit_died` paid the
whole gold, the buff (`kh.add_status`) and the kill-heal to the hero with the final blow; XP was split among everyone in `xp_range`.
The support opener `jungle_help` (`role_ai._plan_support`, 90 s, weight 0.5-0.6 for tank / default kits) set `neutral_ok` and attacked
the jungler's camp whenever it was within 14 m, with no limit, cooldown or "is the jungler actually there" check, and with `neutral_ok`
every camp near the follower was a legal auto-attack target. Any hit that landed last took buff + gold + heal away from the jungler.

Rule (data: `match_balance.json` -> `jungle.assist`): before `early_secs` (120 s), when a camp (kind `camp`, incl. buff camps) dies and the
team's jungler (lane role jungle AND carries 猎杀; alive, within `range` 12 m of the camp, hit it within `recent_secs` 8 s) took part:
* the jungler is credited whoever landed the last hit ("协同"): buff, gold (`camp_gold` bonus included), full xp, kill-heal, monster count;
* the helper (a non-jungler who also hit the camp) gets `helper_xp_pct` / `helper_gold_pct` (15 %) of the camp's xp / gold as a bonus, no buff, no heal;
* the jungler's own last hit with a helper present: jungler keeps all xp (no split), helper still gets the 15 % bonus;
* no jungler nearby / jungler never hit the camp / jungler without 猎杀 / after 120 s: normal last-hit rules.
Beasts, bosses and lane minions are unaffected. `Arena.jungle_assist_pair`, `Arena.is_jungler`, `_reward_for(.., helper)`; `Arena.camp_log` records
`{t, killer, role, credited, buff}` per camp kill (tests / balance).

Hint: a human helper hitting a camp under the rule gets a floating `协同打野：收益归打野` (host-side popup, replicated to online clients,
at most every `hint_every` 6 s per helper). Online: everything is host-authoritative; clients only see the popup / normal reward popups.
Tests: `tests/integration/jungle_test.gd` (transfer, helper bonus, normal after 2:00, no jungler nearby, with / without 猎杀, hint throttle).
