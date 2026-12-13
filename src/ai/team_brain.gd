extends RefCounted
## Per-team shared AI state ("director"): role assignment, what the team has seen of the enemy, lane states,
## the beast / boss ocall and its member list, support openers. Ticked a few times a second by HeroAI.update
## (any AI hero of the team may trigger the tick). One instance per team, stored as arena meta `ai_tb_<team>`.
## Data: assets/data/ai_roles.json. Docs: docs/ai-roles.md.

const AiRoles = preload("res://src/ai/ai_roles.gd")
const PushAI = preload("res://src/ai/push_ai.gd")
const FightAI = preload("res://src/ai/fight_ai.gd")

const TICK := 0.4
const LANER_ROLES := ["top", "mid", "bot"]

var arena = null
var team := 0
var ready := false
var last_tick := -10.0
var seen: Dictionary = {}          # enemy slot -> {pos, time, hp}
var leave_ok: Dictionary = {}      # ally slot -> bool (a laner may leave its lane now)
var ocall: Dictionary = {}          # active objective ocall, see _update_call
var abort_until := 0.0
var openers: Dictionary = {}       # support slot -> opener id
var jstate: Dictionary = {}        # jungler slot -> persistent jungle state
var rolls: Dictionary = {}         # "<kind>:<cycle>" -> bool (does the team commit to this beast / boss spawn)
var spawns: Dictionary = {"beast": 0, "boss": 0}   # spawns seen so far per kind
var _was_alive: Dictionary = {}
var lane_time: Dictionary = {}     # laner slot -> {off, total} seconds away from its lane / total outside the base
var dismissed: Dictionary = {}     # "<kind>:<cycle>" -> true once a call for it expired (no re-calling the same spawn)
var stats: Dictionary = {"calls": 0, "ping": 0, "gathers": 0, "gank_starts": 0, "gank_kills": 0, "counter": 0, "steals": 0,
	"aborts": 0, "roams": 0, "contests": 0, "pushes": 0, "defends": 0, "dives": 0, "siege_ticks": 0, "tower_kills": 0,
	"fights": 0, "fights_won": 0, "fights_lost": 0, "helps": 0, "retreats": 0, "wipes": 0, "wipe_wins": 0, "conversions": 0}
var push_state: Dictionary = {}    # push layer bookkeeping (src/ai/push_ai.gd)
var push_lanes: Dictionary = {}    # lane -> evaluation of the enemy's first attackable structure there
var push_plan: Dictionary = {}     # active group push {lane, members, lead, state, since}
var push_pt: Dictionary = {}       # push tier of the team (most aggressive AI hero)
var defend: Dictionary = {}        # active defence call {tower, lane, members, tier}
var push_last := -10.0
var fight_state: Dictionary = {}   # teamfight layer bookkeeping (src/ai/fight_ai.gd)
var fights: Array = []             # current fights of the allies [{id, center, allies, enemies, balance, urgency, kind, ...}]
var fight_of: Dictionary = {}      # ally slot -> its fight record
var fight_pt: Dictionary = {}      # teamfight tier of the team (most capable AI hero)
var fcall: Dictionary = {}         # active group fight call {pos, enemies, members, state}
var history: Array = []            # [{t, kind, ...}] state transitions (debug / tests)
var gank_marks: Array = []         # [{target_slot, time}] for gank success accounting


## The team's brain (created on first use; assigns lanes to the team's AI heroes).
static func of(p_arena, p_team: int):
	var key = "ai_tb_%d" % p_team
	if p_arena.has_meta(key):
		return p_arena.get_meta(key)
	var tb = load("res://src/ai/team_brain.gd").new()
	tb.arena = p_arena
	tb.team = p_team
	p_arena.set_meta(key, tb)
	AiRoles.apply_team(p_arena, p_team)
	tb.ready = true
	tb._pick_openers()
	return tb


func log_event(kind: String, extra: Dictionary = {}) -> void:
	var e = {"t": snappedf(arena.elapsed, 0.1), "kind": kind, "team": team}
	for k in extra.keys():
		e[k] = extra[k]
	history.append(e)
	if history.size() > 400:
		history.pop_front()


