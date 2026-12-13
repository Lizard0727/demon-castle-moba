extends RefCounted
## Teamfight layer of the AI (docs/ai-roles.md, section "Teamfights"). Two halves:
##  * `update(tb)` (team level, every TeamBrain tick): finds the fights allies are in (damaged by heroes / towers / objectives, enemy heroes
##    close), estimates the local power balance, turns them into help requests (urgency, value) incl. "danger" pings of the player, resolves
##    finished fights (won / lost) and runs the opportunistic group fight call ("wipe": converge, flank, focus, ult combo; after a win the
##    push layer converts it into a tower, see PushAI.convert).
##  * `plan(u, tb)` / `avoid(u, tb)` / `pick_focus(...)` (hero level, asked by RoleAI / HeroAI): join a fight that is worth it
##    (distance vs fight length, win chance, role, own tower duty), retreat from a lost fight instead of feeding, play the stance
##    (front / flank / back / peel) and focus fire.
## All numbers are in assets/data/ai_roles.json -> `teamfight` (per AI level in `teamfight.levels`). No class_name: files `preload` it.

const AiRoles = preload("res://src/ai/ai_roles.gd")
const PushAI = preload("res://src/ai/push_ai.gd")

const LANERS := ["top", "mid", "bot"]
const SQUISHY := ["刺客", "射手", "法师", "治疗", "辅助", "守灯", "召唤", "控制"]


static func cfg() -> Dictionary:
	return AiRoles.section("teamfight")


static func _num(d: Dictionary, k: String, def: float) -> float:
	return float(d.get(k, def))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _tier(u) -> Dictionary:
	return AiRoles.fight_tier(u.ai_level)


# -------------------------------------------------------------------------- power

## Fight strength of a hero (see AiRoles.power).
static func power(h) -> float:
	return AiRoles.power(h)


## "front" (tank / fighter), "flank" (assassin), "back" (marksman / mage) or "peel" (support) from the hero's class string.
static func stance(h) -> String:
	var r = str(h.hero_data.get("role", ""))
	if r.contains("刺客"):
		return "flank"
	for t in ["辅助", "治疗", "守灯", "护盾"]:
		if r.contains(t):
			return "peel"
	if r.contains("坦克") or r.contains("战士") or r.contains("发起") or r.contains("近战"):
		return "front"
	if r.contains("射手") or r.contains("法师") or r.contains("召唤") or r.contains("控制"):
		return "back"
	return "front"


static func _squishy(h) -> bool:
	var r = str(h.hero_data.get("role", ""))
	for t in SQUISHY:
		if r.contains(t):
			return true
	return false


# ------------------------------------------------------------------ team level

static func _team_tier(tb) -> Dictionary:
	var best = {}
	var bh = -1.0
	for h in tb.arena.heroes:
		if h.team != tb.team or AiRoles.is_fixed(h):
			continue
		var t = AiRoles.fight_tier(h.ai_level)
		if float(t.get("help", 0.0)) > bh:
			bh = float(t.get("help", 0.0))
			best = t
	return best


static func _hostile(tb, a) -> bool:
	if not Unit.valid(a) or a.team == tb.team:
		return false
	return a.kind in ["hero", "tower", "boss", "beast"] or a.has_meta("shadow_lord")


static func _in_combat(tb, h, c: Dictionary) -> bool:
	var arena = tb.arena
	if arena.elapsed - h.last_hit_time < _num(c, "combat_secs", 3.0) and _hostile(tb, h.last_attacker):
		return true
	var rad = _num(c, "engage_radius", 13.0)
	for e in arena.heroes:
		if e.team == tb.team or e.dead:
			continue
		var info = tb.seen_info(e.slot, 1.5)
		if not info.is_empty() and _flat(info["pos"], h.global_position) <= rad:
			return true
	return false


