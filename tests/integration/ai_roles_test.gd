extends SceneTree
## Headless AI role / lane simulation (docs/ai-roles.md). Runs a 5v5 of AI heroes accelerated and checks:
##  * lane assignment: class based, one hero per lane per team, bot draft prefers the open lane
##  * every AI hero spends >= 60% of its time in its assigned lane / zone (jungle: jungle, support: with its anchor)
##  * the support performs its opener (jungle_help or protect_adc; both are tested, logged)
##  * the jungler is at the beast / boss pit around their spawn (first beast 150 s, first boss 420 s)
##  * nobody is stuck, no SCRIPT ERROR
## Run: godot --headless --path . --script res://tests/integration/ai_roles_test.gd [-- --seconds=480 --level=normal --opener=jungle_help --report]
## `--report` prints per-hero tables; `--full` simulates a whole match (until the nexus falls) and prints averages.

const AiRoles = preload("res://src/ai/ai_roles.gd")
const TeamBrain = preload("res://src/ai/team_brain.gd")

const LINEUP_0 := ["aldric", "lila", "harold", "gideon", "viola"]
const LINEUP_1 := ["bram", "mara", "jasper", "hollis", "mirel"]
const ZONE_MIN := 0.60
const SAMPLE := 0.5

var arena = null
var limit := 480.0
var level := "normal"
var opener := ""
var report := false
var full := false
var started := false
var finished := false
var failures := 0
var t_next := 0.0
var errors := 0
var logger = null
var samples: Dictionary = {}     # slot -> {n, zone, base, role, opener_n, opener_zone}
var pit_hits: Dictionary = {}    # "team:kind" -> best (min) distance of the jungler within the spawn window
var spawn_t: Dictionary = {}     # kind -> spawn elapsed
var stuck_windows: Dictionary = {}
var win_pos: Dictionary = {}
var win_t: Dictionary = {}
var win_ok: Dictionary = {}
var roles_seen: Dictionary = {}
var events: Dictionary = {}
var winner := -1
var map_id := "classic"
var trace_slot := -1
var trace_next := 0.0
var trace_until := 130.0


class ErrLogger extends Logger:
	var count := 0
	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify, error_type, _backtraces):
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			count += 1


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		failures += 1


func _initialize() -> void:
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])
		elif a.begins_with("--level="):
			level = a.split("=")[1]
		elif a.begins_with("--map="):
			map_id = a.split("=")[1]
		elif a.begins_with("--opener="):
			opener = a.split("=")[1]
		elif a.begins_with("--trace="):
			trace_slot = int(a.split("=")[1])
		elif a.begins_with("--trace_until="):
			trace_until = float(a.split("=")[1])
		elif a == "--report":
			report = true
		elif a == "--full":
			full = true
			limit = 3000.0
	logger = ErrLogger.new()
	OS.add_logger(logger)
	_static_checks()


func _static_checks() -> void:
	print("static lane assignment")
	var heroes = GameData.heroes()
	var by_id = {}
	for h in heroes:
		by_id[h["id"]] = h
	for line in [LINEUP_0, LINEUP_1, ["selena", "ezra", "bram", "aldric", "tamsin"], ["sevrin", "morwen", "orrin", "gideon", "hollis"]]:
		var datas = []
		for id in line:
			datas.append(by_id[id])
		var roles = AiRoles.assign(datas)
		var seen = {}
		for r in roles:
			seen[r] = true
		check(seen.size() == 5, "5 distinct lanes for %s -> %s" % [str(line), str(roles)])
	var natural = AiRoles.assign([by_id["aldric"], by_id["lila"], by_id["harold"], by_id["gideon"], by_id["viola"]])
	check(natural == ["top", "mid", "bot", "jungle", "support"], "natural lineup keeps classes: " + str(natural))
	# draft: with top/mid/jungle/support taken the open lane is bot and shooters are strongly preferred
	var team = [by_id["aldric"], by_id["lila"], by_id["gideon"], by_id["viola"]]
	check(AiRoles.open_roles(team) == ["bot"], "open lane is bot: " + str(AiRoles.open_roles(team)))
	check(AiRoles.draft_weight(by_id["harold"], team) > 5.0 * AiRoles.draft_weight(by_id["bram"], team), "draft weight favours marksman for open bot lane")
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	var hits = 0
	for i in range(60):
		var taken = ["aldric", "lila", "gideon", "viola"]
		var pick = MatchBuilder.pick_bot_hero(rng, taken)
		var d = by_id[pick]
		if AiRoles.score(d, "bot") >= 0.9:
			hits += 1
	check(hits >= 30, "MatchBuilder.pick_bot_hero fills the open bot lane with a bot-class hero (%d/60)" % hits)