## Called every frame by each AI hero; does the real work at most every TICK seconds.
func tick() -> void:
	if arena.elapsed - last_tick < TICK:
		return
	last_tick = arena.elapsed
	_update_seen()
	_update_leave()
	_update_call()
	_update_gank_marks()
	if arena.elapsed - push_last >= PushAI.tick_secs():
		push_last = arena.elapsed
		PushAI.update(self)
	FightAI.update(self)


# --------------------------------------------------------------------- queries

func allies() -> Array:
	var out = []
	for h in arena.heroes:
		if h.team == team and not h.dead:
			out.append(h)
	return out


func enemies() -> Array:
	var out = []
	for h in arena.heroes:
		if h.team != team and not h.dead:
			out.append(h)
	return out


## Living ally holding `role` (first match), or null.
func ally_role(role: String):
	for h in arena.heroes:
		if h.team == team and not h.dead and AiRoles.role_of(h) == role:
			return h
	return null


## Last known info about an enemy hero if seen within `max_age` seconds, else {}.
func seen_info(slot: int, max_age: float) -> Dictionary:
	var s = seen.get(slot, {})
	if s.is_empty() or arena.elapsed - float(s["time"]) > max_age:
		return {}
	return s


func jungle_state(slot: int) -> Dictionary:
	if not jstate.has(slot):
		jstate[slot] = {"last_gank_end": -100.0, "monsters_base": 0, "gank": {}, "counter_until": 0.0, "last_counter": -100.0,
			"lane_time": {}, "marks": 0}
	return jstate[slot]


## Call dictionary if hero `u` is a member of the active ocall, else {}.
func call_for(u) -> Dictionary:
	if ocall.is_empty():
		return {}
	if (ocall["members"] as Array).has(u.slot):
		return ocall
	return {}


func opener_of(u) -> String:
	return str(openers.get(u.slot, "protect_adc"))


## Staging point of an objective for this team (toward the own base, outside the pit).
func stage_point(pos: Vector3) -> Vector3:
	var cfg = AiRoles.section("objectives")
	var base = arena.fountain_point(team)
	var dir = base - pos
	dir.y = 0.0
	if dir.length() < 0.1:
		dir = Vector3(-1, 0, 0)
	return arena.clamp_point(pos + dir.normalized() * float(cfg.get("stage_dist", 9.0)))


# ------------------------------------------------------------------- openers

func _kit_class(h) -> String:
	var heal = false
	for sk in h.skills:
		var r = Skills.ai_role(sk["data"])
		if r == "heal" or r == "shield":
			heal = true
	if heal:
		return "healer"
	if str(h.hero_data.get("role", "")).contains("坦克"):
		return "tank"
	return "default"


func _pick_openers() -> void:
	var cfg = AiRoles.section("support")
	var weights: Dictionary = cfg.get("kit_weights", {})
	for h in arena.heroes:
		if h.team != team or AiRoles.role_of(h) != "support":
			continue
		var forced = str(arena.get_meta("ai_force_opener", ""))
		if forced != "" and (cfg.get("openers", {}) as Dictionary).has(forced):
			openers[h.slot] = forced
			continue
		var w: Dictionary = weights.get(_kit_class(h), weights.get("default", {}))
		var rng = RandomNumberGenerator.new()
		rng.seed = int(arena.match_config.get("seed", 0)) * 131 + h.slot * 7 + 3
		var total = 0.0
		for k in w.keys():
			total += float(w[k])
		var r = rng.randf() * total
		var pick = "protect_adc"
		for k in w.keys():
			r -= float(w[k])
			if r <= 0.0:
				pick = str(k)
				break
		openers[h.slot] = pick
	for slot in openers.keys():
		log_event("opener", {"slot": slot, "opener": openers[slot]})


# ----------------------------------------------------------------------- vision

