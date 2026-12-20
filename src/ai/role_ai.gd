extends RefCounted
## Role plans for AI heroes (top / mid / bot laners, jungler, support). HeroAI._think asks `plan(u, tb)` after its
## fight / recall / order checks; the answer is a Dictionary {mode, goal, target?, why} or {} (= default lane farming).
## Everything tunable lives in assets/data/ai_roles.json (see docs/ai-roles.md); AI level scaling comes from `tiers`.

const AiRoles = preload("res://src/ai/ai_roles.gd")
const PushAI = preload("res://src/ai/push_ai.gd")
const FightAI = preload("res://src/ai/fight_ai.gd")

const LANERS := ["top", "mid", "bot"]
const MINION_KINDS := ["minion", "ranged_minion", "cannon", "super_minion"]


## Plan for hero `u` (AI controlled). `tb` = TeamBrain of its team.
static func plan(u, tb) -> Dictionary:
	var role = AiRoles.role_of(u)
	var tier = AiRoles.tier(u.ai_level)
	var b = u.brain
	b["neutral_ok"] = false
	var pp = PushAI.plan_priority(u, tb)   # leave tower fire, answer a defence call
	if not pp.is_empty():
		return pp
	var fp = FightAI.plan(u, tb)   # teamfight: join / group fight / retreat from a lost fight
	if not fp.is_empty():
		return fp
	if bool(tb.push_state.get("finish", false)) and not tb.push_plan.is_empty() and (tb.push_plan.get("members", []) as Array).has(u.slot):
		var fin = PushAI.plan(u, tb)   # 收尾 (检讨会 P4): the base is open, finishing it comes before objective calls and drifting
		if not fin.is_empty():
			return fin
	var oc = tb.call_for(u)
	var disc = float(tier.get("discipline", 0.85))
	if not oc.is_empty() and randf() < 0.4 + 0.6 * disc:
		var p = _plan_call(u, tb, oc)
		if not p.is_empty():
			return p
	if randf() > disc:
		return _drift(u, role)
	var sp = PushAI.plan(u, tb)   # push with the wave: group push / solo siege
	if not sp.is_empty():
		return sp
	if role != "jungle" and role != "support":
		var ja = _jungle_assist(u, tb, role)   # mid (if enabled in ai_roles.json support.jungle_assist.roles)
		if not ja.is_empty():
			return ja
	match role:
		"jungle":
			return _plan_jungle(u, tb, tier)
		"support":
			return _plan_support(u, tb, tier)
		_:
			return _plan_laner(u, tb, role, tier)


## Focus fire: the enemy hero `u` should hit (teamfight layer), `enemy` = the default pick.
static func focus_target(u, enemy, tb):
	return FightAI.pick_focus(u, tb, enemy)


## May `u` start / keep a fight against `enemy`? Laners do not chase out of their lane (unless grouped / roaming).
static func allow_fight(u, enemy, tb) -> bool:
	if FightAI.avoid(u, enemy, tb):
		return false   # lost fight / retreating: save the hero instead of feeding
	# never chase / trade under an enemy tower that has no friendly minion in range (unless diving)
	if float(u.brain.get("dive_until", -1.0)) <= u.arena.elapsed and PushAI.tower_over(u, enemy.global_position) != null:
		return false
	if float(u.brain.get("defend_until", -1.0)) > u.arena.elapsed or float(u.brain.get("siege_until", -1.0)) > u.arena.elapsed \
			or float(u.brain.get("assist_until", -1.0)) > u.arena.elapsed:
		return true
	var role = AiRoles.role_of(u)
	var leash = float(AiRoles.role_cfg(role).get("lane_leash", 99.0))
	if leash >= 90.0:
		return true
	var oc = tb.call_for(u)
	if not oc.is_empty() and str(oc["state"]) == "go":
		return true
	if not u.brain.get("roam", {}).is_empty():
		return true
	return u.arena.geo.dist_to_lane(u.lane, enemy.global_position) <= leash


# ------------------------------------------------------------------- helpers

static func _jitter(u, k: float = 1.2) -> Vector3:
	return Vector3(float((u.slot % 5) - 2) * k, 0.0, float(((u.slot / 5) + (u.slot % 3)) % 3 - 1) * k)


