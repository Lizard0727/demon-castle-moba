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
var camp_stats: Dictionary = {}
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
var tower_log: Array = []        # [{t, victim_team, lane, tier}] every destroyed tower
var nexus_down := false
var push_mode := false
var sc_idx := -1
var sc_arena = null
var sc_t0 := 0.0
var sc: Dictionary = {}
var scenarios: Array = ["won_fight", "no_suicide", "defend"]
var fight_mode := false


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
		elif a == "--push":
			push_mode = true
		elif a == "--fight":
			push_mode = true
			fight_mode = true
			scenarios = ["assist", "lost_fight", "wipe_convert"]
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
	if push_mode:
		_scenario_step()
		return false
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		arena.game_event.connect(func(type, data):
			events[type] = events.get(type, 0) + 1
			if type == "tower_destroyed":
				tower_log.append({"t": arena.elapsed, "team": int(data["team"]), "lane": int(data["lane"]), "tier": int(data["tier"])})
			elif type == "nexus_destroyed":
				nexus_down = true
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
	# sieging / defending / escorting a push is part of the job, wherever it happens
	var why = str(h.brain.get("why", ""))
	if why.begins_with("siege") or why.begins_with("wipe") or why.begins_with("assist") or why in ["defend", "dive", "tower_retreat", "tower_retreat_hp", "teamfight", "fight_retreat"]:
		return true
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


## Camp kills by role (arena.camp_log): early = before jungle.assist.early_secs. Prints `camps: ...` for the sim table in docs.
func _camp_report() -> void:
	var early_secs = float(arena.balance["jungle"].get("assist", {}).get("early_secs", 120.0))
	var jg_all = 0
	var jg_early = 0       # camps credited to a jungler before early_secs
	var sup_early = 0      # camps a support (or other non-jungler) hit last AND was credited with, before early_secs
	var xfer_early = 0     # helper last-hits transferred to the jungler (jungle.assist)
	var sup_all = 0
	for c in arena.camp_log:
		var early = float(c["t"]) < early_secs
		var cred = arena.hero_by_slot.get(int(c["credited"]), null)
		if cred != null and AiRoles.role_of(cred) == "jungle":
			jg_all += 1
			jg_early += 1 if early else 0
		if str(c["role"]) == "support":
			sup_all += 1
		if early and int(c["killer"]) >= 0 and str(c["role"]) != "jungle":
			if int(c["killer"]) == int(c["credited"]):
				sup_early += 1
			else:
				xfer_early += 1
	print("camps: total=%d jungler=%d (early %d) support_hits=%d early_nonjungler_credited=%d early_transferred=%d" % [arena.camp_log.size(), jg_all, jg_early, sup_all, sup_early, xfer_early])
	camp_stats = {"jg": jg_all, "jg_early": jg_early, "sup_early": sup_early, "xfer_early": xfer_early}
	if limit >= 200.0 and not full:
		check(sup_early <= 1, "non-junglers are credited with <= 1 camp before %ds (%d)" % [int(early_secs), sup_early])
		check(jg_early >= 6, "the jungler clears camps early (%d credited before %ds)" % [jg_early, int(early_secs)])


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
	_camp_report()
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
	# every bot spends its first points on all three basic skills (E used to be learned last)
	for h in arena.heroes:
		if h.level >= 4:
			check(h.skill_level(2) >= 1, "slot %d %s learned E by level %d (Q%d W%d E%d R%d)" % [h.slot, h.hero_data["id"], h.level, h.skill_level(0), h.skill_level(1), h.skill_level(2), h.skill_level(3)])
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
	var mins = int(arena.elapsed / 60.0) + 1
	var row0 = []
	var row1 = []
	for m in range(mins):
		var c0 = 0
		var c1 = 0
		for e in tower_log:
			if int(float(e["t"]) / 60.0) == m:
				if int(e["team"]) == 1:
					c0 += 1   # team 0 destroyed a team-1 tower
				else:
					c1 += 1
		row0.append(c0)
		row1.append(c1)
	print("  tower kills per minute (min 1..%d): team0 %s  team1 %s" % [mins, str(row0), str(row1)])
	print("  game length %.1f min, decided by nexus: %s" % [arena.elapsed / 60.0, str(nexus_down)])
	for k in [0, 1]:
		print("  team %d push stats: %s" % [k, str(_tb(k).stats)])
		var tbk = _tb(k)
		var kills = 0
		var assists = 0
		var deaths = []
		for h in arena.heroes:
			if h.team == k:
				kills += int(h.stats["kills"])
				assists += int(h.stats["assists"])
				deaths.append(int(h.stats["deaths"]))
		print("  team %d teamfights %d (won %d lost %d), helps %d, retreats %d, group fights %d (won %d), conversions %d | deaths per hero %s, assists per kill %.2f" % [k,
			tbk.stats["fights"], tbk.stats["fights_won"], tbk.stats["fights_lost"], tbk.stats["helps"], tbk.stats["retreats"], tbk.stats["wipes"], tbk.stats["wipe_wins"],
			tbk.stats["conversions"], str(deaths), float(assists) / maxf(float(kills), 1.0)])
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


# ------------------------------------------------------------------ push scenarios (--push)
## Short staged situations on a fresh arena (bots only, level "pro", wave timer frozen so only the staged minions exist):
##  won_fight  - 4 of 5 enemy heroes dead, the own wave stands at the enemy mid outer tower: the AI must take the tower
##  no_suicide - 3 own heroes inside an enemy tower's range, no friendly minion anywhere: they must leave and take (almost) no damage
##  defend     - enemy heroes + minions attack the own mid outer tower while the team is away: >= 2 allies must come

func _scenario_step() -> void:
	if sc_arena == null:
		sc_idx += 1
		if sc_idx >= scenarios.size():
			_finish_push()
			return
		_scenario_begin(scenarios[sc_idx])
		return
	arena = sc_arena
	_scenario_sample()
	if arena.elapsed - sc_t0 >= float(sc["secs"]):
		_scenario_end()


func _tower_of(team: int, lane: int, tier: int):
	for t in arena.towers[team]:
		if is_instance_valid(t) and not t.dead and int(t.get_meta("lane", -1)) == lane and int(t.tier) == tier:
			return t
	return null


func _put(h, p: Vector3) -> void:
	h.position = arena.clamp_point(p)
	h.brain["goal"] = h.position
	h.brain["mode"] = "return"


func _scenario_begin(name: String) -> void:
	var a = Arena.new()
	root.add_child(a)
	a.heroes_data = GameData.heroes()
	sc_arena = a
	arena = a
	level = "pro"
	var cfg = _config()
	a.start(cfg)
	a.wave_timer = 1e9
	_tb(0)
	_tb(1)
	a.elapsed = 1000.0
	sc = {"name": name, "secs": 70.0, "min_dist": 1e9, "near_defend": 0, "samples": 0, "dmg0": 0.0, "dead0": 0}
	sc_t0 = a.elapsed
	var t1 = _tower_of(1, 1, 1)
	var t0 = _tower_of(0, 1, 1)
	sc["t1"] = t1
	sc["t0"] = t0
	for h in a.heroes:
		h.gold = 0.0
		h.level = 9
	print("scenario %s" % name)
	match name:
		"won_fight":
			var stage = t1.global_position + Vector3(-12.5, 0, 0)
			var i = 0
			for h in a.heroes:
				if h.team == 0:
					_put(h, stage + Vector3(-float(i), 0, float(i % 2) * 1.5))
					i += 1
				elif h.slot != 9:
					h.take_damage(1e7, a.hero_by_slot[0], true)   # four of five enemies dead
				else:
					_put(h, a.fountain_point(1))
					h.stun_left = 999.0
			for k in range(5):
				var m = _staged_minion(0, 1, t1.global_position + Vector3(-5.0 - float(k) * 0.8, 0, float(k % 3) - 1.0))
			sc["secs"] = 70.0
		"no_suicide":
			for h in a.heroes:
				if h.team == 1:
					_put(h, a.fountain_point(1))
					h.stun_left = 999.0
			var i2 = 0
			for h in a.heroes:
				if h.team == 0:
					_put(h, t1.global_position + Vector3(-6.0 - float(i2) * 0.5, 0, float(i2) * 1.2 - 2.0))
					i2 += 1
			sc["secs"] = 40.0
		"assist":
			var c0 = Vector3(0, 0, 0)
			for h in a.heroes:
				match h.slot:
					0: _put(h, c0 + Vector3(-3, 0, -1))
					1: _put(h, c0 + Vector3(-3, 0, 1))
					2: _put(h, a.fountain_point(0))
					3: _put(h, c0 + Vector3(-22, 0, 9))
					4: _put(h, c0 + Vector3(-44, 0, 0))
					5: _put(h, c0 + Vector3(3, 0, -1))
					6: _put(h, c0 + Vector3(3, 0, 0))
					7: _put(h, c0 + Vector3(3, 0, 1))
					_:
						_put(h, a.fountain_point(1))
						h.stun_left = 999.0
			sc["secs"] = 40.0
		"lost_fight":
			for h in a.heroes:
				if h.team == 0:
					_put(h, Vector3(-3, 0, float(h.slot) - 0.5) if h.slot < 2 else a.fountain_point(0))
				else:
					_put(h, Vector3(3, 0, float(h.slot - 5) - 2.0))
					h.level = 12
			sc["secs"] = 25.0
		"wipe_convert":
			t1.max_hp = 4500.0
			t1.hp = 4500.0
			var base = t1.global_position
			var j = 0
			for h in a.heroes:
				if h.team == 0:
					_put(h, base + Vector3(-34.0 + float(j) * 1.2, 0, float(j % 3) * 1.5 - 1.5))
					j += 1
				elif h.slot <= 6:
					_put(h, base + Vector3(-15.0, 0, float(h.slot - 5) * 2.0))
				else:
					h.take_damage(1e7, a.hero_by_slot[0], true)
					h.respawn_left = 200.0
			for k in range(5):
				_staged_minion(0, 1, base + Vector3(-5.0 - float(k) * 0.8, 0, float(k % 3) - 1.0))
			sc["secs"] = 100.0
		"defend":
			var i3 = 0
			for h in a.heroes:
				if h.team == 1:
					_put(h, t0.global_position + Vector3(6.0 + float(i3), 0, float(i3 % 3) * 1.5 - 1.5))
					h.stun_left = 999.0
					i3 += 1
					if i3 > 2:
						_put(h, a.fountain_point(1))
				else:
					_put(h, a.fountain_point(0))
			for k in range(3):
				_staged_minion(1, 1, t0.global_position + Vector3(5.0 + float(k) * 0.8, 0, float(k) - 1.0))
			sc["secs"] = 60.0


func _staged_minion(team: int, lane: int, pos: Vector3):
	arena._spawn_minion(team, lane, "minion")
	var m = arena.units[arena.units.size() - 1]
	m.position = arena.clamp_point(pos)
	m.hp = 9000.0
	m.max_hp = 9000.0
	var path = arena.geo.path_for(team, lane)
	var idx = 0
	var bd = 1e9
	for i in range(path.size()):
		var d = Vector2(path[i].x - pos.x, path[i].z - pos.z).length()
		if d < bd:
			bd = d
			idx = i
	m.wp_index = mini(idx + 1, path.size() - 1)
	return m


func _scenario_sample() -> void:
	var n = str(sc["name"])
	sc["samples"] += 1
	var t1 = sc["t1"]
	var t0 = sc["t0"]
	if n == "no_suicide" and is_instance_valid(t1):
		var inside = 0
		for h in arena.heroes:
			if h.team == 0 and not h.dead and h.distance_to(t1) < t1.atk_range + t1.radius:
				inside += 1
		if arena.elapsed - sc_t0 > 12.0:
			sc["late_inside"] = int(sc.get("late_inside", 0)) + inside
	if n == "assist":
		var cc = Vector3(0, 0, 0)
		for sl in [3, 4]:
			var hh = arena.hero_by_slot[sl]
			if not hh.dead and hh.global_position.distance_to(cc) <= 14.0 and not sc.has("arr_%d" % sl):
				sc["arr_%d" % sl] = arena.elapsed - sc_t0
	if n == "lost_fight":
		var h3 = arena.hero_by_slot[3]
		var w3 = "%s/%s" % [h3.brain.get("mode", ""), h3.brain.get("why", "")]
		var tr: Array = sc.get("trace3", [])
		if tr.is_empty() or tr[-1][1] != w3:
			tr.append([snappedf(arena.elapsed - sc_t0, 0.1), w3, int(h3.global_position.x), int(h3.global_position.z), h3.dead])
			sc["trace3"] = tr
		for sl in [0, 1]:
			if str(arena.hero_by_slot[sl].brain.get("why", "")) == "fight_retreat":
				sc["retreat_seen"] = true
	if n == "wipe_convert":
		var alive_e = 0
		for h in arena.heroes:
			if h.team == 1 and not h.dead:
				alive_e += 1
		if alive_e == 0 and not sc.has("wipe_t"):
			sc["wipe_t"] = arena.elapsed - sc_t0
		if (not is_instance_valid(t1) or t1.dead) and not sc.has("tower_t"):
			sc["tower_t"] = arena.elapsed - sc_t0
	if n == "defend" and is_instance_valid(t0):
		var near = 0
		for h in arena.heroes:
			if h.team == 0 and not h.dead and h.distance_to(t0) <= 16.0:
				near += 1
		sc["near_defend"] = maxi(int(sc["near_defend"]), near)


func _scenario_end() -> void:
	var n = str(sc["name"])
	var t1 = sc["t1"]
	var dmg0 = 0.0
	var dead0 = 0
	for h in arena.heroes:
		if h.team == 0:
			dmg0 += float(h.stats["damage_taken"])
			dead0 += int(h.stats["deaths"])
	var tb0 = _tb(0)
	match n:
		"won_fight":
			var ratio = 0.0 if not is_instance_valid(t1) or t1.dead else t1.hp / t1.max_hp
			print("  tower hp left %.0f%%, team0 plan history %s" % [ratio * 100.0, str(tb0.history.slice(-6))])
			check(ratio <= 0.4, "won fight is converted: enemy mid outer tower hp left %.0f%% <= 40%%" % (ratio * 100.0))
			check(int(tb0.stats["pushes"]) >= 1 or int(tb0.stats["siege_ticks"]) >= 3, "a push was started (%d pushes, %d siege ticks)" % [tb0.stats["pushes"], tb0.stats["siege_ticks"]])
		"no_suicide":
			print("  damage taken by team 0: %.0f, deaths %d, heroes still inside the range late: %d samples" % [dmg0, dead0, int(sc.get("late_inside", 0))])
			check(dead0 == 0, "no hero dies to a tower without friendly minions (%d deaths)" % dead0)
			check(int(sc.get("late_inside", 0)) <= 2 * int(sc["samples"]) / 20, "heroes stay out of an unescorted tower's range (%d inside samples)" % int(sc.get("late_inside", 0)))
			check(dmg0 < 1500.0, "little tower damage taken (%.0f)" % dmg0)
		"assist":
			print("  helps %d, jungler arrived %s s, far support arrived %s s, history %s" % [tb0.stats["helps"], str(sc.get("arr_3", "never")), str(sc.get("arr_4", "never")), str(tb0.history.slice(-5))])
			check(sc.has("arr_3") and float(sc["arr_3"]) <= 15.0, "the nearby jungler assists the 2v3 within 15 s")
			check(sc.has("arr_4") and float(sc["arr_4"]) <= 35.0, "the far support rotates to the fight")
			check(int(tb0.stats["helps"]) + int(tb0.stats["wipes"]) >= 1, "assists / group fights are counted (%d / %d)" % [int(tb0.stats["helps"]), int(tb0.stats["wipes"])])
		"lost_fight":
			var by_slot = []
			for h in arena.heroes:
				if h.team == 0:
					by_slot.append(int(h.stats["deaths"]))
			print("  ally deaths %d by slot %s, retreats %d, helps %d, wipes %d, history %s" % [dead0, str(by_slot), int(tb0.stats["retreats"]), int(tb0.stats["helps"]), int(tb0.stats["wipes"]), str(tb0.history.slice(-6))])
			check(sc.has("retreat_seen") and int(tb0.stats["retreats"]) >= 1, "a lost 2v5 is disengaged (retreat order seen)")
			print("  jungler trace: ", str(sc.get("trace3", [])))
			check(dead0 <= 3, "no feeding: at most three deaths around a lost 2v5 (%d)" % dead0)
		"wipe_convert":
			print("  wipe at %s s, tower down at %s s, wipes %d conversions %d history %s" % [str(sc.get("wipe_t", "never")), str(sc.get("tower_t", "never")), int(tb0.stats["wipes"]), int(tb0.stats["conversions"]), str(tb0.history.slice(-8))])
			check(sc.has("wipe_t"), "the advantage turns into a team wipe")
			check(sc.has("tower_t") and sc.has("wipe_t") and float(sc["tower_t"]) - float(sc["wipe_t"]) <= 45.0, "the tower falls within 45 s of the wipe")
			check(int(tb0.stats["conversions"]) >= 1, "the won fight is converted into a push (%d)" % int(tb0.stats["conversions"]))
		"defend":
			print("  best number of allies near the tower: %d, defends %d" % [int(sc["near_defend"]), int(tb0.stats["defends"])])
			check(int(sc["near_defend"]) >= 2, "at least two allies rotate to defend the pushed tower (%d)" % int(sc["near_defend"]))
			check(int(tb0.stats["defends"]) >= 1, "a defence call was made")
	check(logger.count == 0, "no SCRIPT ERROR (%d)" % logger.count)
	sc_arena.queue_free()
	sc_arena = null


func _finish_push() -> void:
	finished = true
	print("RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)