static func update(tb) -> void:
	var arena = tb.arena
	var c = cfg()
	tb.fight_pt = _team_tier(tb)
	var fs: Dictionary = tb.fight_state
	if fs.is_empty():
		fs.merge({"next_id": 1, "prev": [], "next_wipe": 0.0})
	if float(tb.fight_pt.get("help", 0.0)) <= 0.0:
		tb.fights = []
		tb.fight_of = {}
		tb.fcall = {}
		return
	var now = arena.elapsed
	var rad = _num(c, "cluster_radius", 15.0)
	var clusters = []
	for h in tb.allies():
		if not _in_combat(tb, h, c):
			continue
		var placed = false
		for cl in clusters:
			if _flat(cl["center"], h.global_position) <= rad:
				cl["seeds"].append(h)
				var m = Vector3.ZERO
				for s in cl["seeds"]:
					m += s.global_position
				cl["center"] = m / float(cl["seeds"].size())
				placed = true
				break
		if not placed:
			clusters.append({"seeds": [h], "center": h.global_position})
	# player pings ("danger") count as help requests
	for p in arena.ping_list:
		if int(p["team"]) == tb.team and str(p["type"]) in (c.get("ping_types", ["danger"]) as Array) and now - float(p["time"]) <= _num(c, "ping_life", 15.0):
			var near = false
			for cl in clusters:
				if _flat(cl["center"], p["pos"]) <= rad:
					near = true
			if not near:
				clusters.append({"seeds": [], "center": p["pos"], "ping": true})
	var out = []
	for cl in clusters:
		var e = _eval(tb, cl, c)
		if not e.is_empty():
			out.append(e)
	# identity: carry id / start over from the previous tick, resolve the vanished ones
	var prev: Array = fs["prev"]
	var new_prev = []
	for e in out:
		var match_i = -1
		var bd = _num(c, "match_radius", 16.0)
		for i in range(prev.size()):
			var d = _flat(prev[i]["center"], e["center"])
			if d < bd:
				bd = d
				match_i = i
		if match_i >= 0:
			var pv = prev[match_i]
			prev.remove_at(match_i)
			e["id"] = pv["id"]
			e["t0"] = pv["t0"]
			e["kills0"] = pv["kills0"]
			e["max_enemies"] = maxi(int(pv["max_enemies"]), e["enemies"].size())
		else:
			e["id"] = fs["next_id"]
			fs["next_id"] += 1
			e["t0"] = now
			e["kills0"] = [arena.team_kills[tb.team], arena.team_kills[1 - tb.team]]
			e["max_enemies"] = e["enemies"].size()
			if not bool(e.get("ping", false)):
				tb.stats["fights"] += 1
		e["last"] = now
		new_prev.append(e)
	for pv in prev:
		if now - float(pv["last"]) < _num(c, "settle", 6.0):
			new_prev.append(pv)
		else:
			_resolve(tb, pv, c)
	fs["prev"] = new_prev
	tb.fights = out
	tb.fight_of = {}
	for e in out:
		for s in e["allies"]:
			tb.fight_of[s] = e
	_update_wipe(tb, fs, c)


