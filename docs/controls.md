# Controls (desktop; touch is unchanged)

## Scheme (Settings > Game > 操作方式, `control_scheme`)
| value | name | left click | right click |
|---|---|---|---|
| `lol` (new default) | 左键移动 / 右键攻击 | walk to the point (never attacks, even over an enemy) | attack the enemy under the cursor (locks it, red mark); empty ground = walk |
| `classic` | 经典（右键移动与攻击） | walk, or attack an enemy under the cursor | same as left |

Existing settings files without `control_scheme` are migrated to `classic`; new players get `lol`. Touch mode ignores the setting
(`Settings.lol_controls()` is false there).

## Attack-move (走 A, action `attack_move`, default **A**, rebindable; A was free)
* **A, then left click on the ground** (both schemes). While A waits: a thin red ring (radius = `controls.amove_cursor_radius`)
  with a cross follows the cursor (`AttackMove.Hint`) and the mouse cursor is a cross. **Esc, X (`cancel_cast`), S (`stop`) or a
  right click cancel** it; the right click then works as an ordinary right click (LoL behaviour). A also drops a skill being aimed.
* **Shift + right click on the ground** = attack-move at once (no A needed).
* Target rule (`src/gameplay/attack_move.gd`, tuning in `match_balance.json` `controls`): an enemy within `amove_cursor_radius`
  (2.2) of the clicked point is attacked at once, the one nearest to the cursor (red target mark as for a right click). Otherwise
  the hero walks to the point (`Unit.amove_point`) and attacks the first enemy that comes within `atk_range + amove_acquire_extra`
  (0.5) on the way (nearest to the hero; heroes, minions, monsters and structures alike, only targetable + visible ones). When that
  target is gone it walks on and keeps looking; reaching the point ends the order. Any other order (move, attack, stop, death,
  madness) clears it.
* Online: a cursor pick is sent as a normal `attack`; a ground attack-move is `{"t": "amove", "p"}` (ClientArena._player_intent diffs
  `amove_point` like move / attack). The host (`NetHost`, validated like `move`) sets the remote hero's `amove_point` and
  `Unit._player_update` picks targets there. Touch mode has no attack-move (unchanged).

## Hold to move (按住持续移动)
A mouse press that results in a **walk** order (lol: left click, or right click on empty ground; classic: either button on the
ground) starts a hold (`Arena._hold_btn`). While that button stays held, the move order is re-issued toward the cursor every
`controls.hold_move_interval` (0.1 s), so online at most ~10 move commands per second (anti-cheat limit is 40). Nothing is re-issued
while the cursor is on the hero's own spot, within `hold_move_min_step` (0.3) of the current goal, or over a HUD control. A button
that can attack (lol right, classic both) that passes over an enemy switches to attacking it **once** and then re-issues nothing
while the cursor stays within `hold_keep_radius` (2.4) of that enemy, so an attack is never cancelled by its own hold. Releasing the
button stops re-issuing; the hero keeps walking to the last point. Pressing on an enemy (an attack order) starts no hold; aiming a
skill, A pending, a camera drag or death end the hold. Touch is unaffected.

## Hero separation (英雄之间轻微碰撞)
`Arena._tick_separation` (host / offline only; ClientArena never runs it, puppets are never moved): every frame, living heroes of
both teams that overlap (distance < `(r_a + r_b) * hero_separation.dist_mult`, hero radius 0.6) are pushed apart along the line
between them at `stiffness` (5) x overlap per second, capped at `max_speed` (1.6 units/s) per hero, so a walking hero (about 4
units/s) still slides past slowly: lighter than LoL. Heroes on exactly the same spot part in a fixed per-pair direction. A hero that
is dashing / displaced (`_disp_left`), airborne, in stasis or channel-rooted is not moved (the other one takes the whole push).
Every push goes through `Arena.clamp_point` (terrain push-out), so nobody is pushed into a wall. Minions / monsters are not part of it.
Data: `match_balance.json` `hero_separation` (`enabled`, `dist_mult`, `stiffness`, `max_speed`).

## Red target highlight
`Arena.focus_target` / `FocusMark` (pooled): red ring on the ground under the target plus a bobbing red arrow above it. Set by an
order that targets an enemy (right click, classic click, attack button). Cleared when the target dies, leaves vision, or any other
command replaces `player.attack_target` (move, stop, new target).

## Skill casting
* Quick cast (`smart_cast` on, default): the skill key casts at the cursor at once; the shape preview flashes for 0.4 s.
* Normal cast (`smart_cast` off): key = start aiming (preview follows the cursor), **left click confirms** (the click is consumed: no
  move), **right click, Esc, X (`cancel_cast`) or the same key cancels** without spending the cooldown. Same rules in both schemes.
