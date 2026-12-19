extends SceneTree
## Champion select flow (匹配 / 排位): 匹配 hides the enemy's picks and spells until the loading screen; seats are shuffled every
## game; ranked shows the first-pick side, seats follow the pick order (1-2-2-2-2-1 snake after the ban phase); the loading
## screen shows both teams' summoner spells in seat order. Headless. Exit code 1 on FAIL.
## Run:  timeout 300 $G --headless --path . --script res://tests/integration/pick_flow_test.gd

var failures: int = 0
var checks: int = 0
const PROF := "user://pick_flow_test_profile.json"


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	await _test_match_draft()
	await _test_seats_vary()
	_test_ranked_plan()
	await _test_ranked_screen()
	await _test_loading()
	_test_room_roster()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	print("pick_flow_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _profile() -> ProfileStore:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	return ProfileStore.new(PROF, false)


func _host() -> Control:
	var host = MetaFlowShotHost.new()
	root.add_child(host)
	return host


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


## Runs a 匹配 draft to the end by stepping its clock (bots lock by time, the human auto-locks at the timer).
func _test_match_draft() -> void:
	print("匹配: enemy picks hidden")
	var host = _host()
	var s = MetaDraftScreen.new()
	s.profile = _profile()
	s.lobby = MatchBuilder.make_lobby("5v5", 4321, "测试者")
	var done = [false, {}]
	s.finished.connect(func(cfg: Dictionary):
		done[0] = true
		done[1] = cfg)
	host.add_child(s)
	await _frames(2)
	var enemy_cards = []
	var ally_cards = []
	for c in s._slot_cards:
		(enemy_cards if int(c.player["team"]) == 1 else ally_cards).append(c)
	var conceal_ok = true
	for c in enemy_cards:
		if not c.conceal or c.show_spells:
			conceal_ok = false
	for c in ally_cards:
		if c.conceal or not c.show_spells:
			conceal_ok = false
	check(conceal_ok, "enemy cards are concealed and hide spells; ally cards show both")
	var leaked = false
	var guard = 0
	var spell_phase_seen = false
	var late_change = false
	var phase_started_at = -1
	var phase_len_ok = true
	while not done[0] and guard < 400:
		s._process(0.25)
		if s._spell_phase and not spell_phase_seen:
			spell_phase_seen = true
			phase_started_at = guard
			var all_locked_now = true
			for c in s._slot_cards:
				if c.state != "locked":
					all_locked_now = false
			check(all_locked_now and s._player_locked, "spell phase starts only once all 10 players (both teams) have locked")
			check(absf(s._spell_left - 15.0) < 0.01 and s._ring.text == "15", "spell phase lasts 15 seconds (ring %s)" % s._ring.text)
			var free_btn = ""
			for id in s._spell_buttons.keys():
				if not s._spells.has(id) and not (s._spell_buttons[id] as Button).disabled:
					free_btn = id
			check(free_btn != "", "spell buttons stay enabled after the hero is locked")
			if free_btn != "":
				s._on_spell(free_btn)
				late_change = s._spells.has(free_btn) and (s._player_dict(s._player_slot)["spells"] as Array).has(free_btn)
		if done[0] and phase_started_at >= 0:
			var secs = (guard - phase_started_at + 1) * 0.25
			phase_len_ok = secs >= 14.9 and secs <= 15.6
		for c in enemy_cards:
			if c.hero_id != "" or (c._status.text != "选择中…" and c._status.text != "已锁定" and c._status.text != "等待中"):
				leaked = true
		if guard % 8 == 0:
			await process_frame
		guard += 1
	check(done[0], "匹配 draft finishes (%d steps)" % guard)
	check(spell_phase_seen, "匹配 has the 15-second spell phase before loading")
	check(late_change, "a summoner spell changed after locking is kept")
	check(phase_len_ok, "loading starts when the 15 seconds are over")
	check(not leaked, "no enemy hero name or portrait shown during champion select")
	var all_locked = true
	for c in enemy_cards:
		if c.state != "locked" or c._status.text != "已锁定":
			all_locked = false
	check(all_locked, "enemy cards say 已锁定 once the bots lock in")
	var ally_named = true
	for c in ally_cards:
		if c.hero_id == "":
			ally_named = false
	check(ally_named, "teammates' heroes are visible")
	if done[0]:
		var cfg: Dictionary = done[1]
		check(MatchBuilder.validate(cfg).is_empty(), "MatchConfig valid")
		var me_sp = []
		for p in cfg["players"]:
			if bool(p["is_player"]):
				me_sp = p["spells"]
		check(me_sp == s._spells, "the late spell change reaches the MatchConfig")
		check(cfg.has("seat_order") and (cfg["seat_order"] as Array).size() == 2, "config carries the seat order")
		var enemy_heroes = true
		for p in cfg["players"]:
			if str(p["hero"]) == "":
				enemy_heroes = false
		check(enemy_heroes, "every player (enemy included) has a hero in the config")
	host.queue_free()
	await _frames(2)


func _test_seats_vary() -> void:
	print("seats: random every game")
	var seats = {}
	for sd in range(24):
		var host = _host()
		var s = MetaDraftScreen.new()
		s.profile = _profile()
		s.lobby = MatchBuilder.make_lobby("5v5", 1000 + sd * 17, "测试者")
		host.add_child(s)
		await process_frame
		var idx = 0
		for p in s._seats[0]:
			if bool(p["is_player"]):
				seats[idx] = true
			idx += 1
		host.queue_free()
		await process_frame
	check(seats.size() >= 4, "the player's seat changes between games (%d of 5 seats seen)" % seats.size())


func _test_ranked_plan() -> void:
	print("排位: ban phase + 1-2-2-2-2-1")
	var players = MatchBuilder.make_lobby("ranked", 3, "测试者")["players"]
	var ok = true
	var seats = {}
	for t in range(Ranked.tier_count()):
		for sd in range(6):
			var plan = Ranked.draft_plan(t, 50 + sd * 13 + t, players)
			var first = int(plan["first_team"])
			var bans_done = false
			var pick_teams = []
			var n_bans = 0
			for turn in plan["turns"]:
				if turn["kind"] == "ban":
					if bans_done:
						ok = false       # all bans come before any pick
					n_bans += 1
				else:
					bans_done = true
					pick_teams.append(int(turn["team"]))
					if bool(turn["player"]):
						seats[pick_teams.size()] = true
			var f = first
			var o = 1 - first
			if pick_teams != [f, o, o, f, f, o, o, f, f, o]:
				ok = false
			if n_bans != 2 * Ranked.ban_count(t) or Ranked.ban_count(t) < 3:
				ok = false
	check(ok, "every tier: bans first (>= 3 per team), then first 1 → other 2 → first 2 → other 2 → first 2 → other 1")
	check(seats.size() >= 4, "the player's pick turn moves between games (%d different turns)" % seats.size())


func _test_ranked_screen() -> void:
	print("排位 screen: first-pick side, seats in pick order, enemy spells hidden")
	for sd in [11, 12, 13, 14]:
		var host = _host()
		var s = MetaRankedDraftScreen.new()
		s.profile = _profile()
		var lobby = MatchBuilder.make_lobby("ranked", sd, "测试者")
		lobby["ranked"] = {"tier": 4, "div": 1, "stars": 0, "points": 0}
		s.lobby = lobby
		host.add_child(s)
		await _frames(2)
		var plan_first = s._first_team
		check(s._first_label != null and s._first_label.text == ("我方先选" if plan_first == 0 else "敌方先选"), "seed %d: top bar says %s" % [sd, s._first_label.text if s._first_label != null else "?"])
		var ordered = true
		for team in range(2):
			var last = 0
			for p in s._seats[team]:
				var no = int(s._pick_order.get(int(p["slot"]), 0))
				if no <= last:
					ordered = false
				last = no
		check(ordered, "seed %d: each team column is in pick order" % sd)
		var enemy_ok = true
		for c in s._slot_cards:
			if int(c.player["team"]) == 1 and (c.conceal or c.show_spells):
				enemy_ok = false
		check(enemy_ok, "seed %d: ranked shows enemy picks but not their spells" % sd)
		s._player_locked = true
		check(s._spells_frozen(), "seed %d: ranked keeps spells locked with the hero" % sd)
		s._player_locked = false
		host.queue_free()
		await _frames(2)


func _test_loading() -> void:
	print("loading screen: both teams' spells, seat order")
	var lobby = MatchBuilder.make_lobby("5v5", 99, "测试者")
	var ids = MetaData.hero_ids()
	for i in range(10):
		lobby["players"][i]["hero"] = ids[i]
	lobby["seat_order"] = [[3, 0, 4, 1, 2], [9, 5, 8, 6, 7]]
	var cfg = MatchBuilder.finalize(lobby)
	var host = _host()
	var l = MetaLoadingScreen.new()
	l.profile = _profile()
	l.config = cfg
	host.add_child(l)
	await _frames(2)
	var rows = l.find_children("Spells", "", true, false)
	var ok = rows.size() == 10
	for r in rows:
		if r.get_child_count() != 2:
			ok = false
	check(ok, "10 player cards each show two summoner spells (%d rows)" % rows.size())
	var order = []
	for team in range(2):
		for p in l._team_in_seat_order(team):
			order.append(int(p["slot"]))
	check(order == [3, 0, 4, 1, 2, 9, 5, 8, 6, 7], "cards follow the champion-select seat order")
	host.queue_free()
	await _frames(2)


## 联机房间: the roster a client receives hides the other team's picks.
func _test_room_roster() -> void:
	print("联机房间: enemy picks hidden in the roster")
	var ns = NetSession.new()
	ns.roster = []
	for slot in range(10):
		ns.roster.append({"slot": slot, "team": slot / 5, "kind": "human" if slot in [0, 1, 6] else "bot", "peer": slot + 1, "name": "p%d" % slot,
			"hero": ["harold", "bram", "", "", "", "", "mara", "", "", ""][slot], "ready": false, "ping": -1})
	var r1 = ns.roster_for(1)
	check(str(r1[0]["hero"]) == "harold" and str(r1[6]["hero"]) == "?", "team 0 player sees teammate's hero, enemy's pick as ?")
	var r6 = ns.roster_for(6)
	check(str(r6[0]["hero"]) == "?" and str(r6[1]["hero"]) == "?" and str(r6[6]["hero"]) == "mara" and str(r6[7]["hero"]) == "", "team 1 player: enemy picks ?, unpicked stay empty, own pick visible")
	check(str(ns.roster[0]["hero"]) == "harold", "host keeps the full roster")
	ns.free()


## Control root with the meta theme (stands in for MetaFlow's root when a screen is shown on its own).
class MetaFlowShotHost extends Control:
	func _init() -> void:
		theme = MetaUI.theme()
		MetaUI.fill(self)