## Fight record around a cluster: allies / enemies near, power balance, urgency, value. {} = not a fight.
static func _eval(tb, cl: Dictionary, c: Dictionary) -> Dictionary:
	var arena = tb.arena
	var center: Vector3 = cl["center"]
	var rad = _num(c, "cluster_radius", 15.0)
	var allies = []
	var a_pow = 0.0
	var min_hp = 1.0
	for h in tb.allies():
		if _flat(h.global_position, center) <= rad:
			allies.append(h.slot)
			a_pow += power(h)
			min_hp = minf(min_hp, h.hp / h.max_hp)
	var enemies = []
	var e_pow = 0.0
	for e in tb.enemies():
		var info = tb.seen_info(e.slot, 2.5)
		if not info.is_empty() and _flat(info["pos"], center) <= rad + 3.0:
			enemies.append(e.slot)
			e_pow += power(e)
	var kind = "fight"
	var obj = null
	for s in arena.slots:
		if (s["kind"] == "beast" or s["kind"] == "boss") and s["unit"] != null and is_instance_valid(s["unit"]) and not s["unit"].dead \
				and _flat(s["unit"].global_position, center) <= 12.0:
			obj = s["unit"]
	var lord = PushAI.shadow_lord(arena, 1 - tb.team)
	if lord != null and _flat(lord.global_position, center) <= 12.0:
		obj = lord
	if obj != null and (obj.hp < obj.max_hp * 0.995 or lord != null):
		e_pow += _num(c, "objective_power", 3.0) * (obj.hp / obj.max_hp)
		kind = "objective"
	if enemies.is_empty() and kind != "objective":
		return {}
	if allies.is_empty() and not bool(cl.get("ping", false)):
		return {}
	var rw = _num(c, "reinf_weight", 0.5)
	for e in tb.enemies():
		if enemies.has(e.slot):
			continue
		var info = tb.seen_info(e.slot, _num(c, "reinf_age", 6.0))
		if not info.is_empty() and _flat(info["pos"], center) <= _num(c, "reinf_radius", 30.0):
			e_pow += rw * power(e)
	var tb_cfg: Dictionary = c.get("tower_bonus", {})
	for t in arena.towers[1 - tb.team]:
		if is_instance_valid(t) and not t.dead and _flat(t.global_position, center) < t.atk_range + t.radius + 3.0:
			e_pow += _num(tb_cfg, "enemy_escorted", 0.4) if PushAI.minions_at(arena, t, tb.team) else _num(tb_cfg, "enemy_bare", 1.2)
			kind = "tower" if kind == "fight" else kind
			break
	for t in arena.towers[tb.team]:
		if is_instance_valid(t) and not t.dead and _flat(t.global_position, center) < t.atk_range + t.radius + 3.0:
			a_pow += _num(tb_cfg, "own", 0.6)
			break
	var balance = a_pow / maxf(e_pow, 0.2)
	var urgency = clampf((1.25 - balance) * 0.6 + (1.0 - min_hp) * 0.4, 0.0, 1.0)
	var value = clampf(0.25 * float(enemies.size()) + (0.4 if kind == "objective" else 0.0), 0.0, 1.0)
	var lane = arena.geo.nearest_lane(center) if arena.geo.dist_to_lanes(center) < 14.0 else -1
	return {"center": center, "allies": allies, "enemies": enemies, "a_pow": a_pow, "e_pow": e_pow, "balance": balance, "urgency": urgency,
		"value": value, "kind": kind, "lane": lane, "ping": bool(cl.get("ping", false))}


static func _resolve(tb, f: Dictionary, c: Dictionary) -> void:
	var arena = tb.arena
	if bool(f.get("ping", false)) or arena.elapsed - float(f["t0"]) < 2.0:
		return
	var dk = int(arena.team_kills[tb.team]) - int(f["kills0"][0])
	var dl = int(arena.team_kills[1 - tb.team]) - int(f["kills0"][1])
	var res = "draw"
	if dk > dl:
		res = "won"
		tb.stats["fights_won"] += 1
	elif dl > dk:
		res = "lost"
		tb.stats["fights_lost"] += 1
	tb.log_event("fight", {"res": res, "kills": dk, "deaths": dl, "enemies": f["max_enemies"], "secs": snappedf(arena.elapsed - float(f["t0"]), 0.1)})
	if res == "won" and bool(tb.fight_pt.get("convert", false)) and arena.elapsed >= _num(c.get("wipe", {}), "convert_min_time", 420.0):
		var dead = 0
		for h in arena.heroes:
			if h.team != tb.team and h.dead:
				dead += 1
		if dead >= int(_num(c.get("wipe", {}), "convert_min_dead", 3.0)):
			PushAI.convert(tb, f["center"])


# ------------------------------------------------------------------- group fight

static func _enemy_groups(tb, c: Dictionary) -> Array:
	var groups = []
	for e in tb.enemies():
		var info = tb.seen_info(e.slot, 2.0)
		if info.is_empty():
			continue
		var placed = false
		for g in groups:
			if _flat(g["center"], info["pos"]) <= 12.0:
				g["list"].append(e)
				var m = Vector3.ZERO
				for x in g["list"]:
					m += tb.seen_info(x.slot, 2.0)["pos"]
				g["center"] = m / float(g["list"].size())
				placed = true
				break
		if not placed:
			groups.append({"list": [e], "center": info["pos"]})
	return groups


