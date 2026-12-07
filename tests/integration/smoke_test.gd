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


func _initialize():
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])
	arena = Arena.new()
	root.add_child(arena)
	arena.game_event.connect(func(type, data): events[type] = events.get(type, 0) + 1)
	arena.match_ended.connect(func(r):
		ended = true
		print("MATCH ENDED winner=", r["winner"], " duration=", int(r["duration"]), " kills=", r["team_kills"], " towers=", r["team_towers"], " mvp=", r["mvp_slot"])
		for p in r["players"]:
			print("   ", p["slot"], " ", p["hero"], " ", p["ai_level"], " lv", p["level"], " ", p["kills"], "/", p["deaths"], "/", p["assists"], " score ", p["score"]))


func _process(delta):
	if not arena.running:
		arena.start("selena")
		print("ARENA units=", arena.units.size(), " heroes=", arena.heroes.size(), " player=", arena.player.hero_data["id"])
		return false
	t += delta
	var p = arena.player
	if step == 0 and t > 1.0:
		step = 1
		p.move_target = Vector3(-30, 0, 0)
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
		print("towers left: ", arena.towers[0].size(), " / ", arena.towers[1].size(), " kills ", arena.team_kills)
		quit()
	return false