func _update_seen() -> void:
	var sight = float(arena.balance["map"].get("vision", 15.0))
	var sources = []
	for u in arena.units:
		if u.team == team and not u.dead and u.kind in ["hero", "minion", "ranged_minion", "cannon", "super_minion", "tower"]:
			sources.append(u.global_position)
	for e in arena.heroes:
		if e.team == team or e.dead:
			continue
		var p = e.global_position
		for s in sources:
			if Vector2(s.x - p.x, s.z - p.z).length() <= sight:
				seen[e.slot] = {"pos": p, "time": arena.elapsed, "hp": e.hp / e.max_hp}
				break


# ----------------------------------------------------------------- lane states

func _enemy_minions_near(p: Vector3, r: float) -> int:
	var n = 0
	for e in arena.units:
		if e.dead or e.team == team or e.team < 0:
			continue
		if e.kind in ["minion", "ranged_minion", "cannon", "super_minion"] and Vector2(e.global_position.x - p.x, e.global_position.z - p.z).length() <= r:
			n += 1
	return n


func _enemy_hero_near(p: Vector3, r: float) -> bool:
	for e in arena.heroes:
		if e.team != team and not e.dead and Vector2(e.global_position.x - p.x, e.global_position.z - p.z).length() <= r:
			return true
	return false


## Nearest living own tower of lane `lane` to point p, or null.
func _own_tower(lane: int, p: Vector3):
	var best = null
	var bd = 1e9
	for t in arena.towers[team]:
		if not is_instance_valid(t) or t.dead or int(t.get_meta("lane", -1)) != lane:
			continue
		var d = t.global_position.distance_to(p)
		if d < bd:
			bd = d
			best = t
	return best


## Share of the time a laner has spent away from its lane (outside the base), 0 when unknown.
func off_lane_ratio(slot: int) -> float:
	var e = lane_time.get(slot, {})
	if e.is_empty() or float(e["total"]) < 60.0:
		return 0.0
	return float(e["off"]) / float(e["total"])


func _update_leave() -> void:
	var ls = AiRoles.section("lane_state")
	var rad = float(ls.get("scan_radius", 11.0))
	for h in arena.heroes:
		if h.team != team:
			continue
		var role = AiRoles.role_of(h)
		var cfg = AiRoles.role_cfg(role)
		if role in LANER_ROLES and not h.dead and h.global_position.distance_to(arena.fountain_point(team)) > 22.0:
			var lt = lane_time.get(h.slot, {"off": 0.0, "total": 0.0})
			lt["total"] += TICK
			if arena.geo.dist_to_lane(h.lane, h.global_position) > float(cfg.get("lane_leash", 11.0)) - 1.0:
				lt["off"] += TICK
			lane_time[h.slot] = lt
		var ok = not h.dead and h.hp / h.max_hp >= float(cfg.get("leave_hp", 0.5))
		if ok and role in LANER_ROLES and off_lane_ratio(h.slot) > float(ls.get("max_off_lane", 0.3)):
			ok = false
		if ok and role in LANER_ROLES:
			ok = _enemy_minions_near(h.global_position, rad) <= int(ls.get("wave_clear_enemy_minions", 1))
			if ok:
				var t = _own_tower(h.lane, h.global_position)
				if t != null and (_enemy_minions_near(t.global_position, rad) > int(ls.get("tower_safe_enemy_minions", 2)) \
						or _enemy_hero_near(t.global_position, float(ls.get("enemy_hero_radius", 11.0)))):
					ok = false
			if ok and _enemy_hero_near(h.global_position, float(ls.get("enemy_hero_radius", 11.0))):
				ok = false
		leave_ok[h.slot] = ok


# ----------------------------------------------------------- objective calling

func _objectives() -> Array:
	var out = []
	for s in arena.slots:
		if s["kind"] != "beast" and s["kind"] != "boss":
			continue
		var alive = s["unit"] != null and is_instance_valid(s["unit"]) and not s["unit"].dead
		if alive and not _was_alive.get(s["kind"], false):
			spawns[s["kind"]] += 1
		_was_alive[s["kind"]] = alive
		out.append({"kind": s["kind"], "pos": s["pos"], "unit": s["unit"] if alive else null, "alive": alive,
			"eta": 0.0 if alive else maxf(float(s["timer"]), 0.0),
			"cycle": "%s:%d" % [s["kind"], spawns[s["kind"]] + (0 if alive else 1)]})
	return out


