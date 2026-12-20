extends SceneTree
## Structure rules test (docs/towers.md "Altars and the crystal"): tower cadence vs heroes and the +3 % consecutive-hit
## ramp, crystal (水晶) shot damage / cadence, lane altar (祭坛) shield + hp bonus when the inner tower falls, crystal shield
## cycle, super minions only in the lane whose altar is down, 保塔兵 only when every lane altar is down, the boss minion
## buff lasting until the shadow lord dies, shields in the net snapshot. Headless. Exit code 1 on FAIL.
## Run: timeout 240 $G --headless --path . --script res://tests/integration/structures_test.gd

const SR = preload("res://src/gameplay/structure_rules.gd")

var fails := 0
var checks := 0
var started := false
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
	else:
		print("ok: ", msg)


func _near(a: float, b: float, eps := 0.01) -> bool:
	return absf(a - b) <= eps * maxf(1.0, absf(b))


func _tower(team, lane, tier):
	for t in arena.towers[team]:
		if t.tier == tier and int(t.get_meta("lane", -1)) == lane:
			return t
	return null


func _kill(u, by):
	u.take_damage(1.0e7, by, true, true)


func _queued(team, lane, kind) -> int:
	var n = 0
	for q in arena._spawn_queue:
		if q["team"] == team and q["lane"] == lane and q["kind"] == kind:
			n += 1
	return n


