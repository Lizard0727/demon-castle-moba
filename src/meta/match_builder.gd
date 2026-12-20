class_name MatchBuilder
extends RefCounted
## Builds MatchConfig dictionaries (design/roadmap-v2.md) and normalises / fakes MatchResult dictionaries.
## All functions are static and scene-free so they can be unit tested.

const TEAM_SIZE := 5
const AiRoles = preload("res://src/ai/ai_roles.gd")


## Weighted random AI level id (weights from ai_levels.json).
static func weighted_ai_level(rng: RandomNumberGenerator) -> String:
	var levels = MetaData.ai_levels()
	var total = 0.0
	for l in levels:
		total += float(l.get("weight", 1.0))
	var r = rng.randf() * total
	for l in levels:
		r -= float(l.get("weight", 1.0))
		if r <= 0.0:
			return str(l["id"])
	return str(levels[levels.size() - 1]["id"]) if not levels.is_empty() else "normal"


## Unique player-like AI username ("夜雨听风", "xiaoming_07", "Lunar丶"): see BotNames / assets/data/bot_names.json.
static func random_name(rng: RandomNumberGenerator, used: Array) -> String:
	return BotNames.generate(rng, used)


## Two distinct summoner spell ids (flash is favoured).
static func random_spells(rng: RandomNumberGenerator) -> Array:
	var ids = []
	for s in MetaData.spells():
		ids.append(str(s["id"]))
	if ids.size() < 2:
		return ids
	var first = "flash" if ids.has("flash") and rng.randf() < 0.8 else ids[rng.randi() % ids.size()]
	var second = first
	while second == first:
		second = ids[rng.randi() % ids.size()]
	return [first, second]


## Random hero id that is not in `taken`; empty string if none is left. Weighted towards heroes that fit a lane the
## team (`taken` = its locked / reserved hero ids) still lacks (src/ai/ai_roles.gd, assets/data/ai_roles.json).
static func pick_bot_hero(rng: RandomNumberGenerator, taken: Array) -> String:
	var pool = []
	for id in MetaData.hero_ids():
		if not taken.has(id):
			pool.append(id)
	if pool.is_empty():
		return ""
	var team_heroes = []
	for id in taken:
		var d = MetaData.hero(str(id))
		if not d.is_empty():
			team_heroes.append(d)
	if team_heroes.size() >= TEAM_SIZE:
		return pool[rng.randi() % pool.size()]
	var weights = []
	var total = 0.0
	for id in pool:
		var w = AiRoles.draft_weight(MetaData.hero(str(id)), team_heroes)
		weights.append(w)
		total += w
	var r = rng.randf() * total
	for i in range(pool.size()):
		r -= weights[i]
		if r <= 0.0:
			return pool[i]
	return pool[pool.size() - 1]


## Lobby before champion select: 10 players with names, AI levels, spells; `hero` is "" until picked.
## `overrides` = {"levels": {slot: ai_level_id}, "heroes": {slot: hero_id}} (practice mode).
## Heroes in overrides are stored as `preset_hero` and respected by the draft.
static func make_lobby(mode: String, seed_value: int, player_name: String, overrides: Dictionary = {}) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var levels: Dictionary = overrides.get("levels", {})
	var heroes: Dictionary = overrides.get("heroes", {})
	var names: Dictionary = overrides.get("names", {})
	var used = [player_name]
	var players = []
	for slot in range(TEAM_SIZE * 2):
		var is_player = slot == 0
		var p = {"slot": slot, "team": slot / TEAM_SIZE, "name": player_name, "hero": "", "is_player": is_player,
			"ai_level": "", "spells": ["flash", "ignite"], "preset_hero": ""}
		if not is_player:
			var lv = str(levels.get(slot, ""))
			if MetaData.ai_level(lv).is_empty():
				lv = weighted_ai_level(rng)
			p["ai_level"] = lv
			var nm = str(names.get(slot, ""))
			if nm == "" or used.has(nm):
				nm = random_name(rng, used)
			p["name"] = nm
			used.append(nm)
			p["spells"] = random_spells(rng)
			var h = str(heroes.get(slot, ""))
			if h != "" and not MetaData.hero(h).is_empty():
				p["preset_hero"] = h
		players.append(p)
	var map_id = str(overrides.get("map", "classic"))
	return {"mode": mode, "player_slot": 0, "players": players, "seed": seed_value, "map": map_id if MapData.MAPS.has(map_id) else "classic"}


## 铭文徽记 loadout of a bot (src/meta/runes.gd): level from its AI level, gems seeded by match seed + slot.
static func bot_runes(ai_level: String, seed_value: int, slot: int) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + slot * 7717 + 5
	return Runes.bot_loadout(ai_level, rng)


