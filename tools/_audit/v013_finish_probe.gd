extends SceneTree
## v0.12 整体检查: match_sim.gd + mechanic instrumentation (wind-ups, bolts, cast times, tower shots / ramp,
## structure shields, crystal shots, super / guard minions, boss empower, tower dives, comeback).
## Works on v0.11.1 too (missing fields read as null). Prints one line `SIM {json}`.
## Run: godot --headless --path ROOT --script res://tools/_audit/v012_sim.gd -- --map=classic --seed=3 --level=strong --lineup=a,b,...

const AiRoles = preload("res://src/ai/ai_roles.gd")

var arena = null
var started := false
var finished := false
var map_id := "classic"
var seed_n := 1
var level := "strong"
var max_secs := 2700.0
var lineup: Array = []
var use_runes := false   ## --runes: every bot gets MatchBuilder.bot_runes for its AI level (as in real matches)
var tower_log: Array = []
var t_next := 0.0

# instrumentation state
var ins := {
	"wind_start": 0, "wind_release": 0, "wind_cancel": {}, "bolts": 0, "bolt_hit": 0, "bolt_fizzle": 0,
	"cast": {}, "tower_shots_hero": 0, "tower_hero_gap": [], "ramp_max": 0, "ramp_hist": {},
	"throne_shots": {"hero": 0, "other": 0}, "throne_hero_gap": [],
	"altar_shield": [], "crystal_shield": [], "shield_end": [],
	"super": {"lane_broken": 0, "empower": 0, "bad": 0, "lord": 0}, "guard": {"ok": 0, "bad": 0, "first_t": -1},
	"empower": [], "empower_bad": 0,
	"deaths_under_tower": 0, "dive_kills": 0, "tower_kills": 0, "hero_deaths": 0,
}
var _wind_prev := {}     # hero slot -> last wind dict (identity)
var _wind_info := {}     # slot -> info at last frame
var _cast_prev := {}     # slot -> cast_wait snapshot
var _bolts := {}         # instance id -> {node, target, last_d, step}
var _tw := {}            # tower instance id -> {timer, last_hero_shot_t, last_target}
var _seen := {}          # unit instance ids already inspected (spawns)
var _emp := {0: null, 1: null}   # empower interval start
var _pending_hits: Array = []    # cast-time hit checks [t_check, caster_slot, idx, [[unit, taken0]...]]
var _last_frame_t := 0.0
var _cph := {}           # team -> crystal phase record while its crystal is exposed
var _cph_next := 0.0


func _initialize() -> void:
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a == "--runes":
			use_runes = true
		elif a.begins_with("--speed="):
			Engine.time_scale = float(a.split("=")[1])
		elif a.begins_with("--map="):
			map_id = a.split("=")[1]
		elif a.begins_with("--seed="):
			seed_n = int(a.split("=")[1])
		elif a.begins_with("--level="):
			level = a.split("=")[1]
		elif a.begins_with("--max="):
			max_secs = float(a.split("=")[1])
		elif a.begins_with("--lineup="):
			lineup = a.split("=")[1].split(",")
	seed(seed_n * 7717 + 3)


func _config() -> Dictionary:
	var teams = [lineup.slice(0, 5), lineup.slice(5, 10)]
	var players = []
	for team in [0, 1]:
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "bot%d" % (team * 5 + i), "hero": teams[team][i],
				"is_player": false, "ai_level": level, "spells": []})
	if use_runes:
		for p in players:
			p["runes"] = MatchBuilder.bot_runes(level, seed_n, int(p["slot"]))
	return {"mode": "practice", "player_slot": 0, "players": players, "seed": seed_n, "map": map_id}


func _process(_delta: float) -> bool:
	if finished:
		return false
	if not started:
		started = true
		arena = Arena.new()
		root.add_child(arena)
		arena.heroes_data = GameData.heroes()
		arena.game_event.connect(_on_event)
		arena.match_ended.connect(func(r): _finish(r))
		arena.start(_config())
		for h in arena.heroes:
			h.is_player = false
		return false
	_observe()
	_probe_finish()
	if arena.elapsed >= max_secs:
		_finish(null)
	return false


