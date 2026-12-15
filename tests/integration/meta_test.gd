extends SceneTree
## Headless test for the meta game logic: ProfileStore, MatchBuilder / MatchConfig, grades and Settings rebinding.
## Run: godot --headless --path . --script res://tests/integration/meta_test.gd

var failures: int = 0
var checks: int = 0
const TMP := "user://meta_test_profile.json"


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	_test_level_curve()
	_test_shop_and_rewards()
	_test_history_and_persistence()
	_test_match_config()
	_test_weighted_levels()
	_test_result_helpers()
	_test_settings_rebind()
	_test_update_settings()
	_test_data_driven()
	_test_ranked_hooks()
	_test_events_profile()
	_test_build_presets()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	print("meta_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _fresh() -> ProfileStore:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	return ProfileStore.new(TMP, false)


func _lobby_config(seed_value: int = 1) -> Dictionary:
	var lobby = MatchBuilder.make_lobby("5v5", seed_value, "测试者")
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var taken = [[], []]
	for p in lobby["players"]:
		var h = MatchBuilder.pick_bot_hero(rng, taken[int(p["team"])])
		p["hero"] = h
		taken[int(p["team"])].append(h)
	return MatchBuilder.finalize(lobby)


func _test_level_curve() -> void:
	print("level curve")
	var p = _fresh()
	check(p.level_for_xp(0) == 1, "0 xp is level 1")
	var need1 = p.xp_to_next(1)
	check(p.level_for_xp(need1 - 1) == 1, "one xp short stays level 1")
	check(p.level_for_xp(need1) == 2, "exact threshold reaches level 2")
	check(p.xp_to_next(2) > p.xp_to_next(1), "curve is increasing")
	var prev = 1
	var mono = true
	for x in range(0, 20000, 137):
		var l = p.level_for_xp(x)
		if l < prev:
			mono = false
		prev = l
	check(mono, "level_for_xp is monotonic")
	check(p.level_for_xp(100000000) == p.level_cap(), "level caps")
	var lp = p.level_progress(need1 + 10)
	check(int(lp["level"]) == 2 and int(lp["into"]) == 10, "level_progress reports remainder")


func _test_shop_and_rewards() -> void:
	print("shop and rewards")
	# make heroes beyond the first 3 purchasable regardless of roster size
	MetaData.config()["free_rotation"]["count"] = 3
	var ids = MetaData.hero_ids()
	check(ids.size() >= 25 and ids.has("tindalos") and ids.has("hastur"), "roster includes batch D heroes (%d)" % ids.size())
	check(ids.has("jin"), "roster includes the crossover hero 傩面武僧·烬 (jin)")
	check(ids.size() >= 28 and ids.has("sikong_yao") and ids.has("moyuan"), "roster includes batch E heroes 司空曜 / 墨渊 (%d)" % ids.size())
	var p = _fresh()
	check(p.owns(ids[0]) and p.owns(ids[2]), "free rotation heroes are owned")
	check(not p.owns(ids[3]), "non-rotation hero is locked")
	p.data["gold"] = 10
	check(not p.buy_hero(ids[3]), "cannot buy when too poor")
	check(p.gold() == 10, "gold unchanged after failed buy")
	p.data["gold"] = MetaData.hero_price(ids[3]) + 7
	check(p.buy_hero(ids[3]), "buy succeeds with enough gold")
	check(p.gold() == 7, "price deducted")
	check(p.owns(ids[3]), "bought hero owned")
	check(not p.buy_hero(ids[3]), "cannot buy twice")
	check(not p.buy_hero("no_such_hero"), "unknown hero rejected")
	var cfg = _lobby_config(3)
	var res = MatchBuilder.normalize_result(MatchBuilder.fake_result(cfg, 0, 3), cfg)
	var win = p.compute_rewards(res)
	var res_loss = MatchBuilder.normalize_result(MatchBuilder.fake_result(cfg, 1, 3), cfg)
	var loss = p.compute_rewards(res_loss)
	check(win["win"] and not loss["win"], "win flag follows winner team")
	check(int(win["xp"]) > 0 and int(win["gold"]) > 0, "rewards are positive")
	check(int(win["gold"]) > int(loss["gold"]) - 1000, "reward formula sane")
	res["mode"] = "practice"
	var prac = p.compute_rewards(res)
	check(int(prac["xp"]) < int(win["xp"]), "practice mode gives reduced xp")
	res["mode"] = "5v5"
	var g0 = p.gold()
	var x0 = p.xp_total()
	var e0 = p.essence()
	var rw = p.add_rewards(res)
	check(p.gold() == g0 + int(rw["gold"]), "add_rewards adds gold")
	check(p.xp_total() == x0 + int(rw["xp"]), "add_rewards adds xp")
	check(p.essence() == e0 + int(rw["essence"]), "add_rewards adds essence")
	var hero = str(rw["hero"])
	check(hero != "" and int(p.hero_mastery(hero)["xp"]) == int(rw["mastery_xp"]), "mastery xp credited to the played hero")
	check(int(p.stats()["matches"]) == 1 and int(p.stats()["wins"]) == 1, "stats updated")
	MetaData.reload()


func _test_history_and_persistence() -> void:
	print("history and persistence")
	var p = _fresh()
	var cfg = _lobby_config(4)
	for i in range(35):
		p.add_rewards(MatchBuilder.normalize_result(MatchBuilder.fake_result(cfg, i % 2, i), cfg))
	check(p.history().size() == ProfileStore.HISTORY_MAX, "history capped at 30")
	check(p.save(), "save works")
	var q = ProfileStore.new(TMP, true)
	check(q.xp_total() == p.xp_total(), "xp survives reload")
	check(q.gold() == p.gold(), "gold survives reload")
	check(q.history().size() == 30, "history survives reload")
	check(int(q.stats()["matches"]) == 35, "stats survive reload")
	check(q.history()[0] is Dictionary and q.history()[0].has("result"), "history entries keep the result")
	q.set_account_name("  新名字  ")
	check(q.account_name() == "新名字", "account rename trims")


func _test_match_config() -> void:
	print("match config")
	for seed_value in [1, 2, 3, 42, 999]:
		var cfg = _lobby_config(seed_value)
		check(cfg["players"].size() == 10, "seed %d: ten players" % seed_value)
		check(MatchBuilder.validate(cfg).is_empty(), "seed %d: config validates (%s)" % [seed_value, str(MatchBuilder.validate(cfg))])
		var team_sets = [{}, {}]
		var names = {}
		var player_count = 0
		for p in cfg["players"]:
			team_sets[int(p["team"])][p["hero"]] = true
			names[p["name"]] = true
			if p["is_player"]:
				player_count += 1
			else:
				check(not MetaData.ai_level(p["ai_level"]).is_empty(), "ai level %s exists" % p["ai_level"])
		check(team_sets[0].size() == 5 and team_sets[1].size() == 5, "seed %d: unique heroes inside each team" % seed_value)
		check(player_count == 1 and names.size() == 10, "seed %d: one human, unique names" % seed_value)
	var cfg2 = _lobby_config(5)
	check(cfg2["players"][0]["is_player"] and int(cfg2["player_slot"]) == 0, "player is slot 0")
	for k in ["slot", "team", "name", "hero", "is_player", "ai_level", "spells"]:
		check(cfg2["players"][1].has(k), "player entry has key " + k)
	var ov = MatchBuilder.make_lobby("practice", 8, "x", {"levels": {3: "pro"}, "heroes": {4: MetaData.hero_ids()[0]}})
	check(ov["players"][3]["ai_level"] == "pro", "practice level override applied")
	check(ov["players"][4]["preset_hero"] == MetaData.hero_ids()[0], "practice hero override stored as preset")
	var spells_ok = true
	for p in cfg2["players"]:
		if (p["spells"] as Array).size() != 2 or p["spells"][0] == p["spells"][1]:
			spells_ok = false
	check(spells_ok, "two distinct summoner spells per player")


func _test_weighted_levels() -> void:
	print("weighted ai levels")
	var rng = RandomNumberGenerator.new()
	rng.seed = 2024
	var counts = {}
	var n = 20000
	for i in range(n):
		var id = MatchBuilder.weighted_ai_level(rng)
		counts[id] = int(counts.get(id, 0)) + 1
	var total_w = 0.0
	for l in MetaData.ai_levels():
		total_w += float(l["weight"])
	for l in MetaData.ai_levels():
		var expect = float(l["weight"]) / total_w
		var got = float(counts.get(l["id"], 0)) / n
		check(absf(got - expect) < 0.02, "%s frequency %.3f ~ %.3f" % [l["id"], got, expect])
	check(counts.get("normal", 0) > counts.get("pro", 0) * 5, "common levels far more frequent than rare ones")


func _test_result_helpers() -> void:
	print("result helpers")
	var cfg = _lobby_config(6)
	var r = MatchBuilder.normalize_result(1, cfg)
	check(int(r["winner"]) == 1 and r["players"].size() == 10, "int winner is converted to a full result")
	check(int(r["players"][0]["kills"]) == 0 and r["players"][0]["items"].is_empty(), "converted result has zeroed stats")
	var fake = MatchBuilder.fake_result(cfg, 0, 9)
	var n = MatchBuilder.normalize_result(fake, cfg)
	check(n["players"].size() == 10 and int(n["mvp_slot"]) >= 0, "fake result normalises")
	check(MetaData.grade_for(9.5) == "S+" and MetaData.grade_for(8.2) == "S" and MetaData.grade_for(7.0) == "A", "grade thresholds high")
	check(MetaData.grade_for(5.5) == "B" and MetaData.grade_for(4.0) == "C" and MetaData.grade_for(1.0) == "D", "grade thresholds low")
	check(MetaData.fmt_time(125.0) == "02:05", "fmt_time")


func _test_update_settings() -> void:
	check(Settings.DEFAULTS["auto_update_check"] == true and Settings.DEFAULTS["hold_aim"] == true, "update / hold-aim defaults on")
	var m = Updater.parse_manifest(JSON.stringify({"build": 3, "history": [{"version": "1", "notes": "a"}, {"notes": "no version"}], "sizes": {"linux": 5}}))
	check(m["history"].size() == 1 and m["sizes"]["linux"] == 5 and m["sha256"].is_empty(), "manifest history / sizes parsed, bad entries dropped")
	check(Updater.time_text(0) == "从未", "time_text never")


func _test_settings_rebind() -> void:
	print("settings rebind")
	Settings.reset_keys()
	Settings.rebind("skill_1", KEY_W)
	check(Settings.key_for("skill_1") == KEY_W, "skill_1 rebound to W")
	check(Settings.key_for("skill_2") == KEY_Q, "conflicting action swapped to Q")
	Settings.rebind("shop", KEY_F5)
	check(Settings.key_for("shop") == KEY_F5, "free key rebinds without swap")
	check(Settings.key_for("skill_3") == KEY_E, "other actions untouched")
	Settings.reset_keys()
	check(Settings.key_for("skill_1") == KEY_Q and Settings.key_for("skill_2") == KEY_W, "reset_keys restores defaults")
	Settings.apply_audio()
	check(AudioServer.get_bus_index("Music") != -1 and AudioServer.get_bus_index("SFX") != -1 and AudioServer.get_bus_index("Voice") != -1, "apply_audio creates Music/SFX/Voice buses")
	Settings.set_value("volume_music", 0.5)
	Settings.apply_audio()
	check(absf(db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))) - 0.5) < 0.01, "music bus volume follows setting")
	Settings.set_value("volume_music", Settings.DEFAULTS["volume_music"])


