extends SceneTree
## 烬 youth Q (冲锋) and R (擒拿) land through a delayed callback (Skills.after). When the target is a minion that is freed
## during the dash, the callback used to hold the unit itself and the engine printed
## "Lambda capture at index 1 was freed. Passed "null" instead." (seen in about half of the matches with 烬).
## The callbacks now keep the target's instance id; this test frees the target mid-dash and checks that the engine logs
## no error at all, and that a normal landing on a living target still works. R only targets heroes, which are never freed
## in a match, so case 3 frees one by hand just to prove the same guard.
## Run: timeout 300 $G --headless --path . --script res://tests/integration/jin_freed_target_test.gd

var arena = null
var started = false
var fails = 0
var passes = 0
var logger = null


class ErrLogger extends Logger:
	var lines: Array = []
	func _log_error(function, file, line, code, rationale, _editor_notify, _error_type, _backtraces):
		var msg = str(rationale) if str(rationale) != "" else str(code)
		if msg.contains("still in use at exit") or msg.contains("leaked"):
			return
		lines.append("%s (%s:%d %s)" % [msg, file, line, function])


func _initialize():
	Engine.time_scale = 2.0
	logger = ErrLogger.new()
	OS.add_logger(logger)


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _ok(label, cond, note = ""):
	if cond:
		passes += 1
		print("  PASS %-22s %s" % [label, note])
	else:
		fails += 1
		print("  FAIL %-22s %s" % [label, note])


func _wait(secs):
	var t0 = arena.elapsed
	var guard = 0
	while arena.elapsed - t0 < secs and guard < 3000:
		await process_frame
		guard += 1


func _minion(pos: Vector3):
	var team = 1 - arena.player.team
	var before = arena.units.size()
	arena._spawn_minion(team, 0, "minion")
	var m = arena.units[before] if arena.units.size() > before else null
	if m != null:
		m.position = pos
		m.global_position = pos
		m.move_target = null
		m.set_process(false)
		m.set_physics_process(false)
	return m


func _free_unit(u):
	arena.units.erase(u)
	u.queue_free()


func _reset():
	var p = arena.player
	if SkillForm.cur(p) != "youth":
		SkillForm.swap(p, "youth")
	p.dead = false
	p.hp = p.max_hp
	p.status.clear()
	p.stun_left = 0.0
	p._disp_left = 0.0
	p.position = Vector3.ZERO
	p.global_position = Vector3.ZERO
	p.rotation.y = PI * 0.5
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var i = 0
	for h in arena.heroes:
		if h != p:
			h.position = Vector3(60 + i * 4, 0, 36 if h.team == 1 else -36)
			h.global_position = h.position
			i += 1
	SkillForm.log.clear()
	await process_frame


func _run():
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("jin")
	await process_frame
	for h in arena.heroes:
		for sl in h.skills:
			sl["level"] = 1
		if h != arena.player:
			h.remote_human = true
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	SkillForm.debug = true
	var p = arena.player

	# 1. youth Q (冲锋) into a minion that is freed before the dash lands
	await _reset()
	var m = _minion(Vector3(4.0, 0, 0))
	await process_frame
	var n0 = logger.lines.size()
	var cast_q = p.cast_skill(0, Vector3(6, 0, 0))
	await process_frame
	if m != null and is_instance_valid(m):
		_free_unit(m)
	await _wait(0.6)
	_ok("Q freed target", cast_q and logger.lines.size() == n0 and SkillForm.log.filter(func(e): return e["k"] == "charge").is_empty(),
		"cast=%s errors=%d" % [cast_q, logger.lines.size() - n0])

	# 2. control: Q into a living minion still lands (charge log entry written)
	await _reset()
	m = _minion(Vector3(4.0, 0, 0))
	await process_frame
	var h0 = m.hp if m != null else 0.0
	p.cast_skill(0, Vector3(6, 0, 0))
	await _wait(0.6)
	var ch = SkillForm.log.filter(func(e): return e["k"] == "charge")
	_ok("Q living target", ch.size() == 1 and str(ch[0].get("hit", "")) != "hero" and is_instance_valid(m) and m.hp < h0,
		"charge logs %d, minion hp %d -> %d" % [ch.size(), int(h0), int(m.hp) if is_instance_valid(m) else -1])

	# 3. R (擒拿) only targets heroes; free the enemy hero mid-grapple (last case: the arena is not used afterwards)
	await _reset()
	var foe = null
	for h in arena.heroes:
		if h.team != p.team:
			foe = h
			break
	foe.position = Vector3(5.5, 0, 0)
	foe.global_position = foe.position
	await process_frame
	n0 = logger.lines.size()
	var cast_r = p.cast_skill(3, foe.global_position)
	await process_frame
	arena.heroes.erase(foe)
	_free_unit(foe)
	await _wait(0.6)
	_ok("R freed target", cast_r and logger.lines.size() == n0 and SkillForm.log.filter(func(e): return e["k"] == "grapple").is_empty(),
		"cast=%s errors=%d" % [cast_r, logger.lines.size() - n0])

	for l in logger.lines:
		print("  engine error: ", l)
	print("JIN FREED TARGET TEST: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)
