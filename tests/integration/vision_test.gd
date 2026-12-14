extends SceneTree
## Fog-of-war leak test: enemies outside friendly vision are fully hidden (node tree, minimap, effects, popups, sounds, net snapshot).

var fails := 0
var arena = null
var started := false


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", m)


func _enemy_hero():
	for h in arena.heroes:
		if h.team != arena.player_team:
			return h
	return null


func _run() -> void:
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("selena")
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	for u in arena.units.duplicate():
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
			arena.units.erase(u)
			u.queue_free()
	var p = arena.player
	var e = _enemy_hero()
	var far = p.global_position + Vector3(60, 0, 0)
	e.global_position = far
	arena.cam_focus = far   # camera dragged onto the enemy, far from the hero
	arena.update_vision()
	_check(not e.seen and not e.visible, "far enemy hero hidden (seen=false, node invisible)")
	# effects at the hidden spot are dropped
	var n0 = arena.get_child_count()
	arena.spawn_popup(far, "99", Color.RED)
	arena.spawn_ring(far, 2.0, Color.RED)
	arena.spawn_beam(far, far + Vector3(3, 0, 0), Color.RED)
	_check(arena.get_child_count() == n0, "no popup / ring / beam spawned in the fog")
	arena.spawn_popup(p.global_position, "99", Color.RED)
	_check(arena.get_child_count() > n0, "popup inside own vision still spawns")
	_check(arena.fx_hidden(far) and not arena.fx_hidden(p.global_position), "fx_hidden follows vision")
	# minimap draws no marker: reads u.seen
	# enters vision
	e.global_position = p.global_position + Vector3(6, 0, 0)
	arena.update_vision()
	_check(e.seen and e.visible, "enemy in hero vision is visible")
	# bush rule
	if arena.terrain != null:
		var bush_hid = arena.terrain.hides(e, p.team)
		_check(not bush_hid or not e.seen, "bush-hidden hero not seen")
	# stealth rule: hidden unless within 3
	for a in arena.units:
		if a.team == p.team and a != p and a.kind != "tower":
			a.global_position = Vector3(300, 0, 300)
	p.global_position = Vector3(0, 0, 30)
	e.global_position = p.global_position + Vector3(6, 0, 0)
	e.add_status("stealth", 5.0)
	arena.update_vision()
	_check(not e.seen, "stealthed enemy at 6 not seen")
	e.global_position = p.global_position + Vector3(2, 0, 0)
	arena.update_vision()
	_check(e.seen, "stealthed enemy within 3 seen")
	e.status.erase("stealth")
	# reveal effect
	e.add_status("stealth", 5.0)
	e.add_status("revealed", 5.0)
	e.global_position = p.global_position + Vector3(8, 0, 0)
	arena.update_vision()
	_check(e.seen, "revealed stealth enemy seen in vision")
	e.status.clear()
	# ally ward-like vision: an allied minion extends vision
	e.global_position = p.global_position + Vector3(60, 0, 0)
	arena._spawn_minion(p.team, 0, "minion")
	var m = arena.units[arena.units.size() - 1]
	m.global_position = e.global_position + Vector3(5, 0, 0)
	arena.update_vision()
	_check(e.seen and e.visible, "ally minion vision reveals far enemy")
	m.dead = true
	arena.update_vision()
	_check(not e.seen and not e.visible, "dead ally vision removed -> hidden again")
	# enemy minion / summon far away hidden
	arena._spawn_minion(1 - p.team, 0, "minion")
	var em = arena.units[arena.units.size() - 1]
	em.global_position = p.global_position + Vector3(70, 0, 0)
	arena.update_vision()
	_check(not em.seen and not em.visible, "far enemy minion hidden")
	# net filter
	var tm = p.team
	var bytes = NetSnapshot.encode(arena, 1, tm)
	var snap = NetSnapshot.decode(bytes)
	var ids = []
	for r in snap["units"]:
		ids.append(int(r[0]))
	_check(not ids.has(e.net_id) and snap["g"]["hid"].has(e.net_id), "host snapshot omits fogged enemy, lists id as hidden")
	_check(not ids.has(em.net_id), "host snapshot omits fogged enemy minion")
	_check(ids.has(p.net_id), "own hero present in snapshot")
	var bytes2 = NetSnapshot.encode(arena, 2, 1 - tm)
	var ids2 = []
	for r in NetSnapshot.decode(bytes2)["units"]:
		ids2.append(int(r[0]))
	_check(ids2.has(e.net_id), "enemy team still sees its own hero")
	var nh = NetHost.new()
	nh.arena = arena
	var sl = arena.sight_list(tm)
	var kd = {"victim_slot": e.slot, "victim_team": e.team, "killer_slot": p.slot, "killer_team": tm, "killer_name": "小兵"}
	var evs = [["popup", far, "1", Color.RED], ["popup", p.global_position, "1", Color.RED], ["px", "x", far, {}], ["ev", "kill", kd]]
	var out = nh.filter_events(evs, tm, sl)
	_check(out.size() == 2, "events outside team vision filtered (%d)" % out.size())
	_check(out.any(func(x): return x[0] == "ev" and x[1] == "kill"), "kill events are team-global (never fog-filtered), banner reaches clients")
	print("vision_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