func _test_data_driven() -> void:
	print("data driven")
	check(MetaData.spells().size() >= 6, "at least six summoner spells configured")
	check(not MetaData.heroes().is_empty(), "roster loaded")
	for h in MetaData.heroes():
		var cat = MetaData.role_category(h)
		if cat == "other":
			print("  warn hero ", h["id"], " role '", h.get("role", ""), "' has no role tab keyword")
		check(MetaData.hero_price(str(h["id"])) > 0, "price for " + str(h["id"]))
	check(MetaData.free_rotation_ids().size() == mini(int(MetaData.config()["free_rotation"]["count"]), MetaData.heroes().size()), "free rotation size")


## Ranked mode hooks in the meta layer (full coverage: tests/integration/ranked_test.gd).
func _test_ranked_hooks() -> void:
	print("ranked hooks")
	var p = _fresh()
	check(p.data.has("ranked") and int(p.ranked_state()["tier"]) == 0, "profile has a ranked block with defaults")
	var cfg = _lobby_config(9)
	var res = MatchBuilder.normalize_result(MatchBuilder.fake_result(cfg, 0, 3), cfg)
	res["mode"] = "ranked"
	res["ranked"] = {"tier": 4}
	var plain = res.duplicate(true)
	plain["mode"] = "5v5"
	check(int(p.compute_rewards(res)["gold"]) > int(p.compute_rewards(plain)["gold"]), "ranked rewards scale with the tier multiplier")
	var rw = p.add_rewards(res)
	check(rw.has("ranked") and not p.history().is_empty() and p.history()[0].has("rank"), "ranked match records the rank change in history")
	check(not p.add_rewards(plain).has("ranked"), "normal matches carry no rank change")
	var lobby = MatchBuilder.make_lobby("ranked", 1, "测试者")
	lobby["ranked"] = {"tier": 2}
	lobby["bans"] = [["a"], ["b"]]
	for pl in lobby["players"]:
		pl["hero"] = "x"
	var conf = MatchBuilder.finalize(lobby)
	check(conf.has("ranked") and conf.has("bans"), "finalize passes the ranked snapshot and bans through")


