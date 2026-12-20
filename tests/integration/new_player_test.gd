extends SceneTree
## 新手保护 and queue changes from the 检讨会 (P24, P26 定案, 高段禁用 4): first 3 matches of an account get 菜鸟 / 普通
## opponents in 匹配 and 练习 (hand-set practice levels kept, teammates and 排位 untouched); 排位 opens at Lv.5; heroes
## show 1-3 difficulty stars; the solo queue waits 2-4 s with a matching 「预计」 text and goes straight to hero select
## (no 「接受」 popup); the top two ranked tiers ban 4 per team. Headless. Prints `N checks, M failures`.
## Run:  $G --headless --path . --script res://tests/integration/new_player_test.gd

var failures: int = 0
var checks: int = 0
const PROF := "user://new_player_test_profile.json"


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_protection()
	_test_difficulty()
	_test_queue_config()
	_test_bans()
	await _test_solo_queue_flow()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	print("new_player_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _enemy_levels(lobby: Dictionary) -> Array:
	var out = []
	for p in lobby["players"]:
		if int(p["team"]) == 1:
			out.append(str(p["ai_level"]))
	return out


func _test_protection() -> void:
	print("新手保护: opponents of the first 3 matches")
	var pool = NewPlayer.enemy_levels()
	check(pool == ["noob", "normal"], "protected opponent levels are 菜鸟 / 普通 (%s)" % str(pool))
	check(NewPlayer.protected(0) and NewPlayer.protected(2) and not NewPlayer.protected(3), "matches 1-3 are protected, the 4th is not")
	var all_ok = true
	var seen = {}
	var allies_free = false
	for sd in range(60):
		var ov = NewPlayer.protect_overrides({}, "5v5", 0, 1000 + sd)
		var lobby = MatchBuilder.make_lobby("5v5", 1000 + sd, "新人", ov)
		for lv in _enemy_levels(lobby):
			seen[lv] = true
			if not pool.has(lv):
				all_ok = false
		for p in lobby["players"]:
			if int(p["team"]) == 0 and not bool(p["is_player"]) and not pool.has(str(p["ai_level"])):
				allies_free = true
	check(all_ok, "60 protected 匹配 lobbies: every opponent is 菜鸟 or 普通")
	check(seen.has("noob") and seen.has("normal"), "both levels appear (%s)" % str(seen.keys()))
	check(allies_free, "teammates keep the normal level spread")
	var later = NewPlayer.protect_overrides({}, "5v5", 3, 7)
	check(not later.has("levels"), "4th match: no override")
	var rk = NewPlayer.protect_overrides({}, "ranked", 0, 7)
	check(not rk.has("levels"), "排位 is not touched (it has its own tier levels)")
	var pr = NewPlayer.protect_overrides({"levels": {5: "pro", 9: "noob"}}, "practice", 1, 9)
	check(str(pr["levels"][5]) == "pro" and str(pr["levels"][9]) == "noob", "practice: levels the player set by hand are kept")
	check(pool.has(str(pr["levels"][6])) and pool.has(str(pr["levels"][8])), "practice: the 随机 opponents are protected")
	# ranked level gate
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	var p = ProfileStore.new(PROF, false)
	var g = p.ranked_gate()
	check(not bool(g["ok"]) and str(g["kind"]) == "level" and str(g["message"]) == "排位赛 Lv.5 开放", "new account: 排位赛 Lv.5 开放 (%s)" % str(g["message"]))
	var xp = 0
	for l in range(1, 5):
		xp += p.xp_to_next(l)
	p.data["xp"] = xp
	check(p.level() == 5 and bool(p.ranked_gate()["ok"]), "Lv.5 account with the free rotation can play 排位")


func _test_difficulty() -> void:
	print("难度星级")
	var ones = []
	var bad = []
	for h in MetaData.heroes():
		var d = int(h.get("difficulty", 0))
		if d < 1 or d > 3:
			bad.append(str(h["id"]))
		if d == 1:
			ones.append(str(h["id"]))
	check(bad.is_empty(), "every hero has difficulty 1-3 %s" % str(bad))
	check(ones.size() >= 2 and ones.size() <= 3, "two or three 1-star heroes (%s)" % str(ones))
	check(not ones.has("brannoch") and not ones.has("viola"), "the two weakest heroes are not marked easy")
	check(NewPlayer.difficulty_stars({"difficulty": 1}) == "★☆☆" and NewPlayer.difficulty_stars({"difficulty": 3}) == "★★★", "star text")


func _test_queue_config() -> void:
	print("排队")
	var q = MetaData.config().get("queue", {})
	var lo = float(q.get("min_wait", 0))
	var hi = float(q.get("max_wait", 0))
	check(lo >= 2.0 and hi <= 4.0 and lo <= hi, "queue waits 2-4 s (%s-%s)" % [lo, hi])
	var est = str(q.get("estimated", ""))
	var secs = -1
	var m = RegEx.create_from_string("(\\d+):(\\d+)").search(est)
	if m:
		secs = int(m.get_string(1)) * 60 + int(m.get_string(2))
	check(secs >= int(lo) and secs <= int(ceil(hi)), "「预计等待 %s」 matches the real wait" % est)
	check(not bool(q.get("solo_accept", true)), "solo queue has no 「接受」 popup")


func _test_bans() -> void:
	print("排位禁用")
	var top = Ranked.top_tier()
	check(Ranked.ban_count(top) == 4 and Ranked.ban_count(top - 1) == 4, "top two tiers ban 4 per team")
	check(Ranked.ban_count(top - 2) == 3, "坠星预言者 bans 3 per team")
	var rest = true
	for t in range(top - 2):
		if Ranked.ban_count(t) != 0:
			rest = false
	check(rest, "low and mid tiers have no ban phase")
	check(MetaRankedDraftScreen.BAN_WARN_TEXT.find("禁用") != -1 and MetaRankedDraftScreen.BAN_WARN_SECS > 0.0, "ban countdown hint exists")


## MetaFlow: 匹配 queue alone -> 「已找到对局」 -> hero select, with no MetaMatchFound popup; protected opponents.
func _test_solo_queue_flow() -> void:
	print("单人排队直接进选人")
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	flow.profile = ProfileStore.new(PROF, false)
	flow.start_queue("5v5")
	var popup_seen = false
	var t0 = Time.get_ticks_msec()
	while flow.state != MetaFlow.State.DRAFT and Time.get_ticks_msec() - t0 < 8000:
		if flow._found != null:
			popup_seen = true
		await process_frame
	var secs = (Time.get_ticks_msec() - t0) / 1000.0
	check(flow.state == MetaFlow.State.DRAFT, "reached hero select (%.1f s)" % secs)
	check(not popup_seen and root.find_children("*", "MetaMatchFound", true, false).is_empty(), "no 「接受」 popup")
	check(secs <= 5.5, "queue + found took %.1f s (2-4 s wait + 0.8 s)" % secs)
	var lobby = flow._screen.lobby if flow._screen != null and "lobby" in flow._screen else {}
	var levels = _enemy_levels(lobby) if not lobby.is_empty() else []
	var ok = not levels.is_empty()
	for lv in levels:
		if not NewPlayer.enemy_levels().has(lv):
			ok = false
	check(ok, "first match: opponents are 菜鸟 / 普通 (%s)" % str(levels))
	flow.queue_free()
	await _frames(2)
