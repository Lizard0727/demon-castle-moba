extends SceneTree
## 铭文徽记 test (src/meta/runes.gd, assets/data/runes.json, docs/runes.md). Headless, deterministic.
##  * data: one rune per lane, 6 effect gems + 10 stat gems each, unique ids, every stat key is a real item_bonus key,
##    every effect gem passive uses a known ItemPassives type
##  * xp curve / level cap, fix_choice (locked or unknown gems replaced, two different stat gems)
##  * profile: default entries, set_rune_gems, match xp to the played lane, essence purchase stops at the cap, save/load
##  * match: a hero gets its assigned lane's rune (main stats scaled by level + both stat gems + effect passive),
##    no loadout = no rune, bots get loadouts from MatchBuilder.finalize, every effect gem's hooks run without errors
## Run: timeout 120 $G --headless --path . --script res://tests/integration/rune_test.gd   (exit 1 on FAIL)

const TMP := "user://rune_test_profile.json"
const PASSIVE_TYPES := ["on_hit", "on_spell", "low_hp", "on_cc", "on_takedown", "aura", "shield_break", "giant_slayer", "cc_ward"]

var arena = null
var fails := 0
var checks := 0
var started := false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		print("  FAIL ", msg)


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _run() -> void:
	_test_data()
	_test_curve_and_choice()
	_test_bot_cap()
	_test_profile()
	await _test_match()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	print("rune_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _test_data() -> void:
	print("data")
	var u = Unit.new()
	var keys: Array = u.item_bonus.keys()
	u.free()
	var lanes := {}
	var ids := {}
	var dup := false
	var bad_keys: Array = []
	var bad_types: Array = []
	for r in Runes.all():
		lanes[str(r["lane"])] = true
		_check(r["effects"].size() == 6 and r["stats"].size() == 10, "%s has 6 effect + 10 stat gems" % r["name"])
		for k in r["main"].keys():
			if not keys.has(k):
				bad_keys.append(k)
		for g in r["effects"] + r["stats"]:
			if ids.has(g["id"]):
				dup = true
			ids[g["id"]] = true
		for g in r["effects"]:
			if not PASSIVE_TYPES.has(str(g["passive"].get("type", ""))):
				bad_types.append(g["id"])
			_check(str(g["id"]).begins_with("rune_"), "effect gem id %s starts with rune_" % g["id"])
		for g in r["stats"]:
			for k in g["bonus"].keys():
				if not keys.has(k):
					bad_keys.append(k)
		_check(int(r["effects"][0]["unlock"]) == 1 and int(r["stats"][0]["unlock"]) == 1 and int(r["stats"][1]["unlock"]) == 1,
			"%s: one effect and two stat gems open at level 1" % r["name"])
	for lane in Runes.LANES:
		_check(lanes.has(lane), "lane %s has a rune" % lane)
	_check(not dup, "gem ids are unique")
	var shapes := {}
	var shape_ok := true
	for r in Runes.all():
		for g in r["effects"]:
			var sh = g.get("shape", [])
			if not (sh is Array) or sh.size() != 3 or shapes.has(str(sh)):
				shape_ok = false
			shapes[str(sh)] = true
	_check(shape_ok and shapes.size() == 30, "every effect gem has its own shape (%d)" % shapes.size())
	var colors := {}
	for r in Runes.all():
		colors[str(r["color"])] = true
	_check(colors.size() == 5, "each lane's rune has its own colour")
	var badge := MetaRuneBadge.new({"level": 12, "effect": "rune_frenzy", "stats": ["m_shell"]}, "bot", 30)
	var br := badge.resolved()
	_check(not br.is_empty() and str(br["effect"]["id"]) == "rune_repeater" and br["stats"].size() == 2, "badge shows the legal gems (locked effect replaced)")
	_check(MetaRuneBadge.new({}, "bot").resolved().is_empty(), "empty badge shows nothing")
	_check(Runes.stat_text("speed", 0.15) == "移速 +0.15" and Runes.stat_text("hp", 110.0) == "生命 +110" and Runes.stat_text("atk_speed", 0.07) == "攻速 +7%", "stat text keeps two decimals (%s)" % Runes.stat_text("speed", 0.15))
	var card := MetaRuneBadge.build_card(br)
	_check(card != null and card.get_child_count() == 1, "badge popup card builds")
	card.free()
	badge.free()
	_check(bad_keys.is_empty(), "all stat keys are item_bonus keys %s" % str(bad_keys))
	_check(bad_types.is_empty(), "all effect passives use known types %s" % str(bad_types))


func _test_curve_and_choice() -> void:
	print("curve / choice")
	_check(Runes.level_for_xp(0) == 1, "0 xp = level 1")
	_check(Runes.level_for_xp(Runes.xp_to_next(1)) == 2, "threshold reaches level 2")
	var cap_xp := Runes.xp_for_level(Runes.level_cap())
	_check(Runes.level_for_xp(cap_xp) == Runes.level_cap() and Runes.level_for_xp(cap_xp * 3) == Runes.level_cap(), "level capped at %d (%d xp)" % [Runes.level_cap(), cap_xp])
	_check(Runes.progress(cap_xp)["maxed"], "progress at cap is maxed")
	var mx := Runes.match_xp(true, 1140.0)
	_check(mx > 90 and mx < 140, "a ~19 min win gives about 110 xp (%d)" % mx)
	_check(Runes.match_xp(true, 1140.0, 0.5) == int(floor(mx * 0.5)) or absi(Runes.match_xp(true, 1140.0, 0.5) - mx / 2) <= 1, "practice halves rune xp")
	var c := Runes.fix_choice("top", 1, "rune_shieldcrack", ["w_crack", "w_crack", "nope"])
	_check(c["effect"] == "rune_unsinking", "locked effect gem falls back to the first one")
	_check(c["stats"].size() == 2 and c["stats"][0] != c["stats"][1], "two different stat gems (%s)" % str(c["stats"]))
	var c40 := Runes.fix_choice("top", 40, "rune_shieldcrack", ["w_crack", "w_rage"])
	_check(c40["effect"] == "rune_shieldcrack" and c40["stats"] == ["w_crack", "w_rage"], "unlocked choice kept at level 40")
	var r := Runes.resolve("bot", {"level": 20, "effect": "rune_repeater", "stats": ["m_shell", "m_trigger"]})
	_check(absf(float(r["bonus"]["atk"]) - (12.0 * 0.5 + 6.0)) < 0.01, "level 20 marksman: half main atk + gem (%.2f)" % float(r["bonus"]["atk"]))
	_check(absf(float(r["bonus"]["atk_speed"]) - (0.05 + 0.07)) < 0.001, "level 20 marksman atk speed %.3f" % float(r["bonus"]["atk_speed"]))
	_check(str(r["passive"].get("id", "")) == "rune_repeater" and str(r["passive"].get("type", "")) == "on_hit", "effect gem resolves to its passive")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bl := Runes.bot_loadout("noob", rng)
	_check(bl.size() == 5 and int(bl["mid"]["level"]) == Runes.bot_level("noob"), "bot loadout covers 5 lanes at its level")
	var legal := true
	for lane in bl.keys():
		var f := Runes.fix_choice(lane, int(bl[lane]["level"]), bl[lane]["effect"], bl[lane]["stats"])
		if f["effect"] != bl[lane]["effect"] or f["stats"] != bl[lane]["stats"]:
			legal = false
	_check(legal, "bot gems are all unlocked and legal")


## P18 (v0.12.3): bots bring at most the human's own-lane rune level + 5, in every mode; rooms use the highest human.
func _test_bot_cap() -> void:
	print("bot cap")
	var lobby = MatchBuilder.make_lobby("5v5", 77, "你")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var taken = [[], []]
	for p in lobby["players"]:
		var h = MatchBuilder.pick_bot_hero(rng, taken[int(p["team"])])
		p["hero"] = h
		taken[int(p["team"])].append(h)
		if not bool(p["is_player"]):
			p["ai_level"] = "pro"
	var cfg = MatchBuilder.finalize(lobby)
	_check(int(cfg["players"][1]["runes"]["mid"]["level"]) == 40, "no human loadout yet: bots keep their level (40)")
	var human = cfg["players"][0]
	var mine := {}
	for lane in Runes.LANES:
		mine[lane] = {"level": 1, "effect": "", "stats": []}
	var hl = str(MetaData.hero(str(human["hero"])).get("lane", "mid"))
	mine[hl] = {"level": 3, "effect": "", "stats": []}
	human["runes"] = mine
	_check(MatchBuilder.cap_bot_runes(cfg) == 8, "cap = own-lane level 3 + 5")
	var ok := true
	var legal := true
	for p in cfg["players"]:
		if bool(p["is_player"]):
			continue
		for lane in p["runes"].keys():
			var e = p["runes"][lane]
			if int(e["level"]) > 8:
				ok = false
			var f := Runes.fix_choice(lane, int(e["level"]), e["effect"], e["stats"])
			if f["effect"] != e["effect"] or f["stats"] != e["stats"]:
				legal = false
	_check(ok, "every bot lane at or below 8")
	_check(legal, "capped bot gems are unlocked and legal")
	_check(int(human["runes"][hl]["level"]) == 3, "the human's own runes are untouched")
	_check(MatchBuilder.cap_bot_runes(cfg) == 8, "idempotent")
	# room: two humans, the higher one counts; bots below the cap keep their level
	var room = {"players": [
		{"slot": 0, "team": 0, "hero": human["hero"], "is_player": true, "runes": mine},
		{"slot": 1, "team": 0, "hero": human["hero"], "is_player": false, "remote": true, "runes": {hl: {"level": 20, "effect": "", "stats": []}}},
		{"slot": 2, "team": 1, "hero": human["hero"], "is_player": false, "runes": Runes.random_loadout(40, rng)},
		{"slot": 3, "team": 1, "hero": human["hero"], "is_player": false, "runes": Runes.random_loadout(12, rng)}]}
	_check(MatchBuilder.cap_bot_runes(room) == 25, "room cap = highest human 20 + 5")
	_check(int(room["players"][2]["runes"]["top"]["level"]) == 25 and int(room["players"][3]["runes"]["top"]["level"]) == 12, "40 -> 25, 12 stays")
	_check(int(room["players"][1]["runes"][hl]["level"]) == 20, "remote human untouched")


func _test_profile() -> void:
	print("profile")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	var p := ProfileStore.new(TMP, false)
	var e := p.rune_entry("support")
	_check(int(e["level"]) == 1 and e["effect"] == "rune_lamp_word" and e["stats"].size() == 2, "fresh profile: level 1 with default gems")
	var lo := p.rune_loadout()
	_check(lo.size() == 5 and lo.has("jungle"), "loadout has every lane")
	var res := {"winner": 0, "duration": 1200.0, "player_slot": 0, "mode": "5v5",
		"players": [{"slot": 0, "team": 0, "hero": "lucan", "role": "bot", "kills": 3, "deaths": 1, "assists": 4}]}
	var rw := p.add_rewards(res)
	_check(rw.has("rune") and str(rw["rune"].get("lane", "")) == "bot", "match xp goes to the played lane (bot)")
	_check(int(p.rune_entry("bot")["xp"]) == Runes.match_xp(true, 1200.0), "bot rune got %d xp" % int(p.rune_entry("bot")["xp"]))
	_check(int(p.rune_entry("top")["xp"]) == 0, "other lanes unchanged")
	var res2 := res.duplicate(true)
	res2["mode"] = "practice"
	res2["players"][0]["role"] = "mid"
	p.add_rewards(res2)
	_check(int(p.rune_entry("mid")["xp"]) == Runes.match_xp(true, 1200.0, 0.5), "practice gives half rune xp")
	p.set_rune_gems("bot", "rune_frenzy", ["m_sight", "m_shell"])
	_check(p.rune_entry("bot")["effect"] == "rune_repeater", "locked gem cannot be equipped")
	p.data["essence"] = 100000
	var spent := p.buy_rune_xp("bot", 100000)
	_check(Runes.level_for_xp(int(p.rune_entry("bot")["xp"])) == Runes.level_cap(), "essence buys up to level %d" % Runes.level_cap())
	var room_before: int = Runes.xp_for_level(Runes.level_cap())
	_check(spent > 0 and spent <= int(ceil(float(room_before) / Runes.essence_xp())) and p.essence() == 100000 - spent, "only the needed essence is spent (%d)" % spent)
	_check(p.buy_rune_xp("bot", 50) == 0, "no essence spent once maxed")
	p.set_rune_gems("bot", "rune_frenzy", ["m_sight", "m_shell"])
	p.save()
	var q := ProfileStore.new(TMP)
	var eb := q.rune_entry("bot")
	_check(eb["effect"] == "rune_frenzy" and eb["stats"] == ["m_sight", "m_shell"] and int(eb["level"]) == Runes.level_cap(), "runes survive save / load")


func _config_with(runes_for_player: Dictionary) -> Dictionary:
	var lobby = MatchBuilder.make_lobby("5v5", 11, "测试者")
	var heroes := ["bram", "orrin", "lila", "harold", "viola", "selena", "gideon", "mara", "jasper", "thorne"]
	for i in range(10):
		lobby["players"][i]["hero"] = heroes[i]
	var cfg = MatchBuilder.finalize(lobby)
	if not runes_for_player.is_empty():
		cfg["players"][0]["runes"] = runes_for_player
	return cfg


func _test_match() -> void:
	print("match")
	var full := {}
	for r in Runes.all():
		full[str(r["lane"])] = {"level": 40, "effect": str(r["effects"][5]["id"]), "stats": [str(r["stats"][0]["id"]), str(r["stats"][1]["id"])]}
	var cfg = _config_with(full)
	var bots_have := true
	for i in range(1, 10):
		if not (cfg["players"][i].get("runes", null) is Dictionary):
			bots_have = false
	_check(bots_have, "finalize gives every bot a rune loadout")
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(cfg)
	await process_frame
	arena.running = false
	var me = arena.player
	_check(me.rune_info.get("lane", "") == "top" and me.rune_info.get("rune", "") == "warrior", "player on bram uses the top rune (%s)" % str(me.rune_info))
	var base = Unit.new()
	base.setup_hero(me.hero_data, 0, false, arena)
	arena.add_child(base)
	var want_hp := 180.0 + 110.0
	_check(absf((me.max_hp - base.max_hp) - want_hp) < 0.5, "level 40 warrior + 锚链石: +%.0f hp (want %.0f)" % [me.max_hp - base.max_hp, want_hp])
	_check(me.hp >= me.max_hp - 0.5, "starts at full hp")
	_check(not ItemPassives.find(me, "shield_break").is_empty(), "effect gem 碎盾 is an active passive")
	me.items.append(arena.items_data[0])
	me.rebuild_item_bonus()
	_check(not ItemPassives.find(me, "shield_break").is_empty(), "rune passive survives buying items")
	var bot_ok := true
	for h in arena.heroes:
		if h != me and str(h.rune_info.get("lane", "")) != str(h.brain.get("role", "")):
			bot_ok = false
	_check(bot_ok, "every bot uses the rune of its assigned role")
	# AI role re-assignment keeps runes in step
	var h2 = arena.heroes[1]
	h2.brain["role"] = "support"
	arena.apply_rune(h2)
	_check(h2.rune_info.get("lane", "") == "support", "apply_rune follows a role change")
	# every effect gem's hooks run once without script errors
	var att = Unit.new()
	att.setup_hero(arena.heroes_data[0], 0, false, arena)
	arena.add_child(att)
	att.global_position = Vector3(-20, 0, 40)
	var tgt = Unit.new()
	tgt.setup_hero(arena.heroes_data[1], 1, false, arena)
	arena.add_child(tgt)
	tgt.global_position = Vector3(-18, 0, 40)
	var n := 0
	for r in Runes.all():
		for g in r["effects"]:
			var res := Runes.resolve(str(r["lane"]), {"level": 40, "effect": str(g["id"]), "stats": []})
			att.rune_passive = res["passive"]
			att.rune_bonus = res["bonus"]
			att.rebuild_item_bonus()
			att.hp = att.max_hp * 0.2
			tgt.hp = tgt.max_hp
			tgt.shield = 100.0
			for i in range(4):
				ItemPassives.on_attack(att, tgt)
			ItemPassives.on_spell(att, tgt)
			ItemPassives.on_takedown(att, tgt)
			att.stun_left = 1.0
			ItemPassives.tick(att, 0.6)
			att.stun_left = 0.0
			tgt.take_damage(50.0, att)
			n += 1
	_check(n == 30, "ran hooks for all 30 effect gems")
	# no loadout = no rune
	var cfg2 = _config_with({})
	for p in cfg2["players"]:
		p.erase("runes")
	var a2 = Arena.new()
	root.add_child(a2)
	await process_frame
	a2.start(cfg2)
	await process_frame
	a2.running = false
	_check(a2.player.rune_info.is_empty() and a2.player.rune_passive.is_empty(), "no loadout: no rune")
	var res3 = arena.call("_build_result", 0) if arena.has_method("_build_result") else {}
	if res3 is Dictionary and not res3.is_empty():
		_check(str(res3["players"][0].get("role", "")) == "top", "match result records the played role")