## Event hooks in the profile (full coverage: event_test.gd): default block, save round trip, coupon price + one-time use.
func _test_events_profile() -> void:
	var p = _fresh()
	check(p.data.has("events") and (p.data["events"] as Dictionary).has("coupons"), "profile has an events block")
	var hid = ""
	for h in MetaData.hero_ids():
		if not p.owns(h):
			hid = h
			break
	var base = MetaData.hero_price(hid)
	check(p.hero_price(hid) == base, "no coupon: shop price unchanged")
	var cfg = (GameData.load_json(LiveEvents.CONFIG_PATH) as Dictionary).duplicate(true)
	cfg["events"][0]["featured"][0]["ids"] = [hid]
	LiveEvents.config_override = cfg
	(p.data["events"]["coupons"] as Array).append({"event": "ancient_chronicles", "pct": 30, "used": false, "day": 7})
	check(p.hero_price(hid) == int(ceil(base * 0.7)), "coupon -30% on a featured hero")
	p.data["gold"] = 100000
	check(p.buy_hero(hid) and LiveEvents.coupons_left(p) == 0, "buying consumes the coupon")
	var q = ProfileStore.new(TMP)
	check((q.data["events"]["coupons"] as Array).size() == 1 and bool(q.data["events"]["coupons"][0]["used"]), "coupon state persists")
	LiveEvents.config_override = {}