func _config() -> Dictionary:
	var arena_tmp = Arena.new()
	arena_tmp.heroes_data = GameData.heroes()
	var cfg = arena_tmp._default_config(LINEUP_0[0])
	arena_tmp.free()
	var levels = ["normal", "good", "normal", "good", "normal"]
	for pl in cfg["players"]:
		var i = int(pl["slot"]) % 5
		pl["hero"] = LINEUP_0[i] if int(pl["team"]) == 0 else LINEUP_1[i]
		pl["ai_level"] = level if level != "mixed" else levels[i]
		pl["is_player"] = false
		pl["name"] = "bot%d" % int(pl["slot"])
	cfg["player_slot"] = 0
	cfg["map"] = map_id
	return cfg


func _process(delta: float) -> bool:
	if finished:
		return false
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		arena.game_event.connect(func(type, data):
			events[type] = events.get(type, 0) + 1
			if type == "dragon_spawned":
				spawn_t["beast"] = arena.elapsed
			elif type == "boss_spawned":
				spawn_t["boss"] = arena.elapsed)
		arena.match_ended.connect(func(r):
			winner = int(r["winner"])
			_finish(r))
		arena.heroes_data = GameData.heroes()
		if opener != "":
			arena.set_meta("ai_force_opener", opener)
		var cfg = _config()
		arena.start(cfg)
		return false
	if trace_slot >= 0 and arena.elapsed >= trace_next and arena.elapsed < trace_until:
		trace_next = arena.elapsed + 4.0
		var h = arena.hero_by_slot[trace_slot]
		var tb = _tb(h.team)
		var adc = tb.ally_role("bot")
		var jg = tb.ally_role("jungle")
		print("  trace t=%d dead=%s mode=%s why=%s hp=%d%% pos=(%d,%d) to_adc=%s adc_mode=%s to_jg=%s jg_mode=%s/%s" % [arena.elapsed, h.dead, h.brain.get("mode", ""), h.brain.get("why", ""), 100.0 * h.hp / h.max_hp, h.global_position.x, h.global_position.z,
			str(int(h.distance_to(adc))) if adc != null else "-", adc.brain.get("mode", "") if adc != null else "-",
			str(int(h.distance_to(jg))) if jg != null else "-", jg.brain.get("mode", "") if jg != null else "-", jg.brain.get("why", "") if jg != null else "-"])
	if arena.elapsed >= t_next:
		t_next = arena.elapsed + SAMPLE
		_sample()
	if arena.elapsed >= limit and not finished:
		_finish(null)
	return false


func _tb(team: int):
	return TeamBrain.of(arena, team)


func _sample() -> void:
	var el = arena.elapsed
	for h in arena.heroes:
		var role = AiRoles.role_of(h)
		roles_seen[h.slot] = role
		var s = samples.get(h.slot, {"n": 0, "zone": 0, "base": 0, "role": role, "on_n": 0, "on_zone": 0, "lane_n": 0})
		samples[h.slot] = s
		if h.dead:
			continue
		var base = arena.fountain_point(h.team)
		if h.global_position.distance_to(base) < 22.0 or h.recall_left > 0.0:
			s["base"] += 1
			_window(h, true)
			continue
		s["n"] += 1
		var tb = _tb(h.team)
		var inz = _in_zone(h, role, tb)
		if inz:
			s["zone"] += 1
		else:
			var wk = "%s/%s" % [h.brain.get("mode", ""), h.brain.get("why", "")]
			if not s.has("off"):
				s["off"] = {}
			s["off"][wk] = int(s["off"].get(wk, 0)) + 1
		if arena.geo.dist_to_lanes(h.global_position) < 6.0:
			s["lane_n"] += 1
		if role == "support":
			var op = tb.opener_of(h)
			if el < 90.0:
				s["on_n"] += 1
				var anchor = tb.ally_role("jungle" if op == "jungle_help" else "bot")
				if anchor != null and anchor != h and h.distance_to(anchor) <= 11.0:
					s["on_zone"] += 1
		_window(h, false)
	# jungler at the pit around the spawn
	for kind in ["beast", "boss"]:
		var slot = null
		for sl in arena.slots:
			if sl["kind"] == kind:
				slot = sl
		if slot == null:
			continue
		var eta = float(slot["timer"]) if slot["unit"] == null else 0.0
		var since = el - float(spawn_t.get(kind, 1e9))
		var in_window = (slot["unit"] == null and eta <= 45.0) or (slot["unit"] != null and since <= 45.0)
		if not in_window:
			continue
		for team in [0, 1]:
			var jg = _tb(team).ally_role("jungle")
			if jg == null:
				continue
			var key = "%d:%s" % [team, kind]
			var d = jg.global_position.distance_to(slot["pos"])
			pit_hits[key] = minf(float(pit_hits.get(key, 1e9)), d)