static func _wipe_avail(tb, center: Vector3, wc: Dictionary) -> Array:
	var out = []
	for h in tb.allies():
		if AiRoles.is_fixed(h) or h.hp / h.max_hp < _num(wc, "hp", 0.55) or str(h.brain.get("mode", "")) == "recall":
			continue
		var oc = tb.call_for(h)
		if not oc.is_empty() and str(oc.get("state", "")) == "go":
			continue
		if h.distance_to_point(center) / maxf(h.current_speed(), 1.0) > _num(wc, "eta", 15.0):
			continue
		out.append(h)
	return out


static func _update_wipe(tb, fs: Dictionary, c: Dictionary) -> void:
	var arena = tb.arena
	var wc: Dictionary = c.get("wipe", {})
	var now = arena.elapsed
	var fc: Dictionary = tb.fcall
	if not fc.is_empty():
		_run_wipe(tb, fc, fs, wc, c)
		return
	if not bool(tb.fight_pt.get("wipe", false)) or now < float(fs["next_wipe"]) or now < _num(wc, "min_time", 300.0):
		return
	var best = {}
	var best_r = 0.0
	for g in _enemy_groups(tb, c):
		var e_pow = 0.0
		var slots = []
		for e in g["list"]:
			e_pow += power(e)
			slots.append(e.slot)
		var avail = _wipe_avail(tb, g["center"], wc)
		if avail.size() < int(_num(wc, "min", 3.0)):
			continue
		for e in tb.enemies():
			if not slots.has(e.slot):
				var info = tb.seen_info(e.slot, 8.0)
				if not info.is_empty() and _flat(info["pos"], g["center"]) <= 35.0:
					e_pow += _num(wc, "unseen_weight", 0.5) * power(e)
		for t in arena.towers[1 - tb.team]:
			if is_instance_valid(t) and not t.dead and _flat(t.global_position, g["center"]) < t.atk_range + t.radius + 3.0:
				e_pow += _num(c.get("tower_bonus", {}), "enemy_escorted", 0.4) if PushAI.minions_at(arena, t, tb.team) else _num(c.get("tower_bonus", {}), "enemy_bare", 1.2)
				break
		var a_pow = 0.0
		for h in avail:
			a_pow += power(h)
		var dead = 0
		for e in arena.heroes:
			if e.team != tb.team and e.dead:
				dead += 1
		var ratio = a_pow / maxf(e_pow, 0.2)
		if ratio >= _num(wc, "adv", 1.5) and (g["list"].size() <= avail.size() - 1 or dead >= 2) and ratio > best_r:
			best_r = ratio
			var members = []
			avail.sort_custom(func(a, b): return a.distance_to_point(g["center"]) < b.distance_to_point(g["center"]))
			for h in avail:
				members.append(h.slot)
			best = {"pos": g["center"], "enemies": slots, "members": members, "state": "stage", "t0": now, "go_t": -1.0, "ratio": ratio,
				"kills0": [arena.team_kills[tb.team], arena.team_kills[1 - tb.team]], "unseen_since": -1.0}
	if not best.is_empty():
		tb.fcall = best
		tb.stats["wipes"] += 1
		tb.log_event("wipe_call", {"enemies": best["enemies"].size(), "members": best["members"].size(), "ratio": snappedf(best_r, 0.01)})


