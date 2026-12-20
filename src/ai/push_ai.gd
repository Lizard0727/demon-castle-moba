extends RefCounted
## Push / siege layer of the AI (docs/ai-roles.md, section "Push and siege"). Two halves:
##  * `update(tb)`  - team level, run by TeamBrain every `push.tick` seconds: evaluates the enemy towers per lane (tier, hp, enemy
##    heroes near, own wave at the tower, ...), keeps the group push plan (`tb.push_plan`) and the defence call (`tb.defend`).
##  * `plan_priority(u, tb)` / `plan(u, tb)` - hero level, asked by RoleAI: tower retreat + defence first, then siege orders.
## Rule of the game this layer plays around: heroes deal only a fraction of their damage to a tower while no friendly minion is in
## the tower's range, and towers shoot minions first. So heroes escort the wave, hit the tower while minions are in range, and
## leave the range when the wave is gone (unless enemy heroes are dead long enough to dive). Everything tunable is the `push`
## section of assets/data/ai_roles.json. No class_name: other files `preload` it.

const AiRoles = preload("res://src/ai/ai_roles.gd")

const MINION_KINDS := ["minion", "ranged_minion", "cannon", "super_minion"]
const LANERS := ["top", "mid", "bot"]


static func cfg() -> Dictionary:
	return AiRoles.section("push")


static func _num(d: Dictionary, k: String, def: float) -> float:
	return float(d.get(k, def))


## Seconds between two team evaluations.
static func tick_secs() -> float:
	return _num(cfg(), "tick", 1.0)


# --------------------------------------------------------------------------- queries

## True when a living minion of `team` stands inside `tower`'s range (uses Arena.tower_has_friendly_minion when it exists).
static func minions_at(arena, tower, team: int) -> bool:
	if tower.kind != "tower":
		return true   # altars and the crystal take full damage (no backdoor rule); the crystal does shoot
	if arena.has_method("tower_backdoor_on") and not arena.tower_backdoor_on(tower):
		return true   # second 水晶卫塔 (partner down): full damage without minions too
	if arena.has_method("tower_has_friendly_minion"):
		return arena.tower_has_friendly_minion(tower, team)
	var reach = tower.atk_range + tower.radius
	for e in arena.units:
		if e.team == team and not e.dead and e.kind in MINION_KINDS and e.distance_to(tower) <= reach:
			return true
	return false


## Number of living minions of `team` inside the range of `tower` (the shadow lord is one of them).
static func minion_count(arena, tower, team: int) -> int:
	var reach = (tower.atk_range if tower.kind == "tower" else 6.0) + tower.radius
	var n = 0
	for e in arena.units:
		if e.team == team and not e.dead and e.kind in MINION_KINDS and e.distance_to(tower) <= reach:
			n += 1
	return n


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _tier_key(t) -> String:
	if t.kind == "throne":
		return "throne"
	if t.kind == "seal":
		return "seal"
	if int(t.tier) >= 3:
		return "nexus"
	return str(int(t.tier))


## Enemy tower of `u` that covers `pos` (no friendly minion in its range), or null. Used to keep fights out of tower fire.
static func tower_over(u, pos: Vector3):
	var arena = u.arena
	for t in arena.towers[1 - u.team]:
		if is_instance_valid(t) and not t.dead and _flat(t.global_position, pos) < t.atk_range + t.radius + 0.5 and not minions_at(arena, t, u.team):
			return t
	return null


## First structure of the enemy that can be attacked in `lane` now: outer / inner tower, the seal, then (lane open) the nexus
## towers and the throne. Null when nothing is attackable.
static func lane_target(arena, enemy: int, lane: int):
	for t in arena.towers[enemy]:
		if is_instance_valid(t) and not t.dead and int(t.get_meta("lane", -1)) == lane and t.is_targetable():
			return t
	var seal = arena.seals[enemy].get(lane, null)
	if is_instance_valid(seal) and not seal.dead:
		return seal if seal.is_targetable() else null
	# lane open: nexus towers, then the throne; the one closest to this lane's end
	var end_pt = arena.geo.sample(lane, 1.0 if enemy == 1 else 0.0)
	var best = null
	var bd = 1e9
	for t in arena.towers[enemy]:
		if is_instance_valid(t) and not t.dead and int(t.get_meta("lane", -1)) < 0 and t.is_targetable():
			var d = _flat(t.global_position, end_pt)
			if d < bd:
				bd = d
				best = t
	if best != null:
		return best
	var th = arena.thrones.get(enemy, null)
	if is_instance_valid(th) and not th.dead and th.is_targetable():
		return th
	return null


## Progress (0 own base .. 1 enemy base) of a point along `lane` for `team`.
static func progress(arena, team: int, lane: int, p: Vector3) -> float:
	var s = arena.geo.project(lane, p)
	return s if team == 0 else 1.0 - s


