extends SceneTree
## Keyboard level-up: learn_1..learn_4 (default F1..F4), learn_all (F5, build order) and Ctrl + skill key.
## Run:  timeout 120 $G --headless --path . --script res://tests/integration/learn_keys_test.gd

var fails := 0
var checks := 0
var started := false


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


func _key(code: int, ctrl := false) -> InputEventKey:
	var e = InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	e.ctrl_pressed = ctrl
	return e


func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	await process_frame
	await process_frame


func _reset(p, lvl: int) -> void:
	p.level = lvl
	for s in p.skills:
		s["level"] = 0


func _run() -> void:
	Settings.reset_keys()
	var auto_before = Settings.get_value("auto_learn")
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	for i in 4:
		await process_frame
	var p = arena.player
	# defaults exist and are distinct from every other binding
	for a in ["learn_1", "learn_2", "learn_3", "learn_4", "learn_all"]:
		_check(Settings.ACTIONS.has(a), "action %s exists" % a)
		var k = Settings.key_for(a)
		for o in Settings.ACTIONS.keys():
			if o != a:
				_check(Settings.key_for(o) != k, "%s default does not collide with %s" % [a, o])
	# --- F1..F3 learn the matching skill
	_reset(p, 6)
	await process_frame
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 1, "F1 learns skill 1")
	await _send(_key(KEY_F2))
	_check(p.skill_level(1) == 1, "F2 learns skill 2")
	await _send(_key(KEY_F3))
	_check(p.skill_level(2) == 1, "F3 learns skill 3")
	_check(p.skill_points() == 3, "three points spent")
	# ult is locked at level 6 until the unlock level: F4 does nothing when can_learn is false
	var ult_ok = p.can_learn(3)
	var pts = p.skill_points()
	await _send(_key(KEY_F4))
	_check(p.skill_level(3) == (1 if ult_ok else 0), "F4 follows can_learn for the ult")
	_check(p.skill_points() == pts - (1 if ult_ok else 0), "F4 spends a point only when allowed")
	# --- locked: skill at max level / no points
	_reset(p, 1)
	await process_frame
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 1, "level 1: one point into F1")
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 1, "no points left: F1 does nothing")
	await _send(_key(KEY_F2))
	_check(p.skill_level(1) == 0, "no points left: F2 does nothing")
	_reset(p, 1)
	await _send(_key(KEY_F4))
	_check(p.skill_level(3) == 0, "ult locked at level 1")
	# --- Ctrl + skill key still learns
	_reset(p, 3)
	await _send(_key(KEY_W, true))
	_check(p.skill_level(1) == 1, "Ctrl+W learns skill 2")
	_check(p.skills[1]["cd_left"] == 0.0, "Ctrl+W does not cast")
	# --- learn_all follows skill_order and spends everything allowed
	_reset(p, 5)
	var order = p.hero_data.get("skill_order", ["Q", "W", "E"])
	var plan = SkillLearn.plan(p)
	_check(plan.size() == 5, "plan spends all 5 points (got %d)" % plan.size())
	_check(plan[0] == (3 if p.can_learn(3) else ["Q", "W", "E", "R"].find(order[0])), "plan starts with the ult when learnable, else the first skill of skill_order")
	await _send(_key(KEY_F5))
	_check(p.skill_points() == 0, "F5 spends every point")
	_check(p.skill_level(["Q", "W", "E", "R"].find(order[0])) >= 2, "F5 favours the build order")
	await _send(_key(KEY_F5))
	_check(p.skill_points() == 0, "F5 with no points is a no-op")
	# a custom build order is honoured
	var saved_order = p.hero_data.get("skill_order", ["Q", "W", "E"])
	p.hero_data["skill_order"] = ["E", "W", "Q"]
	_reset(p, 2)
	var plan_e = SkillLearn.plan(p)
	_check(plan_e.size() == 2 and plan_e[0] == 2, "skill_order [E,W,Q] puts the first point into E (got %s)" % str(plan_e))
	p.hero_data["skill_order"] = saved_order
	# ult-first rule at 6
	_reset(p, 6)
	_check(SkillLearn.plan(p).size() == 6, "plan at level 6 uses six points")
	var plan6 = SkillLearn.plan(p)
	_check(plan6[0] == 3 or not p.can_learn(3), "ult is learned first once unlocked")
	# --- dead hero: nothing
	_reset(p, 3)
	p.dead = true
	p.respawn_left = 999.0
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 0, "dead hero does not learn")
	p.dead = false
	p.respawn_left = 0.0
	# --- chat open blocks
	hud._events.open_chat()
	await process_frame
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 0, "chat open: F1 ignored")
	hud._events.close_chat()
	await process_frame
	# --- rebinding
	Settings.rebind("learn_1", KEY_H)
	_check(Settings.key_for("learn_1") == KEY_H, "learn_1 rebound to H")
	await _send(_key(KEY_F1))
	_check(p.skill_level(0) == 0, "old key F1 no longer learns")
	await _send(_key(KEY_H))
	_check(p.skill_level(0) == 1, "rebound key H learns skill 1")
	Settings.rebind("learn_2", KEY_H)
	_check(Settings.key_for("learn_1") == KEY_F2, "rebinding onto a used key swaps")
	# hint labels on the HUD
	await process_frame
	await process_frame
	_check(hud._extras._plus_keys[1].text == Settings.key_name("learn_2"), "+ button shows the bound key")
	Settings.reset_keys()
	# --- settings panel lists the actions
	var sp = load("res://src/meta/settings_panel.gd")
	_check(sp != null, "settings panel loads")
	Settings.set_value("auto_learn", auto_before)
	print("learn_keys_test: %d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