func _on_event(type, data) -> void:
	var t = int(arena.elapsed)
	match type:
		"tower_destroyed":
			tower_log.append([t, int(data["team"]), int(data.get("tier", 0)), int(data.get("lane", -1))])
		"inhibitor_destroyed":
			tower_log.append([t, int(data["team"]), 9, int(data.get("lane", -1))])   # 9 = lane altar
		"altar_shielded", "crystal_shielded":
			var s = null
			if type == "crystal_shielded":
				s = arena.thrones.get(int(data["team"]), null)
			else:
				s = arena.seals[int(data["team"])].get(int(data["lane"]), null)
			if s != null and is_instance_valid(s):
				var rec = {"t": t, "team": int(data["team"]), "lane": int(data.get("lane", -1)), "shield": int(s.shield), "max_hp": int(s.max_hp),
					"secs": float(s.get_meta("struct_shield_left", 0.0))}
				ins["altar_shield" if type == "altar_shielded" else "crystal_shield"].append(rec)
		"kill":
			_on_kill(data)


func _hero_by_slot(slot):
	for h in arena.heroes:
		if h.slot == slot:
			return h
	return null


func _near_tower(pos: Vector3, team: int):
	## an alive structure of `team` that can shoot at `pos`
	for u in arena.units:
		if is_instance_valid(u) and not u.dead and u.team == team and u.kind in ["tower", "throne"]:
			var d = Vector2(u.global_position.x - pos.x, u.global_position.z - pos.z).length()
			if d <= u.atk_range + 1.0:
				return u
	return null


func _on_kill(data) -> void:
	var v = _hero_by_slot(int(data.get("victim_slot", -1)))
	if v == null:
		return
	ins["hero_deaths"] += 1
	var vt = int(data.get("victim_team", v.team))
	if str(data.get("killer_kind", "")) in ["tower", "throne"]:
		ins["tower_kills"] += 1
	if str(data.get("killer_kind", "")) == "throne":
		ins["throne_kills"] = int(ins.get("throne_kills", 0)) + 1
	for tt in arena.thrones.keys():
		var th = arena.thrones[tt]
		if is_instance_valid(th) and _cph.has(tt) and v.global_position.distance_to(th.global_position) <= 16.0:
			var key = "att_deaths" if vt != tt else "def_deaths"
			_cph[tt][key] = int(_cph[tt].get(key, 0)) + 1
	# died inside the enemy structure's range
	if _near_tower(v.global_position, 1 - vt) != null:
		ins["deaths_under_tower"] += 1
	# dive kill: the victim died inside its own structure's range and a hero got the kill
	var k = _hero_by_slot(int(data.get("killer_slot", -1)))
	if k != null and _near_tower(v.global_position, vt) != null:
		ins["dive_kills"] += 1


func _inc(d: Dictionary, k: String) -> void:
	d[k] = int(d.get(k, 0)) + 1


func _observe() -> void:
	var now = arena.elapsed
	var dt = maxf(now - _last_frame_t, 0.001)
	_last_frame_t = now
	for h in arena.heroes:
		_obs_wind(h)
		_obs_cast(h, now)
	_obs_bolts(dt)
	for u in arena.units:
		if not is_instance_valid(u):
			continue
		var iid = u.get_instance_id()
		if not _seen.has(iid):
			_seen[iid] = true
			_on_spawn(u)
		if u.kind in ["tower", "throne"] and not u.dead:
			_obs_tower(u, now)
	_obs_empower(now)
	if now >= _cph_next:
		_cph_next = now + 5.0
		_obs_crystal(now)
	_obs_shields(now)
	var keep = []
	for p in _pending_hits:
		if now >= float(p[0]):
			var hit = 0
			for e in p[3]:
				if is_instance_valid(e[0]) and float(e[0].stats["damage_taken"]) > float(e[1]):
					hit += 1
			var c = ins["cast"].get(p[1], {})
			c["hit_heroes"] = int(c.get("hit_heroes", 0)) + hit
			if hit > 0:
				c["hit_casts"] = int(c.get("hit_casts", 0)) + 1
			ins["cast"][p[1]] = c
		else:
			keep.append(p)
	_pending_hits = keep


func _obs_wind(h) -> void:
	var w = h.get("wind")
	if w == null:
		return
	var prev = _wind_prev.get(h.slot, null)
	var cur = null if (w as Dictionary).is_empty() else w
	if prev != null and (cur == null or not is_same(prev, cur)):
		# previous wind ended: release sets _swing to 0.3, a cancel zeroes it
		if float(h.get("_swing")) > 0.0:
			ins["wind_release"] += 1
		else:
			var info = _wind_info.get(h.slot, {})
			_inc(ins["wind_cancel"], _cancel_reason(h, prev, info))
	if cur != null and (prev == null or not is_same(prev, cur)):
		ins["wind_start"] += 1
	_wind_prev[h.slot] = cur
	if cur != null:
		_wind_info[h.slot] = {"pos": h.global_position}