## The caller: jungler, else support, else mid (first living).
func caller():
	for r in ["jungle", "support", "mid"]:
		var h = ally_role(r)
		if h != null and not h.is_player and not h.remote_human:
			return h
	return null


func _update_call() -> void:
	var cfg = AiRoles.section("objectives")
	var cl = caller()
	if cl == null:
		_end_call("no_caller")
		return
	var tier = AiRoles.tier(cl.ai_level)
	var lead = 0.0
	if float(tier.get("call_lead", 0.0)) > 0.0:
		lead = lerpf(float(cfg.get("lead_min", 30.0)), float(cfg.get("lead_max", 45.0)), float(tier["call_lead"]))
	# pick the objective: alive, or spawning within the ocall lead
	var best = {}
	var best_score = -1.0
	for o in _objectives():
		var active = o["alive"] or (lead > 0.0 and o["eta"] <= lead)
		if not active:
			continue
		if dismissed.has(o["cycle"]):
			continue
		if not rolls.has(o["cycle"]):
			var P = AiLevels.params(cl.ai_level if cl.ai_level != "" else "normal")
			rolls[o["cycle"]] = randf() < 0.3 + 0.7 * float(P["objective"])
		var score = float(cfg["kind_priority"].get(o["kind"], 1.0)) * (1.0 if o["alive"] else 0.8)
		score -= cl.global_position.distance_to(o["pos"]) / 400.0
		if score > best_score:
			best_score = score
			best = o
	if best.is_empty() or arena.elapsed < abort_until or _base_in_danger():
		_end_call("none" if best.is_empty() else "blocked")
		return
	var kind = str(best["kind"])
	if not ocall.is_empty() and (ocall["kind"] != kind or (ocall["pos"] as Vector3).distance_to(best["pos"]) > 1.0):
		_end_call("switch")
	if ocall.is_empty():
		ocall = {"kind": kind, "pos": best["pos"], "t0": arena.elapsed, "alive_t0": -1.0, "state": "stage", "members": [],
			"caller": cl.slot, "go_t": -1.0, "unit": null, "commit": bool(rolls[best["cycle"]])}
		stats["calls"] += 1
		log_event("call", {"obj": kind, "eta": snappedf(best["eta"], 0.1), "caller": cl.slot})
		_ping(best["pos"], cl)
	ocall["unit"] = best["unit"]
	ocall["alive"] = best["alive"]
	ocall["eta"] = best["eta"]
	if best["alive"] and float(ocall["alive_t0"]) < 0.0:
		ocall["alive_t0"] = arena.elapsed
		if int(ocall.get("contest", 0)) == 0 and best["unit"].hp < best["unit"].max_hp * 0.98 and Unit.valid(best["unit"].last_attacker) \
				and best["unit"].last_attacker.team != team:
			ocall["contest"] = 1
			stats["contests"] += 1
	var life = float(cfg.get("call_life_after_spawn", 60.0)) if bool(ocall["commit"]) else float(cfg.get("no_commit_life", 8.0))
	if best["alive"] and arena.elapsed - float(ocall["alive_t0"]) > life and ocall["state"] != "go":
		dismissed[best["cycle"]] = true
		stats["aborts"] += 1
		_end_call("expired")
		return
	_update_members(kind, best, cl)
	_update_call_state(kind, best, cfg)


func _base_in_danger() -> bool:
	var tp = arena.throne_point(team)
	var n = 0
	for e in arena.heroes:
		if e.team != team and not e.dead and Vector2(e.global_position.x - tp.x, e.global_position.z - tp.z).length() < 18.0:
			n += 1
	return n >= 2


func _end_call(why: String) -> void:
	if ocall.is_empty():
		return
	log_event("call_end", {"obj": ocall["kind"], "why": why, "state": ocall["state"]})
	ocall = {}


