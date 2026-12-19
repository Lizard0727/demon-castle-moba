# Desktop HUD layout (League-style bottom bar)

Touch layout (`src/ui/touch_controls.gd`, legacy bottom strip in `Hud._build_bottom_touch`) is unchanged. Everything below is the
desktop (mouse + keyboard) HUD. Design space is 1280x720 (`stretch/mode = canvas_items`, so 1080p / 1440p simply scale it; screenshots in
`production/qa/evidence/hud/redesign_*`). Layout constants live in `src/ui/hud_bar.gd` (`HudBar`).

## Bottom bar (centred, 650 x 86 = 11.9% of the height)
| Part | Content |
|---|---|
| Panel 1 (x 0-100) | Stat panel: 攻击 攻速 护甲 魔抗 射程 移速 冷缩 吸血 (live from the hero, tooltip lists them) |
| Panel 2 (x 106-476) | Round portrait (XP ring, level badge, respawn count) - summoner spells D / F (34 px discs, stacked) - skills Q W E R (40 px icon, cooldown sweep, level pips, key badge, "+ F1-F4" learn button above the icon) - HP and sanity gauges with numbers under the skills |
| Panel 3 (x 484-650) | Items as a 3x2 grid, gold, 回城 and 商店 buttons |
| Above the bar | Passive slot (`HudPassive`, left of the skills, x 106-228), the "技能点 N [F5] 一键加点" hint (not clickable) and, only while the next build item is affordable, the quick-buy card (x 418-650, bottom 42 px above the bar, docs/controls.md) |

Other places: minimap bottom right by default (corner setting `minimap_corner` and key N unchanged; never grows into the bar),
score strip top right (K / D / A, 补刀, clock; Tab still opens the scoreboard), objective timers (魔王 / 兽) small at the top centre,
no recommended-item strip (removed in v0.12, LoL / Wild Rift style; keys 1/2/3 still buy the next build items; the build stays in the shop), kill feed under the score strip, chat / event log at the left, buff
strip bottom left, announcements / toasts top centre, recall bar above the bar, tower warning top centre.

## Scale
Setting 界面大小 `hud_scale` 0.8-1.2 (设置 > 游戏). The bar scales around its bottom centre, the minimap around its corner (capped so
it never overlaps the bar), the score strip around its screen edge; the quick-buy card is a child of the bar and scales with it. `HudBar.H` stays <= 12% of 720 at scale 1.

## Anti-misclick rules (checked by `tests/integration/hud_layout_test.gd`)
* Every panel is `MOUSE_FILTER_STOP` (bar plate - gaps included, score strip, quick-buy card, minimap, portrait, stats, slots, cells);
  only pure drawing (labels, gauges, banners) is IGNORE. A click on the HUD therefore never reaches the world (`Hud.blocks_point`).
* >= 6 px (8 design px, 6.4 at 80%) between interactive controls, min hit size 18 px; "+" is 44x20.
* Nothing clickable in the 30 px strip above the skills, nor within 8 px of the minimap; the shop button is on the far side from the skills.
* Buttons (`回城`, `商店`, "+") and the quick-buy card act on **release with the cursor still inside**.
* Minimap: only the drawn rectangle reacts; middle press over it is not taken by the camera; see docs/controls.md for peek rules.

## See further
Camera distance +30% by default (`Arena.cam_zoom` 1.3), mouse wheel zoom 0.85-1.75. Heroes / minions / monsters are drawn at 0.82x
(`Unit.VISUAL_SCALE`, towers / thrones unchanged); collision radius, ranges and skill radii are untouched. Health bars / name tags are
boosted 1.2x (`Unit.BAR_BOOST`).