func _cancel_reason(h, w, info) -> String:
	var t = w.get("target", null)
	if h.dead:
		return "self_dead"
	if t == null or not is_instance_valid(t) or t.dead or not t.is_targetable():
		return "target_lost"
	if not t.visible_to(h):
		return "target_hidden"
	if not h.can_act() or h.stun_left > 0.0 or h.status.has("taunt") or h.madness_left > 0.0:
		return "cc"
	var cw = h.get("cast_wait")
	if (cw != null and not cw.is_empty()) or float(h.get("_cast")) > 0.0:
		return "skill"
	if h.recall_left > 0.0:
		return "recall"
	var cfg = arena.balance["hero"].get("attack_windup", {})
	var tol = float(cfg.get("melee_tolerance", 0.8) if h.atk_range <= 3.0 else cfg.get("ranged_tolerance", 1.5))
	if h.distance_to(t) - t.radius > h.atk_range + tol:
		var moved = info.has("pos") and Vector2(h.global_position.x - info["pos"].x, h.global_position.z - info["pos"].z).length() > 0.3
		return "range_self_moved" if moved else "range_target_left"
	if float(h.get("_disp_left")) > 0.0:
		return "displaced"
	if h.status.has("channel_root"):
		return "channel"
	if ins.get("other_ctx", []).size() < 6:
		if not ins.has("other_ctx"):
			ins["other_ctx"] = []
		ins["other_ctx"].append({"hero": str(h.hero_data["id"]), "st": h.status.keys(), "d": snappedf(h.distance_to(t) - t.radius - h.atk_range, 0.01),
			"swing": float(h.get("_swing")), "atk_timer": snappedf(float(h.atk_timer), 0.01), "tk": t.kind, "left": snappedf(float(w.get("left", 0)), 0.01)})
	return "other"


func _obs_cast(h, now) -> void:
	var cw = h.get("cast_wait")
	if cw == null:
		return
	var key = str(h.hero_data["id"])
	var prev = _cast_prev.get(h.slot, null)
	if prev == null and not cw.is_empty():
		var idx = int(cw["idx"])
		_cast_prev[h.slot] = {"idx": idx, "cd": float(h.skills[idx]["cd_left"]), "point": cw["point"]}
		var c = ins["cast"].get(key, {})
		c["start"] = int(c.get("start", 0)) + 1
		ins["cast"][key] = c
	elif prev != null and not cw.is_empty():
		prev["point"] = cw["point"]
	elif prev != null and cw.is_empty():
		_cast_prev.erase(h.slot)
		var idx = int(prev["idx"])
		var c = ins["cast"].get(key, {})
		if float(h.skills[idx]["cd_left"]) > float(prev["cd"]) + 0.5 and not h.dead:
			c["release"] = int(c.get("release", 0)) + 1
			var near = []
			for e in arena.heroes:
				if e.team != h.team and not e.dead and Vector2(e.global_position.x - prev["point"].x, e.global_position.z - prev["point"].z).length() <= 6.0:
					near.append([e, float(e.stats["damage_taken"])])
			if not near.is_empty():
				_pending_hits.append([now + 0.8, key, idx, near])
		else:
			c["cancel"] = int(c.get("cancel", 0)) + 1
			if h.dead:
				c["cancel_dead"] = int(c.get("cancel_dead", 0)) + 1
		ins["cast"][key] = c


func _obs_bolts(dt) -> void:
	for b in get_nodes_in_group("attack_bolt"):
		var iid = b.get_instance_id()
		if not _bolts.has(iid) and not bool(b.get("visual_only")):
			_bolts[iid] = {"node": b, "last_d": 999.0, "step": 0.0, "tgt_ok": true}
			ins["bolts"] += 1
	for iid in _bolts.keys():
		var r = _bolts[iid]
		var b = r["node"]
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			var t = b.target
			if t != null and is_instance_valid(t):
				r["last_d"] = b.global_position.distance_to(Vector3(t.global_position.x, 1.1, t.global_position.z))
				r["tgt_ok"] = not t.dead and t.is_targetable()
			else:
				r["tgt_ok"] = false
			r["step"] = float(b.speed) * dt
		else:
			if r["tgt_ok"] and float(r["last_d"]) <= float(r["step"]) * 1.6 + 0.8:
				ins["bolt_hit"] += 1
			else:
				ins["bolt_fizzle"] += 1
			_bolts.erase(iid)


