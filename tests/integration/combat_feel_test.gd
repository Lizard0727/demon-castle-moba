extends SceneTree
## Combat feel (v0.12): basic-attack wind-up, move cancel with timer reset, ranged attack bolts (travel time, fizzle,
## on-hit effects on arrival, net event) and ultimate cast times (root, telegraph, stun cancel / refund).
## See docs/hit-feel.md "Wind-up, attack bolts and cast times" and docs/skill-schema.md `cast_time`.
## Run: timeout 240 $G --headless --path . --script res://tests/integration/combat_feel_test.gd

var fails := 0
var checks := 0
var started := false
var arena = null
var taps := []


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
	else:
		print("  ok  ", msg)


func _wait(secs: float) -> void:
	var t0 = arena.elapsed
	var guard = 0
	while arena.elapsed - t0 < secs and guard < 4000:
		await process_frame
		guard += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _tap(kind, a = null, b = null, c = null):
	taps.append([kind, a, b, c])
	return null


func _arena(hero_id: String) -> void:
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(hero_id)
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	for u in arena.units.duplicate():
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
			arena.units.erase(u)
			u.queue_free()
	var i = 0
	for h in arena.heroes:
		for sl in h.skills:
			sl["level"] = 1
		if h != arena.player:
			h.remote_human = true   # simulated, but no AI decisions
			_fresh(h, Vector3(60 + i * 4, 0, 40 if h.team == 1 else -40))
			i += 1
	_fresh(arena.player, Vector3.ZERO)
	arena.player.sanity = 90.0
	await process_frame


func _fresh(u, pos: Vector3) -> void:
	u.dead = false
	u.hp = u.max_hp
	u.shield = 0.0
	u.status.clear()
	u.stun_left = 0.0
	u.next_attack = {}
	u.move_target = null
	u.attack_target = null
	u._disp_left = 0.0
	u.atk_timer = 0.0
	u.wind = {}
	u.cast_wait = {}
	u.position = pos
	u.global_position = pos


func _dummy(pos: Vector3, hp := 5000.0):
	var u = Unit.new()
	var st = {"hp": hp, "atk": 0.0, "range": 0.0, "atk_cd": 1.0, "speed": 0.0, "armor": 0.0, "gold": 0.0, "xp": 0.0}
	u.setup_simple("minion", 1 - arena.player.team, st, arena, Color(0.6, 0.6, 0.6), Vector3(0.8, 1.4, 0.8), false)
	u.position = pos
	arena._add_unit(u)
	u.process_mode = Node.PROCESS_MODE_DISABLED
	return u


func _bolts() -> int:
	return get_nodes_in_group("attack_bolt").size()


func _run():
	print("== combat feel test ==")
	await _melee()
	await _ranged()
	await _cast_time()
	print("")
	print("COMBAT FEEL TEST: %d checks, %d failures" % [checks, fails])
	Engine.time_scale = 1.0
	quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ melee wind-up / cancel

