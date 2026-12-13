extends SceneTree
## In-match HUD test: spell buttons, skill level-up buttons / panel (K), recall bar, tower warning, buff strip + popup + codex,
## inspect panel, scoreboard rows with item icons, shared tooltip. Headless. Exit code 1 on FAIL.
## Run:  timeout 120 $G --headless --path . --script res://tests/integration/hud_test.gd

var fails := 0
var checks := 0
var started := false
var arena = null
var hud = null


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	var auto_before = Settings.get_value("auto_learn")
	Settings.set_value("auto_learn", false)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(4)
	var p = arena.player
	# --- spell buttons
	_check(hud._extras._spell_btns.size() == 2, "two summoner spell buttons")
	p.spells[0]["cd_left"] = 30.0
	await _frames(2)
	_check(is_equal_approx(hud._extras._spell_btns[0].cd_left, p.spells[0]["cd_left"]), "spell button mirrors cooldown")
	_check(hud._extras.spell_tip(0).contains(SummonerSpells.get_spell(p.spells[0]["id"]).get("name", "?")), "spell tooltip has the spell name")
	# --- skill levels / learn buttons
	p.level = 5
	for s in p.skills:
		s["level"] = 0
	await _frames(2)
	_check(p.skill_points() == 5, "5 skill points at level 5 with nothing learned")
	_check(hud._extras._plus[0].visible and hud._extras._plus[1].visible, "learn buttons visible for Q and W")
	_check(hud._extras._plus[3].visible == p.can_learn(3), "ult learn button follows can_learn")
	var before = p.skill_points()
	hud._extras._plus[0].pressed.emit()
	await _frames(2)
	_check(p.skill_level(0) == 1 and p.skill_points() == before - 1, "pressing + learns the skill and spends a point")
	_check(hud._slots[0].level == 1 and hud._slots[2].level == 0, "slot mirrors level (greyed when 0)")
	_check(HudSkillPanel.tip_bb(p, 0, "Q").contains("下一级"), "slot tooltip previews next level")
	_check(HudSkillPanel.tip_bb(p, 2, "E").contains("未学习"), "unlearned tooltip")
	var n0 = HudSkillPanel.level_values(p, 0, 1)
	var n1 = HudSkillPanel.level_values(p, 0, 2)
	if n0.size() > 0:
		_check(n1[0][1] > n0[0][1], "damage grows with skill level")
	_check(HudSkillPanel.role_label(p, 0) != "", "skill role label")
	# --- K panel
	hud._skill_panel.open_panel(true)
	await _frames(3)
	_check(hud._skill_panel.visible, "K panel opens")
	var pts = p.skill_points()
	hud._skill_panel._rows[1]["btn"].pressed.emit()
	_check(p.skill_level(1) == 1 and p.skill_points() == pts - 1, "K panel + button learns")
	_check(hud._skill_panel._auto_box != null and not Settings.get_value("auto_learn"), "auto-learn button present and off")
	hud._skill_panel.open_panel(false)
	# --- recall bar
	_check(not hud._extras._recall.visible, "recall bar hidden by default")
	p.recall_left = 3.0
	await _frames(2)
	_check(hud._extras._recall.visible, "recall bar visible while channelling")
	_check(hud._extras._recall.frac > 0.4 and hud._extras._recall.frac < 0.6, "recall bar fraction ~0.5 at 3s of 6s")
	p.recall_left = -1.0
	await _frames(2)
	_check(not hud._extras._recall.visible, "recall bar hides when cancelled")
	# --- tower warning
	_check(not hud._extras._warn.visible, "tower warning hidden")
	arena.tower_rings.warn_you = true
	hud._extras._process(0.016)
	_check(hud._extras._warn.visible, "tower warning banner visible when warn_you")
	arena.tower_rings.warn_you = false
	# --- buff strip
	p.add_status("clarity", 60.0)
	arena.beast_stacks[p.team] = 2
	p.team_buff_left = 40.0
	hud._buffs.refresh()
	var ids = []
	for e in hud._buffs.entries:
		ids.append(e["id"])
	_check("clarity" in ids, "buff strip lists 清明")
	_check("beast" in ids, "buff strip lists 深渊巨兽")
	_check("boss" in ids, "buff strip lists 魔王祝福")
	await _frames(2)
	hud._buffs._on_cell(0)
	_check(hud._buffs.is_popup_open(), "clicking a buff cell opens the popup")
	hud._buffs._on_cell(0)
	_check(not hud._buffs.is_popup_open(), "clicking again closes it")
	hud._buffs.toggle_codex()
	_check(hud._buffs.is_codex_open() and hud._buffs.codex_entries().size() == 5, "codex opens with 5 neutral buffs")
	hud._buffs.toggle_codex()
	p.status.erase("clarity")
	arena.beast_stacks[p.team] = 0
	p.team_buff_left = 0.0
	hud._buffs.refresh()
	_check(hud._buffs.entries.is_empty(), "buff strip empties when buffs end")
	# --- inspect panel
	var enemy = null
	for h in arena.heroes:
		if h.team != p.team:
			enemy = h
	enemy.items = [arena.items_data[0], arena.items_data[1]]
	enemy.rebuild_item_bonus()
	hud._inspect.show_hero(enemy, true)
	await _frames(2)
	_check(hud._inspect.visible and hud._inspect.pinned, "inspect panel pinned on an enemy")
	_check(hud._inspect._r["cells"][0].item != null and hud._inspect._r["cells"][2].item == null, "inspect shows the enemy's items")
	_check(HudItems.tip_bb(enemy.items[0], arena.items_data).contains(enemy.items[0]["name"]), "item tooltip has the item name")
	hud._inspect.hide_hero()
	_check(not hud._inspect.visible, "inspect panel closes")
	# --- scoreboard
	hud._events.force_scoreboard = true
	await _frames(3)
	_check(hud._events._score_rows.size() == arena.heroes.size(), "scoreboard has a row per hero")
	_check(hud._events._score_rows[0]["items"].get_child_count() == 6, "scoreboard rows have six item cells")
	var got = [false]
	hud._events.inspect_requested.connect(func(_h): got[0] = true)
	hud._events._score_rows[1]["items"].get_parent().get_parent().gui_input.emit(_click())
	_check(got[0] and hud._inspect.visible, "clicking a scoreboard row inspects the hero")
	hud._events.force_scoreboard = false
	# --- tooltip registry
	hud._tip.force("[b]x[/b]", Vector2(100, 100))
	await _frames(2)
	_check(hud._tip.visible, "shared tooltip shows forced text")
	hud._tip.unforce()
	# --- shop wiring
	_check(hud._shop_panel != null, "ShopPanel built")
	# --- shop anywhere (match_balance.json shop.anywhere): buying / selling mid-lane, alive or dead
	_check(arena.shop_anywhere(), "shop.anywhere is on in match_balance.json")
	p.global_position = Vector3(0, 0, 0)
	_check(not arena.near_base(p), "test hero stands mid-lane, away from the base")
	_check(arena.can_shop(p), "can shop mid-lane")
	var cheap = null
	for it in arena.items_data:
		if float(it["cost"]) <= 400.0 and it.get("build_from", []).is_empty() and it.get("cat", "") != "consumable":
			cheap = it
			break
	p.items.clear()
	p.rebuild_item_bonus()
	p.gold = 1000.0
	_check(arena.request_buy(p, cheap) == "ok" and p.items.size() == 1, "request_buy works mid-lane")
	_check(arena.request_sell(p, 0) == "ok" and p.items.is_empty(), "request_sell works mid-lane")
	p.gold = 1000.0
	hud._on_buy_requested(cheap["id"])
	_check(p.items.size() == 1, "HUD buy signal works mid-lane")
	hud._on_recommend_buy(arena.items_data[1] if arena.items_data[1] != cheap else arena.items_data[2])
	p.dead = true
	_check(arena.can_shop(p) and arena.request_sell(p, 0) == "ok", "can sell while dead, away from the base")
	p.dead = false
	arena.balance["shop"]["anywhere"] = false
	_check(not arena.can_shop(p) and arena.request_buy(p, cheap) == "far", "with shop.anywhere off the old base-only rule returns 'far'")
	arena.balance["shop"]["anywhere"] = true
	Settings.set_value("auto_learn", auto_before)
	print("hud_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _click():
	var ev = InputEventMouseButton.new()
	ev.pressed = true
	ev.button_index = MOUSE_BUTTON_LEFT
	return ev