func _obs_tower(u, now) -> void:
	var iid = u.get_instance_id()
	var r = _tw.get(iid, {"timer": 0.0, "last_hero_t": -100.0, "last_tgt": 0})
	var tm = float(u.atk_timer)
	if tm > float(r["timer"]) + 0.05:
		var tg = u.get("tower_target")
		var is_hero = tg != null and is_instance_valid(tg) and tg.kind == "hero"
		if u.kind == "throne":
			ins["throne_shots"]["hero" if is_hero else "other"] += 1
		if is_hero:
			var tid = tg.get_instance_id()
			if int(r["last_tgt"]) == tid and now - float(r["last_hero_t"]) < 3.0:
				(ins["throne_hero_gap"] if u.kind == "throne" else ins["tower_hero_gap"]).append(snappedf(now - float(r["last_hero_t"]), 0.01))
			if u.kind == "tower":
				ins["tower_shots_hero"] += 1
			r["last_hero_t"] = now
			r["last_tgt"] = tid
			var n = int((u.get_meta("ramp", {}) as Dictionary).get("n", 0))
			ins["ramp_max"] = maxi(int(ins["ramp_max"]), n)
			_inc(ins["ramp_hist"], str(mini(n, 10)))
		else:
			r["last_tgt"] = 0
	r["timer"] = tm
	_tw[iid] = r


func _on_spawn(u) -> void:
	if u.kind != "super_minion":
		return
	var team = u.team
	if u.has_meta("shadow_lord"):
		ins["super"]["lord"] += 1
		return
	if u.has_meta("guard"):
		var ok = true
		for s in arena.seals[team].values():
			if is_instance_valid(s) and not s.dead:
				ok = false
		ins["guard"]["ok" if ok else "bad"] += 1
		if int(ins["guard"]["first_t"]) < 0:
			ins["guard"]["first_t"] = int(arena.elapsed)
		return
	var lane = int(u.lane)
	var es = arena.seals[1 - team].get(lane, null)
	if es == null or not is_instance_valid(es) or es.dead:
		ins["super"]["lane_broken"] += 1
	elif float(arena.empower_left[team]) > 0.0 or (arena.get("empower_lords") != null and not arena.empower_lords[team].is_empty()):
		ins["super"]["empower"] += 1
	else:
		ins["super"]["bad"] += 1


func _obs_empower(now) -> void:
	for t in [0, 1]:
		var on = float(arena.empower_left[t]) > 0.0
		var lords = arena.get("empower_lords")
		var lord_alive = false
		if lords != null:
			for l in lords[t]:
				if is_instance_valid(l) and not l.dead:
					lord_alive = true
		if on and _emp[t] == null:
			_emp[t] = {"t0": now, "lord_seen": lord_alive}
		elif on and lord_alive:
			_emp[t]["lord_seen"] = true
		elif not on and _emp[t] != null:
			ins["empower"].append({"team": t, "t0": int(_emp[t]["t0"]), "secs": int(now - float(_emp[t]["t0"])), "lord_seen": _emp[t]["lord_seen"], "lord_alive_at_end": lord_alive})
			if lord_alive:
				ins["empower_bad"] += 1
			_emp[t] = null
		# empower still on more than 2 s after every lord died
		if on and _emp[t] != null and _emp[t]["lord_seen"] and not lord_alive:
			if not _emp[t].has("lord_dead_t"):
				_emp[t]["lord_dead_t"] = now
			elif now - float(_emp[t]["lord_dead_t"]) > 2.0 and not _emp[t].has("flag"):
				_emp[t]["flag"] = true
				ins["empower_bad"] += 1


func _obs_shields(now) -> void:
	for u in arena.units:
		if not is_instance_valid(u) or not (u.kind in ["seal", "throne"]):
			continue
		var had = u.has_meta("_v_sh")
		var has = u.has_meta("struct_shield_left")
		if has and not had:
			u.set_meta("_v_sh", {"t0": now, "broken_t": -1.0})
		elif has and had:
			var r = u.get_meta("_v_sh")
			if float(u.shield) <= 0.0 and float(r["broken_t"]) < 0.0:
				r["broken_t"] = now
		elif had and not has:
			var r = u.get_meta("_v_sh")
			ins["shield_end"].append({"kind": u.kind, "team": u.team, "secs": snappedf(now - float(r["t0"]), 0.1),
				"broken_at": snappedf(float(r["broken_t"]) - float(r["t0"]), 0.1) if float(r["broken_t"]) >= 0.0 else -1, "dead": u.dead})
			u.remove_meta("_v_sh")