static func _follow(u, anchor, dist: float, why: String) -> Dictionary:
	var arena = u.arena
	var back = arena.fountain_point(u.team) - anchor.global_position
	back.y = 0.0
	back = back.normalized() if back.length() > 0.1 else Vector3(-1, 0, 0)
	var side = back.cross(Vector3.UP) * float((u.slot % 3) - 1) * 1.2
	var goal = anchor.global_position + back * minf(dist * 0.5, 2.0) + side
	return {"mode": "follow", "goal": arena.clamp_point(goal), "why": why}


static func _plan_call(u, tb, oc: Dictionary) -> Dictionary:
	var pit: Vector3 = oc["pos"]
	var unit = oc.get("unit", null)
	if str(oc["state"]) == "go" and bool(oc.get("alive", false)) and Unit.valid(unit):
		return {"mode": "objective", "target": unit, "goal": unit.global_position, "why": "call_go"}
	var stage = u.arena.clamp_point(tb.stage_point(pit) + _jitter(u))
	# laners keep farming until it is time to walk over (travel time + a margin before the spawn)
	if AiRoles.role_of(u) in LANERS and not bool(oc.get("alive", false)):
		var travel = u.distance_to_point(stage) / maxf(u.current_speed(), 1.0)
		if float(oc.get("eta", 0.0)) > travel + float(AiRoles.section("objectives").get("laner_margin", 8.0)):
			return {}
	return {"mode": "order", "goal": stage, "why": "call_stage"}


## Low-discipline behaviour: noob / pig drift around instead of playing their role.
static func _drift(u, role: String) -> Dictionary:
	var arena = u.arena
	var r = randf()
	if u.ai_level == "pig" and r < 0.35:
		var lane = randi() % arena.geo.lanes.size()
		return {"mode": "return", "goal": HeroAI._lane_goal(u, 0.0, lane), "why": "drift_lane"}
	if r < 0.6:
		return {"mode": "wander", "goal": arena.clamp_point(u.global_position + Vector3(randf_range(-9, 9), 0, randf_range(-9, 9))), "why": "drift"}
	return {}


# ------------------------------------------------------------------- laners

static func _plan_laner(u, tb, role: String, tier: Dictionary) -> Dictionary:
	var arena = u.arena
	var b = u.brain
	var rc = AiRoles.role_cfg(role)
	var ls = AiRoles.section("lane_state")
	var hp_r = u.hp / u.max_hp
	# a roam in progress
	var rm: Dictionary = b.get("roam", {})
	if not rm.is_empty():
		var ally = arena.hero_by_slot.get(rm["ally"], null)
		if arena.elapsed > float(rm["until"]) or hp_r < 0.4 or ally == null or ally.dead:
			b.erase("roam")
			b["last_roam_end"] = arena.elapsed
		else:
			return {"mode": "order", "goal": arena.clamp_point(ally.global_position + _jitter(u, 1.5)), "why": "roam"}
	# mid roams to help the side lanes once its wave is cleared
	if float(rc.get("roam", 0.0)) > 0.0 and bool(tier.get("roam_mid", false)) and bool(tb.leave_ok.get(u.slot, false)) and hp_r > 0.6 \
			and arena.elapsed - float(b.get("last_roam_end", -100.0)) > float(ls.get("roam_return_secs", 28.0)) * 1.6:
		var tgt = _roam_target(u, tb)
		if tgt != null:
			b["roam"] = {"ally": tgt.slot, "until": arena.elapsed + float(ls.get("roam_return_secs", 28.0))}
			tb.stats["roams"] += 1
			tb.log_event("roam", {"slot": u.slot, "to_lane": tgt.lane})
			return {"mode": "order", "goal": arena.clamp_point(tgt.global_position + _jitter(u, 1.5)), "why": "roam"}
	# push when the lane opponent is dead
	if hp_r > 0.6 and _opponent_dead(u, tb):
		return {"mode": "push", "goal": HeroAI._lane_goal(u, -0.1), "why": "push"}
	return {}