static func _lane_point(arena, team: int, lane: int, prog: float) -> Vector3:
	var f = clampf(prog, 0.04, 0.96)
	return arena.geo.sample(lane, f if team == 0 else 1.0 - f)


## The shadow lord of `team` while its blessing lasts, or null.
static func shadow_lord(arena, team: int):
	for e in arena.boss_alerts:
		var lord = e["lord"]
		if int(e["team"]) == team and lord != null and is_instance_valid(lord) and not lord.dead:
			return lord
	return null


# --------------------------------------------------------------------- team level

static func update(tb) -> void:
	var arena = tb.arena
	var st = tb.push_state
	if st.is_empty():
		st.merge({"was_alive": {}, "enemy_deaths": [], "ally_deaths": [], "tower_total": 0, "progress_t": 0.0, "plan_since": 0.0,
			"defend_roll": {}, "lane_t": {}})
	_track(tb, st)
	tb.push_pt = _team_tier(tb)
	st["finish"] = _finish_phase(tb, st)
	if bool(st["finish"]) and float(tb.push_pt.get("aggression", 0.0)) > 0.0:
		# 收尾 (检讨会 P4): one enemy 水晶卫塔 is down, so go and end it with a real group
		var fc: Dictionary = cfg().get("finish", {})
		var pt2: Dictionary = tb.push_pt.duplicate()
		pt2["group_min"] = maxi(int(pt2.get("group_min", 2)), int(_num(fc, "group_min", 3.0)))
		pt2["group_max"] = maxi(int(pt2.get("group_max", 3)), int(_num(fc, "group_max", 4.0)))
		tb.push_pt = pt2
	var lanes = {}
	for lane in range(arena.geo.lanes.size()):
		lanes[lane] = _lane_info(tb, lane)
	tb.push_lanes = lanes
	_update_defend(tb, st)
	_update_plan(tb, st)


## True once the enemy has lost a 水晶卫塔 (fewer alive than the most seen this match). The crystal phase ends games, so
## the push layer then gathers more heroes for the remaining 水晶卫塔 / the crystal and holds the push longer (`finish`).
static func _finish_phase(tb, st: Dictionary) -> bool:
	var enemy = 1 - tb.team
	var living = 0
	for t in tb.arena.towers.get(enemy, []):
		if is_instance_valid(t) and not t.dead and Arena.is_nexus_tower(t):
			living += 1
	st["nexus_max"] = maxi(int(st.get("nexus_max", 0)), living)
	return int(st["nexus_max"]) > 0 and living < int(st["nexus_max"])


static func _team_tier(tb) -> Dictionary:
	var best = {}
	var ba = -1.0
	for h in tb.arena.heroes:
		if h.team != tb.team or AiRoles.is_fixed(h):
			continue
		var pt = AiRoles.push_tier(h.ai_level)
		if float(pt.get("aggression", 0.0)) > ba:
			ba = float(pt.get("aggression", 0.0))
			best = pt
	return best if not best.is_empty() else AiRoles.push_tier("normal")


static func _track(tb, st: Dictionary) -> void:
	var arena = tb.arena
	var now = arena.elapsed
	var wa: Dictionary = st["was_alive"]
	for h in arena.heroes:
		var was = bool(wa.get(h.slot, true))
		if was and h.dead:
			(st["enemy_deaths"] if h.team != tb.team else st["ally_deaths"]).append(now)
		wa[h.slot] = not h.dead
	var win = _num(cfg(), "win_window", 22.0)
	for k in ["enemy_deaths", "ally_deaths"]:
		var keep = []
		for t in st[k]:
			if now - float(t) <= win:
				keep.append(t)
		st[k] = keep
	var total = int(arena.team_towers[0]) + int(arena.team_towers[1])
	if total != int(st["tower_total"]):
		st["tower_total"] = total
		st["progress_t"] = now
	if int(arena.team_towers[tb.team]) > int(tb.stats["tower_kills"]):
		tb.stats["tower_kills"] = int(arena.team_towers[tb.team])


## 0..1: how much the last fights favoured this team (recent enemy hero deaths minus own).
static func fight_win(tb) -> float:
	var st = tb.push_state
	if st.is_empty():
		return 0.0
	return clampf(0.5 * float(st["enemy_deaths"].size()) - 0.4 * float(st["ally_deaths"].size()), 0.0, 1.0)


static func _enemy_stats(tb) -> Dictionary:
	var dead = 0
	var n = 0
	var min_resp = 999.0
	var lvl = 0.0
	for h in tb.arena.heroes:
		if h.team == tb.team:
			continue
		n += 1
		lvl += h.level
		if h.dead:
			dead += 1
			min_resp = minf(min_resp, h.respawn_left)
	return {"dead": dead, "n": n, "min_resp": min_resp, "lvl": lvl / maxf(float(n), 1.0)}


