extends SceneTree
## Desktop controls: scheme setting (lol default / classic kept for old settings files), left click = move, right click =
## attack + red target mark, aim confirm / cancel rules, skill preview shapes (circle / line / cone / self / dash) for
## several heroes, range-key ring. Headless. Run:  timeout 150 $G --headless --path . --script res://tests/integration/controls_test.gd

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


func _key(code: int, pressed: bool) -> void:
	var ev = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press(code: int) -> void:
	_key(code, true)
	await _frames(2)
	_key(code, false)
	await _frames(1)


func _mouse(btn: int, p: Vector2, pressed: bool = true) -> void:
	var ev = InputEventMouseButton.new()
	ev.button_index = btn
	ev.position = root.get_final_transform() * p
	ev.global_position = ev.position
	ev.pressed = pressed
	ev.button_mask = (1 << (btn - 1)) if pressed else 0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _click(btn: int, p: Vector2) -> void:
	_mouse(btn, p, true)
	await _frames(1)
	_mouse(btn, p, false)
	await _frames(2)


func _scr(w: Vector3) -> Vector2:
	return arena.camera.unproject_position(w)


func _run() -> void:
	# --- settings: default scheme + persistence
	_check(Settings.DEFAULTS["control_scheme"] == "lol", "new default scheme is lol (left move / right attack)")
	Settings.set_value("control_scheme", "classic")
	Settings.save()
	var raw = JSON.parse_string(FileAccess.get_file_as_string(Settings.PATH))
	_check(raw is Dictionary and raw.get("control_scheme", "") == "classic", "scheme persists to the settings file")
	Settings.set_value("control_scheme", "lol")
	Settings.set_value("auto_learn", false)
	Settings.set_value("smart_cast", true)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(8)
	var p = arena.player
	p.level = 6
	p.sanity = 100.0
	p.global_position = Vector3(0, 0, 0)
	var enemy = null
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
			if h.team != p.team and enemy == null:
				enemy = h
	enemy.global_position = Vector3(3, 0, 0)
	arena.cam_recenter()
	# the start gold affords the first build item, and the ground points below clicked here fall where the quick-buy
	# card pops up (it swallows clicks by design, quick_buy_test): keep it out of these world-click checks
	hud._quick.set_process(false)
	hud._quick.visible = false
	await _frames(40)
	# --- left click = move even over an enemy
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(0, 0, 6)))
	_check(p.move_target != null and p.attack_target == null, "lol: left click on ground sets a move target")
	await _click(MOUSE_BUTTON_LEFT, _scr(enemy.global_position))
	_check(p.attack_target == null and p.move_target != null, "lol: left click on an enemy only moves (no attack)")
	_check(arena.focus_target == null, "lol: left click sets no red target")
	# --- right click = attack + red mark
	await _click(MOUSE_BUTTON_RIGHT, _scr(enemy.global_position))
	_check(p.attack_target == enemy, "lol: right click on enemy sets the attack target")
	_check(arena.focus_target == enemy and arena._focus_mark != null and arena._focus_mark.visible, "red target marker node visible on the target")
	_check(arena._focus_mark.ring != null and arena._focus_mark.arrow != null, "marker has ring + arrow")
	var mp = arena._focus_mark.ring.global_position
	_check(absf(mp.x - enemy.global_position.x) < 0.1, "marker follows the target")
	# a new move command clears it
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(0, 0, 3)))
	await _frames(2)
	_check(arena.focus_target == null and not arena._focus_mark.visible, "highlight clears on another command")
	await _click(MOUSE_BUTTON_RIGHT, _scr(enemy.global_position))
	_check(arena.focus_target == enemy, "re-targeted before death test")
	enemy.hp = 0.0
	enemy.dead = true
	enemy.respawn_left = 99.0
	await _frames(1)
	_check(arena.focus_target == null and not arena._focus_mark.visible, "highlight clears when the target dies")
	enemy.dead = false
	enemy.hp = enemy.max_hp
	# right click on empty ground still walks
	arena.order_stop()
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(0, 0, -6)))
	_check(p.move_target != null and p.attack_target == null, "lol: right click on ground walks")
	# --- classic scheme unchanged
	Settings.set_value("control_scheme", "classic")
	arena.order_stop()
	await _click(MOUSE_BUTTON_LEFT, _scr(enemy.global_position))
	_check(p.attack_target == enemy, "classic: left click on enemy attacks")
	arena.order_stop()
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(0, 0, 6)))
	_check(p.move_target != null, "classic: right click moves")
	Settings.set_value("control_scheme", "lol")
	arena.order_stop()
	# --- aim confirm / cancel (smart cast off)
	Settings.set_value("smart_cast", false)
	var qi = 0
	var sk0 = Skills.normalize(p.skills[qi]["data"])
	sk0["at"] = "point"
	p.skills[qi]["level"] = 1
	p.skills[qi]["cd_left"] = 0.0
	var kq = Settings.key_for("skill_1")
	await _press(kq)
	_check(arena.aim_idx == qi, "key starts aiming")
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(0, 0, 4)))
	_check(arena.aim_idx == -1 and p.move_target == null and p.attack_target == null, "right click cancels aim without ordering")
	await _press(kq)
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(0, 0, 4)))
	_check(arena.aim_idx == -1 and p.skills[qi]["cd_left"] > 0.0, "left click confirms the cast")
	_check(p.move_target == null, "confirming does not move")
	p.skills[qi]["cd_left"] = 0.0
	await _press(kq)
	await _press(KEY_ESCAPE)
	_check(arena.aim_idx == -1, "Esc cancels aim")
	await _press(kq)
	await _press(Settings.key_for("cancel_cast"))
	_check(arena.aim_idx == -1, "X cancels aim")
	await _press(kq)
	_check(arena._aim_node != null and arena._aim_node.visible, "aim preview visible while aiming")
	arena.cancel_aim()
	Settings.set_value("smart_cast", true)
	# --- hold-to-aim (smart cast on, hold_aim on)
	_check(Settings.get_value("hold_aim") == true, "hold_aim defaults on")
	sk0["at"] = "point"
	p.skills[qi]["cd_left"] = 0.0
	arena.cancel_aim()
	_key(kq, true)
	await _frames(2)
	_check(arena.hold_idx == qi and not (arena._aim_node != null and arena._aim_node.visible), "short hold: no preview yet")
	await create_timer(0.3).timeout
	await _frames(2)
	_check(arena.aim_idx == qi and arena._aim_node.visible, "holding the key shows the preview")
	_check(p.skills[qi]["cd_left"] <= 0.0, "holding does not cast")
	_key(kq, false)
	await _frames(2)
	_check(arena.aim_idx == -1 and arena.hold_idx == -1 and p.skills[qi]["cd_left"] > 0.0, "release casts")
	p.skills[qi]["cd_left"] = 0.0
	_key(kq, true)
	await create_timer(0.3).timeout
	await _frames(2)
	await _press(KEY_ESCAPE)
	_key(kq, false)
	await _frames(2)
	_check(arena.aim_idx == -1 and p.skills[qi]["cd_left"] <= 0.0, "Esc while holding cancels, no cooldown")
	_key(kq, true)
	await create_timer(0.3).timeout
	await _frames(2)
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(0, 0, 4)))
	_key(kq, false)
	await _frames(2)
	_check(p.skills[qi]["cd_left"] <= 0.0 and p.move_target == null, "right click while holding cancels")
	await _press(kq)
	_check(p.skills[qi]["cd_left"] > 0.0 and arena.hold_idx == -1, "tap casts (quick cast)")
	p.skills[qi]["cd_left"] = 0.0
	Settings.set_value("hold_aim", false)
	await _press(kq)
	_check(p.skills[qi]["cd_left"] > 0.0, "hold_aim off: tap casts as before")
	Settings.set_value("hold_aim", true)
	p.skills[qi]["cd_left"] = 0.0
	Settings.set_value("smart_cast", false)
	_key(kq, true)
	await create_timer(0.3).timeout
	await _frames(2)
	_key(kq, false)
	await _frames(2)
	_check(arena.aim_idx == -1 and p.skills[qi]["cd_left"] > 0.0, "smart cast off: long hold + release casts")
	p.skills[qi]["cd_left"] = 0.0
	await _press(kq)
	_check(arena.aim_idx == qi, "smart cast off: tap still starts aiming")
	arena.cancel_aim()
	Settings.set_value("smart_cast", true)
	# --- range key
	arena._tick_range_key()
	_key(Settings.key_for("attack_range"), true)
	await _frames(3)
	_check(arena._aim_node != null and arena._aim_node.visible and arena._aim_node.last_spec.get("kind", "") == "attack", "holding the range key shows the attack range ring")
	_key(Settings.key_for("attack_range"), false)
	await _frames(3)
	_check(not arena._aim_node.visible, "releasing the range key hides it")
	# --- auto attack-range ring while targeting, setting "always", live range
	enemy.global_position = Vector3(3, 0, 0)
	arena.order_stop()
	await _frames(3)
	_check(not arena._aim_node.visible, "no range ring when idle (default setting)")
	await _click(MOUSE_BUTTON_RIGHT, _scr(enemy.global_position))
	await _frames(2)
	_check(arena.focus_target == enemy and arena._aim_node.visible and arena._aim_node.last_spec.get("kind", "") == "attack", "range ring shows while an enemy is right-click targeted")
	var r0 = float(arena._aim_node.last_spec["range"])
	_check(absf(r0 - p.atk_range) < 0.01, "ring range equals the hero attack range")
	p.atk_range += 2.0
	await _frames(2)
	_check(absf(float(arena._aim_node.last_spec["range"]) - p.atk_range) < 0.01 and float(arena._aim_node.last_spec["range"]) > r0 + 1.9, "ring range updates live")
	p.atk_range -= 2.0
	arena.order_stop()
	await _frames(3)
	_check(not arena._aim_node.visible, "range ring hides when the target is cleared")
	Settings.set_value("show_attack_range", "always")
	await _frames(3)
	_check(arena._aim_node.visible, "show_attack_range=always keeps the ring up")
	Settings.set_value("show_attack_range", "target")
	await _frames(3)
	_check(not arena._aim_node.visible, "back to target mode hides it")
	var ta = load("res://src/gameplay/arena.gd").new()
	root.add_child(ta)
	ta.start("tindalos")
	await _frames(2)
	var base_r = ta.player.atk_range
	SkillExt.set_meter(ta.player, 80.0)
	_check(ta.player.atk_range > base_r * 1.2 or SkillExt.form(ta.player).get("range_mult", 1.0) > 1.2, "tindalos folly form raises the attack range the ring reads")
	ta.queue_free()
	var hold_flag := [false]
	arena.attack_held_fn = func(): return hold_flag[0]
	hold_flag[0] = true
	await _frames(3)
	_check(arena._aim_node.visible, "touch attack button held shows the ring")
	hold_flag[0] = false
	arena.attack_held_fn = Callable()
	await _frames(3)
	# --- shapes across heroes
	var seen := {}
	for hid in ["harold", "selena", "lila", "mara", "tindalos", "hastur", "nyx", "viola"]:
		var a2 = load("res://src/gameplay/arena.gd").new()
		root.add_child(a2)
		a2.start(hid)
		await _frames(2)
		var hp = a2.player
		hp.global_position = Vector3(0, 0, 0)
		for sl in hp.skills:
			var sk = Skills.normalize(sl["data"])
			var near = SkillPreview.describe(hp, sk, Vector3(0, 0, 3.0))
			var far = SkillPreview.describe(hp, sk, Vector3(0, 0, 60.0))
			seen[near["kind"]] = true
			match near["kind"]:
				"circle":
					_check(far["in_range"] == false and far["center"].distance_to(hp.global_position) <= float(far["range"]) + 0.1, "%s %s: circle clamps to range and reports out of range" % [hid, sk["key"]])
					_check(near["radius"] > 0.0 and near["range"] > 0.0, "%s %s: circle has radius and range" % [hid, sk["key"]])
				"line":
					_check(near["length"] > 0.0 and near["width"] > 0.0, "%s %s: line has length and width" % [hid, sk["key"]])
				"cone":
					_check(near["angle"] > 0.0 and near["length"] > 0.0, "%s %s: cone has angle and length" % [hid, sk["key"]])
				"self":
					_check(near["radius"] > 0.0 and near["center"].is_equal_approx(Vector3(0, 0, 0)), "%s %s: self skill radius around the hero" % [hid, sk["key"]])
		a2.queue_free()
		await _frames(2)
	print("shapes seen: ", seen.keys())
	for k in ["circle", "line", "self"]:
		_check(seen.has(k), "a hero skill produces shape kind " + k)
	# synthetic cone + colour
	p.global_position = Vector3(0, 0, 0)
	var cone = SkillPreview.describe(p, {"key": "Q", "action": "burst", "at": "self", "radius": 5.0, "cone": 90, "fx": {"damage": 10, "dmg_type": "phys"}}, Vector3(4, 0, 0))
	_check(cone["kind"] == "cone" and cone["angle"] == 90.0 and cone["length"] == 5.0 and cone["color"] == SkillPreview.COL_PHYS, "cone spec + phys colour")
	var mag = SkillPreview.describe(p, {"key": "W", "action": "projectile", "at": "dir", "range": 12.0, "width": 1.2, "fx": {"damage": 10, "dmg_type": "magic"}}, Vector3(4, 0, 0))
	_check(mag["kind"] == "line" and mag["length"] == 12.0 and mag["color"] == SkillPreview.COL_MAGIC, "projectile line + magic colour")
	var heal = SkillPreview.describe(p, {"key": "E", "action": "burst", "at": "point", "range": 7.0, "radius": 2.0, "ally_fx": {"heal": 50}}, Vector3(30, 0, 0))
	_check(heal["color"] == SkillPreview.COL_HEAL and not heal["in_range"] and heal["center"].x <= 7.1, "heal colour + out of range clamp")
	# preview node renders every kind without errors and is pooled (same child count)
	var pv = SkillPreview.new()
	root.add_child(pv)
	var n0 = pv.get_child_count()
	for sk in [{"action": "burst", "at": "self", "radius": 5.0, "cone": 90}, {"action": "line", "at": "dir", "range": 9.0, "width": 1.0}, {"action": "burst", "at": "point", "range": 6.0, "radius": 2.0}, {"action": "dash", "at": "dir", "dash": {"dist": 6.0}}]:
		pv.show_skill(p, sk, Vector3(3, 0, 3))
		await _frames(1)
	_check(pv.get_child_count() == n0 and pv.visible, "preview node pool: no children created while drawing")
	pv.show_skill(p, {"action": "burst", "at": "point", "range": 6.0, "radius": 2.0}, Vector3(3, 0, 3), true, 0.1)
	await create_timer(0.4).timeout
	_check(not pv.visible, "flash preview hides itself")
	print("controls_test: %d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