## Ally laner of a side lane that needs help: enemy heroes close to it, or a weak enemy laner there.
static func _roam_target(u, tb):
	var arena = u.arena
	var best = null
	var best_v = 1.0
	for a in tb.allies():
		if a == u or AiRoles.role_of(a) not in LANERS or a.lane == u.lane:
			continue
		if u.distance_to(a) > 55.0:
			continue
		var v = 0.0
		for e in tb.enemies():
			if e.global_position.distance_to(a.global_position) < 16.0:
				v += 0.8 + (1.0 - e.hp / e.max_hp)
		for e in tb.enemies():
			if e.lane == a.lane and AiRoles.role_of(e) in LANERS and e.hp / e.max_hp < 0.45 and not tb.seen_info(e.slot, 8.0).is_empty():
				v += 0.7
		v -= u.distance_to(a) / 160.0
		if v > best_v:
			best_v = v
			best = a
	return best


static func _opponent_dead(u, tb) -> bool:
	var any = false
	for e in tb.arena.heroes:
		if e.team == u.team or e.lane != u.lane or AiRoles.role_of(e) not in LANERS:
			continue
		any = true
		if not e.dead:
			return false
	return any


# ------------------------------------------------------------------- jungle

static func _camp_slots(u, enemy_side: bool = false) -> Array:
	var out = []
	for s in u.arena.slots:
		if s["kind"] != "camp":
			continue
		var side = int(s["side"])
		if enemy_side:
			if side == 1 - u.team:
				out.append(s)
		elif side == u.team or side == -1:
			out.append(s)
	return out


static func _slot_alive(s) -> bool:
	return s["unit"] != null and is_instance_valid(s["unit"]) and not s["unit"].dead


static func _plan_jungle(u, tb, tier: Dictionary) -> Dictionary:
	var arena = u.arena
	var cfg = AiRoles.section("jungle")
	var js = tb.jungle_state(u.slot)
	var hp_r = u.hp / u.max_hp
	if not u.brain.has("jinit"):   # new life (Unit.revive clears the brain): forget the old gank / counter-jungle plan
		u.brain["jinit"] = true
		js["gank"] = {}
		js["counter_until"] = 0.0
	# 1. steal an objective the enemy is fighting over
	if bool(tier.get("steal", false)) and hp_r > 0.4:
		for s in arena.slots:
			if (s["kind"] != "beast" and s["kind"] != "boss") or not _slot_alive(s):
				continue
			var o = s["unit"]
			if o.hp / o.max_hp < float(cfg.get("steal_hp_ratio", 0.45)) and Unit.valid(o.last_attacker) and o.last_attacker.team != u.team \
					and u.distance_to(o) < 40.0:
				if js.get("steal_id", -1) != o.get_instance_id():
					js["steal_id"] = o.get_instance_id()
					tb.stats["steals"] += 1
					tb.log_event("steal", {"slot": u.slot, "obj": s["kind"]})
				return {"mode": "objective", "target": o, "goal": o.global_position, "why": "steal"}
	# 2. a gank in progress
	var g: Dictionary = js["gank"]
	if not g.is_empty():
		var e = arena.hero_by_slot.get(g["target"], null)
		if e == null or e.dead or arena.elapsed - float(g["t0"]) > float(cfg.get("gank_timeout", 24.0)) or hp_r < 0.35:
			js["gank"] = {}
			js["last_gank_end"] = arena.elapsed
			js["monsters_base"] = int(u.stats["monsters"])
			tb.log_event("gank_end", {"slot": u.slot, "dead": e == null or e.dead})
		else:
			if e.visible_to(u) and u.distance_to(e) < HeroAI.SIGHT + 1.0 and (not HeroAI._under_enemy_tower(u, e) or e.hp / e.max_hp < 0.35):
				return {"mode": "fight", "target": e, "goal": e.global_position, "why": "gank"}
			var info = tb.seen_info(e.slot, 8.0)
			var gp = info["pos"] if not info.is_empty() else arena.geo.sample(int(g["lane"]), 0.55 if u.team == 0 else 0.45)
			return {"mode": "gank", "goal": arena.clamp_point(gp), "why": "gank"}
	# 3. start a gank
	var cleared = int(u.stats["monsters"]) - int(js["monsters_base"])
	if arena.elapsed >= float(cfg.get("gank_min_time", 95.0)) and u.level >= int(cfg.get("gank_min_level", 3)) \
			and hp_r >= float(cfg.get("gank_hp", 0.6)) and arena.elapsed - float(js["last_gank_end"]) >= float(cfg.get("gank_cooldown", 40.0)) \
			and cleared >= int(cfg.get("camps_before_gank", 3)):
		var pick = _pick_gank(u, tb, tier, cfg, js)
		if not pick.is_empty():
			js["gank"] = {"lane": pick["lane"], "target": pick["target"], "t0": arena.elapsed}
			js["lane_time"][pick["lane"]] = arena.elapsed
			tb.stats["gank_starts"] += 1
			tb.mark_gank(u.slot, pick["target"])
			tb.log_event("gank", {"slot": u.slot, "lane": pick["lane"], "target": pick["target"], "score": snappedf(pick["score"], 0.01)})
			return {"mode": "gank", "goal": arena.clamp_point(pick["pos"]), "why": "gank_start"}
	# 4. counter-jungle
	var cj = _plan_counter(u, tb, tier, cfg, js)
	if not cj.is_empty():
		return cj
	# 5. clear own camps along the cheapest route
	return _plan_camps(u, tb, cfg)