static func _lane_info(tb, lane: int) -> Dictionary:
	var arena = tb.arena
	var c = cfg()
	var enemy = 1 - tb.team
	var t = lane_target(arena, enemy, lane)
	if t == null:
		return {"lane": lane, "target": null}
	var reach = (t.atk_range if t.kind == "tower" else 6.0) + t.radius
	var my_min = 0
	var en_min = 0
	var front = -1.0
	for e in arena.units:
		if e.dead or e.team < 0 or not (e.kind in MINION_KINDS):
			continue
		var d = e.distance_to(t)
		if e.team == tb.team:
			if d <= reach:
				my_min += 1
			if e.lane == lane:
				front = maxf(front, progress(arena, tb.team, lane, e.global_position))
		elif d <= reach + 3.0:
			en_min += 1
	var en_h = 0
	var al_h = 0
	var er = _num(c, "enemy_radius", 18.0)
	var ar = _num(c, "ally_radius", 22.0)
	for h in arena.heroes:
		if h.dead:
			continue
		if h.team == tb.team:
			if h.distance_to(t) <= ar:
				al_h += 1
		else:
			var info = tb.seen_info(h.slot, 5.0)
			if not info.is_empty() and _flat(info["pos"], t.global_position) <= er:
				en_h += 1
	return {"lane": lane, "target": t, "tier": _tier_key(t), "hp": t.hp / t.max_hp, "my_min": my_min, "en_min": en_min, "en_h": en_h,
		"al_h": al_h, "front": front, "is_tower": t.kind == "tower"}


static func _lane_score(tb, info: Dictionary, es: Dictionary, st: Dictionary, pt: Dictionary) -> float:
	var arena = tb.arena
	var c = cfg()
	var w: Dictionary = c.get("score", {})
	var tv = _num(c.get("tier_value", {}), str(info["tier"]), 0.4)
	var s = tv + (1.0 - float(info["hp"])) * _num(w, "hp_low", 0.8)
	s += minf(float(info["my_min"]), 4.0) * _num(w, "wave", 0.3) - minf(float(info["en_min"]), 4.0) * _num(w, "enemy_wave", 0.1)
	s += float(es["dead"]) / maxf(float(es["n"]), 1.0) * _num(w, "enemy_dead", 1.8)
	var fin = bool(st.get("finish", false)) and str(info["tier"]) in ["nexus", "throne"]
	var fc: Dictionary = c.get("finish", {})
	s -= float(info["en_h"]) * _num(w, "enemy_near", 0.8) * (_num(fc, "enemy_near_mult", 0.5) if fin else 1.0)
	if fin:
		s += _num(fc, "bonus", 1.5)
	elif bool(st.get("finish", false)):
		s -= _num(fc, "other_penalty", 1.2)   # finish the base before taking side-lane towers
	s += minf(float(info["al_h"]), 3.0) * _num(w, "ally_near", 0.3)
	s += fight_win(tb) * _num(w, "fight_win", 0.9)
	if arena.empower_left.get(tb.team, 0.0) > 0.0:
		s += _num(w, "buff", 0.7)
	s += minf(float(arena.beast_stacks.get(tb.team, 0)), 3.0) * _num(w, "beast", 0.1)
	var lord = shadow_lord(arena, tb.team)
	if lord != null and bool(pt.get("lord", true)) and lord.lane == int(info["lane"]):
		s += _num(w, "lord", 2.5)
	var lead = 0.0
	var n_my = 0
	var lv_my = 0.0
	for h in arena.heroes:
		if h.team == tb.team:
			lv_my += h.level
			n_my += 1
	lead = lv_my / maxf(float(n_my), 1.0) - float(es["lvl"])
	s += clampf(lead, -3.0, 3.0) * _num(w, "lead", 0.12)
	# nothing has fallen for a while: be braver, so games end
	var stall: Dictionary = c.get("stall", {})
	var idle = arena.elapsed - float(st["progress_t"]) - _num(stall, "grace", 150.0)
	if idle > 0.0:
		s += minf(idle / 60.0 * _num(stall, "per_minute", 0.35), _num(stall, "cap", 1.2))
	return s


## A won fight at `pos`: start a forced group push on the lane whose attackable structure is nearest (respawn window), siege state at once.
static func convert(tb, pos: Vector3) -> bool:
	var arena = tb.arena
	var pt: Dictionary = tb.push_pt
	if float(pt.get("aggression", 0.0)) <= 0.0:
		return false
	var best = {}
	var bd = _num(cfg(), "convert_radius", 80.0)
	for lane in tb.push_lanes.keys():
		var info = tb.push_lanes[lane]
		if info["target"] == null:
			continue
		var d = _flat(info["target"].global_position, pos)
		if d < bd:
			bd = d
			best = info
	if best.is_empty():
		return false
	var plan = _new_plan(tb, best, pt, tb.push_state)
	if plan.is_empty():
		return false
	plan["forced_until"] = arena.elapsed + _num(cfg(), "convert_secs", 40.0)
	plan["state"] = "siege"
	tb.push_plan = plan
	tb.stats["pushes"] += 1
	tb.stats["conversions"] += 1
	tb.log_event("convert", {"lane": plan["lane"], "tier": best["tier"], "members": plan["members"].size()})
	return true


