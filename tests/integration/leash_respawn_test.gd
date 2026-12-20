extends SceneTree
## Leash effects must forget a hero once it has died. 烬 (修罗) R 伏魔·血月屠场 keeps every enemy that was inside the altar
## from leaving it (pulled back to the rim, blinks included). Two ways it reached a respawned hero at the fountain and
## dragged it back to the fight: (A) the enemy died inside and respawned while the altar still ran; (B) 烬 died with the
## altar running, the altar timer froze while he was dead and resumed after his respawn. Also 塔姆辛 W 铁笼 (barrier "in").
## Headless. Run: timeout 300 $G --headless --path . --script res://tests/integration/leash_respawn_test.gd

var started := false
var checks := 0
var fails := 0
var arena = null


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


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(a, secs: float) -> void:
	var t0 = a.elapsed
	var guard = 0
	while a.elapsed - t0 < secs and guard < 4000:
		await process_frame
		guard += 1


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _config(ids: Array, player_slot := 0) -> Dictionary:
	var players = []
	for i in 10:
		var team = 0 if i < 5 else 1
		players.append({"slot": i, "team": team, "name": "测试%d" % i, "hero": ids[i % ids.size()], "is_player": i == player_slot,
			"ai_level": "", "spells": []})
	return {"mode": "practice", "player_slot": player_slot, "players": players, "seed": 1, "map": "classic"}


func _quiet(a) -> void:
	a.wave_timer = 1.0e9
	for s in a.slots:
		s["timer"] = 1.0e9
	a._dark_tide_next = 1.0e9
	for u in a.units.duplicate():
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
			a.units.erase(u)
			u.queue_free()
	for h in a.heroes:
		if h != a.player:
			h.remote_human = true   # simulated, but no AI decisions


func _kill(h, killer) -> void:
	for k in 8:
		if h.dead:
			return
		for st in ["stasis", "banished", "untargetable", "invuln", "cc_immune"]:
			h.status.erase(st)
		if h.has_meta("f_rlyeh"):
			h.remove_meta("f_rlyeh")
		h.shield = 0.0
		h.take_damage(h.max_hp * 20.0 + 5000.0, killer, true)
		if not h.dead:
			await process_frame


func _spawn_of(a, h) -> Vector3:
	return a.spawn_point(h.team, int(h.get_meta("spawn_index")))



func _setup(ids: Array):
	if arena != null:
		arena.queue_free()
		await _frames(2)
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(_config(ids))
	await process_frame
	_quiet(arena)
	await process_frame


func _respawn_now(h) -> void:
	h.respawn_left = 0.05
	var guard = 0
	while h.dead and guard < 400:
		await process_frame
		guard += 1


func _altar_case(caster_dies: bool) -> void:
	await _setup(["jin", "aldric", "aldric", "aldric", "aldric", "ezra"])
	var jin = arena.heroes[0]
	var ez = arena.heroes[5]
	var mid = arena.clamp_point(Vector3(0, 0, 0))
	jin.global_position = mid
	ez.global_position = arena.clamp_point(mid + Vector3(2, 0, 0))
	await _frames(2)
	var fx = {"altar": {"secs": 4.0, "radius": 8.0, "rate": 10, "fx": {"damage": 0.0}}}
	SkillForm.apply_self(jin, fx, 1.0, jin)
	var al = jin.passive_state.get("x_altars", [])
	_check(al.size() == 1 and (al[0]["inside"] as Array).has(ez), "altar cast with 以斯拉 inside")
	var tag = "caster dies too" if caster_dies else "caster alive"
	if caster_dies:
		await _kill(jin, ez)
	await _kill(ez, arena.heroes[1])
	await _respawn_now(ez)
	await _frames(2)
	var sp = _spawn_of(arena, ez)
	if caster_dies:
		await _respawn_now(jin)
	await _wait(arena, 1.0)
	_check(_flat(ez.global_position, sp) < 4.0, "%s: respawned 以斯拉 stays at the fountain (%.1f m from spawn, %.1f m from the altar)" % [tag, _flat(ez.global_position, sp), _flat(ez.global_position, mid)])
	var left = jin.passive_state.get("x_altars", [])
	if caster_dies:
		_check(left.is_empty(), "%s: the altar ended when 烬 died (%d left)" % [tag, left.size()])
	else:
		_check(left.is_empty() or not (left[0]["inside"] as Array).has(ez), "%s: 以斯拉 left the altar's list when he died" % tag)


func _cage_case() -> void:
	await _setup(["tamsin", "aldric", "aldric", "aldric", "aldric", "ezra"])
	var tm = arena.heroes[0]
	var ez = arena.heroes[5]
	var mid = arena.clamp_point(Vector3(0, 0, 0))
	ez.global_position = mid
	await _frames(2)
	var zone = null
	var skd = {}
	for s in tm.skills:
		if s["data"].get("zone", {}).get("barrier", "") == "in":
			zone = s["data"]["zone"].duplicate(true)
			skd = s["data"]
	_check(zone != null, "塔姆辛 has the cage zone")
	if zone == null:
		return
	zone["duration"] = 30.0
	SkillZone.spawn(arena, tm, mid, zone, skd, 1.0)
	await _frames(3)
	await _kill(ez, arena.heroes[1])
	await _respawn_now(ez)
	await _wait(arena, 1.0)
	var sp = _spawn_of(arena, ez)
	_check(_flat(ez.global_position, sp) < 4.0, "cage: respawned 以斯拉 is not pulled back into the cage (%.1f m from spawn)" % _flat(ez.global_position, sp))


func _run():
	print("== leash respawn test ==")
	Engine.time_scale = 3.0
	var t0 = Time.get_ticks_msec()
	await _altar_case(false)
	await _altar_case(true)
	await _cage_case()
	Engine.time_scale = 1.0
	print("LEASH RESPAWN TEST: %d checks, %d failures (%.1f s)" % [checks, fails, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if fails > 0 else 0)