static func _plan_camps(u, tb, cfg: Dictionary) -> Dictionary:
	var arena = u.arena
	var best = null
	var best_cost = 1e9
	var spd = maxf(u.current_speed(), 1.0)
	for s in _camp_slots(u):
		var alive = _slot_alive(s)
		var eta = 0.0 if alive else maxf(float(s["timer"]), 0.0)
		var travel = u.distance_to_point(s["pos"]) / spd
		var cost = travel + maxf(0.0, eta - travel)   # ready camps by distance, respawning ones by their respawn time
		if alive and str(s["type"]) != "small":
			cost -= 3.0   # buff camps first
		if cost < best_cost:
			best_cost = cost
			best = s
	if best == null:
		return {}
	if _slot_alive(best):
		return {"mode": "jungle", "target": best["unit"], "goal": best["pos"], "why": "camp"}
	return {"mode": "order", "goal": best["pos"], "why": "camp_wait"}


static func _plan_counter(u, tb, tier: Dictionary, cfg: Dictionary, js: Dictionary) -> Dictionary:
	if not bool(tier.get("counter_jungle", false)):
		return {}
	var arena = u.arena
	var cj: Dictionary = cfg.get("counter_jungle", {})
	var hp_r = u.hp / u.max_hp
	var active = arena.elapsed < float(js["counter_until"])
	if not active:
		if u.level < int(cj.get("min_level", 4)) or hp_r < float(cj.get("hp", 0.7)) or arena.elapsed - float(js["last_counter"]) < float(cj.get("cooldown", 50.0)):
			return {}
		var ej = null
		for e in tb.enemies():
			if AiRoles.role_of(e) == "jungle":
				ej = e
		if ej == null:
			return {}
		var info = tb.seen_info(ej.slot, float(cj.get("seen_secs", 14.0)))
		if info.is_empty() or arena.geo.dist_to_lanes(info["pos"]) > 8.0:
			return {}   # enemy jungler not seen in a lane: do not leave the own jungle
	var best = null
	var bd = 1e9
	for s in _camp_slots(u, true):
		if not _slot_alive(s):
			continue
		var near_enemy = false
		for e in tb.enemies():
			if e.global_position.distance_to(s["pos"]) < 14.0:
				near_enemy = true
		if near_enemy:
			continue
		var d = u.distance_to_point(s["pos"])
		if d < bd:
			bd = d
			best = s
	if best == null:
		js["counter_until"] = 0.0
		return {}
	if not active:
		js["counter_until"] = arena.elapsed + float(cj.get("duration", 18.0))
		js["last_counter"] = arena.elapsed
		tb.stats["counter"] += 1
		tb.log_event("counter_jungle", {"slot": u.slot})
	return {"mode": "jungle", "target": best["unit"], "goal": best["pos"], "why": "counter"}