func _melee() -> void:
	await _arena("orrin")
	var p = arena.player
	_check(p.atk_range <= 3.0, "orrin is melee (range %.1f)" % p.atk_range)
	var w = p.windup_secs()
	var cfg = arena.balance["hero"]["attack_windup"]
	_check(w >= float(cfg["min"]) - 0.001 and w <= float(cfg["max"]) + 0.001, "wind-up %.3f s within [%.2f, %.2f]" % [w, cfg["min"], cfg["max"]])
	_check(absf(w - clampf(float(cfg["frac"]) * p.attack_interval(), float(cfg["min"]), float(cfg["max"]))) < 0.001, "wind-up = frac x attack interval")
	var d = _dummy(Vector3(1.6, 0, 0))
	await process_frame
	# direct call (tests / tools): the hit still lands at once
	var hp0 = d.hp
	p.try_attack(d)
	_check(d.hp < hp0 and not p.is_winding_up(), "try_attack from outside the unit tick hits at once (%d)" % int(hp0 - d.hp))
	p.atk_timer = 0.0
	# real order: wind-up first
	hp0 = d.hp
	p.attack_target = d
	await _frames(2)
	_check(p.is_winding_up(), "attack order starts a wind-up")
	_check(d.hp == hp0, "no damage during the wind-up")
	_check(p.atk_timer > p.attack_interval() - 0.2, "attack cooldown started at wind-up start (%.2f)" % p.atk_timer)
	var pos0 = p.global_position
	await _wait(w + 0.08)
	_check(d.hp < hp0, "damage lands after the wind-up (%d)" % int(hp0 - d.hp))
	_check(p.global_position.distance_to(pos0) < 0.01, "hero stood still during the wind-up")
	# cancel by a move order: no damage, timer reset
	await _wait(p.atk_timer + 0.02)
	hp0 = d.hp
	await _frames(2)
	_check(p.is_winding_up(), "next attack winds up again")
	p.attack_target = null
	p.move_target = Vector3(-4, 0, 0)
	await _frames(2)
	_check(not p.is_winding_up() and p.atk_timer == 0.0, "move order cancels the wind-up and resets the attack timer")
	await _wait(w + 0.1)
	_check(d.hp == hp0, "cancelled attack deals no damage")
	_check(p.global_position.x < -0.05, "hero walks after the cancel")
	# re-attack at once after the cancel (animation cancel)
	p.move_target = null
	_fresh(p, Vector3.ZERO)
	p.attack_target = d
	await _frames(2)
	_check(p.is_winding_up(), "a new attack can start right after a cancel")
	# stop (S) cancels, a skill cancels, a stun cancels
	p.attack_target = null
	await _frames(2)
	_check(not p.is_winding_up(), "stop cancels the wind-up")
	p.attack_target = d
	await _frames(2)
	p.stun_left = 0.5
	await _frames(2)
	_check(not p.is_winding_up() and d.hp == hp0, "stun cancels the wind-up without damage")
	p.stun_left = 0.0
	p.atk_timer = 0.0
	await _frames(2)
	_check(p.is_winding_up(), "wind-up again after the stun")
	for sl in p.skills:
		sl["cd_left"] = 0.0
	var cast_ok = false
	for i in 3:
		if p.cast_skill(i, d.global_position):
			cast_ok = true
			break
	if cast_ok:
		_check(not p.is_winding_up(), "casting a skill cancels the wind-up")
	# melee range tolerance: a small step back keeps the swing, a big one cancels it
	_fresh(p, Vector3.ZERO)
	d.global_position = Vector3(1.6, 0, 0)
	p.attack_target = d
	await _frames(2)
	d.global_position = Vector3(1.6 + p.atk_range * 0.0 + 0.5, 0, 0)
	await _frames(1)
	_check(p.is_winding_up(), "target stepping 0.5 m away stays inside the melee tolerance")
	d.global_position = Vector3(12.0, 0, 0)
	await _frames(2)
	_check(not p.is_winding_up(), "target far out of reach cancels the wind-up")
	d.global_position = Vector3(1.6, 0, 0)
	# target death cancels
	_fresh(p, Vector3.ZERO)
	p.attack_target = d
	await _frames(2)
	d.dead = true
	await _frames(2)
	_check(not p.is_winding_up(), "target death cancels the wind-up")
	p.attack_target = null
	d.dead = false


# ------------------------------------------------------------------ ranged bolts

func _ranged() -> void:
	await _arena("harold")
	var p = arena.player
	_check(p.atk_range > 3.0, "harold is ranged (range %.1f)" % p.atk_range)
	var w = p.windup_secs()
	var d = _dummy(Vector3(7.5, 0, 0))
	await process_frame
	taps.clear()
	arena.net_tap = Callable(self, "_tap")
	var hp0 = d.hp
	var st0 = int(p.passive_state.get("stacks", 0))
	p.next_attack = {"n": 1, "fx": {"slow": {"pct": 0.3, "secs": 2.0}}}
	p.attack_target = d
	await _frames(2)
	_check(p.is_winding_up() and _bolts() == 0, "ranged attack winds up before firing")
	var t_rel = -1.0
	var t_hit = -1.0
	var guard = 0
	while guard < 600 and t_hit < 0.0:
		await process_frame
		guard += 1
		if t_rel < 0.0 and _bolts() > 0:
			t_rel = arena.elapsed
			_check(d.hp == hp0, "no damage when the bolt leaves")
			_check(int(p.passive_state.get("stacks", 0)) == st0 and not d.has_status("slow"), "on-hit passive / empowered fx not applied at release")
		if d.hp < hp0:
			t_hit = arena.elapsed
	var bolt_ev = false
	for t in taps:
		if t[0] == "bolt" and t[2] == d.net_id:
			bolt_ev = true
	arena.net_tap = Callable()
	_check(t_rel > 0.0, "a homing bolt is spawned at release")
	_check(bolt_ev, "the bolt is mirrored to online clients (net event 'bolt')")
	var spd = float(arena.balance["hero"]["attack_bolt"]["speed"])
	var expect = (7.5 - 0.5) / spd
	_check(t_hit > 0.0 and t_hit - t_rel >= expect * 0.6, "bolt travel time %.2f s (expected ~%.2f)" % [t_hit - t_rel, expect])
	_check(int(p.passive_state.get("stacks", 0)) == st0 + 1, "hero passive (stacks) fires on arrival")
	_check(d.has_status("slow"), "next_attack fx lands on arrival")
	_check(p.next_attack.is_empty(), "empowered attack charge consumed")
	# fizzle: the target turns invisible while the bolt flies
	await _wait(p.atk_timer + 0.02)
	hp0 = d.hp
	guard = 0
	while _bolts() == 0 and guard < 400:
		await process_frame
		guard += 1
	_check(_bolts() > 0, "second bolt in flight")
	d.add_status("stealth", 3.0)
	p.attack_target = null
	await _wait(0.6)
	_check(_bolts() == 0 and d.hp == hp0, "bolt fizzles when the target turns invisible")
	d.status.erase("stealth")
	# fizzle: the target dies
	_fresh(p, Vector3.ZERO)
	p.attack_target = d
	guard = 0
	while _bolts() == 0 and guard < 400:
		await process_frame
		guard += 1
	d.dead = true
	await _wait(0.5)
	_check(_bolts() == 0, "bolt fizzles when the target dies")
	d.dead = false
	p.attack_target = null
	# move cancel works for ranged too
	_fresh(p, Vector3.ZERO)
	hp0 = d.hp
	p.attack_target = d
	await _frames(2)
	p.attack_target = null
	p.move_target = Vector3(-3, 0, 0)
	await _wait(w + 0.6)
	_check(_bolts() == 0 and d.hp == hp0 and p.atk_timer == 0.0, "move cancels a ranged wind-up (no bolt, timer reset)")
	# towers keep their instant shot (no bolt)
	var tower = null
	for t in arena.towers[1 - p.team]:
		tower = t
		break
	if tower != null:
		tower.atk_timer = 0.0
		var hp1 = p.hp
		p.global_position = tower.global_position + Vector3(3.0, 0, 0)
		var shot = tower.try_attack(p)
		_check(not shot or (p.hp < hp1 and _bolts() == 0), "tower shots stay instant")