static func _update_plan(tb, st: Dictionary) -> void:
	var arena = tb.arena
	var pt: Dictionary = tb.push_pt
	var plan: Dictionary = tb.push_plan
	var aggr = float(pt.get("aggression", 0.0))
	if not plan.is_empty() and float(plan.get("forced_until", -1.0)) > arena.elapsed and aggr > 0.0:
		var finfo = tb.push_lanes.get(int(plan["lane"]), {})
		if finfo.is_empty() or finfo["target"] == null:
			_drop_plan(tb, "no_target")
		else:
			_refresh_members(tb, plan, pt)
			plan["target_hp"] = finfo["hp"]
		return
	if aggr <= 0.0 or arena.elapsed < _num(cfg(), "min_time", 150.0):
		_drop_plan(tb, "off")
		return
	var es = _enemy_stats(tb)
	var start = float(pt.get("start", 2.0)) - 0.3 * aggr
	var stop = start - _num(cfg(), "hysteresis", 0.6)
	var best = null
	var best_s = -1e9
	var cur_s = -1e9
	for lane in tb.push_lanes.keys():
		var info = tb.push_lanes[lane]
		if info["target"] == null:
			continue
		var s = _lane_score(tb, info, es, st, pt)
		info["score"] = s
		if not plan.is_empty() and int(plan["lane"]) == int(lane):
			cur_s = s
		if s > best_s:
			best_s = s
			best = info
	if best == null:
		_drop_plan(tb, "no_target")
		return
	# keep the current plan until it falls below `stop` or another lane is clearly better
	if not plan.is_empty():
		var cur = tb.push_lanes.get(int(plan["lane"]), {})
		if cur.is_empty() or cur["target"] == null or cur_s < stop:
			_drop_plan(tb, "weak")
			plan = {}
		elif best_s > cur_s + _num(cfg(), "switch_margin", 0.6) and int(best["lane"]) != int(plan["lane"]):
			_drop_plan(tb, "switch")
			plan = {}
	if plan.is_empty():
		if best_s < start:
			return
		plan = _new_plan(tb, best, pt, st)
		if plan.is_empty():
			return
		tb.push_plan = plan
		tb.stats["pushes"] += 1
		tb.log_event("push", {"lane": plan["lane"], "tier": best["tier"], "score": snappedf(best_s, 0.01), "members": plan["members"].size()})
	_refresh_members(tb, plan, pt)
	var info2 = tb.push_lanes[int(plan["lane"])]
	plan["target_hp"] = info2["hp"]
	# gather until enough members stand at the staging point; do not wait forever
	var present = 0
	var stage = stage_point(tb, info2)
	for s in plan["members"]:
		var h = arena.hero_by_slot.get(s, null)
		if h != null and not h.dead and _flat(h.global_position, stage) <= _num(cfg(), "gather_radius", 16.0):
			present += 1
	var need = mini(int(pt.get("group_min", 2)), maxi(plan["members"].size(), 1))
	var state = "siege" if present >= need or arena.elapsed - float(plan["since"]) > _num(cfg(), "gather_timeout", 35.0) else "gather"
	if state != plan["state"]:
		plan["state"] = state
		tb.log_event("push_state", {"lane": plan["lane"], "state": state, "present": present})


static func _drop_plan(tb, why: String) -> void:
	if tb.push_plan.is_empty():
		return
	tb.log_event("push_end", {"lane": tb.push_plan["lane"], "why": why})
	tb.push_plan = {}


static func _new_plan(tb, info: Dictionary, pt: Dictionary, st: Dictionary) -> Dictionary:
	var plan = {"lane": int(info["lane"]), "members": [], "lead": -1, "since": tb.arena.elapsed, "state": "gather", "target_hp": info["hp"]}
	_refresh_members(tb, plan, pt)
	if plan["members"].size() < int(pt.get("group_min", 2)):
		# a lone lane owner may still start when it has the wave at the tower (solo siege covers that case)
		return {}
	return plan


