extends SceneTree
## Effect cost in a 10-hero fight: all heroes spam every skill at each other for N frames; prints ms / frame (script + node churn;
## headless has no GPU cost). Run with a fixed timestep so before / after are comparable:
##   godot --headless --fixed-fps 60 --path . --script res://tools/vfx/vfx_perf.gd -- quality=2 frames=900
var arena = null
var n := 0
var frames := 900
var t0 := 0
var worst := 0.0
var last := 0
var sum_nodes := 0
var peak_nodes := 0
var casts := 0


func _process(_d) -> bool:
	n += 1
	if n == 1:
		for a in OS.get_cmdline_user_args():
			var kv = str(a).split("=", true, 1)
			if kv.size() == 2:
				if kv[0] == "quality":
					Settings.set_value("vfx_quality", int(kv[1]))
				elif kv[0] == "frames":
					frames = int(kv[1])
		Settings.set_value("auto_learn", true)
		seed(1234)
		arena = load("res://src/gameplay/arena.gd").new()
		root.add_child(arena)
		arena.start("harold")
		arena.wave_timer = 5.0
	elif n == 3:
		_cluster()
	elif n > 10:
		if n == 11:
			t0 = Time.get_ticks_usec()
			last = t0
		var now = Time.get_ticks_usec()
		if n > 11:
			worst = maxf(worst, float(now - last) / 1000.0)
		last = now
		if n % 20 == 0:
			_spam()
		var nc = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		sum_nodes += nc
		peak_nodes = maxi(peak_nodes, nc)
		if n - 10 >= frames:
			var total = float(Time.get_ticks_usec() - t0) / 1000.0
			print("vfx_perf quality=%d frames=%d avg_ms=%.3f worst_ms=%.2f avg_nodes=%d peak_nodes=%d casts=%d " % [Settings.vfx_quality(), frames, total / frames, worst, sum_nodes / frames, peak_nodes, casts])
			quit()
	return false


func _cluster() -> void:
	var i = 0
	for h in arena.heroes:
		h.max_hp = 1000000.0
		h.hp = 1000000.0
		h.level = 11
		h.max_all_skills()
		var side = -1.0 if h.team == arena.player_team else 1.0
		h.global_position = Vector3(side * 3.0, 0, -4.0 + (i % 5) * 2.0)
		i += 1


func _spam() -> void:
	for h in arena.heroes:
		if h.dead:
			continue
		h.sanity = 100.0
		for s in h.skills:
			s["cd_left"] = 0.0
		var foe = null
		for e in arena.heroes:
			if e.team != h.team and not e.dead:
				foe = e
				break
		if foe == null:
			continue
		h.global_position = Vector3(-3.0 if h.team == arena.player_team else 3.0, 0, h.global_position.z)
		if h.has_method("cast_skill") and h.cast_skill(randi() % 4, foe.global_position):
			casts += 1