# ------------------------------------------------------------------ ultimate cast time

func _cast_time() -> void:
	await _arena("mara")
	var p = arena.player
	var r = p.skills[3]
	var ct = float(r["data"].get("cast_time", 0.0))
	_check(ct >= 0.25 and ct <= 0.6, "mara R has a cast time (%.2f s)" % ct)
	var foe = null
	for h in arena.heroes:
		if h.team != p.team:
			foe = h
			break
	_fresh(foe, Vector3(6.0, 0, 0))
	await process_frame
	taps.clear()
	arena.net_tap = Callable(self, "_tap")
	var ok = p.cast_skill(3, Vector3(6.0, 0, 0))
	_check(ok and p.is_casting(), "cast starts the cast time")
	_check(p.has_status("channel_root") and p.current_speed() == 0.0, "hero is rooted while casting")
	_check(float(r["cd_left"]) == 0.0, "no cooldown spent yet")
	var tele = false
	for t in taps:
		if t[0] == "svfx" and str(t[1]) == "tele" and t[3] is Dictionary and absf(float(t[3].get("dur", 0.0)) - ct) < 0.01:
			tele = true
	_check(tele, "area telegraph shown (mirrored svfx 'tele', dur = cast time)")
	_check(not p.try_attack(foe), "no basic attack during the cast time")
	await _frames(2)
	_check(not foe.has_status("silence"), "no effect before the cast time ends")
	await _wait(ct + 0.1)
	arena.net_tap = Callable()
	_check(not p.is_casting() and foe.has_status("silence"), "ultimate fires after the cast time")
	_check(float(r["cd_left"]) > 10.0, "cooldown starts when it fires")
	_check(not p.has_status("channel_root"), "root ends with the cast")
	# stun cancels: nothing fires, cooldown refunded (cast_time_cancel_refund)
	_fresh(foe, Vector3(6.0, 0, 0))
	r["cd_left"] = 0.0
	p.sanity = 90.0
	await process_frame
	_check(p.cast_skill(3, Vector3(6.0, 0, 0)) and p.is_casting(), "second cast starts")
	await _frames(2)
	Skills.apply_enemy_fx(foe, {"stun": 0.6}, p, 1.0, {"origin": foe.global_position})
	await _frames(2)
	var refund = float(arena.balance["hero"]["cast_time_cancel_refund"])
	_check(not p.is_casting(), "stun interrupts the cast time")
	_check(absf(float(r["cd_left"]) - Skills.cooldown_of(p, r) * (1.0 - refund)) < 0.5, "cooldown after the interrupt = (1 - refund) x cd (%.1f)" % float(r["cd_left"]))
	await _wait(ct + 0.2)
	_check(not foe.has_status("silence"), "interrupted ultimate never fires")
	# silence also cancels; a voluntary cancel (X) costs nothing
	p.stun_left = 0.0
	r["cd_left"] = 0.0
	await _frames(2)
	p.cast_skill(3, Vector3(6.0, 0, 0))
	await _frames(1)
	p.add_status("silence", 0.5)
	await _frames(2)
	_check(not p.is_casting(), "silence interrupts the cast time")
	p.status.erase("silence")
	r["cd_left"] = 0.0
	p.cast_skill(3, Vector3(6.0, 0, 0))
	p.cancel_cast()
	_check(not p.is_casting() and float(r["cd_left"]) == 0.0, "voluntary cancel: no cooldown")
	# the five ultimates with a cast time
	var with_ct = []
	for h in arena.heroes_data:
		var rk = h["skills"][3]
		if float(rk.get("cast_time", 0.0)) > 0.0:
			with_ct.append(h["id"])
	_check(with_ct.size() >= 4 and with_ct.size() <= 6, "4-6 ultimates have a cast time (%s)" % ", ".join(with_ct))