## Best gank {lane, target, pos, score} or {} when no lane is worth it.
static func _pick_gank(u, tb, tier: Dictionary, cfg: Dictionary, js: Dictionary) -> Dictionary:
	var arena = u.arena
	var w: Dictionary = cfg.get("gank_weights", {})
	var gs = float(tier.get("gank_skill", 0.5))
	var best = {}
	var best_score = 0.8   # threshold
	for lane in range(arena.geo.lanes.size()):
		var target = null
		var thp = 2.0
		for e in tb.enemies():
			if e.lane != lane or AiRoles.role_of(e) not in ["top", "mid", "bot", "support"]:
				continue
			var hpr = e.hp / e.max_hp
			if hpr < thp:
				thp = hpr
				target = e
		if target == null:
			continue
		var info = tb.seen_info(target.slot, 6.0)
		var seen = not info.is_empty()
		var hpr2 = float(info["hp"]) if seen else 0.7
		var s_pos = arena.geo.project(lane, target.global_position)
		var prog = s_pos if target.team == 0 else 1.0 - s_pos
		var pushed = clampf((prog - 0.4) * 3.0, 0.0, 1.0)
		var ally_near = 0.0
		for a in tb.allies():
			if a != u and a.lane == lane and AiRoles.role_of(a) in LANERS and a.global_position.distance_to(target.global_position) < 24.0:
				ally_near = 1.0
		var cd = 0.0
		if bool(tier.get("cd_aware", false)):
			var n = 0
			var down = 0
			for sk in target.skills:
				if int(sk.get("level", 0)) > 0:
					n += 1
					if float(sk["cd_left"]) > 1.0:
						down += 1
			cd = float(down) / float(maxi(n, 1))
			for sp in target.spells:
				if float(sp["cd_left"]) > 1.0:
					cd += 0.25
		var sc = (1.0 - hpr2) * float(w.get("low_hp", 1.5)) + pushed * float(w.get("pushed", 1.0)) + ally_near * float(w.get("ally_near", 0.8)) \
				+ cd * float(w.get("cd_down", 0.9)) - (0.0 if seen else float(w.get("unseen_penalty", 0.7))) \
				- u.distance_to(target) * float(w.get("dist_penalty", 0.012))
		if arena.elapsed - float(js["lane_time"].get(lane, -100.0)) < 60.0:
			sc -= float(w.get("recent_penalty", 0.8))
		if gs > 0.5 and HeroAI._under_enemy_tower(u, target):
			sc -= 0.8
		sc = sc * gs + randf() * 1.6 * (1.0 - gs)
		if sc > best_score:
			best_score = sc
			best = {"lane": lane, "target": target.slot, "pos": target.global_position, "score": sc}
	return best


# ------------------------------------------------------------------ jungle assist

## Helper visit to the jungler's camp (docs/jungle.md `jungle.assist`, ai_roles.json `support.jungle_assist`): only while the
## jungler is fighting a camp within `camp_radius`, at most `max_helpers` per camp, `visit_secs` per visit, then `cooldown`.
## Returns a jungle plan on the jungler's camp (neutral targets allowed) or {} (the caller follows / lanes instead).
static func _jungle_assist(u, tb, role: String) -> Dictionary:
	var cfg: Dictionary = AiRoles.section("support").get("jungle_assist", {})
	if cfg.is_empty() or not (role in (cfg.get("roles", []) as Array)):
		return {}
	var arena = u.arena
	var b = u.brain
	var t = arena.elapsed
	var jg = tb.ally_role("jungle")
	var camp = null
	if jg != null and jg != u and not jg.dead and jg.brain.get("mode", "") == "jungle":
		var jt = jg.brain.get("target", null)
		if Unit.valid(jt) and jt.kind == "camp" and jg.distance_to(jt) <= float(cfg.get("camp_radius", 9.0)):
			camp = jt
	var visit: Dictionary = b.get("assist_visit", {})
	if camp == null or (not visit.is_empty() and int(visit["camp"]) != camp.get_instance_id()):
		if not visit.is_empty():   # camp died / jungler moved on
			b["assist_visit"] = {}
			b["assist_next"] = t + float(cfg.get("cooldown", 22.0)) * 0.4
		if camp == null:
			return {}
		visit = {}
	if visit.is_empty():
		if t < float(b.get("assist_next", 0.0)):
			return {}
		if role == "mid" and not bool(tb.leave_ok.get(u.slot, false)):
			return {}   # the lane still needs the laner
		var helpers = 0
		for a in tb.allies():
			if a != u and not a.dead and int(a.brain.get("assist_visit", {}).get("camp", -1)) == camp.get_instance_id():
				helpers += 1
		if helpers >= int(cfg.get("max_helpers", 1)):
			return {}
		visit = {"camp": camp.get_instance_id(), "start": t}
		b["assist_visit"] = visit
	if t - float(visit["start"]) > float(cfg.get("visit_secs", 16.0)):
		b["assist_visit"] = {}
		b["assist_next"] = t + float(cfg.get("cooldown", 22.0))
		return {}
	b["neutral_ok"] = true
	if u.distance_to(camp) < 14.0:
		return {"mode": "jungle", "target": camp, "goal": camp.global_position, "why": "jungle_assist"}
	return _follow(u, jg, float(cfg.get("stay_back", 2.6)), "jungle_assist")