## True when the team backed off from the pit because the enemy was there in force (a legitimate reason to stay away).
func _aborted_near(team: int, kind: String) -> bool:
	var t0 = float(spawn_t.get(kind, 1e9))
	for e in _tb(team).history:
		if e["kind"] == "call_end" and e.get("obj", "") == kind and e.get("why", "") == "outnumbered" and absf(float(e["t"]) - t0) <= 60.0:
			return true
	return false


func _in_zone(h, role: String, tb) -> bool:
	match role:
		"jungle":
			return arena.geo.dist_to_lanes(h.global_position) > 5.0 or _near_camp(h)
		"support":
			if arena.geo.dist_to_lane(h.lane, h.global_position) <= 10.0:
				return true
			for a in arena.heroes:
				if a.team == h.team and a != h and not a.dead and a.distance_to(h) <= 12.0:
					return true
			return false
		_:
			return arena.geo.dist_to_lane(h.lane, h.global_position) <= 10.0


func _near_camp(h) -> bool:
	for s in arena.slots:
		if s["kind"] == "camp" and h.global_position.distance_to(s["pos"]) < 8.0:
			return true
	return false


## Stuck detection: alive and out of base for a whole 30 s window, moved < 1.5, nothing hostile within 8.
func _window(h, at_base: bool) -> void:
	var el = arena.elapsed
	if not win_t.has(h.slot):
		win_t[h.slot] = el
		win_pos[h.slot] = h.global_position
		win_ok[h.slot] = true
	if h.dead or at_base:
		win_ok[h.slot] = false
	for e in arena.units:
		if not e.dead and e.team != h.team and e != h and (e.kind in ["hero", "minion", "ranged_minion", "cannon", "super_minion", "camp", "beast", "boss", "tower", "seal"]) \
				and e.global_position.distance_to(h.global_position) < 9.0:
			win_ok[h.slot] = false
			break
	if h.stun_left > 0.0 or h.recall_left > 0.0 or str(h.brain.get("why", "")) in ["camp_wait", "call_stage"]:
		win_ok[h.slot] = false   # waiting for a camp respawn / staging before a beast or boss spawn is legitimate
	if el - float(win_t[h.slot]) >= 30.0:
		if bool(win_ok[h.slot]) and h.global_position.distance_to(win_pos[h.slot]) < 1.5:
			stuck_windows[h.slot] = int(stuck_windows.get(h.slot, 0)) + 1
			print("  stuck: slot ", h.slot, " ", h.hero_data["id"], " mode=", h.brain.get("mode", ""), " why=", h.brain.get("why", ""), " at ", h.global_position)
		win_t[h.slot] = el
		win_pos[h.slot] = h.global_position
		win_ok[h.slot] = true