## Members of the group push: the lane owner first, then mid / jungle / support by closeness (hp ok, not in an objective call).
static func _refresh_members(tb, plan: Dictionary, pt: Dictionary) -> void:
	var arena = tb.arena
	var info = tb.push_lanes.get(int(plan["lane"]), {})
	if info.is_empty() or info["target"] == null:
		return
	var c = cfg()
	var rw: Dictionary = c.get("role_weight", {})
	var maxn = int(pt.get("group_max", 3))
	if shadow_lord(arena, tb.team) != null and shadow_lord(arena, tb.team).lane == int(plan["lane"]):
		maxn += 1
	var stage = stage_point(tb, info)
	var cands = []
	for h in tb.allies():
		if AiRoles.is_fixed(h):
			continue
		if h.hp / h.max_hp < _num(c, "member_hp", 0.5) and not plan["members"].has(h.slot):
			continue
		if h.hp / h.max_hp < _num(c, "member_hp", 0.5) * 0.6:
			continue
		if str(h.brain.get("mode", "")) == "recall":
			continue
		var oc = tb.call_for(h)
		if not oc.is_empty() and str(oc.get("state", "")) == "go":
			continue
		var role = AiRoles.role_of(h)
		var d = _flat(h.global_position, stage)
		if d > _num(c, "max_travel", 110.0):
			continue
		var sc = _num(rw, role, 0.5)
		if role in LANERS and h.lane == int(plan["lane"]):
			sc += _num(rw, "own_lane", 2.0)
		sc -= d / 70.0
		if plan["members"].has(h.slot):
			sc += 0.6   # stay stable
		cands.append({"h": h, "s": sc})
	cands.sort_custom(func(a, b): return a["s"] > b["s"])
	var members = []
	for e in cands:
		if members.size() >= maxn:
			break
		members.append(e["h"].slot)
	plan["members"] = members
	# lead = the first non-support member (the support escorts it)
	plan["lead"] = -1
	for s in members:
		var h = arena.hero_by_slot.get(s, null)
		if h != null and AiRoles.role_of(h) != "support":
			plan["lead"] = s
			break


# ------------------------------------------------------------------------- defence

static func _own_structures(tb) -> Array:
	var out = []
	for t in tb.arena.towers[tb.team]:
		if is_instance_valid(t) and not t.dead:
			out.append(t)
	for s in tb.arena.seals[tb.team].values():
		if is_instance_valid(s) and not s.dead:
			out.append(s)
	var th = tb.arena.thrones.get(tb.team, null)
	if is_instance_valid(th) and not th.dead:
		out.append(th)
	return out


static func _update_defend(tb, st: Dictionary) -> void:
	var arena = tb.arena
	var c = cfg()
	var dc: Dictionary = c.get("defend", {})
	var pt: Dictionary = tb.push_pt
	var cur: Dictionary = tb.defend
	if not cur.is_empty() and not is_instance_valid(cur.get("tower", null)):
		cur = {}
		tb.defend = {}
	if float(pt.get("defend", 0.0)) <= 0.0:
		tb.defend = {}
		return
	var best = null
	var best_pr = 0.0
	var best_eh = 0
	var best_epow = 0.0
	var elord = shadow_lord(arena, 1 - tb.team)
	for t in _own_structures(tb):
		var R = (t.atk_range if t.kind == "tower" else 8.0) + t.radius
		var eh = 0
		var epow = 0.0
		for h in arena.heroes:
			if h.team == tb.team or h.dead:
				continue
			var info = tb.seen_info(h.slot, 4.0)
			if not info.is_empty() and _flat(info["pos"], t.global_position) <= R + _num(dc, "hero_pad", 9.0):
				eh += 1
				epow += AiRoles.power(h)
		var em = 0
		for e in arena.units:
			if e.dead or e.team == tb.team or e.team < 0 or not (e.kind in MINION_KINDS):
				continue
			if e.distance_to(t) <= R + 2.0:
				em += 1
		var lord_near = elord != null and elord.distance_to(t) <= R + 8.0
		var hit = Unit.valid(t.last_attacker) and arena.elapsed - t.last_hit_time < 3.0 and t.last_attacker.team != tb.team
		var threat = float(eh) + minf(float(em), 4.0) * _num(dc, "minion", 0.3) + (_num(dc, "hit", 0.8) if hit else 0.0) \
				+ (1.0 - t.hp / t.max_hp) * _num(dc, "hp_low", 0.5) + (_num(dc, "lord", 2.0) if lord_near else 0.0)
		if eh == 0 and not lord_near:
			continue   # only enemy heroes (or their lord) are a push; minion waves are the own tower's job
		if threat < _num(dc, "threshold", 1.2):
			continue
		var pr = threat + _num(c.get("defend_tier_value", {}), _tier_key(t), 0.3)
		if pr > best_pr:
			best_pr = pr
			best = t
			best_eh = eh + (2 if lord_near else 0)
			best_epow = epow + (_num(dc, "lord_power", 3.0) if lord_near else 0.0)
	if best == null:
		if not cur.is_empty():
			if arena.elapsed - float(cur.get("last_threat", 0.0)) > _num(dc, "release", 4.0):
				tb.log_event("defend_end", {"lane": cur.get("lane", -1)})
				tb.defend = {}
				st["defend_roll"] = {}
		return
	var same = not cur.is_empty() and cur["tower"] == best
	if cur.is_empty() or (not same and arena.elapsed - float(cur.get("since", 0.0)) >= _num(dc, "hold", 6.0)):
		cur = {"tower": best, "lane": int(best.get_meta("lane", arena.geo.nearest_lane(best.global_position))), "since": arena.elapsed,
			"tier": _tier_key(best), "members": [], "last_threat": arena.elapsed, "eh": best_eh}
		tb.defend = cur
		st["defend_roll"] = {}
		tb.stats["defends"] += 1
		tb.log_event("defend", {"lane": cur["lane"], "tier": cur["tier"], "enemies": best_eh})
	cur["last_threat"] = arena.elapsed
	cur["eh"] = best_eh
	cur["e_pow"] = best_epow
	_assign_defenders(tb, cur, st, dc)