static func _run_wipe(tb, fc: Dictionary, fs: Dictionary, wc: Dictionary, c: Dictionary) -> void:
	var arena = tb.arena
	var now = arena.elapsed
	# members still fit, enemy position and strength
	var members = []
	var a_pow = 0.0
	var ac = Vector3.ZERO
	for s in fc["members"]:
		var h = arena.hero_by_slot.get(s, null)
		if h != null and not h.dead and h.hp / h.max_hp >= _num(wc, "hp", 0.55) * 0.6 and str(h.brain.get("mode", "")) != "recall":
			members.append(s)
			a_pow += power(h)
			ac += h.global_position
	fc["members"] = members
	var alive = []
	var e_pow = 0.0
	var ec = Vector3.ZERO
	var seen_n = 0
	for s in fc["enemies"]:
		var e = arena.hero_by_slot.get(s, null)
		if e == null or e.dead:
			continue
		alive.append(s)
		e_pow += power(e)
		var info = tb.seen_info(s, 2.0)
		if not info.is_empty():
			ec += info["pos"]
			seen_n += 1
	fc["enemies_alive"] = alive
	if seen_n > 0:
		fc["pos"] = ec / float(seen_n)
		fc["unseen_since"] = -1.0
	elif float(fc["unseen_since"]) < 0.0:
		fc["unseen_since"] = now
	var why = ""
	if members.size() < 2:
		why = "no_members"
	elif alive.is_empty():
		why = "win"
	elif a_pow / maxf(e_pow, 0.2) < _num(c.get("help", {}), "lost_balance", 0.55):
		why = "lost"
	elif float(fc["unseen_since"]) >= 0.0 and now - float(fc["unseen_since"]) > _num(wc, "end_unseen", 5.0):
		why = "lost_target"
	elif now - float(fc["t0"]) > _num(wc, "max_life", 35.0):
		why = "timeout"
	if why != "":
		var dk = int(arena.team_kills[tb.team]) - int(fc["kills0"][0])
		var dead = 0
		for h in arena.heroes:
			if h.team != tb.team and h.dead:
				dead += 1
		if dk >= 2 or why == "win":
			tb.stats["wipe_wins"] += 1
		tb.log_event("wipe_end", {"why": why, "kills": dk, "dead": dead, "state": fc["state"]})
		tb.fcall = {}
		fs["next_wipe"] = now + _num(wc, "cooldown", 25.0)
		if dk >= 2 and dead >= int(_num(wc, "convert_min_dead", 3.0)) and bool(tb.fight_pt.get("convert", false)) and now >= _num(wc, "convert_min_time", 420.0):
			PushAI.convert(tb, fc["pos"])
		return
	# stage -> go: enough members at the staging point (or the staging timed out and the odds still hold)
	if fc["state"] == "stage":
		var center = ac / float(members.size())
		var stage = stage_point(fc["pos"], center, wc)
		var present = 0
		for s in members:
			if arena.hero_by_slot[s].distance_to_point(stage) <= _num(wc, "present_radius", 14.0):
				present += 1
		if present >= mini(int(_num(wc, "min", 3.0)), members.size()) or now - float(fc["t0"]) > _num(wc, "stage_timeout", 9.0):
			fc["state"] = "go"
			fc["go_t"] = now
			tb.log_event("wipe_go", {"present": present, "members": members.size()})


## Staging point of a group fight: behind the target toward the own group.
static func stage_point(target: Vector3, group_center: Vector3, wc: Dictionary) -> Vector3:
	var dir = group_center - target
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3(-1, 0, 0)
	return target + dir * _num(wc, "stage_dist", 11.0)


# ---------------------------------------------------------------------- hero level

## Enemy hero `u` should focus: low hp, squishy, hurting, crowd controlled, in reach, not under a bare tower. `hint` = the default pick.
static func pick_focus(u, tb, hint):
	var ft = _tier(u)
	var fq = float(ft.get("focus", 0.7))
	var c = cfg()
	var best = hint
	var bs = -1e9
	var reach = maxf(u.atk_range, 3.0) + 8.0
	for e in u.arena.heroes:
		if e.team == u.team or e.dead or not e.visible_to(u):
			continue
		var d = u.distance_to(e)
		if d > _num(c, "focus_radius", 14.0):
			continue
		var sc = 2.0 * (1.0 - e.hp / e.max_hp) + (1.0 if _squishy(e) else 0.0) + e.atk / 400.0 - d / reach
		if e.stun_left > 0.2 or e.has_status("root") or e.has_status("taunt"):
			sc += 0.4
		if e == hint:
			sc += 0.3
		if PushAI.tower_over(u, e.global_position) != null:
			sc -= 1.5
		sc = sc * fq + randf() * (1.0 - fq) * 1.5
		if sc > bs:
			bs = sc
			best = e
	return best


