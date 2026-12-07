extends SceneTree
## Probe for batch-C heroes (sevrin, morwen, tamsin): starts a 5v5 AI match with all four on team 0, runs it
## `--seconds=N` (sim seconds) and prints per-hero stats, casts and unit counts (summons).
## Run: timeout 300 $G --headless --path . --script res://tests/integration/hero_probe_c_test.gd -- --seconds=90
## Then grep the output for "SCRIPT ERROR" (must be 0).

var arena = null
var started = false
var limit = 90.0
var casts = {}
var shots = ""
var player_hero = "sevrin"
var shot_done = false
var summons_seen = 0


func _initialize():
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])
		if a.begins_with("--shots="):
			shots = a.split("=")[1]
		if a.begins_with("--hero="):
			player_hero = a.split("=")[1]


func _config():
	var t0 = ["tamsin", "sevrin", "morwen", "harold", "viola"]
	var j = t0.find(player_hero)
	if j >= 0:
		t0[j] = t0[1]
	t0[1] = player_hero
	var t1 = ["aldric", "orrin", "lila", "jasper", "thorne"]
	var players = []
	for team in [0, 1]:
		var list = t0 if team == 0 else t1
		for i in 5:
			var is_pl = team == 0 and i == 1
			players.append({"slot": team * 5 + i, "team": team, "name": "你" if is_pl else "旅人%d" % (team * 5 + i), "hero": list[i],
				"is_player": is_pl, "ai_level": "" if is_pl else "normal", "spells": []})
	return {"mode": "practice", "player_slot": 1, "players": players, "seed": 1}


func _process(_delta):
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		arena.start(_config())
		print("PROBE heroes=", arena.heroes.size(), " player=", arena.player.hero_data["id"])
		return false
	if not arena.running:
		return false
	var n = 0
	for u in arena.units:
		if u.kind == "summon" and not u.dead:
			n += 1
	summons_seen = maxi(summons_seen, n)
	if shots != "" and not shot_done and arena.elapsed > 6.0:
		shot_done = true
		DirAccess.make_dir_recursive_absolute(shots)
		var img = root.get_viewport().get_texture().get_image()
		img.save_png("%s/ingame_%s.png" % [shots, player_hero])
		print("PROBE shot saved ", player_hero)
	if arena.elapsed > limit:
		for h in arena.heroes:
			print("  ", h.slot, " ", h.hero_data["id"], " lvl=", h.level, " hp=", int(h.hp), "/", int(h.max_hp), " K/D/A=", h.stats["kills"], "/", h.stats["deaths"], "/", h.stats["assists"], " dead=", h.dead)
		print("PROBE max summons alive=", summons_seen, " elapsed=", int(arena.elapsed))
		quit(0)
	return false
