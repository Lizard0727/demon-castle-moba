extends SceneTree
## Respawn position (bug report "死亡復活時可能會出現復活在原地"): a dead hero must come back at its team's spawn point and
## stay there, whatever it was doing when it died.
##  Host / offline, every hero of the roster: the hero is sent to the middle of the map, casts all four skills (opens
##  recast windows such as 伊莎贝拉 W 回溯沙漏 / 玛莉丝 W 镜中门, starts ultimate cast times, transforms), starts a recall, gets a
##  knockback and is killed. After the respawn it must stand at its spawn point with no recall / dash / recast window
##  left, and pressing every skill again (aimed at its own base) must not carry it back to where it died.
##  Online client: a ClientArena fed with the host's snapshots shows a respawned hero at its spawn point on the first
##  frame (not at the death spot for the interpolation delay), and the client's own hero does not re-send a move order
##  clicked before it died (the host would walk it back to the death spot).
## Runs at Engine.time_scale 3.
## Run: timeout 300 $G --headless --path . --script res://tests/integration/respawn_test.gd [-- --hero=isabeau]

var fails := 0
var checks := 0
var started := false
var arena = null
var only_hero := ""


class FakeClient extends ClientArena:
	var sent: Array = []

	func net_send(cmd):
		sent.append(cmd)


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


## One hero: busy at the map's middle, killed, respawned, every skill pressed again.
func _hero_case(a, h, spot: Vector3) -> void:
	var hid = str(h.hero_data.get("id", "?"))
	var killer = null
	for e in a.heroes:
		if e.team != h.team:
			killer = e
			break
	h.max_all_skills()
	h.sanity = 90.0
	h.status.clear()
	h.stun_left = 0.0
	h.global_position = a.clamp_point(spot)
	await _frames(2)
	var aim = a.clamp_point(h.global_position + Vector3(0, 0, 4))
	var opened = []
	for i in h.skills.size():
		h.skills[i]["cd_left"] = 0.0
		h.stun_left = 0.0
		h.cast_skill(i, aim)
		await _frames(1)
		if float(h.skills[i].get("recast_left", 0.0)) > 0.0:
			opened.append(i)
	h.stun_left = 0.0
	h.status.erase("fear")
	h.recall_left = -1.0
	h.start_recall()
	h.displace(Vector3(4, 0, 0), 0.6)
	await _frames(1)
	var death_spot = h.global_position
	await _kill(h, killer)
	_check(h.dead, "%s: killed" % hid)
	if not h.dead:
		return
	await _wait(a, 0.4)   # lie dead for a moment (net clients keep receiving snapshots)
	h.respawn_left = 0.05
	var guard = 0
	while h.dead and guard < 400:
		await process_frame
		guard += 1
	_check(not h.dead, "%s: respawned" % hid)
	await _frames(2)
	var sp = _spawn_of(a, h)
	_check(_flat(h.global_position, sp) < 2.0, "%s: respawns at its spawn point (%.1f m from it, %.1f m from the death spot)" % [hid, _flat(h.global_position, sp), _flat(h.global_position, death_spot)])
	_check(h.recall_left <= 0.0 and h._disp_left <= 0.0 and h.cast_wait.is_empty(), "%s: no recall / dash / cast time survives death (recall %.2f disp %.2f)" % [hid, h.recall_left, h._disp_left])
	var open_after = []
	for i in h.skills.size():
		if float(h.skills[i].get("recast_left", 0.0)) > 0.0:
			open_after.append(i)
	_check(open_after.is_empty(), "%s: no recast window survives death (open before death %s, after %s)" % [hid, opened, open_after])
	# press every skill again, aimed at the own base: nothing may take the hero back to where it died
	var home = a.fountain_point(h.team)
	for i in h.skills.size():
		h.stun_left = 0.0
		h.cast_skill(i, a.clamp_point(h.global_position + (home - h.global_position).normalized() * 3.0))
		await _frames(1)
	await _wait(a, 0.6)
	var back = _flat(sp, death_spot) - _flat(h.global_position, death_spot)
	_check(back < 12.0, "%s: skills pressed after the respawn do not carry it back toward the death spot (moved %.1f m closer)" % [hid, back])
	h.recall_left = -1.0
	h.global_position = sp


func _host_all() -> void:
	var ids = []
	for d in GameData.heroes():
		if only_hero == "" or str(d["id"]) == only_hero:
			ids.append(str(d["id"]))
	print("host: %d heroes" % ids.size())
	var b = 0
	while b < ids.size():
		var chunk = ids.slice(b, b + 10)
		b += 10
		if arena != null:
			arena.queue_free()
			await _frames(2)
		arena = Arena.new()
		root.add_child(arena)
		await process_frame
		arena.start(_config(chunk))
		await process_frame
		_quiet(arena)
		await process_frame
		for i in mini(chunk.size(), arena.heroes.size()):
			var h = arena.heroes[i]
			for o in arena.heroes:
				if o != h and not o.dead:
					o.global_position = _spawn_of(arena, o)
			await _hero_case(arena, h, Vector3(-3.0 + (i % 3) * 3.0, 0, -2.0 + (i % 2) * 4.0))
	# 伊莎贝拉 W / 玛莉丝 W specifically: anchor at the middle, die inside the 4 s window, respawn, press W
	if only_hero == "" or only_hero == "isabeau":
		await _recast_anchor_case("isabeau", 1)
		await _recast_anchor_case("maelis", 2)