func _run():
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("selena")
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	for u in arena.units.duplicate():
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
			arena.units.erase(u)
			u.queue_free()
	var bal = arena.balance
	arena.elapsed = 1300.0   # past tower.hero_dmg.flat_cap_min: per-shot base damage is constant
	var p = arena.player   # team 0
	var foe = null
	for h in arena.heroes:
		if h.team == 1:
			foe = h
			break
	var other = null
	for h in arena.heroes:
		if h.team == 0 and h != p:
			other = h
			break

	# ------------------------------------------------------------ names
	var throne1 = arena.thrones[1]
	var seal10 = arena.seals[1][0]
	_check(throne1.unit_name == "水晶" and seal10.unit_name == "祭坛", "names: crystal 水晶, lane altar 祭坛")
	_check(arena.killer_label(throne1) == "水晶" and arena.killer_label(seal10) == "祭坛", "kill-feed labels")
	_check(seal10.get_node_or_null("ShieldFx") != null and throne1.get_node_or_null("ShieldFx") != null, "shield dome nodes on altar and crystal")

	# ------------------------------------------------------------ (1) tower cadence + ramp
	var t1 = _tower(1, 0, 1)
	var c = bal["tower"]
	p.global_position = t1.global_position + Vector3(3.0, 0, 0)
	for h in arena.heroes:
		if h != p:
			h.global_position = Vector3(0, 0, 60)
	p.hp = p.max_hp
	t1.atk_timer = 0.0
	t1._tower_update()
	_check(t1.tower_target == p, "outer tower targets the lone hero")
	_check(_near(t1.atk_timer, float(c["hero_atk_cd"])), "tower shoots heroes every %.2f s (timer %.2f)" % [float(c["hero_atk_cd"]), t1.atk_timer])
	t1.set_meta("ramp", {})
	var base = arena.tower_shot_damage(t1, p)
	var d = []
	for i in 4:
		d.append(arena.structure_shot_damage(t1, p))
		arena.elapsed += 0.9
	var pct = float(c["hero_ramp_pct"])
	_check(_near(d[0], base) and _near(d[1], base * (1.0 + pct)) and _near(d[2], base * (1.0 + 2.0 * pct)) and _near(d[3], base * (1.0 + 3.0 * pct)),
		"ramp +%d%% per consecutive hit: %s" % [int(pct * 100.0), str(d)])
	arena.elapsed += 3.0   # gap > hero_atk_cd + hero_ramp_reset
	_check(_near(arena.structure_shot_damage(t1, p), base), "ramp resets after a gap")
	arena.structure_shot_damage(t1, p)
	arena.elapsed += 0.9
	other.hp = other.max_hp
	var base_o = arena.tower_shot_damage(t1, other)
	_check(_near(arena.structure_shot_damage(t1, other), base_o), "ramp resets on a new target")
	var m = Unit.new()
	m.setup_simple("minion", 0, bal["minion"].duplicate(), arena, Color.GREEN, Vector3(0.8, 1, 0.8), false)
	arena._add_unit(m)
	m.global_position = t1.global_position + Vector3(2.0, 0, 0)
	_check(_near(arena.structure_shot_damage(t1, m), t1.atk) and SR.ramp_stacks(t1) == 0, "minions take tower.atk, no ramp")
	t1.atk_timer = 0.0
	t1._tower_update()
	_check(t1.tower_target == m and _near(t1.atk_timer, t1.atk_cd), "tower shoots minions at its old cadence (%.2f s)" % t1.atk_timer)
	arena.units.erase(m)
	m.queue_free()

	# ------------------------------------------------------------ (2) crystal shots
	var nexus = null
	for t in arena.towers[1]:
		if t.tier == 3:
			nexus = t
	var thb = bal["throne"]
	var mult = float(thb["dmg_vs_tower"])
	_check(_near(throne1.atk, nexus.atk * mult), "crystal atk = nexus tower atk x%.1f (%.0f)" % [mult, throne1.atk])
	throne1.set_meta("ramp", {})
	_check(_near(arena.structure_shot_damage(throne1, p), arena.tower_shot_damage(nexus, p) * mult), "crystal hero shot = nexus tower shot x%.1f" % mult)
	arena.elapsed += 2.0
	_check(_near(arena.structure_shot_damage(throne1, p), arena.tower_shot_damage(nexus, p) * mult * (1.0 + pct)), "crystal ramps too")
	p.global_position = throne1.global_position + Vector3(4.0, 0, 0)
	throne1.atk_timer = 0.0
	var hp0 = p.hp
	throne1._tower_update()
	_check(throne1.tower_target == p and p.hp < hp0, "crystal shoots an enemy hero in range (%.0f dmg)" % (hp0 - p.hp))
	_check(_near(throne1.atk_timer, 2.0), "crystal fires every 2 s (timer %.2f)" % throne1.atk_timer)
	p.global_position = Vector3(0, 0, 60)
	p.hp = p.max_hp

	# ------------------------------------------------------------ (3) lane altar shield
	var seal_hp0 = seal10.max_hp
	_kill(t1, p)
	_check(seal10.shield <= 0.0, "no altar shield after the outer tower")
	var t2 = _tower(1, 0, 2)
	_kill(t2, p)
	var fd = bal["seal"]["front_down"]
	_check(_near(seal10.max_hp, seal_hp0 * (1.0 + float(fd["hp_bonus_pct"]))) and _near(seal10.hp, seal10.max_hp), "altar max hp +%d%% and healed (%.0f -> %.0f)" % [int(float(fd["hp_bonus_pct"]) * 100.0), seal_hp0, seal10.max_hp])
	_check(_near(seal10.shield, seal_hp0 * float(fd["shield_pct"])), "altar shield = %d%% of its hp (%.0f)" % [int(float(fd["shield_pct"]) * 100.0), seal10.shield])
	_check(_near(SR.shield_left(seal10), float(fd["secs"])), "altar shield lasts %d s" % int(fd["secs"]))
	var sh0 = seal10.shield
	var hpb = seal10.hp
	seal10.take_damage(1000.0, p, true, true)
	_check(_near(seal10.hp, hpb) and _near(seal10.shield, sh0 - 1000.0), "altar shield absorbs damage first")
	var snap = NetSnapshot.decode(NetSnapshot.encode(arena, 1))
	var srow = null
	for r in snap.get("units", []):
		if int(r[0]) == seal10.net_id:
			srow = r
	_check(srow != null and _near(float(srow[7]), seal10.shield) and _near(float(srow[5]), seal10.max_hp), "net snapshot carries the altar shield and new max hp")
	SR.tick(arena, float(fd["secs"]) - 1.0)
	_check(seal10.shield > 0.0, "shield still up before the timer")
	SR.tick(arena, 1.5)
	_check(seal10.shield == 0.0 and SR.shield_left(seal10) == 0.0, "altar shield removed after %d s" % int(fd["secs"]))
	_check(_near(seal10.max_hp, seal_hp0 * 1.2), "hp bonus stays")

	# ------------------------------------------------------------ (4) super minions only in the broken lane
	arena.empower_left = {0: 0.0, 1: 0.0}
	arena.empower_lords = {0: [], 1: []}
	_kill(seal10, p)
	_check(not arena.seals[1].has(0), "altar destroyed")
	arena._spawn_queue.clear()
	arena._queue_wave()
	_check(_queued(0, 0, "super_minion") == 1 and _queued(0, 1, "super_minion") == 0 and _queued(0, 2, "super_minion") == 0,
		"super minion only in the lane with the destroyed altar")
	_check(not SR.guards_active(arena, 1) and _queued(1, 0, "guard_minion") == 0, "no 保塔兵 while other altars stand")

	# ------------------------------------------------------------ (5) guards when every altar is down
	for lane in [1, 2]:
		_kill(_tower(1, lane, 1), p)
		_kill(_tower(1, lane, 2), p)
		_kill(arena.seals[1][lane], p)
	_check(arena.seals[1].is_empty() and SR.guards_active(arena, 1), "all altars down: guards active")
	arena._spawn_queue.clear()
	arena._queue_wave()
	var per = int(bal["guard_minion"]["per_lane"])
	var ok_g = true
	for lane in 3:
		ok_g = ok_g and _queued(1, lane, "guard_minion") == per and _queued(0, lane, "super_minion") == 1 and _queued(0, lane, "guard_minion") == 0
	_check(ok_g, "%d 保塔兵 per lane for the defender, super minions in every lane for the attacker" % per)
	var before = arena.units.size()
	arena._spawn_minion(1, 0, "guard_minion")
	var g = arena.units[arena.units.size() - 1]
	_check(arena.units.size() == before + 1 and g.kind == "super_minion" and g.unit_name == "保塔兵" and arena.killer_label(g) == "保塔兵", "guard spawns as 保塔兵 (super-minion body)")
	arena._spawn_queue.clear()

	# ------------------------------------------------------------ (6) crystal shield cycle
	var shc = thb["shield"]
	SR.tick(arena, 0.01)
	_check(throne1.shield == 0.0 and not SR.crystal_exposed(throne1), "no crystal shield while base towers stand")
	for t in arena.towers[1].duplicate():
		if t.tier == 3:
			_kill(t, p)
	_check(SR.crystal_exposed(throne1) and throne1.is_targetable(), "crystal exposed")
	var t0 = arena.elapsed
	SR.tick(arena, 0.01)
	_check(_near(throne1.shield, throne1.max_hp * float(shc["pct"])), "crystal gets %d%% max hp shield at once (%.0f)" % [int(float(shc["pct"]) * 100.0), throne1.shield])
	arena.elapsed = t0 + float(shc["lasts"]) - 1.0
	SR.tick(arena, float(shc["lasts"]) - 1.0)
	_check(throne1.shield > 0.0, "crystal shield up at %d s" % int(float(shc["lasts"]) - 1.0))
	arena.elapsed = t0 + float(shc["lasts"]) + 0.5
	SR.tick(arena, 1.5)
	_check(throne1.shield == 0.0, "crystal shield gone after %d s" % int(shc["lasts"]))
	arena.elapsed = t0 + float(shc["every"]) - 1.0
	SR.tick(arena, 0.01)
	_check(throne1.shield == 0.0, "no new shield before %d s" % int(shc["every"]))
	arena.elapsed = t0 + float(shc["every"]) + 0.1
	SR.tick(arena, 0.01)
	_check(_near(throne1.shield, throne1.max_hp * float(shc["pct"])), "crystal shield again %d s after the previous one" % int(shc["every"]))

	# ------------------------------------------------------------ (7) boss minion buff: fixed buff_secs (v0.12.3 default)
	var fake = Node3D.new()
	root.add_child(fake)
	fake.global_position = Vector3(0, 0, 0)
	var bsecs = float(bal["boss"]["buff_secs"])
	_check(not bool(bal["boss"]["empower_until_lord_dies"]) and _near(bsecs, 50.0), "default: minion buff on a fixed 50 s timer")
	arena._on_boss_died(fake, p, p)
	_check(_near(arena.empower_left[0], bsecs) and arena.empower_lords[0].size() == 1, "boss kill: minion buff = buff_secs, lord tracked")
	arena._tick_empower(bsecs - 1.0)
	_check(arena.empower_left[0] > 0.0 and not arena.empower_lords[0].is_empty(), "minion buff still up at %d s" % int(bsecs - 1.0))
	arena._tick_empower(1.5)
	_check(arena.empower_left[0] == 0.0 and not arena.empower_lords[0][0].dead, "minion buff ends at buff_secs while the lord still lives")
	# old rule behind the flag: lasts until the shadow lord dies
	bal["boss"]["empower_until_lord_dies"] = true
	arena.empower_left[0] = bsecs
	arena._tick_empower(bsecs + 30.0)
	_check(arena.empower_left[0] > 0.0, "buff outlasts buff_secs while the lord lives")
	var lord = arena.empower_lords[0][0]
	lord.dead = true
	arena._tick_empower(0.05)
	_check(arena.empower_left[0] == 0.0, "buff ends when the lord dies")
	arena.empower_lords[0] = []
	arena.empower_left[0] = 50.0
	arena._tick_empower(10.0)
	_check(_near(arena.empower_left[0], 40.0), "no lord: timer fallback")
	bal["boss"]["empower_until_lord_dies"] = false

	print("structures_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)
