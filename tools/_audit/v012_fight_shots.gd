extends SceneTree
## v0.12 check: a real strong-AI bot match with the HUD, fast-forwarded; saves frame bursts of team fights and of the
## moments a lane altar / the crystal gets its shield (and the crystal shooting), so overhead bars, names, damage
## numbers, bolts, cast-time telegraphs and shield effects can be looked at.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1920x1080 \
##     --fixed-fps 20 --script res://tools/_audit/v012_fight_shots.gd -- --out=DIR --lineup=a,b,... --seed=N --map=classic
var out_dir := "build/shots/v012"
var lineup: Array = []
var seed_n := 1001
var map_id := "classic"
var fast := 5.0
var max_t := 1800.0
var fights_max := 4
var arena = null
var hud = null
var burst := {}          # {name, left, every, n, t_end}
var fights := 0
var last_fight_t := -100.0
var frame := 0
var events: Array = []
var altar_shots := 0
var crystal_shots := 0
var cast_shots := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var k = a.get_slice("=", 0)
		var v = a.get_slice("=", 1)
		match k:
			"--out": out_dir = v
			"--lineup": lineup = v.split(",")
			"--seed": seed_n = int(v)
			"--map": map_id = v
			"--fast": fast = float(v)
			"--max": max_t = float(v)
			"--fights": fights_max = int(v)
	seed(seed_n * 7717 + 3)
	_start.call_deferred()


func _start() -> void:
	Settings.set_value("auto_learn", true)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var players = []
	for team in [0, 1]:
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "", "hero": lineup[team * 5 + i],
				"is_player": team * 5 + i == 0, "ai_level": "strong", "spells": []})
	arena.game_event.connect(_on_event)
	arena.start({"mode": "practice", "player_slot": 0, "players": players, "seed": seed_n, "map": map_id})
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	for h in arena.heroes:
		h.is_player = false   # the player slot is driven by the AI too (camera follows it)
	Engine.time_scale = fast
	DirAccess.make_dir_recursive_absolute(out_dir)


func _on_event(type, data) -> void:
	if arena == null:
		return
	events.append("%.1f %s %s" % [arena.elapsed, type, JSON.stringify(data)])
	if type == "altar_shielded" and altar_shots < 2 and burst.is_empty():
		var s = arena.seals[int(data["team"])].get(int(data["lane"]), null)
		if s != null:
			altar_shots += 1
			_begin("altar%d" % altar_shots, s, 24, 3)
	elif type == "crystal_shielded" and crystal_shots < 2 and burst.is_empty():
		crystal_shots += 1
		_begin("crystal%d" % crystal_shots, arena.thrones[int(data["team"])], 40, 3)


func _begin(name: String, target, n: int, every: int) -> void:
	burst = {"name": name, "n": n, "every": every, "i": 0, "target": target}
	Engine.time_scale = 1.0
	root.disable_3d = false
	if target != null and is_instance_valid(target):
		arena.spectate_target = target
	print("BURST ", name, " t=", arena.elapsed)


func _fight_center():
	## a spot with >= 3 living heroes of each team within 9 m of it (a team fight); returns the hero there or null
	for h in arena.heroes:
		if h.dead:
			continue
		var c = [0, 0]
		for o in arena.heroes:
			if not o.dead and o.global_position.distance_to(h.global_position) <= 9.0:
				c[o.team] += 1
		if c[0] >= 3 and c[1] >= 3:
			return h
	return null


func _save(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	img.save_png(path)


func _process(_d) -> bool:
	if arena == null:
		return false
	frame += 1
	if arena.finished or arena.elapsed >= max_t or (fights >= fights_max and altar_shots >= 1 and crystal_shots >= 1 and burst.is_empty()):
		var f = FileAccess.open(out_dir + "/events.txt", FileAccess.WRITE)
		f.store_string("\n".join(events))
		print("SHOTS DONE fights=%d altar=%d crystal=%d t=%.0f" % [fights, altar_shots, crystal_shots, arena.elapsed])
		quit(0)
		return false
	if burst.is_empty():
		Engine.time_scale = fast
		root.disable_3d = true   # fast-forward without drawing the world (software GL is slow)
		if fights < fights_max and arena.elapsed - last_fight_t > 60.0 and arena.elapsed > 120.0:
			var c = _fight_center() if not arena.player.dead else null   # skip the death screen (dimmed view)
			if c != null:
				fights += 1
				last_fight_t = arena.elapsed
				_begin("fight%d" % fights, c, 120 if fights == 1 else 40, 1 if fights == 1 else 3)
		elif cast_shots < 3:
			for h in arena.heroes:
				var cw = h.get("cast_wait")
				if cw != null and not cw.is_empty():
					cast_shots += 1
					burst = {"name": "cast%d_%s" % [cast_shots, h.hero_data["id"]], "n": 3, "every": 1, "i": 0, "target": h}
					Engine.time_scale = 1.0
					root.disable_3d = false
					arena.spectate_target = h
					break
		return false
	var b = burst
	var tg = b["target"]
	if tg != null and is_instance_valid(tg) and not tg.dead and str(b["name"]).begins_with("fight"):
		arena.spectate_target = tg
	if frame % int(b["every"]) == 0:
		_save("%s/%s_%02d.png" % [out_dir, b["name"], int(b["i"])])
		b["i"] = int(b["i"]) + 1
		if int(b["i"]) >= int(b["n"]):
			burst = {}
			arena.spectate_target = arena.player
	return false
