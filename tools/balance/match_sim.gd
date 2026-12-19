extends SceneTree
## Headless full-match AI 5v5 simulation for balance work (docs/balance-v0.7.md).
## Drafts two teams with MatchBuilder.pick_bot_hero (seeded), plays until a nexus falls (or --max seconds) at
## Engine.time_scale 6 and prints ONE line `SIM {json}` with: duration, winner, kills, towers, tower kill times,
## per-hero level / K/D/A / damage / gold / items, and item timeline (time of first T3 and of a "full build" = 6 items
## of which >= 5 are tier 3 or finished boots). tools/balance/match_sims.py runs it N times and aggregates.
## Run: godot --headless --path . --script res://tools/balance/match_sim.gd -- --map=classic --seed=3 [--level=normal]
## 铭文徽记 (src/meta/runes.gd): --runes=none (default) | bot (level by AI level) | N (every bot at rune level N);
##   --rune_side=both|0|1 (which team brings runes), --rune_lanes=top,mid,... (only these lanes' runes; default all).

const AiRoles = preload("res://src/ai/ai_roles.gd")

var arena = null
var started := false
var finished := false
var map_id := "classic"
var seed_n := 1
var level := "normal"
var max_secs := 2700.0
var tower_log: Array = []
var item_t: Dictionary = {}     # slot -> {first_t3, full, value_t: {gold: t}}
var t_next := 0.0
var lineup: Array = []
var runes := "none"
var rune_side := "both"
var rune_lanes: Array = []


func _initialize() -> void:
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			map_id = a.split("=")[1]
		elif a.begins_with("--seed="):
			seed_n = int(a.split("=")[1])
		elif a.begins_with("--level="):
			level = a.split("=")[1]
		elif a.begins_with("--max="):
			max_secs = float(a.split("=")[1])
		elif a.begins_with("--lineup="):
			lineup = a.split("=")[1].split(",")
		elif a.begins_with("--runes="):
			runes = a.split("=")[1]
		elif a.begins_with("--rune_side="):
			rune_side = a.split("=")[1]
		elif a.begins_with("--rune_lanes="):
			rune_lanes = Array(a.split("=")[1].split(","))
	seed(seed_n * 7717 + 3)


func _config() -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_n * 104729 + 7
	var teams = [[], []]
	if lineup.size() == 10:
		teams = [lineup.slice(0, 5), lineup.slice(5, 10)]
	else:
		var taken_all = []
		for i in 5:
			for t in [0, 1]:
				var pick = MatchBuilder.pick_bot_hero(rng, teams[t] + _others(taken_all, teams[t]))
				if pick == "":
					continue
				teams[t].append(pick)
				taken_all.append(pick)
	var players = []
	for team in [0, 1]:
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "bot%d" % (team * 5 + i), "hero": teams[team][i],
				"is_player": false, "ai_level": level, "spells": []})
			if runes != "none" and (rune_side == "both" or rune_side == str(team)):
				var rr = RandomNumberGenerator.new()
				rr.seed = seed_n * 131 + team * 5 + i
				var lo = Runes.bot_loadout(level, rr) if runes == "bot" else Runes.random_loadout(int(runes), rr)
				if not rune_lanes.is_empty():
					for k in lo.keys():
						if not rune_lanes.has(k):
							lo.erase(k)
				players[-1]["runes"] = lo
	return {"mode": "practice", "player_slot": 0, "players": players, "seed": seed_n, "map": map_id}


## Heroes already picked by the other team (so the draft never duplicates a hero across teams).
func _others(all_taken: Array, mine: Array) -> Array:
	var out = []
	for id in all_taken:
		if not mine.has(id):
			out.append(id)
	return out


func _process(_delta: float) -> bool:
	if finished:
		return false
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		arena.heroes_data = GameData.heroes()
		arena.game_event.connect(func(type, data):
			if type == "tower_destroyed":
				tower_log.append([int(arena.elapsed), int(data["team"]), int(data.get("tier", 0))]))
		arena.match_ended.connect(func(r): _finish(r))
		arena.start(_config())
		for h in arena.heroes:
			h.is_player = false
		return false
	if arena.elapsed >= t_next:
		t_next = arena.elapsed + 1.0
		_sample()
	if arena.elapsed >= max_secs:
		_finish(null)
	return false


func _sample() -> void:
	for h in arena.heroes:
		var e = item_t.get(h.slot, {"first_t3": -1, "full": -1, "value": {}})
		var t3 = 0
		var value = 0.0
		for it in h.items:
			value += float(it["cost"])
			if int(it.get("tier", 1)) >= 3 or (it.get("cat", "") == "move" and int(it.get("tier", 1)) >= 2):
				t3 += 1
		if t3 >= 1 and int(e["first_t3"]) < 0 and h.items.any(func(x): return int(x.get("tier", 1)) >= 3):
			e["first_t3"] = int(arena.elapsed)
		if h.items.size() >= 6 and t3 >= 5 and int(e["full"]) < 0:
			e["full"] = int(arena.elapsed)
		for g in [3000, 6000, 9000, 12000]:
			if value >= g and not e["value"].has(str(g)):
				e["value"][str(g)] = int(arena.elapsed)
		item_t[h.slot] = e


func _finish(r) -> void:
	if finished:
		return
	finished = true
	_sample()
	var heroes = []
	for h in arena.heroes:
		var ids = []
		for it in h.items:
			ids.append(it["id"])
		heroes.append({"slot": h.slot, "team": h.team, "id": h.hero_data["id"], "role": h.hero_data.get("role", ""),
			"lane": AiRoles.role_of(h), "rune": h.rune_info.duplicate(), "lv": h.level, "k": h.stats["kills"], "d": h.stats["deaths"], "a": h.stats["assists"],
			"dmg": int(h.stats["damage_dealt"]), "taken": int(h.stats["damage_taken"]), "gold": int(h.stats["gold_earned"]),
			"items": ids, "it": item_t.get(h.slot, {})})
	var out = {"map": map_id, "seed": seed_n, "level": level, "dur": int(arena.elapsed), "winner": (int(r["winner"]) if r != null else -1),
		"kills": arena.team_kills.duplicate(), "towers": arena.team_towers.duplicate(), "tower_log": tower_log,
		"dragons": arena.team_dragons.duplicate(), "bosses": arena.team_bosses.duplicate(), "heroes": heroes}
	print("SIM ", JSON.stringify(out))
	quit(0)