# ------------------------------------------------------------------ support

static func _plan_support(u, tb, tier: Dictionary) -> Dictionary:
	var arena = u.arena
	var scfg = AiRoles.section("support")
	var opener = tb.opener_of(u)
	var ocfg: Dictionary = (scfg["openers"] as Dictionary).get(opener, {})
	var rcfg: Dictionary = scfg.get("roam", {})
	var t = arena.elapsed
	var secs = float(ocfg.get("secs", 90.0))
	var adc = tb.ally_role("bot")
	var jg = tb.ally_role("jungle")
	var mid = tb.ally_role("mid")
	var hp_r = u.hp / u.max_hp
	# recall together with the marksman
	if bool(scfg.get("recall_with_adc", true)) and adc != null and adc.brain.get("mode", "") == "recall" and u.distance_to(adc) < 14.0 \
			and not arena.near_base(u) and u.gold > 350.0:
		return {"mode": "recall", "goal": arena.fountain_point(u.team), "why": "recall_with_adc"}
	# peel: a carry in trouble
	var peel = _peel_target(u, tb, float(rcfg.get("peel_hp", 0.55)))
	if peel != null and hp_r > 0.35 and not (opener == "jungle_help" and t < secs and jg != null):
		return {"mode": "fight", "target": peel, "goal": peel.global_position, "why": "peel"}
	var ob: Dictionary = u.brain.get("opener_obey", {})
	if ob.is_empty() or t > float(ob["until"]):
		ob = {"until": t + 12.0, "val": randf() < float(tier.get("opener", 0.8))}   # loyalty is re-rolled in chunks, not every think
		u.brain["opener_obey"] = ob
	var obey = bool(ob["val"])
	var follow_d = float(ocfg.get("follow_dist", 3.4))
	if t < secs and not obey:
		return {}   # a loose player: plain lane farming instead of sticking to the opener
	if t < secs:
		if opener == "jungle_help" and jg != null:
			var ja = _jungle_assist(u, tb, "support")
			if not ja.is_empty():
				return ja
			return _follow(u, jg, follow_d, "opener_jungle_help")
		if opener == "protect_adc" and adc != null:
			return _follow(u, adc, follow_d, "opener_protect_adc")
		if opener == "protect_adc" and mid != null:
			return _follow(u, mid, follow_d, "opener_protect_adc")
	# after the opener
	var t_after = t - secs
	var swap = float(rcfg.get("swap_secs", 40.0))
	var order = ["mid", "bot", "top"]
	if opener == "jungle_help" and t_after < swap and mid != null:
		return _follow(u, mid, float(rcfg.get("follow_dist", 4.2)), "then_mid")
	var idx = int(maxf(t_after, 0.0) / swap) % order.size()
	for k in range(order.size()):
		var a = tb.ally_role(order[(idx + k) % order.size()])
		if a != null and a != u:
			return _follow(u, a, float(rcfg.get("follow_dist", 4.2)), "roam_" + str(order[(idx + k) % order.size()]))
	return {}


## Enemy hero threatening a hurt / attacked ally carry near `u`.
static func _peel_target(u, tb, peel_hp: float):
	var best = null
	var bd = 1e9
	for a in tb.allies():
		if a == u or AiRoles.role_of(a) not in ["mid", "bot", "top"] or u.distance_to(a) > 22.0:
			continue
		for e in tb.enemies():
			if not e.visible_to(u):
				continue
			var d = e.global_position.distance_to(a.global_position)
			if d < 8.0 and (a.hp / a.max_hp < peel_hp or d < 5.0) and d < bd:
				bd = d
				best = e
	return best
