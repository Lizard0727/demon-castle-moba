extends SceneTree
## Smoke probe for hero batch B (lucan, maelis, brannoch, hollis): starts a 5v5 Arena whose team 0 contains all four
## (the player plays one), lets the AI fight ~60 s of sim time, casts the player's skills now and then, and reports
## state. SCRIPT ERROR lines in the output (grep) are the real verdict.
## Run:  timeout 300 $G --headless --path . --script res://tests/integration/hero_probe_b_test.gd [-- --player=lucan --seconds=60]

const HEROES_B = ["lucan", "maelis", "brannoch", "hollis"]
var arena = null
var started = false
var player_hero = "lucan"
var limit = 60.0
var t0 = -1.0
var casts = 0
var next_cast = 5.0


func _initialize():
	Engine.time_scale = 4.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--player="):
			player_hero = a.split("=")[1]
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])


func _config():
	var mine = HEROES_B.duplicate()
	mine.erase(player_hero)
	var team0 = [player_hero] + mine + ["aldric"]
	var team1 = ["selena", "orrin", "lila", "harold", "viola"]
	var players = []
	for i in 10:
		var team = 0 if i < 5 else 1
		var hid = team0[i] if team == 0 else team1[i - 5]
		players.append({"slot": i, "team": team, "name": "测试%d" % i, "hero": hid, "is_player": i == 0,
			"ai_level": "" if i == 0 else "normal", "spells": ["flash", "ignite"]})
	return {"mode": "5v5", "player_slot": 0, "players": players, "seed": 11}


func _process(_delta):
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		var cfg = _config()
		var errs = MatchBuilder.validate(cfg)
		if not errs.is_empty():
			print("CONFIG PROBLEMS: ", errs)
		arena.start(cfg)
		t0 = arena.elapsed
		print("PROBE start player=", arena.player.hero_data["id"], " heroes=", arena.heroes.size())
		return false
	if not arena.running:
		return false
	var el = arena.elapsed - t0
	if el > next_cast and not arena.player.dead:
		next_cast += 4.0
		var p = arena.player
		var foe = null
		var best = 1.0e9
		for h in arena.heroes:
			if h.team != p.team and not h.dead:
				var d = h.global_position.distance_to(p.global_position)
				if d < best:
					best = d
					foe = h
		var aim = foe.global_position if foe != null else p.global_position + Vector3(4, 0, 0)
		for i in 4:
			if p.cast_skill(i, aim):
				casts += 1
	if el >= limit:
		print("PROBE done sim=%ds casts=%d units=%d" % [int(el), casts, arena.units.size()])
		for h in arena.heroes:
			if h.hero_data["id"] in HEROES_B:
				print("  %s team=%d lvl=%d hp=%d/%d K/D/A=%d/%d/%d dead=%s" % [h.hero_data["id"], h.team, h.level, int(h.hp), int(h.max_hp),
					h.stats["kills"], h.stats["deaths"], h.stats["assists"], h.dead])
		quit(0)
	return false
