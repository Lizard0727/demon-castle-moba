extends SceneTree
## Headless smoke test: starts a 5v5 match directly on the Arena (no menus), lets AI play, casts all
## of the player's skills and prints the state. Run:
## godot --headless --path . --script res://tests/integration/smoke_test.gd [-- --seconds=120]

var arena = null
var t = 0.0
var step = 0
var limit = 120.0
var events = {}
var ended = false
var map_id = "classic"   # --map=canyon
var ai_player = false     # --ai-player: the player's hero is AI controlled too (fair 5v5 for match length checks)
var started = false
var lane_max_prog = [0.0, 0.0, 0.0]   # furthest lane fraction any team-0 minion reached (per lane)
var lane_min_prog = [1.0, 1.0, 1.0]   # smallest fraction reached by a team-1 minion


func _initialize():
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])
		if a == "--ai-player":
			ai_player = true
		if a.begins_with("--map="):
			map_id = a.split("=")[1]
	arena = Arena.new()
	root.add_child(arena)
	arena.game_event.connect(func(type, data): events[type] = events.get(type, 0) + 1)
	arena.match_ended.connect(func(r):
		ended = true
		print("MATCH ENDED winner=", r["winner"], " duration=", int(r["duration"]), " kills=", r["team_kills"], " towers=", r["team_towers"], " mvp=", r["mvp_slot"])
		for p in r["players"]:
			print("   ", p["slot"], " ", p["hero"], " ", p["ai_level"], " lv", p["level"], " ", p["kills"], "/", p["deaths"], "/", p["assists"], " score ", p["score"]))


func _process(delta):
	if not arena.running and not started:
		started = true
		arena.heroes_data = GameData.heroes()
		var cfg = arena._default_config("selena")
		cfg["map"] = map_id
		arena.start(cfg)
		if ai_player:
			arena.player.is_player = false
			arena.player.ai_level = "normal"
		print("ARENA units=", arena.units.size(), " heroes=", arena.heroes.size(), " player=", arena.player.hero_data["id"])
		return false
	t += delta
	var p = arena.player
	if step >= 1 and step < 3:
		for u in arena.units:
			if is_instance_valid(u) and not u.dead and u.kind in ["minion", "ranged_minion", "cannon", "super_minion"] and u.lane >= 0 and u.lane < 3:
				var s = arena.geo.project(u.lane, u.global_position)
				if u.team == 0:
					lane_max_prog[u.lane] = maxf(lane_max_prog[u.lane], s)
				else:
					lane_min_prog[u.lane] = minf(lane_min_prog[u.lane], s)
	if ai_player and step == 0:
		step = 2
	if step == 0 and t > 1.0:
		step = 1
		p.move_target = arena.geo.sample(1, 0.3)
	if step == 1 and t > 8.0:
		step = 2
		for i in range(4):
			print("cast ", i, " -> ", p.cast_skill(i, p.global_position + Vector3(5, 0, 0)))
	if step == 2 and (t > limit or ended):
		step = 3
		print("t=", t, " units=", arena.units.size(), " elapsed=", arena.elapsed, " running=", arena.running)
		for h in arena.heroes:
			print("  ", h.slot, " ", h.hero_data["id"], " ", h.ai_level, " team=", h.team, " hp=", int(h.hp), " lvl=", h.level, " gold=", int(h.gold), " K/D/A=", h.stats["kills"], "/", h.stats["deaths"], "/", h.stats["assists"], " cs=", h.stats["minions"], " dead=", h.dead, " mode=", h.brain.get("mode", ""))
		print("events: ", events)
		print("map=", arena.map.id, " lane progress reached: team0 max ", lane_max_prog, " team1 min ", lane_min_prog)
		var camps_alive = 0
		var neutrals = []
		for sl in arena.slots:
			if sl["unit"] != null and is_instance_valid(sl["unit"]):
				if sl["kind"] == "camp":
					camps_alive += 1
				else:
					neutrals.append(sl["kind"])
		print("camps alive: ", camps_alive, " / ", arena.slots.size() - 2, " neutrals up: ", neutrals, " beast/boss kills by team: ", arena.team_dragons, arena.team_bosses)
		print("towers left: ", arena.towers[0].size(), " / ", arena.towers[1].size(), " kills ", arena.team_kills)
		quit()
	return false