## True when `u` should not start / keep a fight with `enemy`: it is retreating, or its fight is already lost.
static func avoid(u, enemy, tb) -> bool:
	if u.arena.elapsed < float(cfg().get("help", {}).get("min_time", 0.0)):
		return false
	if float(u.brain.get("retreat_until", -1.0)) > u.arena.elapsed:
		return true
	var cl = tb.fight_of.get(u.slot, null)
	return cl != null and _lost_for(u, tb, cl, _tier(u))


static func _lost_for(u, tb, cl: Dictionary, ft: Dictionary) -> bool:
	var c = cfg()
	var hc: Dictionary = c.get("help", {})
	var bal = float(cl["balance"]) * (1.0 + (hash_noise(u.slot, int(cl["id"])) - 0.5) * 2.0 * float(ft.get("misread", 0.1)))
	if bal >= _num(hc, "lost_balance", 0.55) or (int(cl["enemies"].size()) < 2 and cl["kind"] != "objective"):
		return false
	# the tier decides once per fight whether it reads the fight right (low tiers keep feeding)
	var rolls: Dictionary = u.brain.get("dis_roll", {})
	if not rolls.has(cl["id"]):
		rolls[cl["id"]] = randf() < float(ft.get("disengage", 0.8))
		u.brain["dis_roll"] = rolls
	return bool(rolls[cl["id"]])


static func _retreat(u, tb, cl: Dictionary) -> Dictionary:
	var arena = u.arena
	var now = arena.elapsed
	if float(u.brain.get("retreat_until", -1.0)) < now:
		var seen: Dictionary = u.brain.get("ret_seen", {})
		if not seen.has(cl["id"]):
			seen[cl["id"]] = true
			u.brain["ret_seen"] = seen
			tb.stats["retreats"] += 1
	u.brain["retreat_until"] = now + 3.0
	var best = arena.fountain_point(u.team)
	var bd = u.distance_to_point(best) + 20.0
	for t in arena.towers[u.team]:
		if is_instance_valid(t) and not t.dead:
			var d = u.distance_to(t)
			if d < bd:
				bd = d
				best = t.global_position
	var toward = arena.fountain_point(u.team) - best
	toward.y = 0.0
	if toward.length() > 0.1:
		best += toward.normalized() * 3.0
	return {"mode": "order", "goal": arena.clamp_point(best), "why": "fight_retreat"}


## Teamfight plan of `u`: group fight member, retreat from a lost fight, fight in the own cluster, or help another one. {} = nothing.
static func plan(u, tb) -> Dictionary:
	var ft = _tier(u)
	if float(ft.get("help", 0.0)) <= 0.0 or u.dead:
		return {}
	var arena = u.arena
	u.brain["fight_ult"] = false
	if arena.elapsed < float(cfg().get("help", {}).get("min_time", 0.0)):
		return {}   # laning phase: openers and lane play own the first minutes
	var fc: Dictionary = tb.fcall
	if not fc.is_empty() and (fc["members"] as Array).has(u.slot):
		var p = _plan_wipe(u, tb, fc, ft)
		if not p.is_empty():
			return p
	var cl = tb.fight_of.get(u.slot, null)
	if cl != null:
		if _lost_for(u, tb, cl, ft):
			return _retreat(u, tb, cl)
		u.brain["assist_until"] = arena.elapsed + 2.5
		var foc = pick_focus(u, tb, null)
		if foc != null:
			u.brain["fight_ult"] = bool(ft.get("combo", false))
			return {"mode": "fight", "target": foc, "goal": foc.global_position, "why": "teamfight"}
		return {}
	return _plan_help(u, tb, ft)