func _recast_anchor_case(hid: String, slot_idx: int) -> void:
	if arena != null:
		arena.queue_free()
		await _frames(2)
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(_config([hid, "aldric"]))
	await process_frame
	_quiet(arena)
	await process_frame
	var h = arena.player
	h.max_all_skills()
	h.sanity = 90.0
	h.global_position = arena.clamp_point(Vector3(0, 0, 0))
	await _frames(2)
	var ok = h.cast_skill(slot_idx, arena.clamp_point(Vector3(0, 0, 3)))
	_check(ok and float(h.skills[slot_idx].get("recast_left", 0.0)) > 0.0, "%s: first cast opens the recast window" % hid)
	var death_spot = h.global_position
	await _kill(h, arena.heroes[5])
	h.respawn_left = 0.05
	var guard = 0
	while h.dead and guard < 400:
		await process_frame
		guard += 1
	await _frames(2)
	var sp = _spawn_of(arena, h)
	h.cast_skill(slot_idx, arena.clamp_point(sp + Vector3(0, 0, 2)))
	await _wait(arena, 0.5)
	_check(_flat(h.global_position, sp) < 10.0, "%s: pressing the recast skill after the respawn keeps it at the base (%.1f m from spawn, %.1f m from the death spot)" % [hid, _flat(h.global_position, sp), _flat(h.global_position, death_spot)])


## Online: host Arena + FakeClient(ClientArena) in one tree, snapshots piped by hand every frame.
func _client_case() -> void:
	if arena != null:
		arena.queue_free()
		await _frames(2)
		arena = null
	var ids = ["aldric", "isabeau", "maelis", "hastur", "nyar"]
	var host = Arena.new()
	root.add_child(host)
	await process_frame
	host.start(_config(ids, 0))
	await process_frame
	_quiet(host)
	var cl = FakeClient.new()
	root.add_child(cl)
	await process_frame
	cl.start(_config(ids, 1))   # the client plays slot 1
	await process_frame
	var seq = [0]
	var sync = func():
		seq[0] += 1
		cl.apply_snapshot(NetSnapshot.decode(NetSnapshot.encode(host, seq[0], -1)))
	for k in 5:
		sync.call()
		await process_frame
	var by_slot = {}
	for u in cl.heroes:
		by_slot[u.slot] = u
	_check(cl.player != null and cl.player.slot == 1, "client: plays slot 1")
	# --- a remote enemy hero (slot 6) and the client's own hero (slot 1) die in the middle
	var host_slot = {}
	for u in host.heroes:
		host_slot[u.slot] = u
	var hr = host_slot[6]
	var hp1 = host_slot[1]
	var cr = by_slot.get(6, null)
	var cp = by_slot.get(1, null)
	hr.global_position = host.clamp_point(Vector3(2, 0, 4))
	hp1.global_position = host.clamp_point(Vector3(-2, 0, -4))
	for k in 12:
		sync.call()
		await process_frame
	await _wait(cl, 0.25)
	_check(cr != null and _flat(cr.global_position, hr.global_position) < 1.0, "client: remote hero shown at the host position before death")
	var death_r = hr.global_position
	var death_p = hp1.global_position
	cp.move_target = death_p + Vector3(1, 0, 0)   # an order clicked just before / while dying
	cl.sent.clear()
	await _kill(hr, host_slot[0])
	await _kill(hp1, host_slot[5])
	for k in 20:   # dead for a while: the death-spot samples pile up in the client's track
		sync.call()
		await process_frame
	_check(cr.dead and cp.dead, "client: both heroes dead on the client")
	cp.move_target = death_p + Vector3(1, 0, 0)
	hr.respawn_left = 0.01
	hp1.respawn_left = 0.01
	var guard = 0
	while (hr.dead or hp1.dead) and guard < 200:
		await process_frame
		guard += 1
	sync.call()
	await process_frame   # one puppet_tick
	var sp_r = _spawn_of(host, hr)
	var sp_p = _spawn_of(host, hp1)
	_check(not cr.dead and not cp.dead, "client: both heroes revived on the client")
	_check(_flat(cr.global_position, sp_r) < 1.5, "client: remote hero appears at its spawn point on the first frame (%.1f m from spawn, %.1f m from the death spot)" % [_flat(cr.global_position, sp_r), _flat(cr.global_position, death_r)])
	_check(_flat(cp.global_position, sp_p) < 1.5, "client: own hero appears at its spawn point on the first frame (%.1f m from spawn)" % _flat(cp.global_position, sp_p))
	for k in 6:
		sync.call()
		await process_frame
	var moves = []
	for c in cl.sent:
		if str(c.get("t", "")) in ["move", "attack", "amove"]:
			moves.append(c)
	_check(moves.is_empty(), "client: no order from before the death is re-sent after the respawn (%s)" % [moves])
	_check(cp.move_target == null, "client: own hero has no stale move target after the respawn")
	_check(_flat(cr.global_position, sp_r) < 1.5 and _flat(cp.global_position, sp_p) < 1.5, "client: both stay at their spawn points")
	cl.queue_free()
	host.queue_free()
	await _frames(2)


func _run():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hero="):
			only_hero = a.substr(7)
	print("== respawn test ==")
	Engine.time_scale = 3.0
	var t0 = Time.get_ticks_msec()
	await _host_all()
	if arena != null:
		arena.queue_free()
		await _frames(2)
		arena = null
	if only_hero == "":
		await _client_case()
	Engine.time_scale = 1.0
	print("")
	print("RESPAWN TEST: %d checks, %d failures (%.1f s)" % [checks, fails, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if fails > 0 else 0)