* **Hold to aim** (`hold_aim`, 设置 > 游戏 > 长按瞄准, default on; desktop only, touch keeps drag-to-aim): pressing an aimable skill key
  (`at` = dir / point / target / ally / any, incl. the recast half of a two-stage skill) starts a hold (`Arena.hold_idx`). Held < 0.18 s
  (`HOLD_TAP`) = a tap: quick cast on release (smart_cast on) or start aiming (smart_cast off) as before. Held longer: the preview
  follows the cursor and **releasing the key casts at the cursor**. Esc / X (`cancel_cast`) / S (`stop`) / right click while holding cancel
  without casting (no cooldown); the later key release does nothing. Self-cast skills, skills on cooldown / silenced, Ctrl+key learn and
  F1-F5 spells are unaffected (cast / denied on press). The HUD skill buttons are display-only on desktop, so only keys hold-aim.
* Not in the way: clicks over any UI control (shop, minimap, overlays) are ignored by world orders (`gui_hovered_control`); the minimap
  click handler is unchanged; camera drag = middle mouse or Alt + left drag (checked before orders; never started over a HUD panel / the minimap); Space / Y camera keys unchanged.
* Basic-attack range ring (`SkillPreview.show_attack_range`, radius = live `player.atk_range`, so Tindalos' folly form, items and buffs apply at once).
  Setting 显示普攻范围 (`show_attack_range`): `target` (default) = shown while an enemy is locked as the attack target (right click /
  touch select) or while V (`attack_range`, rebindable; C is inspect, Alt is camera drag) is held; `always` = permanently. Touch:
  also while the attack button is held (`Arena.attack_held_fn`). Never drawn while a skill is being aimed (that preview has its own faint ring).

## Skill preview (`src/gameplay/skill_preview.gd`, pooled single node, data driven from the skill dict)
`SkillPreview.describe(hero, skill, aim)` returns kind/range/radius/width/length/angle/center/in_range/color:
point/zone/summon/blink/unit-target = cast-range ring + disc at the cursor clamped to range; line / projectile (dir) = rectangle
`width x range`; dash = rectangle `dash.dist` + landing disc; burst with `cone` = sector (angle, radius); self burst/zone/channel =
disc around the hero. A very faint thin ring (alpha <= 35%) shows the basic-attack range while aiming. Look = "UI guide" (faint fill ~11%, thin crisp outline, dashed double ring for cast range; shader `assets/shaders/ui_guide.gdshader`, palette in `assets/data/ui_style.json`, never additive like skill VFX). Colour: physical amber-steel, magic violet, true white,
heal/shield green (ally-target marker only), utility pale gold; **out of range** = desaturated red-grey **dashed** outline + "超出范围" label. Setting 范围指示透明度 (`guide_opacity`, 50%-150%) scales every indicator incl. the touch aim guide and target ring; low effects quality drops the soft edge / inner ring.

## Passive HUD (`passive.hud`, see docs/skill-schema.md v4 section)
`passive.hud = {kind: meter|stacks|cooldown|state|passive, max?, color?, label?, when?}`; defaults come from the passive type
(`PassiveInfo.default_hud`). HUD slot (`HudPassive`, above the HP orb; bottom strip in touch layout) shows name, bar / pips /
cooldown, active-form highlight and a hover / long-press tooltip; meter/stacks/cooldown passives also get a small world meter above
the own hero (`PassiveMeter3D`). Always-on passives get a plain "被动 · 常驻" badge. Online: `SkillExt.net_state` carries stacks (`ps`),
n-th attack counter (`pn`), cooldown (`pc`) and the passive-key wait (`pw`), meter already in `m`.

Stateful passives with a HUD entry (tests/integration/passive_hud_test.gd asserts every stateful type has one): meter = tindalos
(痴愚), hastur (狂热 + T disguise ready); stacks = harold (层数), n-th attack counters = lila gideon jasper bram isabeau lucan brannoch
hollis morwen tamsin; cooldown = viola ezra mirel maelis; state = thorne (low-sanity armour). Badge only: aldric nyx selena orrin mara
gregor sevrin.

## Camera (desktop)
* **No drift** towards the move direction: the camera follows the hero, or sits where the player put it (drag, minimap, edge pan)
  until Space (`center_cam`) / Y (`cam_lock`).
* **Edge pan** is an option again (设置 > 游戏 > 镜头贴边滚动, `cam_edge_pan`, **default off**; a new key: the old removed
  `camera_edge_pan` value in old settings files is ignored). When on and the camera is not locked (Y), the mouse within
  `controls.edge_pan_margin` (2.5% of the window's short side, min 2 px) of an edge pans the camera at `controls.edge_pan_speed`
  (16 units/s) x 视角灵敏度, diagonally in corners, detaching it from the hero until Space. Never while the mouse is over a HUD
  control, outside the window (OS mouse-exit notification) or the window is unfocused, during a camera drag, or in touch mode
  (`Arena.tick_edge_pan`).
* **Zoom**: mouse wheel (not over a HUD panel) between `Arena.CAM_ZOOM_MIN` 0.85 and `CAM_ZOOM_MAX` 1.75; default `cam_zoom` 1.3
  (the old view was 1.0: camera distance +30%). Touch has no wheel zoom.
* **Drag sensitivity** `cam_sensitivity` (设置 > 游戏 > 视角灵敏度, 0.5x-3x, default 1.8x, persisted) multiplies middle-drag /
  Alt + left drag, edge pan and the touch one-finger drag (`Arena.cam_gain()`, `cam_pan_screen(from, to, gain)`). There are no keyboard pan keys.
* **Minimap peek** (desktop): left press on the map jumps the camera there without touching the hero's orders; dragging over the map
  scrubs; releasing after a short click (< 0.3 s) leaves the camera detached until Space / Y, releasing after a hold snaps back to the
  hero. A locked camera (Y) is unlocked by a peek. **Right click on the map still moves the hero** (existing behaviour, kept). The old
  left click "小心" ping on the corner map was replaced by the peek; the command map (large) still pings / commands. Only the drawn
  map rectangle reacts (the margin swallows the click); touch keeps tap = move, long press = ping.

## Quick buy (快速购买, `src/ui/hud_quick_buy.gd`, setting 快速购买提示 `quick_buy`, default on)
LoL / Wild Rift style since v0.12: **no recommended-items strip in battle any more** (the always-on column on the right edge covered
the battlefield; the old setting `show_recommend` is ignored). The full recommended build stays in the shop panel (我的出装 / 推荐
tabs, key P). In battle nothing is shown until the **next item of the loadout is affordable** (gold >= its live price, a free slot or
a ready 合成) and the shop can be used there (`Arena.can_shop`: always with `shop.anywhere`, else at the base / while dead); then a
small card pops up:
* **Desktop**: right-aligned with the bottom bar, just above its item / shop side (bottom 42 design px above the bar top, so it clears
  the "nothing clickable right above the skill keys" strip, the "+" buttons and the 技能点 badge; left of the minimap). A child of the
  bar, so it scales with `hud_scale` (0.8-1.2). 232 x 62 design px.
* **Touch**: centred above the info line over the item row (frame y 500-562), clear of the joystick zone and every touch button.
* Content: item icon (desktop: key badge `1`; 合成 / 部件 tag), name (left) and price (right) on one row (the name is cut with "…"
  before the price), then 2 rows: the stats (short names 攻击 / 攻速 / 冷缩 / 吸血 / 移速, whole stats only) and the `unique` effect
  (or the `desc` flavour text); every row is cut to the card width with "…" (hover = full tooltip).
* **Buy**: left click / tap on the card (on release inside; right clicks are swallowed; the card swallows clicks while it fades out
  after a buy, so a double click never walks the hero), or the key on the badge.
* **Keys** `buy_rec_1/2/3` (default **1 / 2 / 3**, 设置 > 按键) still buy the 1st / 2nd / 3rd next item of the loadout without any
  strip (same rules as before; `HudRecommend` is now a logic-only node that keeps the build order). The card shows the first
  affordable one, so its badge is usually 1.
* Which item: the one already shown while it stays affordable, else the first affordable one in loadout order. No flicker: affordable
  for 0.35 s before it fades in (0.18 s), fades out at once (0.12 s) when gold runs short, after a buy (the next item pops after the
  delay), while the shop panel is open, **while recalling** (the 回城中 bar sits there), with the setting off or once the match is over.
* Gold short: nothing is shown at all.
tests/integration/quick_buy_test.gd checks the layout at 0.8-1.2, timing, click / key buying, recall / shop / setting hiding and that
every catalog item's text fits; touch_test checks the touch card against the joystick and buttons and that a tap buys.

## Tests
`tests/integration/controls_test.gd` (schemes, aiming, previews) and `tests/integration/controls_feel_test.gd` (attack-move target
choice / on the way / cancel / host command / client intent, hold-to-move re-issue + throttle + no attack cancel, hero separation
(gentle, no overlap after ~1 s, dashing hero fixed, no wall push), visual-only hit stop, edge pan only when enabled).