func _ping(pos: Vector3, from) -> void:
	# only the human's team sees (and hears) calls; the enemy team calls silently
	if team == arena.player_team and not arena.is_client:
		arena.add_ping(pos, "objective", team, from.slot)
		stats["ping"] += 1


func _update_members(kind: String, o: Dictionary, cl) -> void:
	var cfg = AiRoles.section("objectives")
	var cands = []
	for h in allies():
		if h.is_player or h.remote_human:
			continue
		var role = AiRoles.role_of(h)
		if role in LANER_ROLES and not bool(ocall.get("commit", true)):
			continue
		if role in LANER_ROLES and not bool(leave_ok.get(h.slot, false)):
			# a laner already near the pit may still join
			if h.global_position.distance_to(o["pos"]) > 14.0:
				continue
		if h.hp / h.max_hp < 0.45:
			continue
		var pr = float(AiRoles.role_cfg(role).get("group_priority", 0.5)) + 0.4 * (1.0 - clampf(h.global_position.distance_to(o["pos"]) / 90.0, 0.0, 1.0))
		cands.append({"h": h, "s": pr})
	cands.sort_custom(func(a, b): return a["s"] > b["s"])
	var members = []
	var size = int((cfg.get("group_size", {}) as Dictionary).get(kind, 4))
	for c in cands:
		if members.size() >= size:
			break
		members.append(c["h"].slot)
	ocall["members"] = members


func _update_call_state(kind: String, o: Dictionary, cfg: Dictionary) -> void:
	var members: Array = ocall["members"]
	var need = int((cfg.get("min_group", {}) as Dictionary).get(kind, 3))
	var pit: Vector3 = ocall["pos"]
	var gather = float(cfg.get("gather_radius", 10.0))
	var present = 0
	var allies_pit = 0
	var enemies_pit = 0
	for h in allies():
		if h.global_position.distance_to(pit) <= 18.0:
			allies_pit += 1
	for e in enemies():
		if e.global_position.distance_to(pit) <= 18.0:
			enemies_pit += 1
	for s in members:
		var h = arena.hero_by_slot.get(s, null)
		if h != null and not h.dead and h.global_position.distance_to(pit) <= gather + 6.0:
			present += 1
	var prev = str(ocall["state"])
	var state = prev
	if not o["alive"]:
		state = "stage"
	else:
		var jg = ally_role("jungle")
		var solo = kind == "beast" and jg != null and members.has(jg.slot) and jg.level >= int(cfg.get("solo_beast_level", 7)) \
				and jg.hp / jg.max_hp >= float(cfg.get("solo_beast_hp", 0.8)) and enemies_pit == 0
		if enemies_pit >= allies_pit + int(cfg.get("abort_enemy_surplus", 2)) and prev != "go":
			abort_until = arena.elapsed + float(cfg.get("abort_cooldown", 25.0))
			stats["aborts"] += 1
			_end_call("outnumbered")
			return
		if not bool(ocall.get("commit", true)):
			state = "stage"
		elif present >= mini(need, maxi(members.size(), 1)) and (members.size() >= need or solo):
			state = "go"
		elif solo and members.has(jg.slot):
			state = "go"
		elif prev == "go" and present >= 2:
			state = "go"
		else:
			state = "stage"
	if state != prev:
		ocall["state"] = state
		log_event("call_state", {"obj": kind, "state": state, "present": present, "members": members.size()})
		if state == "go":
			ocall["go_t"] = arena.elapsed
			stats["gathers"] += 1


# ------------------------------------------------------------------ gank marks

func mark_gank(jungler_slot: int, target_slot: int) -> void:
	gank_marks.append({"target": target_slot, "time": arena.elapsed, "jg": jungler_slot})


func _update_gank_marks() -> void:
	var keep = []
	for m in gank_marks:
		var e = arena.hero_by_slot.get(m["target"], null)
		if e != null and e.dead and arena.elapsed - float(m["time"]) < 25.0:
			stats["gank_kills"] += 1
			log_event("gank_kill", {"target": m["target"], "jg": m["jg"]})
			continue
		if arena.elapsed - float(m["time"]) < 25.0:
			keep.append(m)
	gank_marks = keep