## Rune level a human brings to this match: their loadout's level for their hero's lane (where Arena puts them).
static func human_rune_level(p: Dictionary) -> int:
	var rl = p.get("runes", null)
	if not (rl is Dictionary) or (rl as Dictionary).is_empty():
		return -1
	var lane = str(MetaData.hero(str(p.get("hero", ""))).get("lane", ""))
	if (rl as Dictionary).has(lane) and rl[lane] is Dictionary:
		return int(rl[lane].get("level", 1))
	var best = -1
	for k in rl.keys():
		if rl[k] is Dictionary:
			best = maxi(best, int(rl[k].get("level", 1)))
	return best


## v0.12.3 (P18): bots bring at most the humans' rune level + runes.json `bot_over_player` (5). With several humans (rooms)
## the highest human level counts. Lowers every lane entry of every bot loadout and re-legalises its gems (Runes.fix_choice).
## Configs without a human loadout (sims, tests, old callers) are left alone. Idempotent; returns the cap (-1 = none).
static func cap_bot_runes(config: Dictionary) -> int:
	var top = -1
	for p in config.get("players", []):
		if bool(p.get("is_player", false)) or bool(p.get("remote", false)):
			top = maxi(top, human_rune_level(p))
	if top < 0:
		return -1
	var cap = clampi(top + int(Runes.config().get("bot_over_player", 5)), 1, Runes.level_cap())
	for p in config.get("players", []):
		if bool(p.get("is_player", false)) or bool(p.get("remote", false)) or not (p.get("runes", null) is Dictionary):
			continue
		for lane in p["runes"].keys():
			var e = p["runes"][lane]
			if not (e is Dictionary) or int(e.get("level", 1)) <= cap:
				continue
			var fixed = Runes.fix_choice(str(lane), cap, str(e.get("effect", "")), e.get("stats", []))
			p["runes"][lane] = {"level": cap, "effect": fixed["effect"], "stats": fixed["stats"]}
	return cap


## Converts a finished lobby (every `hero` set) into the MatchConfig handed to Arena.start().
static func finalize(lobby: Dictionary) -> Dictionary:
	var players = []
	for p in lobby["players"]:
		players.append({"slot": int(p["slot"]), "team": int(p["team"]), "name": str(p["name"]), "hero": str(p["hero"]),
			"is_player": bool(p["is_player"]), "ai_level": str(p["ai_level"]), "spells": (p["spells"] as Array).duplicate()})
		if p.get("runes", null) is Dictionary:
			players[-1]["runes"] = (p["runes"] as Dictionary).duplicate(true)
		elif not bool(p["is_player"]):
			players[-1]["runes"] = bot_runes(str(p["ai_level"]), int(lobby.get("seed", 0)), int(p["slot"]))
	var map_id = str(lobby.get("map", "classic"))
	var config = {"mode": str(lobby["mode"]), "player_slot": int(lobby.get("player_slot", 0)), "players": players, "seed": int(lobby.get("seed", 0)),
		"map": map_id if MapData.MAPS.has(map_id) else "classic"}
	cap_bot_runes(config)   # no-op until a human's runes are in (MetaFlow._add_player_runes / NetSession.host_start call it again)
	for k in ["ranked", "bans", "seat_order"]:   # ranked draft extras (src/meta/ranked.gd): rank snapshot, bans per team; seat order of champion select
		if lobby.has(k):
			config[k] = lobby[k]
	return config


## Returns a list of problems with a MatchConfig (empty when valid).
static func validate(config: Dictionary) -> Array:
	var errs = []
	var players: Array = config.get("players", [])
	if players.size() != TEAM_SIZE * 2:
		errs.append("需要 10 名玩家")
	var seen = [{}, {}]
	var player_count = 0
	for p in players:
		var t = int(p.get("team", 0))
		var h = str(p.get("hero", ""))
		if MetaData.hero(h).is_empty():
			errs.append("未知英雄: " + h)
		if t >= 0 and t < 2:
			if seen[t].has(h):
				errs.append("同队重复英雄: " + h)
			seen[t][h] = true
		if bool(p.get("is_player", false)):
			player_count += 1
		else:
			if MetaData.ai_level(str(p.get("ai_level", ""))).is_empty():
				errs.append("未知AI等级: " + str(p.get("ai_level", "")))
		if (p.get("spells", []) as Array).size() != 2:
			errs.append("召唤师技能数量错误")
	if player_count != 1:
		errs.append("必须恰好一名真人玩家")
	return errs


# ----------------------------------------------------------------------------- results