func _obs_crystal(now) -> void:
	for tt in arena.thrones.keys():
		var th = arena.thrones[tt]
		var exposed = true
		for u in th.req_all:
			if is_instance_valid(u) and not u.dead:
				exposed = false
		if not exposed:
			continue
		if not _cph.has(tt):
			_cph[tt] = {"t0": int(now), "samples": []}
		var att = 0
		var dfd = 0
		var mins = 0
		for h in arena.heroes:
			if not h.dead and h.global_position.distance_to(th.global_position) <= 14.0:
				if h.team == tt:
					dfd += 1
				else:
					att += 1
		for u in arena.units:
			if is_instance_valid(u) and not u.dead and u.team == 1 - tt and u.kind in ["minion", "ranged_minion", "cannon", "super_minion"] and u.global_position.distance_to(th.global_position) <= 12.0:
				mins += 1
		var smp: Array = _cph[tt]["samples"]
		if smp.size() < 120:
			smp.append([int(now), int(th.hp) if not th.dead else 0, int(th.shield), att, dfd, mins])


var _ptrace := []
var _pnext := 0.0
func _probe_finish() -> void:
	if arena.elapsed < _pnext:
		return
	_pnext = arena.elapsed + 5.0
	for team in [0, 1]:
		if not arena.has_meta("ai_tb_%d" % team):
			continue
		var tb = arena.get_meta("ai_tb_%d" % team)
		if not bool(tb.push_state.get("finish", false)):
			continue
		var enemy = 1 - team
		var tgt = null
		for t in arena.towers.get(enemy, []):
			if is_instance_valid(t) and not t.dead and Arena.is_nexus_tower(t):
				tgt = t
		if tgt == null:
			tgt = arena.thrones.get(enemy, null)
		var alive = 0
		var near = 0
		var en_near = 0
		var modes = []
		for h in arena.heroes:
			if h.dead:
				continue
			if h.team == team:
				alive += 1
				if tgt != null and is_instance_valid(tgt) and h.distance_to(tgt) < 25.0:
					near += 1
				modes.append(str(h.brain.get("mode", "")) + "/" + str(h.brain.get("why", "")) + ("*" if (tb.push_plan.get("members", []) as Array).has(h.slot) else "") + "@" + str(int(h.distance_to(tgt))) if tgt != null and is_instance_valid(tgt) else "")
			elif tgt != null and is_instance_valid(tgt) and h.distance_to(tgt) < 25.0:
				en_near += 1
		var mins = 0
		var emins = 0
		for m in arena.units:
			if m.dead or not (m.kind in Skills.MINION_KINDS) or tgt == null or not is_instance_valid(tgt):
				continue
			if m.distance_to(tgt) < 14.0:
				if m.team == team:
					mins += 1
				else:
					emins += 1
		var plan = tb.push_plan
		_ptrace.append([int(arena.elapsed), team, alive, near, en_near, mins, emins, int(tgt.hp) if tgt != null and is_instance_valid(tgt) else -1, (str(plan.get("lane", "-")) + ":" + str(plan.get("state", "-")) + ":" + str(plan.get("members", []).size())) if not plan.is_empty() else "none", modes])


func _finish(r) -> void:
	if finished:
		return
	finished = true
	ins["ptrace"] = _ptrace
	_obs_crystal(arena.elapsed)
	ins["crystal_phase"] = _cph
	var heroes = []
	for h in arena.heroes:
		var ids = []
		for it in h.items:
			ids.append(it["id"])
		heroes.append({"slot": h.slot, "team": h.team, "id": h.hero_data["id"], "role": h.hero_data.get("role", ""),
			"lane": AiRoles.role_of(h), "lv": h.level, "k": h.stats["kills"], "d": h.stats["deaths"], "a": h.stats["assists"],
			"dmg": int(h.stats["damage_dealt"]), "taken": int(h.stats["damage_taken"]), "gold": int(h.stats["gold_earned"]), "items": ids})
	var g = ins["tower_hero_gap"]
	if g.size() > 400:
		ins["tower_hero_gap"] = g.slice(0, 400)
	var out = {"map": map_id, "seed": seed_n, "level": level, "dur": int(arena.elapsed), "winner": (int(r["winner"]) if r != null else -1),
		"kills": arena.team_kills.duplicate(), "towers": arena.team_towers.duplicate(), "tower_log": tower_log,
		"dragons": arena.team_dragons.duplicate(), "bosses": arena.team_bosses.duplicate(), "heroes": heroes, "ins": ins}
	print("SIM ", JSON.stringify(out))
	quit(0)
