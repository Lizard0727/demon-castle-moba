# Meta UI (lobby, shop, queue, draft, loading, results, settings)

Code lives in `src/meta/`; `src/core/main.gd` is only a bootstrap that creates `MetaFlow`.
Tuning (prices, xp curve, reward formulas, timers, summoner spells, tips) is in `assets/data/meta_config.json`.
Heroes, items and AI levels are read from `hero_roster.json`, `item_catalog.json`, `ai_levels.json` - no ids are hardcoded.

## Flow
`MetaFlow` states: MAIN_MENU -> (PRACTICE_SETUP | QUEUE -> MATCH_FOUND) -> DRAFT -> LOADING -> IN_MATCH -> RESULT -> MAIN_MENU
(plus HEROES / HISTORY / PROFILE sub-screens). In IN_MATCH it creates `Arena` + `Hud` under its parent, calls
`arena.start(config)` (MatchConfig) and listens to `arena.match_ended(result)` (a Dictionary; an int winner is also accepted).
After the result screen the arena and HUD are freed. `main_node._start(hero_id)` still works (practice match, no menus).

## Files
- `profile_store.gd` ProfileStore: `user://profile.json`, `shared()`, `owns/buy_hero/add_rewards/compute_rewards/level_progress/hero_mastery`.
- `match_builder.gd` MatchBuilder: `make_lobby`, `finalize` (-> MatchConfig), `validate`, `normalize_result`, `fake_result`, `weighted_ai_level`.
- `bot_names.gd` BotNames: player-like AI usernames from `assets/data/bot_names.json` (`MatchBuilder.random_name` uses it).
- Lobby 好友 column + 组队: my friend code, 邀请 on online friends, party box (队伍 n/5, 离开); while grouped the leader's
  mode cards read 组队匹配 / 组队排位 and members wait ("等待队长"). Flow in `meta_flow.gd` ("组队"), protocol in docs/netplay.md.
- `MetaUI.toast`: a new toast replaces one still on screen (same spot, never two overlapping).
- `meta_data.gd` MetaData, `meta_ui.gd` MetaUI (palette, Theme, textures with placeholders), `widgets/` (MetaButton, MetaPortrait, ...), `screens/` (one file per screen).
- `settings_panel.gd` SettingsPanel, `pause_menu.gd` MetaPauseMenu.
- Shaders: `assets/shaders/ui_meta_bg.gdshader` (fog + embers), `ui_feather.gdshader` (art edge fade).

## Demos
Append the user args after `--`:
- `godot --path . -- --result-demo` (or `--result-demo=lose`)
- `godot --path . -- --meta-demo=<menu|heroes|queue|found|draft|loading|practice|history|profile|settings>`
Tests: `godot --headless --path . --script res://tests/integration/meta_test.gd`.

## SettingsPanel (menu or in-match)
```gdscript
var p = SettingsPanel.new()
add_child(p)            # any Control/CanvasLayer parent; process_mode is ALWAYS
p.closed.connect(func(): print("saved"))
p.open()                # tabs: 声音 / 画面 / 按键 / 游戏; open(2) jumps to the key tab
```
Changes apply immediately (`Settings.apply_audio()` / `apply_display()`) and are saved on close.

## MetaPauseMenu (wire into Hud / Arena)
```gdscript
var pm = MetaPauseMenu.new()
add_child(pm)                          # Esc toggles it and pauses the tree
pm.surrender_requested.connect(func(): arena.surrender(arena.player_team))
pm.quit_requested.connect(func(): flow.cleanup_match(); flow.goto_menu())   # quit without result
```
`pm.open()/close()/toggle()`, `pm.handle_escape = false` to disable the Esc handling, `pm.allow_surrender = false` to hide the button.
The tree must not be paused by anything else while it is closed (it restores the previous paused state on close).

## Audio buses
`Settings.apply_audio()` creates Music / SFX / Voice buses under Master. Menu audio is routed to them by MetaFlow;
`AudioFx` instances created elsewhere (Arena) still play on Master until their players get `bus = "SFX"` / `"Music"`.

## 信箱 (Mailbox)
Main-menu top-bar button with unread badge -> `MetaMailboxScreen` (state `MetaFlow.State.MAILBOX`, Esc/back returns to the menu; the 英雄任选箱 picker and its dialogs close first). Details, data and tests: `docs/mailbox.md`.