static func _assign_defenders(tb, cur: Dictionary, st: Dictionary, dc: Dictionary) -> void:
	var arena = tb.arena
	var t = cur["tower"]
	var plan: Dictionary = tb.push_plan
	var need = clampi(int(cur["eh"]), 1, int(dc.get("max", 3)))
	var override_tier = str(cur["tier"]) in ["seal", "nexus", "throne"]
	var cands = []
	for h in tb.allies():
		if AiRoles.is_fixed(h) or h.hp / h.max_hp < _num(dc, "member_hp", 0.4):
			continue
		var pt = AiRoles.push_tier(h.ai_level)
		if float(pt.get("defend", 0.0)) <= 0.0:
			continue
		if str(h.brain.get("mode", "")) == "recall":
			continue
		var oc = tb.call_for(h)
		if not oc.is_empty() and str(oc.get("state", "")) == "go":
			continue
		if not plan.is_empty() and (plan["members"] as Array).has(h.slot) and not override_tier and str(plan["state"]) == "siege" and float(plan.get("target_hp", 1.0)) < 0.5:
			continue   # about to take a tower: finish it
		if not st["defend_roll"].has(h.slot):
			st["defend_roll"][h.slot] = randf() < float(pt.get("defend", 0.5))
		if not bool(st["defend_roll"][h.slot]):
			continue
		var eta = h.distance_to(t) / maxf(h.current_speed(), 1.0)
		if eta > _num(dc, "eta", 24.0) and h.distance_to(t) > 14.0:
			continue
		var sc = 1.0 - eta / _num(dc, "eta", 24.0) + float(AiRoles.role_cfg(AiRoles.role_of(h)).get("defend_help", 0.5))
		if int(h.lane) == int(cur["lane"]) and AiRoles.role_of(h) in LANERS:
			sc += 1.0
		cands.append({"h": h, "s": sc})
	cands.sort_custom(func(a, b): return a["s"] > b["s"])
	var members = []
	var a_pow = _num(dc, "tower_power", 0.8)
	for e in cands:
		if members.size() >= need + int(dc.get("extra", 1)):
			break
		members.append(e["h"].slot)
		a_pow += AiRoles.power(e["h"])
	# an unwinnable defence is not joined (the structure is lost, the heroes are saved)
	if a_pow / maxf(float(cur.get("e_pow", 0.0)), 0.2) < _num(dc, "min_balance", 0.6):
		members = []
	cur["members"] = members


# ------------------------------------------------------------------------ geometry

## Where heroes wait for the wave: outside the tower range, behind the front friendly minion.
static func stage_point(tb, info: Dictionary) -> Vector3:
	return stage_goal_at(tb.arena, tb.team, info)


static func stage_goal_at(arena, team: int, info: Dictionary, jitter: Vector3 = Vector3.ZERO) -> Vector3:
	var c = cfg()
	var lane = int(info["lane"])
	var t = info["target"]
	var len = maxf(float(arena.geo.lane_len[lane]), 10.0)
	var R = (t.atk_range if t.kind == "tower" else 5.0) + t.radius
	var prog_t = progress(arena, team, lane, t.global_position)
	var gp = prog_t - (R + _num(c, "stage_gap", 3.0)) / len
	var front = float(info.get("front", -1.0))
	if front >= 0.0:
		gp = minf(gp, front - _num(c, "wave_back", 2.5) / len)
	else:
		gp -= _num(c, "no_wave_back", 6.0) / len
	var p = _lane_point(arena, team, lane, gp)
	# a 水晶卫塔 / the crystal can stand well off this lane (峡谷): then wait just outside its range, on the side of
	# the own fountain, instead of at a lane point far away from it (检讨会 P4)
	if t.kind == "throne" or Arena.is_nexus_tower(t):
		var near_d = R + _num(c, "stage_gap", 3.0)
		if _flat(p, t.global_position) > near_d + _num(c, "stage_off_lane", 10.0):
			var dir = arena.fountain_point(team) - t.global_position
			dir.y = 0.0
			dir = dir.normalized() if dir.length() > 0.1 else Vector3(-1, 0, 0)
			p = t.global_position + dir * near_d
	return arena.clamp_point(p + jitter)