## 出装顺序: per-hero order, 3 presets, persistence, invalid ids (UI: hero_detail_test.gd).
func _test_build_presets() -> void:
	var p = _fresh()
	var hid = MetaData.hero_ids()[0]
	check(p.get_build(hid).is_empty() and p.build_preset(hid) == 1, "no saved build by default, preset 1")
	p.set_build(hid, ["fog_boots", "nope", "fog_boots", "bone_dagger"])
	check(p.get_build(hid) == ["fog_boots", "bone_dagger"], "invalid / duplicate ids are dropped")
	p.select_build_preset(hid, 3)
	check(p.get_build(hid).is_empty(), "preset 3 starts empty")
	p.set_build(hid, ["bone_dagger"])
	p.select_build_preset(hid, 1)
	check(p.get_build(hid) == ["fog_boots", "bone_dagger"], "preset 1 kept its order")
	var q = ProfileStore.new(TMP)
	check(q.get_build(hid) == ["fog_boots", "bone_dagger"] and q.preset_builds(hid)[2] == ["bone_dagger"], "builds persist across reload")
	var many = []
	for it in MetaData.items():
		many.append(str(it["id"]))
	p.set_build(hid, many)
	check(p.get_build(hid).size() == ProfileStore.BUILD_MAX, "build capped at BUILD_MAX")
