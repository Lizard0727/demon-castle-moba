extends SceneTree
## Ranked mode (排位赛) tests: pure logic (Ranked), profile integration, draft rules, plus screenshots.
## Logic only:  godot --headless --path . --script res://tests/integration/ranked_test.gd
## Screenshots:  xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 --script res://tests/integration/ranked_test.gd -- --shots=production/qa/evidence/ranked

var failures: int = 0
var checks: int = 0
const TMP := "user://ranked_test_profile.json"
var shots_dir: String = ""


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
	_test_config()
	_test_stars()
	_test_protection()
	_test_promotion_demotion()
	_test_ladder()
	_test_season()
	_test_gate()
	_test_ai_levels()
	_test_draft_plan()
	_test_bans_and_picks()
	_test_profile()
	if shots_dir != "":
		await _shots()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	print("ranked_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


## State at (tier, div, stars) with everything else default.
func _st(t: int, d: int = 0, stars: int = 0) -> Dictionary:
	var s = Ranked.default_state(1)
	s["tier"] = t
	s["div"] = d
	s["stars"] = stars
	s["best_tier"] = t
	for i in range(t + 1):
		if not (Ranked.tier_id(i) in s["reached"]):
			s["reached"].append(Ranked.tier_id(i))
	return s


func _win(s: Dictionary, mvp: bool = false) -> Dictionary:
	return Ranked.apply_result(s, {"win": true, "mvp": mvp})


func _loss(s: Dictionary, svp: bool = false) -> Dictionary:
	return Ranked.apply_result(s, {"win": false, "svp": svp})


# ----------------------------------------------------------------------------- config

func _test_config() -> void:
	print("config sanity")
	Ranked.reload()
	var errs = Ranked.config_errors()
	for e in errs:
		print("    ", e)
	check(errs.is_empty(), "ranked_config.json has no sanity errors")
	check(Ranked.tier_count() >= 7 and Ranked.tier_count() <= 9, "7-9 major tiers (%d)" % Ranked.tier_count())
	check(Ranked.is_ladder(Ranked.top_tier()), "top tier is the points ladder")
	check(Ranked.tier_name(0) != "" and Ranked.tier_name(Ranked.top_tier()) == "深渊之主", "tier names are themed")
	var names = {}
	var colors = {}
	for i in range(Ranked.tier_count()):
		names[Ranked.tier_name(i)] = true
		colors[Ranked.tier_color(i).to_html()] = true
	check(names.size() == Ranked.tier_count(), "tier names are unique")
	check(colors.size() == Ranked.tier_count(), "tier colours are unique")
	check(Ranked.division_label(2, 0) == "IV" and Ranked.division_label(2, 3) == "I", "division numerals run IV..I")
	check(Ranked.division_label(Ranked.top_tier(), 0) == "", "ladder tier has no division numeral")
	var prev = 0.0
	var mono = true
	for t in range(Ranked.tier_count()):
		if Ranked.reward_mult(t) < prev:
			mono = false
		prev = Ranked.reward_mult(t)
	check(mono and Ranked.reward_mult(Ranked.top_tier()) > Ranked.reward_mult(0) - 0.001, "reward multiplier never drops with tier")
	for i in range(Ranked.flat(Ranked.top_tier(), 0) + 1):
		var p = Ranked.from_flat(i)
		if Ranked.flat(int(p["tier"]), int(p["div"])) != i:
			check(false, "flat/from_flat round trip at %d" % i)
			break
	check(true, "flat / from_flat round trip")
	check(Ranked.total_stars_to_top() > 60, "ladder to the top is a long climb (%d stars)" % Ranked.total_stars_to_top())
	var prev_ban = 0
	var ban_mono = true
	for t in range(Ranked.tier_count()):
		if Ranked.ban_count(t) < prev_ban:
			ban_mono = false
		prev_ban = Ranked.ban_count(t)
	check(ban_mono, "ban count never drops with tier")
	check(Ranked.ban_count(0) == 0 and Ranked.ban_count(Ranked.top_tier()) >= 3, "no bans at the bottom, 3 at the top")
	check(Ranked.ladder_rank(0) > Ranked.ladder_rank(500) and Ranked.ladder_rank(5000) == 1, "ladder placement improves with points")


# ----------------------------------------------------------------------------- stars

func _test_stars() -> void:
	print("star gain / loss")
	# tier 3 (古印持有者, 4 stars/div, not protected)
	var s = _st(3, 1, 1)
	var r = _win(s)
	check(int(r["state"]["stars"]) == 2 and int(r["change"]["stars_delta"]) == 1, "win gives +1 star")
	check(int(r["state"]["win_streak"]) == 1, "win streak counts")
	r = _loss(_st(3, 1, 2))
	check(int(r["state"]["stars"]) == 1 and int(r["change"]["stars_delta"]) == -1, "loss costs 1 star")
	check(int(r["state"]["loss_streak"]) == 1 and int(r["state"]["win_streak"]) == 0, "loss resets win streak, counts loss streak")
	# streak bonus
	var st = _st(3, 1, 0)
	st["win_streak"] = 2
	r = _win(st)
	check(bool(r["change"]["streak_bonus"]) and int(r["state"]["stars"]) == 2, "3rd win in a row gives +1 extra star")
	st = _st(1, 1, 0)
	st["win_streak"] = 5
	r = _win(st)
	check(not bool(r["change"]["streak_bonus"]) and int(r["state"]["stars"]) == 1, "no streak bonus below the threshold tier")
	# mvp bonus
	r = _win(_st(3, 1, 0), true)
	check(bool(r["change"]["mvp_bonus"]) and int(r["state"]["stars"]) == 2, "winning MVP gives a bonus star")
	st = _st(3, 1, 0)
	st["win_streak"] = 2
	r = _win(st, true)
	check(int(r["change"]["stars_delta"]) == 3, "streak + MVP = +3 (capped by max_gain)")
	r = _win(_st(7, 0, 0), true)
	check(not bool(r["change"]["mvp_bonus"]), "no MVP bonus star above max_tier")
	# loss streak tracked
	var x = _st(3, 1, 3)
	for _i in range(3):
		x = _loss(x)["state"]
	check(int(x["loss_streak"]) == 3, "loss streak tracked over 3 games")
	x = _win(x)["state"]
	check(int(x["loss_streak"]) == 0 and int(x["games"]) == 4 and int(x["wins"]) == 1, "win clears loss streak; games / wins counted")


# ----------------------------------------------------------------------------- protection

func _test_protection() -> void:
	print("protection")
	var r = _loss(_st(0, 2, 1))
	check(int(r["state"]["stars"]) == 1 and r["change"]["protected"] == "low_tier", "lowest tiers lose no stars")
	r = _loss(_st(1, 0, 0))
	check(int(r["state"]["tier"]) == 1 and int(r["state"]["div"]) == 0 and r["change"]["protected"] == "low_tier", "lowest tiers never demote")
	# best loser
	r = _loss(_st(3, 1, 2), true)
	check(int(r["state"]["stars"]) == 2 and r["change"]["protected"] == "best_loser", "best loser keeps the star")
	# first loss in a freshly promoted division is free
	var st = _st(3, 1, Ranked.stars_cap(3))
	var p = _win(st)
	check(bool(p["change"]["promoted"]) and bool(p["state"]["fresh"]), "promotion arms first-loss protection")
	var l1 = _loss(p["state"])
	check(l1["change"]["protected"] == "first_loss" and int(l1["state"]["stars"]) == int(p["state"]["stars"]), "first loss after promotion is free")
	var l2 = _loss(l1["state"])
	check(int(l2["change"]["stars_delta"]) == -1, "second loss costs a star")
	# shield
	st = _st(4, 1, 2)
	st["shields"] = 2
	st["shield_armed"] = true
	r = _loss(st)
	check(r["change"]["protected"] == "shield" and bool(r["change"]["shield_used"]) and int(r["state"]["shields"]) == 1 and int(r["state"]["stars"]) == 2, "armed shield blocks the star loss and is consumed")
	check(not bool(r["state"]["shield_armed"]), "shield disarms after the match")
	r = _win(st)
	check(int(r["state"]["shields"]) == 2, "shield is not consumed by a win")
	st["shields"] = 0
	check(not bool(Ranked.set_shield_armed(st, true)["shield_armed"]), "cannot arm without a shield")
	st["shield_armed"] = true
	r = _loss(st)
	check(int(r["state"]["stars"]) == 1, "armed flag without stock does nothing")
	# shield is not wasted when a free protection already applies
	st = _st(0, 0, 0)
	st["shields"] = 1
	st["shield_armed"] = true
	r = _loss(st)
	check(int(r["state"]["shields"]) == 1, "shield is kept when the loss was free anyway")
	# tier floor: tier 2 division IV cannot fall into tier 1
	r = _loss(_st(2, 0, 0))
	check(int(r["state"]["tier"]) == 2 and r["change"]["protected"] == "tier_floor", "tier floor: no drop out of 提灯守夜人")


# ----------------------------------------------------------------------------- promotion / demotion

func _test_promotion_demotion() -> void:
	print("promotion / demotion")
	var cap = Ranked.stars_cap(3)
	var r = _win(_st(3, 0, cap))
	check(int(r["state"]["div"]) == 1 and int(r["state"]["stars"]) == 1 and bool(r["change"]["promoted"]), "win at full stars promotes to the next division with 1 star")
	var st = _st(3, 0, cap)
	st["win_streak"] = 2
	r = _win(st)
	check(int(r["state"]["div"]) == 1 and int(r["state"]["stars"]) == 2, "overflow stars carry into the new division")
	r = _win(_st(3, 3, cap))
	check(int(r["state"]["tier"]) == 4 and int(r["state"]["div"]) == 0 and bool(r["change"]["tier_up"]), "top division of a tier promotes into the next tier")
	check(int(r["change"]["first_reach"][0]) == 4, "first reach of a tier is reported")
	check(int(r["change"]["rewards"]["gold"]) > 0 and int(r["change"]["rewards"]["essence"]) > 0, "first-reach rewards are paid")
	check(int(r["state"]["demote_guard"]) > 0, "tier promotion grants a demotion guard")
	check(Ranked.tier_id(4) in r["state"]["reached"], "reached list records the tier")
	var again = _loss(r["state"])
	check(again["change"]["protected"] != "" and int(again["state"]["tier"]) == 4, "a fresh tier's first loss is protected")
	# no second payout when it is already recorded
	var s2 = _st(3, 3, cap)
	s2["reached"].append(Ranked.tier_id(4))
	r = _win(s2)
	check(r["change"]["first_reach"].is_empty() and int(r["change"]["rewards"]["gold"]) == 0, "first-reach rewards are paid only once")
	# demotion within a tier
	st = _st(4, 2, 0)
	r = _loss(st)
	check(int(r["state"]["div"]) == 1 and int(r["state"]["stars"]) == Ranked.stars_cap(4) - 1 and bool(r["change"]["demoted"]), "loss at 0 stars drops a division (cap-1 stars)")
	# demotion across tiers
	st = _st(4, 0, 0)
	r = _loss(st)
	check(int(r["state"]["tier"]) == 3 and int(r["state"]["div"]) == 3 and bool(r["change"]["tier_down"]), "loss at 0 stars in the lowest division drops a tier")
	# demotion guard saves once
	st = _st(4, 0, 0)
	st["demote_guard"] = 1
	r = _loss(st)
	check(int(r["state"]["tier"]) == 4 and int(r["state"]["demote_guard"]) == 0 and r["change"]["protected"] == "demote_guard", "demotion protection game prevents one demotion")
	r = _loss(r["state"])
	check(bool(r["change"]["tier_down"]), "the guard is single use")
	# full climb simulation never breaks invariants
	var sim = _st(0, 0, 0)
	var rng = RandomNumberGenerator.new()
	rng.seed = 99
	var ok = true
	var best = 0
	for _i in range(600):
		var res = Ranked.apply_result(sim, {"win": rng.randf() < 0.62, "mvp": rng.randf() < 0.15, "svp": rng.randf() < 0.2})
		sim = res["state"]
		best = maxi(best, int(sim["tier"]))
		if int(sim["tier"]) < 0 or int(sim["tier"]) > Ranked.top_tier() or int(sim["div"]) >= Ranked.div_count(int(sim["tier"])) or int(sim["stars"]) > Ranked.stars_cap(int(sim["tier"])) or int(sim["stars"]) < 0 or int(sim["points"]) < 0:
			ok = false
	check(ok, "600-game random walk keeps the rank state valid")
	check(best >= 4, "a 62%% win rate climbs well past the middle (best tier %d)" % best)


# ----------------------------------------------------------------------------- ladder

func _test_ladder() -> void:
	print("top ladder")
	var top = Ranked.top_tier()
	var st = _st(top - 1, Ranked.div_count(top - 1) - 1, Ranked.stars_cap(top - 1))
	var r = _win(st)
	check(int(r["state"]["tier"]) == top and int(r["state"]["points"]) == 0, "promotion into the ladder starts at 0 points")
	var lad = _st(top)
	lad["points"] = 100
	r = _win(lad)
	check(int(r["state"]["points"]) == 125 and int(r["change"]["points_delta"]) == 25, "ladder win gives points")
	lad["win_streak"] = 2
	r = _win(lad)
	check(int(r["change"]["points_delta"]) == 35 and bool(r["change"]["streak_bonus"]), "ladder win streak bonus")
	r = _loss(lad)
	check(int(r["state"]["points"]) == 80, "ladder loss costs points")
	r = _loss(lad, true)
	check(int(r["state"]["points"]) == 90, "best loser loses half the points on the ladder")
	lad["points"] = 10
	r = _loss(lad)
	check(int(r["state"]["points"]) == 0 and int(r["state"]["tier"]) == top, "ladder points floor at 0 before demotion")
	r = _loss(r["state"])
	check(int(r["state"]["tier"]) == top - 1 and bool(r["change"]["tier_down"]), "loss at 0 points drops out of the ladder")


# ----------------------------------------------------------------------------- seasons

func _test_season() -> void:
	print("season reset")
	var cfg = Ranked.cfg()
	var start = Ranked._date_unix(str(cfg["season"]["start"]))
	var span = int(cfg["season"]["days"]) * 86400
	var s1 = Ranked.season_at(start + 100)
	var s2 = Ranked.season_at(start + span + 100)
	check(int(s1["id"]) == int(cfg["season"]["id_base"]) and int(s2["id"]) == int(s1["id"]) + 1, "season id advances with time")
	check(int(s1["days_left"]) > 80 and str(s1["name"]).begins_with("第"), "season info has a name and days left")
	var st = _st(5, 2, 3)
	st["best_tier"] = 6
	st["win_streak"] = 4
	st["games"] = 40
	var res = Ranked.sync_season(st, int(st["season"]))
	check(res["summary"].is_empty(), "same season: no reset")
	res = Ranked.sync_season(st, int(st["season"]) + 1)
	var ns = res["state"]
	check(int(ns["season"]) == 2, "new season id stored")
	check(Ranked.flat(int(ns["tier"]), int(ns["div"])) == Ranked.flat(5, 2) - 2, "soft reset drops 2 divisions")
	check(int(ns["stars"]) == 0 and int(ns["win_streak"]) == 0 and int(ns["games"]) == 0, "soft reset clears stars, streaks and counters")
	check(int(ns["best_tier"]) == int(ns["tier"]), "best tier restarts from the new position")
	var rw = res["summary"]["rewards"]
	check(int(rw["gold"]) == int(Ranked.season_reward(6)["gold"]) and int(rw["gold"]) > 0, "season rewards follow the best tier")
	check(int(ns["shields"]) >= int(st["shields"]), "season grants shields")
	# reached tiers persist
	check(Ranked.tier_id(5) in ns["reached"], "first-reach history survives the reset")
	# floor
	var low = Ranked.soft_reset(_st(0, 1, 1), 2)
	check(int(low["tier"]) == 0 and int(low["div"]) == 0, "soft reset floors at the lowest division")
	# from the ladder
	var top = _st(Ranked.top_tier())
	top["points"] = 400
	var from_top = Ranked.soft_reset(top, 2)
	check(int(from_top["tier"]) == Ranked.top_tier() - 1 and int(from_top["points"]) == 0, "ladder players land just below the ladder")
	# tier mode
	var saved = Ranked.cfg().duplicate(true)
	var alt = Ranked.cfg().duplicate(true)
	alt["soft_reset"]["mode"] = "tier"
	alt["soft_reset"]["tiers"] = 1
	Ranked.override = alt
	var t5 = Ranked.soft_reset(_st(5, 2, 3), 2)
	check(int(t5["tier"]) == 4 and int(t5["div"]) == 2, "tier-mode soft reset drops one major tier")
	Ranked.override = saved
	Ranked.reload()
	# migration of an old / odd save
	var mig = Ranked.migrate({"tier": 99, "div": -3, "stars": 77, "shields": "x"})
	check(int(mig["tier"]) == Ranked.top_tier() and int(mig["stars"]) == 0 and int(mig["div"]) == 0, "migrate clamps nonsense values")
	check(Ranked.migrate({}).has("reached") and Ranked.migrate(null).has("shields"), "migrate fills defaults")


# ----------------------------------------------------------------------------- gate

func _test_gate() -> void:
	print("hero ownership gate")
	check(not Ranked.can_enter(3) and Ranked.can_enter(4) and Ranked.can_enter(10), "need at least 4 heroes")
	var g = Ranked.gate(2)
	check(str(g["message"]).find("4") != -1 and str(g["message"]).find("排位") != -1 and str(g["hint"]).find("2") != -1, "gate message explains the requirement and how to get more")
	check(Ranked.gate(5)["message"] == "", "no message when the gate is open")
	# real profile: free rotation 3 + purchases
	var saved_rot = int(MetaData.config()["free_rotation"]["count"])
	MetaData.config()["free_rotation"]["count"] = 3
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	var p = ProfileStore.new(TMP, false)
	check(not p.ranked_gate()["ok"], "profile with 3 owned heroes is gated")
	var ids = MetaData.hero_ids()
	p.data["gold"] = 100000
	p.buy_hero(ids[3])
	check(p.ranked_gate()["ok"], "buying a 4th hero opens ranked")
	MetaData.config()["free_rotation"]["count"] = saved_rot


# ----------------------------------------------------------------------------- AI strength

func _test_ai_levels() -> void:
	print("AI strength by tier")
	var rng = RandomNumberGenerator.new()
	rng.seed = 5
	var avg = []
	for t in range(Ranked.tier_count()):
		var sum = 0.0
		var n = 0
		for _i in range(60):
			var lv = Ranked.ai_levels_for(t, rng)
			check(lv.size() == 9 and not lv.has(0), "9 bot levels, none for the human (tier %d)" % t) if _i == 0 else null
			for slot in lv.keys():
				sum += Ranked.level_power(str(lv[slot]))
				n += 1
		avg.append(sum / n)
	var mono = true
	for i in range(1, avg.size()):
		if avg[i] < avg[i - 1]:
			mono = false
	check(mono, "average AI strength rises with tier")
	check(avg[avg.size() - 1] > avg[0] + 2.0, "top tier bots are far stronger than bottom (%.1f vs %.1f)" % [avg[avg.size() - 1], avg[0]])
	# valid ids and balanced teams
	var balanced = true
	var valid = true
	for i in range(40):
		var lv = Ranked.ai_levels_for(6, rng)
		for slot in lv.keys():
			if MetaData.ai_level(str(lv[slot])).is_empty():
				valid = false
		var a = Ranked.team_power(lv, 0) + 4.0
		var b = Ranked.team_power(lv, 1)
		if absf(a - b) > 6.5:
			balanced = false
	check(valid, "every generated level id exists in ai_levels.json")
	check(balanced, "teams are kept close in total strength")
	# loss streak relief
	var w_normal = Ranked.ai_weights(7, 0)
	var w_relief = Ranked.ai_weights(7, 3)
	check(w_normal != w_relief and w_relief == Ranked.ai_weights(6, 0), "a 3-loss streak eases the AI one tier")


# ----------------------------------------------------------------------------- draft plan

func _players() -> Array:
	return MatchBuilder.make_lobby("ranked", 1, "测试者")["players"]


func _test_draft_plan() -> void:
	print("draft plan")
	var players = _players()
	for t in [0, 3, 5, 8]:
		var plan = Ranked.draft_plan(t, 1234 + t, players)
		var bans = [0, 0]
		var picks = [[], []]
		for turn in plan["turns"]:
			if turn["kind"] == "ban":
				bans[int(turn["team"])] += 1
			else:
				picks[int(turn["team"])].append(int(turn["slot"]))
		check(bans[0] == Ranked.ban_count(t) and bans[1] == Ranked.ban_count(t), "tier %d: %d bans per team" % [t, Ranked.ban_count(t)])
		check(picks[0].size() == 5 and picks[1].size() == 5, "tier %d: every player picks exactly once" % t)
		var seen = {}
		for tm in range(2):
			for sl in picks[tm]:
				seen[sl] = true
				if sl / 5 != tm:
					seen[-1] = true
		check(seen.size() == 10 and not seen.has(-1), "tier %d: pick turns cover all 10 slots on the right teams" % t)
	var plan2 = Ranked.draft_plan(8, 77, players)
	var pattern = []
	var last = -1
	var run = 0
	for turn in plan2["turns"]:
		if turn["kind"] != "pick":
			continue
		if int(turn["team"]) == last:
			run += 1
		else:
			if run > 0:
				pattern.append(run)
			last = int(turn["team"])
			run = 1
	pattern.append(run)
	check(pattern == [1, 2, 2, 2, 2, 1], "pick order is the 1-2-2-2-2-1 snake (%s)" % str(pattern))
	var first_ban = -1
	var alt = true
	var prev_team = -1
	for turn in plan2["turns"]:
		if turn["kind"] != "ban":
			continue
		if int(turn["team"]) == prev_team:
			alt = false
		prev_team = int(turn["team"])
	check(alt, "bans alternate between the teams")
	var human = 0
	for turn in plan2["turns"]:
		if turn["kind"] == "ban" and bool(turn["player"]):
			human += 1
	check(human == Ranked.player_ban_count(8), "human makes the configured number of bans (%d)" % human)
	var a = Ranked.draft_plan(5, 42, players)
	var b = Ranked.draft_plan(5, 42, players)
	check(JSON.stringify(a) == JSON.stringify(b), "same seed gives the same plan")
	var firsts = {}
	for sd in range(30):
		firsts[Ranked.draft_plan(5, sd, players)["first_team"]] = true
	check(firsts.size() == 2, "first-pick team varies with the seed")


# ----------------------------------------------------------------------------- bans / picks

func _test_bans_and_picks() -> void:
	print("bans and AI picks")
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	var ids = MetaData.hero_ids()
	var owned = ids.slice(0, 6)
	check(Ranked.ban_error("nope", [], owned) != "", "unknown hero cannot be banned")
	check(Ranked.ban_error(ids[8], [ids[8]], owned) != "", "already banned hero cannot be banned again")
	check(Ranked.ban_error(ids[8], [], owned) == "", "any hero of the roster can be banned")
	var banned = [owned[0], owned[1], owned[2], owned[3], owned[4]]
	check(Ranked.ban_error(owned[5], banned, owned) != "", "the human cannot ban their last usable hero")
	check(Ranked.pick_error(owned[0], [owned[0]], [], owned) != "", "banned hero is not pickable")
	check(Ranked.pick_error(owned[1], [], [owned[1]], owned) != "", "teammate's hero is not pickable")
	check(Ranked.pick_error(ids[10], [], [], owned) != "", "unowned hero is not pickable")
	check(Ranked.pick_error(owned[2], [], [], owned) == "", "owned free hero is pickable")
	check(Ranked.player_pool(owned, [owned[0]], [owned[1]]).size() == 4, "player pool = owned minus bans minus teammates")
	# AI bans: valid, unique, protect the human's pool
	var mastery = {owned[2]: 900, owned[3]: 100}
	var all_ok = true
	var protected_ok = true
	for tier in [0, 4, 8]:
		var bans = []
		for _i in range(12):
			var b = Ranked.ai_ban({"banned": bans, "tier": tier, "side": "enemy", "owned": owned, "mastery": mastery, "popularity": {}, "likely": [owned[2]], "rng": rng})
			if b["id"] == "" or bans.has(b["id"]) or MetaData.hero(str(b["id"])).is_empty():
				all_ok = false
				break
			bans.append(b["id"])
		var left = Ranked.player_pool(owned, bans, [])
		if left.size() < int(Ranked.cfg()["bans"]["protect_pool_min"]):
			protected_ok = false
	check(all_ok, "AI bans are valid and never repeat")
	check(protected_ok, "enemy bans always leave the human at least protect_pool_min heroes")
	# smart bans go after the human's best-mastered hero
	var hits = 0
	for i in range(40):
		var b = Ranked.ai_ban({"banned": [], "tier": 8, "side": "enemy", "owned": owned, "mastery": mastery, "popularity": {}, "likely": [owned[2]], "rng": rng})
		if b["id"] == owned[2]:
			hits += 1
	check(hits >= 30, "top-tier AI bans the human's most played hero (%d/40)" % hits)
	var meta_hits = {}
	for i in range(40):
		var b = Ranked.ai_ban({"banned": [], "tier": 0, "side": "enemy", "owned": owned, "mastery": mastery, "popularity": {}, "likely": [], "rng": rng})
		meta_hits[b["id"]] = true
	check(meta_hits.size() >= 2, "low-tier AI bans are varied (%d different)" % meta_hits.size())
	# ally bans: never the human's own heroes, counter the likely pick
	var ally_ok = true
	var counter_hits = 0
	for i in range(30):
		var b = Ranked.ai_ban({"banned": [], "tier": 8, "side": "ally", "owned": owned, "mastery": mastery, "popularity": {}, "likely": [owned[0]], "rng": rng})
		if owned.has(b["id"]):
			ally_ok = false
		if Ranked.counter_score(str(b["id"]), owned[0]) > 0.0:
			counter_hits += 1
	check(ally_ok, "ally AI never bans the human's heroes")
	check(counter_hits >= 20, "ally AI bans counters to the human's likely pick (%d/30)" % counter_hits)
	# picks: legal, lane aware, protect the human's pool
	var pick_ok = true
	var lane_hits = 0
	var trials = 40
	for i in range(trials):
		var team = []
		var bans = [ids[0], ids[1]]
		var lanes_ok = {}
		for _k in range(5):
			var h = Ranked.ai_pick({"banned": bans, "team_picked": team, "enemy_picked": [], "ai_level": "expert", "rng": rng})
			if h == "" or team.has(h) or bans.has(h):
				pick_ok = false
			team.append(h)
			lanes_ok[Ranked.hero_lane(h)] = true
		if lanes_ok.size() >= 4:
			lane_hits += 1
	check(pick_ok, "AI picks are legal (not banned, not duplicated in team)")
	check(lane_hits >= 28, "expert AI teams cover the lanes (%d/%d with >=4 lanes)" % [lane_hits, trials])
	var guard_ok = true
	for i in range(40):
		var guard = [owned[4], owned[5]]
		var h = Ranked.ai_pick({"banned": [], "team_picked": [], "enemy_picked": [], "ai_level": "noob", "rng": rng, "guard_pool": guard})
		if guard.size() - 1 < 1 and guard.has(h):
			guard_ok = false
	var single_ok = true
	for i in range(60):
		var h = Ranked.ai_pick({"banned": [], "team_picked": [], "enemy_picked": [], "ai_level": "normal", "rng": rng, "guard_pool": [owned[0]]})
		if h == owned[0]:
			single_ok = false
	check(guard_ok and single_ok, "AI never takes the human's last usable hero")
	var hist = [{"result": {"players": [{"hero": ids[0]}, {"hero": ids[0]}, {"hero": ids[1]}]}}]
	var pop = Ranked.popularity_from_history(hist)
	check(is_equal_approx(float(pop[ids[0]]), 1.0) and is_equal_approx(float(pop[ids[1]]), 0.5), "popularity from match history")
	var outc = Ranked.outcome_from_result({"winner": 1, "player_slot": 0, "svp_slot": 0, "mvp_slot": 6, "players": [{"slot": 0, "team": 0, "score": 7.2}]})
	check(not outc["win"] and outc["svp"] and not outc["mvp"], "outcome_from_result detects the best loser")
	outc = Ranked.outcome_from_result({"winner": 1, "player_slot": 0, "svp_slot": 0, "players": [{"slot": 0, "team": 0, "score": 3.0}]})
	check(not outc["svp"], "a low score does not count as best loser")
	outc = Ranked.outcome_from_result({"winner": 0, "player_slot": 0, "mvp_slot": 0, "players": [{"slot": 0, "team": 0, "score": 8.0}]})
	check(outc["win"] and outc["mvp"], "outcome_from_result detects winning MVP")


# ----------------------------------------------------------------------------- profile integration

func _ranked_result(win: bool, mvp_slot: int = -1) -> Dictionary:
	var lobby = MatchBuilder.make_lobby("ranked", 3, "测试者")
	var rng = RandomNumberGenerator.new()
	rng.seed = 3
	var taken = [[], []]
	for p in lobby["players"]:
		var h = MatchBuilder.pick_bot_hero(rng, taken[int(p["team"])])
		p["hero"] = h
		taken[int(p["team"])].append(h)
	var config = MatchBuilder.finalize(lobby)
	var res = MatchBuilder.normalize_result(MatchBuilder.fake_result(config, 0 if win else 1, 5), config)
	res["mvp_slot"] = mvp_slot
	res["svp_slot"] = -1
	return res


func _test_profile() -> void:
	print("profile integration")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	var p = ProfileStore.new(TMP, false)
	check(p.data.has("ranked") and int(p.ranked_state()["tier"]) == 0, "fresh profile has a ranked block")
	check(int(p.ranked_state()["season"]) == int(Ranked.season_at()["id"]), "fresh profile starts in the current season")
	# legacy save without the key
	var f = FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "name": "旧档", "xp": 10, "gold": 77}))
	f.close()
	var old = ProfileStore.new(TMP)
	check(old.account_name() == "旧档" and old.gold() == 77, "old save still loads")
	check(old.data.has("ranked") and int(old.ranked_state()["shields"]) == int(Ranked.cfg()["shields"]["start"]), "old save gets ranked defaults")
	# a ranked result
	var res = _ranked_result(true)
	res["mode"] = "ranked"
	res["ranked"] = {"tier": 0, "div": 0, "stars": 0}
	var plain = res.duplicate(true)
	plain["mode"] = "5v5"
	plain.erase("ranked")
	var base = old.compute_rewards(plain)
	var rk = old.compute_rewards(res)
	check(int(rk["gold"]) == int(base["gold"]), "tier 0 ranked pays the normal reward")
	res["ranked"]["tier"] = 6
	var rk6 = old.compute_rewards(res)
	check(int(rk6["gold"]) > int(base["gold"]) and int(rk6["xp"]) > int(base["xp"]), "reward multiplier scales with the player's tier")
	var gold0 = old.gold()
	res["ranked"]["tier"] = 0
	var rw = old.add_rewards(res)
	check(rw.has("ranked") and bool(rw["ranked"]["win"]), "add_rewards returns the rank change")
	var after = old.ranked_state()
	check(int(after["stars"]) > 0 or int(after["div"]) > 0, "win moved the rank forward")
	check(int(after["games"]) == 1 and int(after["wins"]) == 1, "ranked games are counted")
	var h0 = old.history()[0]
	check(h0.has("rank") and bool(h0["rank"]["win"]) and str(h0["mode"]) == "ranked", "match history records the rank change")
	# loss at the bottom is protected, still recorded
	var lres = _ranked_result(false)
	lres["mode"] = "ranked"
	lres["ranked"] = {"tier": 0, "div": 0, "stars": 0}
	var lrw = old.add_rewards(lres)
	check(lrw["ranked"]["protected"] == "low_tier", "bottom-tier loss is protected")
	check(int(old.ranked_state()["loss_streak"]) == 1, "loss streak is stored")
	# non-ranked matches do not touch rank
	var games = int(old.ranked_state()["games"])
	old.add_rewards(plain)
	check(int(old.ranked_state()["games"]) == games, "normal matches leave the rank alone")
	# first reach pays gold + essence + xp
	var st = old.ranked_state()
	st["tier"] = 0
	st["div"] = 3
	st["stars"] = Ranked.stars_cap(0)
	old.data["ranked"] = st
	var g1 = old.gold()
	var e1 = old.essence()
	var wres = _ranked_result(true)
	wres["mode"] = "ranked"
	wres["ranked"] = {"tier": 0}
	var wrw = old.add_rewards(wres)
	check(bool(wrw["ranked"]["tier_up"]) and old.gold() >= g1 + int(wrw["gold"]) + int(Ranked.cfg()["first_reach"][1]["gold"]), "first-reach gold is credited")
	check(old.essence() >= e1 + int(Ranked.cfg()["first_reach"][1]["essence"]), "first-reach essence is credited")
	# persistence
	old.save()
	var again = ProfileStore.new(TMP)
	check(int(again.ranked_state()["tier"]) == 1 and int(again.ranked_state()["games"]) == int(old.ranked_state()["games"]), "ranked state persists")
	# season rollover through the profile
	again.data["ranked"]["season"] = int(Ranked.season_at()["id"]) - 1
	again.data["ranked"]["best_tier"] = 5
	var gold_before = again.gold()
	var summary = again.ranked_sync_season()
	check(not summary.is_empty() and again.gold() == gold_before + int(Ranked.season_reward(5)["gold"]), "season rollover pays the season reward")
	check(not again.ranked_pending_season().is_empty(), "season summary waits for the menu to show it")
	again.ranked_clear_pending_season()
	check(again.ranked_pending_season().is_empty(), "season summary can be dismissed")
	check(again.ranked_sync_season().is_empty(), "no double reset in the same season")
	# shield toggle
	again.data["ranked"]["shields"] = 2
	again.ranked_set_shield(true)
	check(bool(again.ranked_state()["shield_armed"]), "profile can arm a shield")
	again.ranked_set_shield(false)
	check(not bool(again.ranked_state()["shield_armed"]), "profile can disarm a shield")


# ----------------------------------------------------------------------------- screenshots (visual evidence)

func _shots() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + shots_dir))
	# placeholder: filled in by the screen milestones
	await process_frame