func _finish(result) -> void:
	if finished:
		return
	finished = true
	var el = arena.elapsed
	print("== AI roles simulation: level=%s opener=%s simulated=%ds winner=%d" % [level, opener if opener != "" else "auto", int(el), winner])
	print("events: ", events)
	# roles
	for team in [0, 1]:
		var roles = []
		for h in arena.heroes:
			if h.team == team:
				roles.append(AiRoles.role_of(h))
		var uniq = {}
		for r in roles:
			uniq[r] = true
		check(uniq.size() == 5, "team %d has one hero per lane: %s" % [team, str(roles)])
	# lane share
	var total_share = 0.0
	var n_share = 0
	for h in arena.heroes:
		var s = samples[h.slot]
		var share = float(s["zone"]) / maxf(float(s["n"]), 1.0)
		total_share += share
		n_share += 1
		print("  slot %d %-9s %-8s %-6s lvl %2d zone %3d%% (n=%d, base %d, in-lane %d%%) K/D/A %d/%d/%d cs %d mons %d" % [h.slot, h.hero_data["id"], AiRoles.role_of(h), h.ai_level,
			h.level, int(share * 100.0), s["n"], s["base"], int(100.0 * float(s["lane_n"]) / maxf(float(s["n"]), 1.0)), h.stats["kills"], h.stats["deaths"], h.stats["assists"], h.stats["minions"], h.stats["monsters"]])
		if report and s.has("off"):
			print("      off-zone: ", s["off"])
		check(share >= ZONE_MIN, "slot %d %s (%s) zone share %.0f%% >= 60%%" % [h.slot, h.hero_data["id"], AiRoles.role_of(h), share * 100.0])
	# support opener
	for team in [0, 1]:
		var tb = _tb(team)
		for h in arena.heroes:
			if h.team != team or AiRoles.role_of(h) != "support":
				continue
			var s2 = samples[h.slot]
			var f = float(s2["on_zone"]) / maxf(float(s2["on_n"]), 1.0)
			print("  support slot %d opener=%s on-target %.0f%% of the first 90 s (n=%d)" % [h.slot, tb.opener_of(h), f * 100.0, s2["on_n"]])
			check(f >= 0.5, "support slot %d performs opener %s (%.0f%%)" % [h.slot, tb.opener_of(h), f * 100.0])
	# jungle at objectives
	for key in pit_hits.keys():
		var team_k = int(str(key).split(":")[0])
		var kind_k = str(key).split(":")[1]
		var excused = _aborted_near(team_k, kind_k)
		check(float(pit_hits[key]) <= 14.0 or excused, "jungler %s within 14 of the pit around spawn (closest %.1f%s)" % [key, float(pit_hits[key]), ", call aborted: enemy outnumbered us there" if excused else ""])
	for kind in ["beast", "boss"]:
		if not spawn_t.has(kind):
			continue
		var reached = 0
		for team in [0, 1]:
			if pit_hits.has("%d:%s" % [team, kind]) and float(pit_hits["%d:%s" % [team, kind]]) <= 14.0:
				reached += 1
		check(reached >= 1, "at least one jungler reached the %s pit in its spawn window (%d/2)" % [kind, reached])
	# calls / ganks / stuck
	for team in [0, 1]:
		var tb2 = _tb(team)
		print("  team %d director stats: %s" % [team, str(tb2.stats)])
		if report:
			for e in tb2.history:
				print("    ", e)
		check(int(tb2.stats["calls"]) >= 1, "team %d called at least one objective" % team)
		check(int(tb2.stats["gank_starts"]) >= 1 or el < 200.0, "team %d jungler ganked" % team)
	var stuck_total = 0
	for k in stuck_windows.keys():
		stuck_total += int(stuck_windows[k])
	check(stuck_total == 0, "nobody stuck (%d stuck windows)" % stuck_total)
	check(logger.count == 0, "no SCRIPT ERROR (%d)" % logger.count)
	print("avg zone share %.0f%%" % (100.0 * total_share / maxf(float(n_share), 1.0)))
	if full:
		_full_report()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)


func _full_report() -> void:
	var lv = [0.0, 0.0]
	var cnt = [0, 0]
	for h in arena.heroes:
		lv[h.team] += h.level
		cnt[h.team] += 1
	print("FULL MATCH: duration %ds winner team %d" % [int(arena.elapsed), winner])
	print("  average level: team0 %.1f team1 %.1f" % [lv[0] / cnt[0], lv[1] / cnt[1]])
	print("  kills %s towers destroyed(by team) %s beasts %s bosses %s" % [str(arena.team_kills), str(arena.team_towers), str(arena.team_dragons), str(arena.team_bosses)])
	var by_role = {}
	for h in arena.heroes:
		var s = samples[h.slot]
		var r = AiRoles.role_of(h)
		var e = by_role.get(r, {"n": 0, "zone": 0, "lane": 0, "cnt": 0})
		e["n"] += s["n"]
		e["zone"] += s["zone"]
		e["lane"] += s["lane_n"]
		e["cnt"] += 1
		by_role[r] = e
	for r in by_role.keys():
		var e2 = by_role[r]
		print("  role %-8s zone %3d%%  on-lane %3d%%" % [r, int(100.0 * e2["zone"] / maxf(float(e2["n"]), 1.0)), int(100.0 * e2["lane"] / maxf(float(e2["n"]), 1.0))])
