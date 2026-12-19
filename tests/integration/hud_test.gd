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
	var spells_ok = true
	for r in hud._events._score_rows:
		var sp = (r["items"].get_parent() as Node).get_node_or_null("Spells")
		if sp == null or sp.get_child_count() != (r["hero"].spells as Array).size() or sp.get_child_count() != 2 or not str(sp.tooltip_text).begins_with("召唤师技能"):
			spells_ok = false
	_check(spells_ok, "scoreboard shows both summoner spells of every hero, allies and enemies")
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
	# --- recommended strip follows a saved order (partial components included)
	var strip = HudRecommend.new()
	var nx = strip.compute_next(["fog_boots", "bone_dagger"], arena.items_data, [])
	_check(nx.size() == 3 and str(nx[0]["item"]["id"]) == "fog_boots", "strip: first build item first")
	nx = strip.compute_next(["bone_dagger", "fog_boots"], arena.items_data, [])
	_check(nx[0]["tag"] == "部件", "strip: components of the first item come first")
	strip.free()
	# --- kill banners (team-global, non-hero killers, queueing)
	var kb = hud._events.kill_banner
	_check(kb != null, "kill banner exists")
	var mine = p.slot
	var ally = null
	var foe = null
	for h in arena.heroes:
		if h != p and h.team == p.team and ally == null:
			ally = h
		if h.team != p.team and foe == null:
			foe = h
	var base = func(v, k, vt, kt, extra):
		var d = {"victim_slot": v, "victim_team": vt, "killer_slot": k, "killer_team": kt, "assists": [], "streak": 0, "multikill": 0, "first_blood": false, "shutdown": false, "ace": false, "killer_kind": "hero", "killer_name": ""}
		d.merge(extra, true)
		return d
	var m1 = KillBanner.describe(arena, base.call(foe.slot, mine, foe.team, p.team, {}))
	_check(m1["kind"] == "you_kill" and m1["big"] and m1["title"] == "击杀", "you kill an enemy hero -> big gold banner")
	var m2 = KillBanner.describe(arena, base.call(mine, foe.slot, p.team, foe.team, {}))
	_check(m2["kind"] == "you_die" and m2["big"] and m2["text"].contains("你被") and m2["text"].contains("击杀"), "enemy hero kills you -> big red banner")
	var m3 = KillBanner.describe(arena, base.call(foe.slot, ally.slot, foe.team, p.team, {"multikill": 2, "first_blood": true}))
	_check(m3["kind"] == "ally_kill" and not m3["big"] and m3["tags"].has("双杀") and m3["tags"].has("第一滴血"), "teammate kills enemy -> small banner with tags")
	var m4 = KillBanner.describe(arena, base.call(ally.slot, foe.slot, p.team, foe.team, {"assists": [foe.slot]}))
	_check(m4["kind"] == "ally_die" and m4["text"].begins_with("队友") and not m4["assists"].is_empty(), "enemy kills teammate -> small red banner with assists")
	var m5 = KillBanner.describe(arena, base.call(mine, -1, p.team, 1 - p.team, {"killer_slot": -1, "killer_kind": "minion", "killer_name": "小兵"}))
	_check(m5["text"] == "你被 小兵 击杀", "killed by minion shows its Chinese name")
	var m6 = KillBanner.describe(arena, base.call(ally.slot, -1, p.team, -2, {"killer_kind": ""}))
	_check(m6["text"].contains("阵亡了"), "teammate dying to the environment")
	var m7 = KillBanner.describe(arena, base.call(mine, -1, p.team, -2, {"killer_kind": ""}))
	_check(m7["text"] == "你阵亡了", "self death / environment shows 你阵亡了")
	_check(arena.killer_label(null) == "", "no killer -> empty label")
	var tw_unit = null
	for u in arena.get_tree().get_nodes_in_group("units"):
		if is_instance_valid(u) and u.kind == "tower":
			tw_unit = u
			break
	if tw_unit != null:
		_check(arena.killer_label(tw_unit) != "", "tower killer has a name")
	# through the real event path
	var kn0 = kb.shown_log.size()
	arena.game_event.emit("kill", base.call(foe.slot, mine, foe.team, p.team, {}))
	arena.game_event.emit("kill", base.call(mine, foe.slot, p.team, foe.team, {}))
	for i in range(4):
		arena.game_event.emit("kill", base.call(foe.slot, ally.slot, foe.team, p.team, {}))
	await _frames(3)
	_check(kb.shown_log.size() > kn0 and kb.visible_count() <= 1 + KillBanner.MAX_SMALL, "banners shown, at most 1 big + 3 small visible")
	_check(kb.queued_count() >= 1 or kb.visible_count() >= 4, "burst beyond 3 small is queued")
	var vh = float(root.get_viewport().get_visible_rect().size.y)
	var top_f = kb._box.global_position.y / vh
	var bot_f = (kb._box.global_position.y + kb._box.size.y) / vh
	_check(top_f >= 0.05 and top_f <= 0.16, "kill banner anchored in the top 5-16%% (%.2f)" % top_f)
	_check(bot_f < 0.30, "kill banners never reach the centre band (bottom %.2f)" % bot_f)
	# compact column: at most the room above KillBanner.MAX_BOTTOM is used, every kill_banner_size (scaled column)
	for kbs in [0.8, 1.0, 1.25]:
		Settings.set_value("kill_banner_size", kbs)
		for i in range(5):
			arena.game_event.emit("kill", base.call(foe.slot, ally.slot, foe.team, p.team, {"assists": [mine], "multikill": 2}))
		arena.game_event.emit("kill", base.call(foe.slot, mine, foe.team, p.team, {"first_blood": true, "streak": 4, "assists": [ally.slot]}))
		await _frames(4)
		var kbot = kb.shown_bottom()
		_check(kbot < 0.0 or kbot <= KillBanner.MAX_BOTTOM * kb.size.y + 0.5, "size %.2f: kill banners end above %d%% of the height (%.1f px)" % [kbs, int(KillBanner.MAX_BOTTOM * 100), kbot])
		_check(kbot < 0.0 or kbot <= kb.hero_top() - 7.5, "size %.2f: kill banners end above the hero's name tag (%.1f < %.1f)" % [kbs, kbot, kb.hero_top()])
		# rows never print over each other
		var prev_end = -1.0
		var rows_ok = true
		for c in kb._box.get_children():
			var r = c.get_global_rect()
			if r.position.y < prev_end - 0.5:
				rows_ok = false
			prev_end = r.end.y
		_check(rows_ok, "size %.2f: banner rows do not overlap" % kbs)
	Settings.set_value("kill_banner_size", 1.0)
	# your own death: the death panel says who killed you, no second big "阵亡" ribbon
	var shown_die = func(): return kb.shown_log.filter(func(m): return m["kind"] == "you_die").size()
	var die0 = shown_die.call()
	arena.game_event.emit("kill", base.call(mine, foe.slot, p.team, foe.team, {}))
	await _frames(2)
	_check(shown_die.call() == die0 and kb.last_death.get("kind", "") == "you_die", "own death goes to the death panel, not a kill ribbon")
	_check(hud._events.death_line("队友").contains("被 ") and hud._events.death_line("队友").contains("观战中"), "death panel line: killer + spectate target")
	Settings.set_value("kill_banner", false)
	var kn1 = kb.shown_log.size() + kb.queued_count()
	arena.game_event.emit("kill", base.call(foe.slot, mine, foe.team, p.team, {}))
	await _frames(2)
	_check(kb.shown_log.size() + kb.queued_count() == kn1, "setting off suppresses banners")
	Settings.set_value("kill_banner", true)
	# an enemy minion dying never makes a hero kill banner
	var kn2 = kb.shown_log.size() + kb.queued_count()
	for u in arena.get_tree().get_nodes_in_group("units"):
		if is_instance_valid(u) and u.kind == "minion" and u.team != p.team:
			u.take_damage(99999.0, p) if u.has_method("take_damage") else null
			break
	await _frames(2)
	_check(kb.shown_log.size() + kb.queued_count() == kn2, "no banner for a dead enemy minion")
	if OS.get_environment("KB_SHOT") != "":
		await _shots(kb, base, p, ally, foe)
	Settings.set_value("auto_learn", auto_before)
	print("hud_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _click():
	var ev = InputEventMouseButton.new()
	ev.pressed = true
	ev.button_index = MOUSE_BUTTON_LEFT
	return ev


## Evidence screenshots (only when KB_SHOT=<dir> is set; needs a rendering driver, not headless).
func _shots(kb, base, p, ally, foe) -> void:
	var dir = OS.get_environment("KB_SHOT")
	DirAccess.make_dir_recursive_absolute(dir)
	var cases = {
		"you_kill": [base.call(foe.slot, p.slot, foe.team, p.team, {"first_blood": true, "assists": [ally.slot], "multikill": 2})],
		"you_die": [base.call(p.slot, foe.slot, p.team, foe.team, {})],
		"ally_kill": [base.call(foe.slot, ally.slot, foe.team, p.team, {"streak": 4})],
		"ally_die": [base.call(ally.slot, foe.slot, p.team, foe.team, {})],
		"minion_kill": [base.call(p.slot, -1, p.team, 1 - p.team, {"killer_kind": "minion", "killer_name": "小兵"})],
		"stacked": [base.call(foe.slot, p.slot, foe.team, p.team, {}), base.call(foe.slot, ally.slot, foe.team, p.team, {}), base.call(ally.slot, -1, p.team, 1 - p.team, {"killer_kind": "tower", "killer_name": "防御塔"}), base.call(ally.slot, foe.slot, p.team, foe.team, {})],
	}
	for k in cases.keys():
		await _frames(60)
		for d in cases[k]:
			arena.game_event.emit("kill", d)
		await _frames(5)
		root.get_viewport().get_texture().get_image().save_jpg("%s/kill_banner_%s.jpg" % [dir, k], 0.85)