static func _plan_wipe(u, tb, fc: Dictionary, ft: Dictionary) -> Dictionary:
	var arena = u.arena
	var wc: Dictionary = cfg().get("wipe", {})
	var now = arena.elapsed
	var ac = Vector3.ZERO
	for s in fc["members"]:
		ac += arena.hero_by_slot[s].global_position
	ac /= float(maxi(fc["members"].size(), 1))
	var st = stance(u)
	var back = {"front": 0.0, "flank": 3.0, "back": 5.0, "peel": 4.0}
	if fc["state"] == "stage":
		var sp = stage_point(fc["pos"], ac, wc)
		var dir = (sp - fc["pos"]).normalized() if _flat(sp, fc["pos"]) > 0.1 else Vector3(-1, 0, 0)
		var side = dir.cross(Vector3.UP) * float((u.slot % 3) - 1) * 2.0
		return {"mode": "order", "goal": arena.clamp_point(sp + dir * float(back[st]) + side), "why": "wipe_stage"}
	var delay = _num(wc.get("stance_delay", {}), st, 0.0)
	var go_age = now - float(fc["go_t"])
	var foc = pick_focus(u, tb, null)
	u.brain["assist_until"] = now + 2.5
	if foc == null:
		return {"mode": "order", "goal": arena.clamp_point(fc["pos"]), "why": "wipe_go"}
	if go_age < delay and u.distance_to(foc) > u.atk_range + 6.0:
		return {"mode": "order", "goal": arena.clamp_point(fc["pos"] + (ac - fc["pos"]).normalized() * 8.0), "why": "wipe_hold"}
	if st == "flank" and u.distance_to(foc) > _num(wc, "flank_dist", 10.0):
		var dir2 = foc.global_position - ac
		dir2.y = 0.0
		dir2 = dir2.normalized() if dir2.length() > 0.1 else Vector3(1, 0, 0)
		var perp = dir2.cross(Vector3.UP) * (1.0 if u.slot % 2 == 0 else -1.0)
		return {"mode": "order", "goal": arena.clamp_point(foc.global_position + dir2 * 4.0 + perp * 5.0), "why": "wipe_flank"}
	if bool(ft.get("combo", false)):
		var cc = foc.stun_left > 0.2 or foc.has_status("root") or foc.has_status("taunt") or foc.has_status("slow")
		u.brain["fight_ult"] = st != "flank" or cc or foc.hp / foc.max_hp < 0.55 or go_age > _num(wc, "combo_delay", 3.0)
	return {"mode": "fight", "target": foc, "goal": foc.global_position, "why": "wipe_go"}


