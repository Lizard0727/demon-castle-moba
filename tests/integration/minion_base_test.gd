extends SceneTree
## Regression: lane minions that finished their lane must keep walking to the enemy throne (they used to oscillate around
## the last waypoint on the canyon map, ~14 m short of the throne). Headless; exit 1 on FAIL.
## Run: timeout 120 $G --headless --fixed-fps 60 --path . --script res://tests/integration/minion_base_test.gd
var started := false


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _run():
	var fails := 0
	for map_id in ["canyon", "classic"]:
		var arena = Arena.new()
		root.add_child(arena)
		arena.heroes_data = GameData.heroes()
		var cfg = arena._default_config("selena")
		cfg["map"] = map_id
		arena.start(cfg)
		await process_frame
		Engine.time_scale = 4.0
		arena.wave_timer = 1.0e9
		for sl in arena.slots:
			sl["timer"] = 1.0e9
		for u in arena.units.duplicate():
			if is_instance_valid(u) and (u.kind in ["minion", "ranged_minion", "super_minion", "cannon"] or (u.team == 1 and u.kind in ["tower", "seal", "inhibitor"])):
				u.queue_free()
				arena.units.erase(u)
		for h in arena.heroes:   # enemy heroes sit this out (dead, no respawn) so a defender can't hold the minion in a fight
			if h.team == 1:
				h.dead = true
				h.respawn_left = 1.0e9
				h.visible = false
		var path = arena.geo.path_for(0, 1)
		var m = Unit.new()
		m.setup_simple("minion", 0, arena.balance["minion"].duplicate(), arena, Color.WHITE, Vector3(1, 1, 1), false)
		m.max_hp = 1.0e7
		m.hp = 1.0e7
		arena._add_unit(m)
		m.global_position = path[path.size() - 1] + Vector3(-1.0, 0, 1.0)
		m.lane = 1
		m.wp_index = path.size() - 1
		for i in 60 * 12:
			await process_frame
		var d = m.global_position.distance_to(arena.throne_point(1))
		var ok = d < 8.0
		print(("PASS" if ok else "FAIL"), ": ", map_id, " minion ends ", snappedf(d, 0.1), " m from the enemy throne")
		if not ok:
			fails += 1
		arena.queue_free()
		Engine.time_scale = 1.0
		await process_frame
	quit(1 if fails > 0 else 0)