## Fills missing keys so the result screen can always render. `raw` may be a Dictionary (MatchResult)
## or an int winner team (legacy Arena signal), in which case stats are zeroed.
static func normalize_result(raw, config: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var cfg_players: Array = config.get("players", [])
	if raw is Dictionary:
		out = (raw as Dictionary).duplicate(true)
	else:
		out = {"winner": int(raw), "duration": 0.0}
	var player_slot = int(config.get("player_slot", 0))
	var player_team = 0
	for p in cfg_players:
		if int(p["slot"]) == player_slot:
			player_team = int(p["team"])
	out["winner"] = int(out.get("winner", 0))
	out["duration"] = float(out.get("duration", 0.0))
	out["player_team"] = int(out.get("player_team", player_team))
	out["player_slot"] = int(out.get("player_slot", player_slot))
	out["mode"] = str(out.get("mode", config.get("mode", "5v5")))
	if bool(config.get("party", false)):
		out["party"] = true   # played with friends (online party); 活动任务 "和好友组队"
	var have: Dictionary = {}
	for p in out.get("players", []):
		have[int(p.get("slot", -1))] = p
	var players = []
	for cp in cfg_players:
		var slot = int(cp["slot"])
		var src: Dictionary = have.get(slot, {})
		var p = {"slot": slot, "team": int(cp["team"]), "name": str(cp["name"]), "hero": str(cp["hero"]), "ai_level": str(cp["ai_level"]),
			"level": 1, "kills": 0, "deaths": 0, "assists": 0, "gold_earned": 0, "damage_dealt": 0, "damage_taken": 0,
			"healing": 0, "minions": 0, "monsters": 0, "towers": 0, "items": [], "score": 0.0}
		for k in src.keys():
			p[k] = src[k]
		p["name"] = str(cp["name"])   # the config is authoritative for display names
		players.append(p)
	if players.is_empty():
		for p in out.get("players", []):
			players.append(p)
	out["players"] = players
	for k in ["team_kills", "team_towers", "dragons", "bosses"]:
		var arr = out.get(k, [0, 0])
		out[k] = arr if arr is Array and arr.size() >= 2 else [0, 0]
	out["mvp_slot"] = int(out.get("mvp_slot", -1))
	out["first_blood_slot"] = int(out.get("first_blood_slot", -1))
	return out


## Plausible fake MatchResult for the debug entry and tests. `winner` is the winning team.
static func fake_result(config: Dictionary, winner: int, seed_value: int = 7) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var item_ids = []
	for it in MetaData.items():
		item_ids.append(str(it["id"]))
	var players = []
	var team_kills = [0, 0]
	var team_towers = [0, 0]
	var best = -1.0
	var mvp = 0
	for cp in config["players"]:
		var team = int(cp["team"])
		var won = team == winner
		var k = rng.randi_range(2, 12) + (3 if won else 0)
		var d = rng.randi_range(1, 9) + (0 if won else 3)
		var a = rng.randi_range(2, 16)
		var t = rng.randi_range(0, 2) if won else rng.randi_range(0, 1)
		var items = []
		var pool = item_ids.duplicate()
		pool.shuffle()
		for i in range(mini(rng.randi_range(3, 6), pool.size())):
			items.append(pool[i])
		var score = clampf(5.0 + (k + a * 0.5 - d * 0.8) * 0.28 + (0.8 if won else -0.6) + rng.randf_range(-0.8, 0.8), 0.5, 10.0)
		team_kills[team] += k
		team_towers[team] += t
		if won and score > best:
			best = score
			mvp = int(cp["slot"])
		players.append({"slot": int(cp["slot"]), "team": team, "name": cp["name"], "hero": cp["hero"], "ai_level": cp["ai_level"],
			"level": rng.randi_range(11, 18), "kills": k, "deaths": d, "assists": a, "gold_earned": rng.randi_range(7000, 16000),
			"damage_dealt": rng.randi_range(12000, 42000), "damage_taken": rng.randi_range(9000, 36000), "healing": rng.randi_range(0, 9000),
			"minions": rng.randi_range(60, 240), "monsters": rng.randi_range(0, 40), "towers": t, "items": items, "score": snappedf(score, 0.1)})
	return {"winner": winner, "duration": 1260.0 + rng.randf_range(0, 900), "player_team": 0, "player_slot": int(config.get("player_slot", 0)),
		"mode": str(config.get("mode", "5v5")), "players": players, "team_kills": team_kills, "team_towers": team_towers,
		"dragons": [rng.randi_range(0, 3), rng.randi_range(0, 3)], "bosses": [rng.randi_range(0, 1), rng.randi_range(0, 1)],
		"mvp_slot": mvp, "first_blood_slot": rng.randi_range(0, 9)}