static func _plan_help(u, tb, ft: Dictionary) -> Dictionary:
	var arena = u.arena
	var c = cfg()
	var hc: Dictionary = c.get("help", {})
	var now = arena.elapsed
	var role = AiRoles.role_of(u)
	var rw = _num(hc.get("role", {}), role, 0.6)
	if now < _num(hc, "min_time", 100.0) or rw <= 0.0 or u.hp / u.max_hp < _num(hc, "hp", 0.4) or str(u.brain.get("mode", "")) == "recall":
		return {}
	if not tb.call_for(u).is_empty():
		return {}   # staging / fighting for a beast or boss call comes first
	var max_eta = _num(hc, "max_eta", 16.0) * float(ft.get("help", 1.0))
	var seen: Dictionary = u.brain.get("fseen", {})
	var best = null
	var bs = -1e9
	var duty = _lane_duty(u, tb, role, hc)
	var mine = power(u)
	for cl in tb.fights:
		if (cl["allies"] as Array).has(u.slot):
			continue
		var eta = u.distance_to_point(cl["center"]) / maxf(u.current_speed(), 1.0)
		if eta > max_eta:
			continue
		var id = cl["id"]
		if not seen.has(id):
			var late = randf() < float(ft.get("late", 0.0))
			seen[id] = {"t": now, "delay": float(ft.get("react", 0.5)) * randf_range(0.8, 1.3) + (float(ft.get("late_secs", 2.0)) if late else 0.0),
				"over": randf() < float(ft.get("overcommit", 0.0))}
			u.brain["fseen"] = seen
		var sn: Dictionary = seen[id]
		if now - float(sn["t"]) < float(sn["delay"]):
			continue
		var noise = 1.0 + (hash_noise(u.slot, id) - 0.5) * 2.0 * float(ft.get("misread", 0.1))
		var after = (float(cl["a_pow"]) + mine) / maxf(float(cl["e_pow"]), 0.2) * noise
		var sticky = u.brain.get("assist", {}).get("id", -1) == id
		var need = _num(hc, "min_balance", 0.95) + _num(hc, "far_penalty", 0.5) * eta / max_eta - _num(hc, "urgency_relief", 0.3) * float(cl["urgency"]) \
				- (_num(hc, "stick", 0.2) if sticky else 0.0) + (duty if cl["kind"] != "objective" else duty * 0.5)
		if cl["kind"] == "objective":
			need -= 0.1
		need /= rw
		var ok = after >= need
		if not ok and bool(sn["over"]) and after >= _num(hc, "lost_balance", 0.55) * 0.6:
			ok = true   # low tiers overcommit
		if not ok:
			continue
		var sc = float(cl["urgency"]) * 0.5 + float(cl["value"]) * 0.3 - eta / max_eta * 0.4
		if sc > bs:
			bs = sc
			best = cl
	if best == null:
		if not u.brain.get("assist", {}).is_empty() and float(u.brain["assist"]["until"]) < now:
			u.brain["assist"] = {}
		return {}
	var a = u.brain.get("assist", {})
	if a.is_empty() or a.get("id", -1) != best["id"]:
		var counted: Dictionary = u.brain.get("assist_counted", {})
		if not counted.has(best["id"]):
			counted[best["id"]] = true
			u.brain["assist_counted"] = counted
			tb.stats["helps"] += 1
			tb.log_event("assist", {"slot": u.slot, "what": best["kind"], "balance": snappedf(best["balance"], 0.01)})
	u.brain["assist"] = {"id": best["id"], "until": now + 2.5}
	u.brain["assist_until"] = now + 2.5
	return _assist_plan(u, tb, best, ft)


## Stable pseudo-noise in 0..1 per hero and fight (misjudgement does not flicker every think).
static func hash_noise(slot: int, id: int) -> float:
	return float((slot * 7919 + id * 104729) % 1000) / 1000.0


static func _lane_duty(u, tb, role: String, hc: Dictionary) -> float:
	if not (role in LANERS):
		return 0.0
	var arena = u.arena
	for t in arena.towers[u.team]:
		if is_instance_valid(t) and not t.dead and int(t.get_meta("lane", -1)) == u.lane and t.hp / t.max_hp < 0.7:
			var en = tb._enemy_minions_near(t.global_position, 11.0)
			if en >= 3 and not PushAI.minions_at(arena, t, 1 - u.team) :
				return _num(hc, "lane_duty", 0.45)
	return 0.0


static func _assist_plan(u, tb, cl: Dictionary, ft: Dictionary) -> Dictionary:
	var arena = u.arena
	var foc = pick_focus(u, tb, null)
	if foc != null and u.distance_to(foc) <= _num(cfg(), "focus_radius", 14.0) + 2.0:
		u.brain["fight_ult"] = bool(ft.get("combo", false))
		return {"mode": "fight", "target": foc, "goal": foc.global_position, "why": "assist_fight"}
	var center: Vector3 = cl["center"]
	var from = u.global_position - center
	from.y = 0.0
	from = from.normalized() if from.length() > 0.1 else Vector3(-1, 0, 0)
	var st = stance(u)
	var off = {"front": 1.5, "flank": 7.0, "back": 6.0, "peel": 4.0}
	var dir = from
	if st == "flank":
		dir = from.rotated(Vector3.UP, deg_to_rad(65.0 if u.slot % 2 == 0 else -65.0))
	return {"mode": "order", "goal": arena.clamp_point(center + dir * float(off[st])), "why": "assist"}