static func _jitter(u) -> Vector3:
	return Vector3(float((u.slot % 5) - 2) * 0.7, 0.0, float(((u.slot / 5) + (u.slot % 3)) % 3 - 1) * 0.7)


# --------------------------------------------------------------------- hero level

## Highest priority plans: leave tower fire, answer a defence call. {} = nothing to do.
static func plan_priority(u, tb) -> Dictionary:
	var pt = AiRoles.push_tier(u.ai_level)
	if float(pt.get("aggression", 0.0)) <= 0.0 or u.dead:
		return {}
	var r = _tower_retreat(u, tb, pt)
	if not r.is_empty():
		return r
	return _plan_defend(u, tb, pt)


static func _tower_retreat(u, tb, pt: Dictionary) -> Dictionary:
	var arena = u.arena
	var rc: Dictionary = cfg().get("retreat", {})
	var hp_r = u.hp / u.max_hp
	var diving = float(u.brain.get("dive_until", -1.0)) > arena.elapsed
	for t in arena.towers[1 - u.team]:
		if not is_instance_valid(t) or t.dead:
			continue
		var R = t.atk_range + t.radius
		var d = u.distance_to(t)
		if d > R + _num(rc, "margin", 1.0):
			continue
		var covered = minions_at(arena, t, u.team)
		var targeted = t.tower_target == u
		if not covered and not (diving and hp_r > _num(rc, "dive_hp", 0.35)):
			return _retreat_goal(u, tb, t, "tower_retreat")
		if covered and targeted and hp_r < _num(rc, "siege_hp", 0.4):
			return _retreat_goal(u, tb, t, "tower_retreat_hp")
	return {}


static func _retreat_goal(u, tb, t, why: String) -> Dictionary:
	var arena = u.arena
	var lane = int(t.get_meta("lane", arena.geo.nearest_lane(t.global_position)))
	var info = {"lane": lane, "target": t, "front": -1.0}
	u.brain["push_retreat_until"] = arena.elapsed + 1.5
	return {"mode": "order", "goal": stage_goal_at(arena, u.team, info, _jitter(u)), "why": why}


static func _plan_defend(u, tb, pt: Dictionary) -> Dictionary:
	var d: Dictionary = tb.defend
	if d.is_empty() or not (d["members"] as Array).has(u.slot):
		return {}
	var t = d["tower"]
	if not is_instance_valid(t) or t.dead:
		return {}
	var arena = u.arena
	u.brain["defend_until"] = arena.elapsed + 3.0
	# stand between the tower and the attackers, inside the tower's cover
	var toward = Vector3.ZERO
	var n = 0
	for h in arena.heroes:
		if h.team != u.team and not h.dead:
			var info = tb.seen_info(h.slot, 4.0)
			if not info.is_empty() and _flat(info["pos"], t.global_position) <= 24.0:
				toward += info["pos"] - t.global_position
				n += 1
	var goal = t.global_position
	if n > 0:
		toward.y = 0.0
		goal += toward.normalized() * minf(toward.length() / float(n), 3.5)
	return {"mode": "order", "goal": arena.clamp_point(goal + _jitter(u)), "why": "defend"}


## Siege plan for `u`: a group push member, or a laner whose wave is at an enemy tower. {} = no push duty.
static func plan(u, tb) -> Dictionary:
	var pt = AiRoles.push_tier(u.ai_level)
	if float(pt.get("aggression", 0.0)) <= 0.0:
		return {}
	var role = AiRoles.role_of(u)
	var pl: Dictionary = tb.push_plan
	var hp_r = u.hp / u.max_hp
	if not pl.is_empty() and (pl["members"] as Array).has(u.slot):
		var info = tb.push_lanes.get(int(pl["lane"]), {})
		if not info.is_empty() and info["target"] != null:
			if role == "support" and int(pl["lead"]) >= 0 and int(pl["lead"]) != u.slot:
				var lead = u.arena.hero_by_slot.get(int(pl["lead"]), null)
				if lead != null and not lead.dead:
					return _escort(u, lead)
			return _siege(u, tb, info, pt, str(pl["state"]) == "siege")
	if role in LANERS and bool(pt.get("solo", false)) and u.arena.elapsed >= _num(cfg(), "solo_time", 300.0):
		var info2 = tb.push_lanes.get(u.lane, {})
		if not info2.is_empty() and info2["target"] != null and hp_r >= _num(cfg(), "solo_hp", 0.55):
			var ground = int(info2["my_min"]) >= int(pt.get("solo_min", 2)) or float(u.brain.get("siege_until", -1.0)) > u.arena.elapsed
			var split_ok = pl.is_empty() or bool(pt.get("split", false)) or int(pl["lane"]) == u.lane
			if ground and int(info2["en_h"]) <= int(pt.get("solo_enemies", 0)) and split_ok:
				return _siege(u, tb, info2, pt, true)
	return {}


