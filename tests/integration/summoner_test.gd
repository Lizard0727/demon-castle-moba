extends SceneTree
## Summoner spell test: every assassin (any lane) may take 猎杀 / 斩杀, bots pick them, 斩杀 is data-driven and strong
## (missing-health scaling, dash, kill reset). Headless. Exit code 1 on FAIL.
## Run:  timeout 300 $G --headless --path . --script res://tests/integration/summoner_test.gd

var fails := 0
var checks := 0
var started := false


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame


func _assassins() -> Array:
	var out = []
	for id in MetaData.hero_ids():
		if SummonerSpells.has_role(MetaData.hero(id), ["刺客"]):
			out.append(id)
	return out


func _run() -> void:
	var smite = SummonerSpells.get_spell("smite")
	var ex = SummonerSpells.get_spell("execute")
	# --- data
	_check(not smite.is_empty() and not ex.is_empty(), "smite and execute exist")
	_check((smite["only_roles"] as Array).has("刺客"), "smite lists the assassin role in summoner_spells.json")
	_check(float(ex["damage"]) >= 200.0 and float(ex["per_level"]) >= 35.0 and float(ex["cd"]) <= 90.0, "execute is buffed (damage / per-level / cooldown)")
	_check(float(ex["missing_pct"]) > 0.0 and float(ex["kill_reset"]) > 0.0 and float(ex["dash"]) > 0.0, "execute has missing-health scaling, kill reset and dash")
	_check(str(ex["desc"]).find("斩杀") != -1 or str(ex["desc"]).find("冷却") != -1, "execute description mentions the kill reset")
	# --- roster: every assassin can equip them
	var assassins = _assassins()
	_check(assassins.size() >= 5, "roster has at least five assassin-role heroes (%d)" % assassins.size())
	var lanes = {}
	for id in assassins:
		var h = MetaData.hero(id)
		lanes[str(h["lane"])] = true
		_check(SummonerSpells.allowed(smite, h), "%s (assassin, %s) may take 猎杀" % [id, h["lane"]])
		_check(SummonerSpells.allowed(ex, h), "%s may take 斩杀" % id)
		var pick = SummonerSpells.fix_choice(["execute", "smite"], h, RandomNumberGenerator.new())
		_check("execute" in pick and ("smite" in pick), "%s keeps both 斩杀 and 猎杀 when requested" % id)
		# bots: the assassin bias gives 斩杀 to most seeds, and never breaks the jungle 猎杀 rule
		var got_ex = 0
		for sd in range(40):
			var rng = RandomNumberGenerator.new()
			rng.seed = sd * 31 + 5
			var bp = SummonerSpells.fix_choice(["flash", "heal"], h, rng, true)
			_check(bp.size() == 2 and bp[0] != bp[1], "%s bot spells are two distinct ids" % id)
			if "execute" in bp:
				got_ex += 1
			if str(h["lane"]) == "jungle":
				_check("smite" in bp, "%s (jungle) bot always carries 猎杀" % id)
		if str(h["lane"]) != "jungle":   # jungle bots keep flash + 猎杀
			_check(got_ex >= 20, "%s bots pick 斩杀 most of the time (%d/40)" % [id, got_ex])
	_check(lanes.size() >= 3, "assassins cover several lanes (%s)" % str(lanes.keys()))
	# non-assassin, non-jungle heroes still cannot take 猎杀
	for id in MetaData.hero_ids():
		var h = MetaData.hero(id)
		if str(h["lane"]) != "jungle" and not (id in assassins):
			_check(not SummonerSpells.allowed(smite, h), "%s (non-assassin, non-jungle) cannot take 猎杀" % id)
			_check("smite" not in SummonerSpells.fix_choice(["smite", "flash"], h, RandomNumberGenerator.new(), true), "%s: smite dropped" % id)
	# --- every assassin casts 斩杀 in a real arena: damage, dash, kill reset
	for id in assassins:
		await _cast_test(id)
	print("summoner_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _cast_test(hero_id: String) -> void:
	var team0 = [hero_id, "aldric", "viola", "harold", "lila"]
	team0.erase(hero_id)
	team0.push_front(hero_id)
	var team1 = ["selena", "orrin", "lila", "harold", "viola"]
	var players = []
	for i in 10:
		var team = 0 if i < 5 else 1
		var hid = team0[i] if team == 0 else team1[i - 5]
		if team == 0 and i > 0 and hid == hero_id:
			hid = "aldric"
		players.append({"slot": i, "team": team, "name": "测试%d" % i, "hero": hid, "is_player": i == 0,
			"ai_level": "" if i == 0 else "normal", "spells": ["execute", "smite"] if i == 0 else ["flash", "heal"]})
	var arena = Arena.new()
	root.add_child(arena)
	arena.start({"mode": "5v5", "player_slot": 0, "players": players, "seed": 3})
	await _frames(3)
	var p = arena.player
	_check(p.hero_data["id"] == hero_id and p.spells.size() == 2, "%s: player spawned with two spells" % hero_id)
	var ids = [p.spells[0]["id"], p.spells[1]["id"]]
	_check("execute" in ids and "smite" in ids, "%s: carries 斩杀 + 猎杀 in the arena (%s)" % [hero_id, str(ids)])
	var foe = null
	for h in arena.heroes:
		if h.team != p.team:
			foe = h
			break
	for h in arena.heroes:   # park everyone else far away so the test is deterministic
		if h != p and h != foe:
			h.global_position = Vector3(-50, 0, 30) if h.team == 0 else Vector3(50, 0, 30)
	p.global_position = Vector3(0, 0, 0)
	foe.global_position = Vector3(5.5, 0, 0)
	foe.status.erase("stealth")
	var idx = 0 if p.spells[0]["id"] == "execute" else 1
	# (a) healthy target: damage scales with level + missing health
	foe.hp = foe.max_hp
	var want = SummonerSpells.execute_damage(ex_def(), p.level, foe)
	var before = foe.hp
	var start = p.global_position
	_check(SummonerSpells.cast(p, idx, foe.global_position), "%s: casts 斩杀" % hero_id)
	var dealt = before - foe.hp
	_check(dealt > 0.5 * want, "%s: 斩杀 hurt a healthy enemy (%d vs %d)" % [hero_id, int(dealt), int(want)])
	_check(p.global_position.distance_to(start) > 1.0 and p.distance_to(foe) < 4.5, "%s: dashed toward the target" % hero_id)
	_check(p.spells[idx]["cd_left"] > 0.9 * SummonerSpells.cooldown_of(p, idx), "%s: full cooldown without a kill" % hero_id)
	_check(not SummonerSpells.cast(p, idx, foe.global_position), "%s: cannot recast on cooldown" % hero_id)
	# higher level => more damage; lower target health => more damage
	var d1 = SummonerSpells.execute_damage(ex_def(), 1, foe)
	var d9 = SummonerSpells.execute_damage(ex_def(), 9, foe)
	_check(d9 > d1 + 7.0 * float(ex_def()["per_level"]) - 1.0, "%s: damage grows per hero level" % hero_id)
	foe.hp = foe.max_hp * 0.7
	var hi = SummonerSpells.execute_damage(ex_def(), 5, foe)
	foe.hp = foe.max_hp * 0.2
	var lo = SummonerSpells.execute_damage(ex_def(), 5, foe)
	_check(lo > hi * 1.5, "%s: damage grows as the target loses health" % hero_id)
	# (b) kill: cooldown reset + haste
	p.spells[idx]["cd_left"] = 0.0
	p.global_position = Vector3(0, 0, 0)
	foe.global_position = Vector3(5.0, 0, 0)
	foe.hp = 20.0
	foe.shield = 0.0
	_check(SummonerSpells.cast(p, idx, foe.global_position), "%s: casts 斩杀 on a weak enemy" % hero_id)
	_check(foe.dead, "%s: 斩杀 kills a weak enemy" % hero_id)
	var full = SummonerSpells.cooldown_of(p, idx)
	_check(p.spells[idx]["cd_left"] <= full * (1.0 - float(ex_def()["kill_reset"])) + 0.01, "%s: kill refunds the cooldown (%.1f of %.1f)" % [hero_id, p.spells[idx]["cd_left"], full])
	_check(p.has_status("haste"), "%s: kill grants haste" % hero_id)
	arena.queue_free()
	await _frames(2)


func ex_def() -> Dictionary:
	return SummonerSpells.get_spell("execute")