static func _escort(u, lead) -> Dictionary:
	var arena = u.arena
	var back = arena.fountain_point(u.team) - lead.global_position
	back.y = 0.0
	back = back.normalized() if back.length() > 0.1 else Vector3(-1, 0, 0)
	var side = back.cross(Vector3.UP) * float((u.slot % 3) - 1) * 1.2
	return {"mode": "order", "goal": arena.clamp_point(lead.global_position + back * 2.2 + side), "why": "siege_escort"}


## Hit the target while friendly minions tank the tower, else wait / escort the wave, dive only when the enemy is dead.
static func _siege(u, tb, info: Dictionary, pt: Dictionary, go: bool) -> Dictionary:
	var arena = u.arena
	var t = info["target"]
	if not is_instance_valid(t) or t.dead:
		return {}
	var now = arena.elapsed
	var live_m = minions_at(arena, t, u.team)
	var hold = float(u.brain.get("siege_until", -1.0)) > now
	var m_ok = live_m and (int(minion_count(arena, t, u.team)) >= int(pt.get("siege_min", 2)) or hold or not bool(info.get("is_tower", true)))
	if not bool(info.get("is_tower", true)):
		m_ok = true
	if bool(info.get("is_tower", true)) and arena.has_method("tower_backdoor_on") and not arena.tower_backdoor_on(t):
		m_ok = true   # second 水晶卫塔 (partner down): heroes hit it at full damage, no wave needed (检讨会 P4)
	var dive = false
	if not live_m:
		dive = _dive_ok(u, tb, info, pt)
	var slack = int(_num(cfg().get("finish", {}), "outnumber_slack", 1.0)) if bool(tb.push_state.get("finish", false)) and str(info["tier"]) in ["nexus", "throne"] else 0
	var outnumbered = int(info["en_h"]) > int(info["al_h"]) + slack and shadow_lord(arena, u.team) == null
	if go and (m_ok or dive) and not outnumbered and now > float(u.brain.get("push_retreat_until", -1.0)):
		if dive:
			if float(u.brain.get("dive_until", -1.0)) < now:
				tb.stats["dives"] += 1
				tb.log_event("dive", {"slot": u.slot, "tier": info["tier"], "lane": info["lane"]})
			u.brain["dive_until"] = now + 2.5
		else:
			u.brain["siege_until"] = now + 3.0
		tb.stats["siege_ticks"] += 1
		return {"mode": "objective", "target": t, "goal": t.global_position, "why": "dive" if dive else "siege"}
	return {"mode": "order", "goal": stage_goal_at(arena, u.team, info, _jitter(u)), "why": "siege_wait" if not outnumbered else "siege_hold"}


## Enemy heroes dead long enough to kill the tower before they are back (everybody near counts, 30 % damage without minions).
static func _dive_ok(u, tb, info: Dictionary, pt: Dictionary) -> bool:
	if not bool(pt.get("dive", false)):
		return false
	var dc: Dictionary = cfg().get("dive", {})
	var arena = u.arena
	if u.hp / u.max_hp < _num(dc, "hp", 0.6) or int(info["en_h"]) > 0:
		return false
	var es = _enemy_stats(tb)
	if int(es["dead"]) < int(dc.get("min_dead", 3)):
		return false
	var t = info["target"]
	var mult = float(arena.balance["tower"].get("no_minion_hero_dmg_mult", 0.3)) if arena.balance.has("tower") else 0.3
	if arena.has_method("tower_backdoor_on") and not arena.tower_backdoor_on(info["target"]):
		mult = 1.0
	var dps = 0.0
	for a in tb.allies():
		if a.distance_to(t) <= _num(dc, "team_radius", 24.0) and not (a.hp / a.max_hp < _num(dc, "hp", 0.6)):
			dps += a.atk / maxf(a.attack_interval(), 0.3)
	dps *= mult * 100.0 / (100.0 + float(t.armor))
	if dps <= 1.0:
		return false
	var travel = maxf(u.distance_to(t) - t.atk_range, 0.0) / maxf(u.current_speed(), 1.0)
	return (t.hp + maxf(t.shield, 0.0)) / dps + travel <= float(es["min_resp"]) + _num(dc, "slack", 5.0)
