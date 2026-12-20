class_name SkillExtG
extends RefCounted
## Batch G (PROJECT: NEXUS crossover) hero rules, docs/heroes_ext_g.md: 零界壁垒·AEGIS (aegis), 裂隙行者·RIFT (rift),
## 规则改写者·ECHO (echo). Data in assets/data/hero_roster_ext_g.json (tools/balance/heroes_g_data.py). Gameplay is host-only;
## looks are VfxExtG styles played through SkillVfx.play (mirrored online).
##
## Hooks (one line each): Skills.can_cast / cast (aim, variant, after_cast) / apply_enemy_fx (cc_mult, unmovable, on_fx_hit,
## enemy keys) / apply_self_fx (self keys); Unit (_process tick, cd rate, take_damage resist + on_damage, try_attack disarm,
## land_attack on_attack); SummonerSpells.can_cast (grounded flash); SkillProjectile (spawn, per-frame block, hit power,
## after hit, finish); AttackBolt (dome block); SkillZone (zone_tick); HeroAI._skills (ai).
##
## Keys:
##   AEGIS passive.quantum {per_pct, block, land, shield, shield_hp, decay, ooc}  meter 0-100 -> status g_oc (overclock)
##   self fx g_brace {secs, slow, reduce, keep, keep_cap, arc, pulse {range, cone, ratio, cap, fx}}
##   zone g_grav {at, fx, ground, oc_fx}; skill g_intercept {ally_r, shield, shield_hp, radius, meter}; zone g_dome {...}
##   RIFT passive.rifts {max, secs, line {width, icd, fx, mark}}; proj g_rift; skill g_phase / g_step {...}; self fx g_collapse
##   ECHO passive.data {cd_per}; skill g_rules {vector, area, ret}; self fx g_rule (cycle); enemy fx g_pause {secs, immune}
##   enemy fx g_defdown {pct, secs}; self fx g_override {secs, radius, q_cd, burst fx}

const IDS = ["aegis", "rift", "echo"]
const RULES = ["vector", "area", "return"]
const COMBOS = ["vector+area", "area+return", "vector+return"]
const RULE_NAME = {"vector": "向量改写", "area": "范围改写", "return": "回返改写", "vector+area": "向量+范围", "area+return": "范围+回返", "vector+return": "向量+回返"}
const BLUE = Color(0.22, 0.78, 1.0)
const RED = Color(1.0, 0.19, 0.19)
const VIOLET = Color(0.63, 0.31, 1.0)

static var debug := false
static var log: Array = []


static func _log(kind: String, d: Dictionary) -> void:
	if debug:
		d["k"] = kind
		log.append(d)


static func owns(u) -> bool:
	return u != null and is_instance_valid(u) and u.kind == "hero" and str(u.hero_data.get("id", "")) in IDS


static func _id(u) -> String:
	return str(u.hero_data.get("id", "")) if u != null and is_instance_valid(u) and u.kind == "hero" else ""


static func _ps(u) -> Dictionary:
	return u.hero_data.get("passive", {})


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


static func _popup(u, text: String, col: Color) -> void:
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), text, col)


static func _fx(arena, style: String, col: Color, p: Dictionary) -> void:
	SkillVfx.play(arena, style, col, p)


static func _pw(u) -> float:
	return Skills.power_of(u)


static func _key(sk) -> String:
	return str(sk.get("key", ""))


static func _slot(u, key: String) -> Variant:
	for s in u.skills:
		if str(s["data"].get("key", "")) == key:
			return s
	return null


static func _foes(u, p: Vector3, r: float, heroes_only := true) -> Array:
	var out = []
	for e in Skills.units_in_circle(u.arena, p, r):
		if e.team != u.team and not e.dead and e.is_targetable() and (not heroes_only or e.kind == "hero"):
			out.append(e)
	return out


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab = _flat(b - a)
	var ap = _flat(p - a)
	var l2 = ab.length_squared()
	if l2 < 0.0001:
		return ap.length()
	var t = clampf(ap.dot(ab) / l2, 0.0, 1.0)
	return _flat(a + ab * t).distance_to(_flat(p))


## Intersection of segments p1-p2 and q1-q2 on the ground (null when they do not cross).
static func _seg_cross(p1: Vector3, p2: Vector3, q1: Vector3, q2: Vector3) -> Variant:
	var r = Vector2(p2.x - p1.x, p2.z - p1.z)
	var s = Vector2(q2.x - q1.x, q2.z - q1.z)
	var den = r.cross(s)
	if absf(den) < 0.0001:
		return null
	var qp = Vector2(q1.x - p1.x, q1.z - p1.z)
	var t = qp.cross(s) / den
	var w = qp.cross(r) / den
	if t < 0.0 or t > 1.0 or w < 0.0 or w > 1.0:
		return null
	return Vector3(p1.x + r.x * t, 0, p1.z + r.y * t)


# =============================================================================================== hooks: Skills

## Skills.can_cast: RIFT W/R need a rift; grounded heroes cannot dash or blink.
static func can_cast(caster, slot) -> bool:
	var sk = slot["data"]
	if caster.status.has("g_pause"):
		return false
	if caster.status.has("g_grounded") and str(sk.get("action", "")) in ["dash", "blink"]:
		return false
	match _id(caster):
		"rift":
			var k = _key(sk)
			if k == "W" and float(slot.get("recast_left", 0.0)) <= 0.0:
				return rifts_of(caster).size() > 0
			if k == "R":
				return _near_rifts(caster).size() > 0
	return true


## SummonerSpells.can_cast: a grounded hero cannot flash.
static func can_spell(caster, idx: int) -> bool:
	if not caster.status.has("g_grounded") or idx < 0 or idx >= caster.spells.size():
		return true
	return str(SummonerSpells.get_spell(caster.spells[idx]["id"]).get("kind", "")) != "blink"


## Skills.cast: rewrites the aim point (AEGIS E ally lock, RIFT W picks a rift).
static func aim(caster, sk, point: Vector3) -> Vector3:
	match _id(caster):
		"aegis":
			if sk.has("g_intercept"):
				var gi = sk["g_intercept"]
				var ally = null
				var best = float(gi.get("ally_r", 2.2))
				for h in caster.arena.heroes:
					if h == caster or h.dead or h.team != caster.team:
						continue
					var d = _flat(h.global_position).distance_to(_flat(point))
					if d <= best and caster.distance_to(h) <= float(sk.get("g_reach", 9.0)):
						best = d
						ally = h
				if ally != null:
					caster.passive_state["g_icpt_ally"] = ally
					var foe = null
					var fd = 9.0
					for e in caster.arena.heroes:
						if e.team != caster.team and not e.dead and e.visible_to(caster) and ally.distance_to(e) < fd:
							fd = ally.distance_to(e)
							foe = e
					var p = _flat(ally.global_position)
					if foe != null:
						p += _flat(foe.global_position - ally.global_position).normalized() * 1.3
					sk["dash"]["dist"] = clampf(_flat(caster.global_position).distance_to(p), 1.0, float(sk.get("g_reach", 9.0)))
					return p
				caster.passive_state.erase("g_icpt_ally")
				sk["dash"]["dist"] = clampf(_flat(caster.global_position).distance_to(_flat(point)), 2.0, float(sk.get("range", 7.0)))
		"rift":
			if sk.has("g_phase"):
				var r = _nearest_rift(caster, point, float(sk.get("range", 16.0)))
				if r != null:
					caster.passive_state["g_phase_rift"] = r
					return r["pos"]
	return point


## Skills.cast (first press): a dict of the skill to use this time (overclock, rewritten rule).
static func variant(caster, slot, sk):
	match _id(caster):
		"aegis":
			if sk.has("g_intercept") and not caster.status.has("g_oc"):
				return sk.duplicate(true)   # aim() sets this cast's dash length
			if caster.status.has("g_oc") and _key(sk) in ["Q", "W", "E", "R"]:
				var v = sk.duplicate(true)
				v["g_oc"] = true
				if v.has("zone") and v["zone"].has("g_grav"):
					v["zone"]["radius"] = float(v["zone"]["radius"]) * float(v["zone"]["g_grav"].get("oc_radius", 1.25))
					v["zone"]["g_grav"]["oc"] = true
				if v.has("zone") and v["zone"].has("g_dome"):
					v["zone"]["g_dome"]["oc"] = true
				if v.get("self_fx", {}).has("g_brace"):
					v["self_fx"]["g_brace"]["oc"] = true
				return v
		"echo":
			if _key(sk) == "Q":
				var rule = str(caster.passive_state.get("g_rule", ""))
				if rule != "" and (caster.status.has("g_override") or SkillExt.meter(caster) >= 1.0):
					return _rule_skill(caster, sk, rule)
	return sk


## Skills.cast end hook.
static func after_cast(caster, slot, sk, ctx) -> void:
	if not owns(caster):
		return
	var arena = caster.arena
	var k = _key(slot["data"])
	match _id(caster):
		"aegis":
			if sk.get("g_oc", false):
				caster.status.erase("g_oc")
				SkillExt.set_meter(caster, 0.0)
				_fx(arena, "g_core_flash", BLUE, {"center": _flat(caster.global_position)})
				_log("oc_used", {"key": k})
			if sk.has("g_intercept"):
				_intercept(caster, sk, ctx)
		"rift":
			if sk.has("g_phase") and not ctx.get("recast", false) and str(sk.get("to", "")) != "origin":
				var r = caster.passive_state.get("g_phase_rift", null)
				if r != null:
					r["pos"] = _flat(ctx["origin"])   # the rift takes the old place (swap)
					r["born"] = arena.elapsed
					r["end"] = arena.elapsed + float(_ps(caster).get("rifts", {}).get("secs", 5.0))
					_fx(arena, "g_phase", RED, {"from": _flat(ctx["origin"]), "to": _flat(caster.global_position)})
					_fx(arena, "g_rift", RED, {"center": r["pos"], "dir": ctx["dir"], "dur": r["end"] - arena.elapsed})
					caster.passive_state["g_thrust"] = true
					_log("phase", {})
			if sk.has("g_step"):
				_shatter_step(caster, sk, ctx)
		"echo":
			if k == "Q":
				var rule = str(sk.get("g_rule_name", ""))
				if rule != "":
					caster.passive_state["g_rule"] = ""
					if not caster.status.has("g_override"):
						SkillExt.add_meter(caster, -1.0)
					_log("rule_fired", {"rule": rule})
				if caster.status.has("g_override"):
					slot["cd_left"] = minf(float(slot["cd_left"]), float(caster.status["g_override"].get("q_cd", 1.0)))
			if k == "E" and sk.has("g_ghost"):
				_glitch_ghost(caster, sk["g_ghost"], _flat(ctx["origin"]), ctx["power"])


## Skills.apply_enemy_fx: tenacity inside the AEGIS dome.
static func cc_mult(t) -> float:
	return 1.0 - float(t.status["g_dome_in"].get("ten", 0.0)) if t.status.has("g_dome_in") else 1.0


## Skills.apply_enemy_fx: a bracing AEGIS cannot be knocked back or pulled.
static func unmovable(t) -> bool:
	return t.status.has("g_brace")


## Skills.apply_enemy_fx: a damaging fx landed (ECHO fragments are counted by the meter's on_hit_hero; RIFT Q cd cut).
static func on_fx_hit(caster, t) -> void:
	if _id(caster) == "echo" and t.kind == "hero" and t.team != caster.team:
		_gain(caster)


static func _gain(u) -> void:
	var el = u.arena.elapsed
	if el - float(u.passive_state.get("g_gain_t", -9.0)) < float(_ps(u).get("data", {}).get("icd", 0.8)):
		return
	u.passive_state["g_gain_t"] = el
	SkillExt.add_meter(u, 1.0)
	_chips(u)


static func apply_enemy(caster, fx, t, power, cc_ok, cc_scale) -> void:
	if fx.has("g_defdown"):
		t.add_status("g_defdown", float(fx["g_defdown"]["secs"]), {"pct": float(fx["g_defdown"]["pct"])})
	if fx.has("g_pause") and cc_ok and t.kind == "hero" and not t.status.has("g_pause_imm"):
		var gp = fx["g_pause"]
		var secs = float(gp.get("secs", 0.75)) * cc_scale
		t.cancel_cast_wait(true)
		t.cancel_windup()
		t.add_status("silence", secs)
		t.add_status("g_pause", secs)
		t.add_status("g_pause_imm", float(gp.get("immune", 4.0)))
		t.arena.spawn_popup(t.global_position + Vector3(0, 3.0, 0), "错误停顿", VIOLET)
		_log("pause", {"t": t.hero_data.get("id", "")})


static func apply_self(t, fx, power, giver) -> void:
	if fx.has("g_brace"):
		_brace_start(t, fx["g_brace"], power)
	if fx.has("g_rule"):
		_cycle_rule(t)
	if fx.has("g_collapse"):
		_collapse_start(t, fx["g_collapse"], power)
	if fx.has("g_override"):
		var go = fx["g_override"]
		t.add_status("g_override", float(go.get("secs", 5.0)), {"q_cd": float(go.get("q_cd", 1.0)), "c": _flat(t.global_position),
			"r": float(go.get("radius", 6.5)), "fx": go.get("burst", {}), "p": power, "rule_i": -1})
		t.passive_state["g_rule"] = ""
		var q = _slot(t, "Q")
		if q != null:
			q["cd_left"] = minf(float(q["cd_left"]), float(go.get("q_cd", 1.0)))
		_fx(t.arena, "g_override", VIOLET, {"center": _flat(t.global_position), "radius": float(go.get("radius", 6.5)), "dur": float(go.get("secs", 5.0))})


# =============================================================================================== hooks: Unit

static func tick(u, delta: float) -> void:
	match _id(u):
		"aegis":
			_aegis_tick(u, delta)
		"rift":
			_rift_tick(u, delta)
		"echo":
			_echo_tick(u, delta)


## Unit cooldown rate multiplier for one skill slot (ECHO fragments speed up Q/W/E).
static func cd_mult(u, slot) -> float:
	if _id(u) != "echo" or _key(slot["data"]) == "R":
		return 1.0
	return 1.0 + float(_ps(u).get("data", {}).get("cd_per", 0.1)) * SkillExt.meter(u)


## Unit.take_damage: armor / magic resist multiplier (AEGIS overloaded gravity matrix).
static func resist_mult(u) -> float:
	return 1.0 - float(u.status["g_defdown"].get("pct", 0.0)) if u.status.has("g_defdown") else 1.0


static func disarmed(u) -> bool:
	return u.status.has("g_pause")


## Unit.take_damage (after the hit): AEGIS quantum charge, brace absorb record.
static func on_damage(u, source, amount: float) -> void:
	if amount <= 0.0 or _id(u) != "aegis" or source == null or not is_instance_valid(source) or source.team == u.team:
		return
	if u.status.has("g_brace"):
		var st = u.status["g_brace"]
		var red = clampf(float(st.get("reduce", 0.4)), 0.0, 0.9)
		st["absorbed"] = float(st.get("absorbed", 0.0)) + amount * red / maxf(1.0 - red, 0.1)
	var src = source.summon_owner if source.kind == "summon" and Unit.valid(source.summon_owner) else source
	if src.kind == "hero":
		var q = _ps(u).get("quantum", {})
		_charge(u, amount / maxf(u.max_hp, 1.0) * 100.0 * float(q.get("per_pct", 2.0)))


## Unit.land_attack (after the hit): ECHO fragment from a basic attack on an enemy hero.
static func on_attack(u, target) -> void:
	if _id(u) == "echo" and Unit.valid(target) and target.kind == "hero" and target.team != u.team:
		_gain(u)
	if _id(u) == "rift" and u.passive_state.get("g_thrust", false) and Unit.valid(target):
		u.passive_state["g_thrust"] = false
		_fx(u.arena, "g_line_burst", RED, {"center": _flat(target.global_position), "radius": 1.2})


# =============================================================================================== AEGIS

static func _charge(u, amt: float) -> void:
	if amt <= 0.0 or u.status.has("g_oc"):
		return
	SkillExt.add_meter(u, amt)
	if SkillExt.meter(u) >= SkillExt.meter_max(u) - 0.01:
		var q = _ps(u).get("quantum", {})
		var sh = (float(q.get("shield", 60.0)) + float(q.get("shield_hp", 0.06)) * u.max_hp) * _pw(u)
		u.shield += sh
		u.add_status("g_oc", 9999.0, {"sh": sh})
		_popup(u, "量子超频", BLUE)
		_fx(u.arena, "g_core_flash", BLUE, {"center": _flat(u.global_position)})
		_log("overclock", {"shield": sh})


static func _aegis_tick(u, delta: float) -> void:
	_reg_aegis(u)
	if u.dead:
		return
	var el = u.arena.elapsed
	if u.status.has("g_oc"):
		var st = u.status["g_oc"]
		var q = _ps(u).get("quantum", {})
		if el - float(u.last_hit_time) > float(q.get("ooc", 3.0)) and float(st.get("sh", 0.0)) > 0.0:
			var dec = minf(float(st["sh"]), float(q.get("decay", 0.1)) * float(st.get("sh0", st["sh"])) * delta)
			if not st.has("sh0"):
				st["sh0"] = st["sh"]
			st["sh"] = float(st["sh"]) - dec
			u.shield = maxf(0.0, u.shield - dec)
	if u.status.has("g_brace"):
		var b = u.status["g_brace"]
		if el - float(b.get("vfx_t", -9.0)) >= 0.5:
			b["vfx_t"] = el
			_fx(u.arena, "g_hex_shield", BLUE, {"center": _flat(u.global_position), "dir": _face(u), "radius": 1.6, "dur": 0.55})
		if float(b["left"]) <= delta * 1.5 and not b.get("done", false):
			b["done"] = true
			_brace_end(u, b)


static func _face(u) -> Vector3:
	return Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))


static func _brace_start(u, bd: Dictionary, power: float) -> void:
	var secs = float(bd.get("secs", 2.5))
	u.add_status("g_brace", secs, {"reduce": float(bd.get("reduce", 0.4)), "absorbed": 0.0, "cfg": bd, "p": power,
		"oc": bd.get("oc", false), "arc": float(bd.get("arc", 120.0)), "done": false})
	u.add_status("reduce", secs, {"pct": float(bd.get("reduce", 0.4))})
	u.add_status("g_selfslow", secs)
	u.speed_buff_mult = 1.0 - float(bd.get("slow", 0.2))
	u.speed_buff_left = secs
	_log("brace", {"oc": bd.get("oc", false)})


static func _brace_end(u, b: Dictionary) -> void:
	var bd = b.get("cfg", {})
	var absorbed = float(b.get("absorbed", 0.0))
	u.status.erase("reduce")
	if b.get("oc", false):
		var pu = bd.get("pulse", {})
		var dir = _face(u)
		var c = _flat(u.global_position)
		var fx = pu.get("fx", {}).duplicate(true)
		fx["damage"] = float(fx.get("damage", 60.0)) + minf(absorbed * float(pu.get("ratio", 0.35)), float(pu.get("cap", 260.0))) / maxf(float(b.get("p", 1.0)), 0.1)
		var hit = Skills.units_in_cone(u.arena, u, c, dir, float(pu.get("range", 5.0)), float(pu.get("cone", 100.0)))
		for e in hit:
			if e.team != u.team:
				Skills.apply_enemy_fx(u, fx, e, float(b.get("p", 1.0)), {"origin": c})
		_fx(u.arena, "g_pulse_wave", BLUE, {"from": c, "to": c + dir * float(pu.get("range", 5.0)), "width": 4.0, "dir": dir})
		u.arena.audio.play("hit_heavy", c)
		_log("pulse", {"absorbed": absorbed, "dmg": fx["damage"], "hits": hit.size()})
	else:
		var keep = minf(absorbed * float(bd.get("keep", 0.3)), float(bd.get("keep_cap", 120.0)))
		if keep >= 1.0:
			u.shield += keep
			_popup(u, "护盾 +" + str(int(keep)), BLUE)
		_log("brace_keep", {"absorbed": absorbed, "keep": keep})


## Projectile from the front of a bracing AEGIS (or entering an enemy AEGIS dome from outside) -> blocked.
static func _shield_blocks(p, pos: Vector3) -> bool:
	var arena = p.arena
	var c = p.caster
	if c == null or not is_instance_valid(c):
		return false
	for h in arena.get_meta("g_aegis", []):
		if not is_instance_valid(h) or h.dead or h.team == c.team or not h.status.has("g_brace"):
			continue
		var rel = _flat(pos - h.global_position)
		if rel.length() > 1.9 or rel.length() < 0.01:
			continue
		var face = _face(h)
		if rel.normalized().dot(face) >= cos(deg_to_rad(float(h.status["g_brace"].get("arc", 120.0)) * 0.5)):
			var b = h.status["g_brace"]
			var est = float(p.sk.get("fx", {}).get("damage", 50.0)) * float(p.power)
			b["absorbed"] = float(b.get("absorbed", 0.0)) + est
			_charge(h, float(_ps(h).get("quantum", {}).get("block", 8.0)))
			_fx(arena, "g_hex_ripple", BLUE, {"center": _flat(pos), "dir": face})
			_log("block", {"by": "shield"})
			return true
	return _dome_blocks(arena, c.team, p.origin, pos)


static func _dome_blocks(arena, team: int, from: Vector3, pos: Vector3) -> bool:
	for z in arena.get_meta("g_domes", []):
		if not is_instance_valid(z) or z.is_queued_for_deletion() or not Unit.valid(z.caster) or z.caster.team == team:
			continue
		var c = _flat(z.global_position)
		if _flat(pos).distance_to(c) <= z.radius and _flat(from).distance_to(c) > z.radius:
			_fx(arena, "g_hex_ripple", BLUE, {"center": _flat(pos), "dir": _flat(pos - c).normalized()})
			_log("block", {"by": "dome"})
			return true
	return false


static func _intercept(caster, sk, ctx) -> void:
	var gi = sk["g_intercept"]
	var dd = sk.get("dash", {})
	var from = _flat(ctx["origin"])
	var to = caster.arena.clamp_point(from + ctx["dir"] * float(dd.get("dist", 7.0)))
	var secs = maxf(from.distance_to(to) / float(dd.get("speed", 26.0)), 0.05)
	_fx(caster.arena, "g_thruster", BLUE, {"from": from, "to": to})
	var oc = sk.get("g_oc", false)
	var pw = ctx["power"]
	Skills.after(caster, secs + 0.02, func():
		if not Unit.valid(caster):
			return
		var c = _flat(caster.global_position)
		_fx(caster.arena, "g_shock_ring", BLUE, {"center": c, "radius": float(gi.get("radius", 2.6))})
		var sh = (float(gi.get("shield", 60.0)) + float(gi.get("shield_hp", 0.04)) * caster.max_hp) * pw * (1.6 if oc else 1.0)
		for h in caster.arena.heroes:
			if h.team == caster.team and not h.dead and _flat(h.global_position).distance_to(c) <= float(gi.get("ally_radius", 4.0)):
				h.shield += sh
		_charge(caster, float(gi.get("meter", 30.0)))
		var foe = null
		var fd = 8.0
		for e in caster.arena.heroes:
			if e.team != caster.team and not e.dead and caster.distance_to(e) < fd:
				fd = caster.distance_to(e)
				foe = e
		if foe != null:
			caster.face_point(foe.global_position)
		_log("intercept", {"shield": sh, "ally": caster.passive_state.get("g_icpt_ally", null) != null}))


# =============================================================================================== RIFT

static func rifts_of(u) -> Array:
	var out = []
	for r in u.arena.get_meta("g_rifts", []):
		if r["owner"] == u:
			out.append(r)
	return out


static func _near_rifts(u) -> Array:
	var reach = float(_ps(u).get("rifts", {}).get("reach", 14.0))
	return rifts_of(u).filter(func(r): return _flat(u.global_position).distance_to(r["pos"]) <= reach)


static func _nearest_rift(u, p: Vector3, rng: float) -> Variant:
	var best = null
	var bd = 1e9
	for r in rifts_of(u):
		if _flat(u.global_position).distance_to(r["pos"]) > rng:
			continue
		var d = _flat(p).distance_to(r["pos"])
		if d < bd:
			bd = d
			best = r
	return best


static func add_rift(u, pos: Vector3, dir := Vector3.RIGHT) -> void:
	var arena = u.arena
	var cfg = _ps(u).get("rifts", {})
	var all = arena.get_meta("g_rifts", [])
	var mine = rifts_of(u)
	while mine.size() >= int(cfg.get("max", 3)):
		var old = mine.pop_front()
		all.erase(old)
		_fx(arena, "g_rift_close", RED, {"center": old["pos"]})
	var n = int(u.passive_state.get("g_rift_n", 0)) + 1
	u.passive_state["g_rift_n"] = n
	var r = {"owner": u, "pos": _flat(arena.clamp_point(pos)), "born": arena.elapsed, "end": arena.elapsed + float(cfg.get("secs", 5.0)), "id": n}
	all.append(r)
	arena.set_meta("g_rifts", all)
	_fx(arena, "g_rift", RED, {"center": r["pos"], "dir": dir, "dur": float(cfg.get("secs", 5.0))})
	SkillExt.set_meter(u, float(rifts_of(u).size()))
	_log("rift", {"n": rifts_of(u).size()})


static func _remove_rift(u, r) -> void:
	var all = u.arena.get_meta("g_rifts", [])
	all.erase(r)
	SkillExt.set_meter(u, float(rifts_of(u).size()))


static func _lines(u) -> Array:
	var mine = rifts_of(u)
	var dead = u.passive_state.get("g_dead_pairs", {})
	var out = []
	for i in range(mine.size()):
		for j in range(i + 1, mine.size()):
			var key = str(mine[i]["id"]) + ":" + str(mine[j]["id"])
			if not dead.has(key):
				out.append({"a": mine[i]["pos"], "b": mine[j]["pos"], "key": key})
	return out


static func _rift_tick(u, delta: float) -> void:
	var arena = u.arena
	var el = arena.elapsed
	var all = arena.get_meta("g_rifts", [])
	for r in rifts_of(u):
		if el >= float(r["end"]):
			all.erase(r)
			_fx(arena, "g_rift_close", RED, {"center": r["pos"]})
	SkillExt.set_meter(u, float(rifts_of(u).size()))
	if u.dead:
		return
	var cfg = _ps(u).get("rifts", {}).get("line", {})
	var lines = _lines(u)
	if el - float(u.passive_state.get("g_line_vfx", -9.0)) >= 0.2:
		u.passive_state["g_line_vfx"] = el
		for ln in lines:
			_fx(arena, "g_rift_line", RED, {"from": ln["a"], "to": ln["b"], "dur": 0.25})
	if lines.is_empty():
		return
	var icd = u.passive_state.get("g_line_icd", {})
	var w = float(cfg.get("width", 0.6))
	for e in arena.units:
		if e.dead or e.team == u.team or e.team < 0 and e.kind != "camp" or not e.is_targetable():
			continue
		if not (e.kind in ["hero", "camp", "summon"] + Skills.MINION_KINDS):
			continue
		for ln in lines:
			if _seg_dist(e.global_position, ln["a"], ln["b"]) > w + e.radius:
				continue
			var k = ln["key"] + "@" + str(e.get_instance_id())
			if el < float(icd.get(k, -9.0)):
				continue
			icd[k] = el + float(cfg.get("icd", 1.5))
			Skills.apply_enemy_fx(u, cfg.get("fx", {}), e, _pw(u), {"origin": e.global_position})
			if e.kind == "hero" and not e.dead:
				var mk = cfg.get("mark", {})
				e.add_status("mark", float(mk.get("secs", 3.0)), {"bonus": float(mk.get("bonus", 0.15)), "by": u})
				e.add_status("g_exposed", float(cfg.get("reveal", 2.0)))
			_log("line_hit", {"t": e.kind})
	u.passive_state["g_line_icd"] = icd


static func _shatter_step(caster, sk, ctx) -> void:
	var gs = sk["g_step"]
	var dd = sk.get("dash", {})
	var from = _flat(ctx["origin"])
	var to = _flat(caster.arena.clamp_point(from + ctx["dir"] * float(dd.get("dist", 6.0))))
	var secs = maxf(from.distance_to(to) / float(dd.get("speed", 30.0)), 0.05)
	_fx(caster.arena, "g_lightband", RED, {"from": from, "to": to, "width": 1.4})
	var pw = ctx["power"]
	# the first rift line the path crosses detonates (at most one per cast)
	var hit_ln = null
	var cross = null
	var best = 1e9
	for ln in _lines(caster):
		var x = _seg_cross(from, to, ln["a"], ln["b"])
		if x == null:
			if _seg_dist(ln["a"], from, to) < 0.4:
				x = ln["a"]
			elif _seg_dist(ln["b"], from, to) < 0.4:
				x = ln["b"]
			else:
				continue
		var d = from.distance_to(x)
		if d < best:
			best = d
			cross = x
			hit_ln = ln
	if hit_ln != null:
		var dead = caster.passive_state.get("g_dead_pairs", {})
		dead[hit_ln["key"]] = true
		caster.passive_state["g_dead_pairs"] = dead
		var t_at = secs * clampf(best / maxf(from.distance_to(to), 0.1), 0.0, 1.0)
		var bfx = gs.get("burst", {})
		Skills.after(caster, t_at, func():
			if not Unit.valid(caster):
				return
			_fx(caster.arena, "g_line_burst", RED, {"center": cross, "radius": float(gs.get("radius", 2.5))})
			for e in Skills.units_in_circle(caster.arena, cross, float(gs.get("radius", 2.5))):
				if e.team != caster.team:
					Skills.apply_enemy_fx(caster, bfx, e, pw, {"origin": cross})
			caster.atk_timer = 0.0
			_log("detonate", {}))
	var start = from
	Skills.after(caster, secs + 0.05, func():
		if Unit.valid(caster):
			add_rift(caster, start, ctx["dir"]))


static func _collapse_start(u, cd: Dictionary, power: float) -> void:
	var rifts = _near_rifts(u)
	if rifts.is_empty():
		return
	for r in rifts:
		_fx(u.arena, "g_rift", RED, {"center": r["pos"], "dir": Vector3.RIGHT, "dur": float(cd.get("delay", 0.6)) + 0.2})
	Skills.after(u, float(cd.get("delay", 0.6)), func():
		if Unit.valid(u):
			_collapse_now(u, cd, power))


static func _collapse_now(u, cd: Dictionary, power: float) -> void:
	var arena = u.arena
	var rifts = _near_rifts(u)
	var lines = _lines(u)
	if rifts.is_empty():
		return
	var rr = float(cd.get("radius", 2.8))
	var lw = float(cd.get("line_width", 1.0))
	var tri = rifts.size() >= 3
	var cen = Vector3.ZERO
	for r in rifts:
		cen += r["pos"]
		_fx(arena, "g_collapse", RED, {"center": r["pos"], "radius": rr})
	cen /= float(rifts.size())
	var killed = false
	var hits_total = 0
	for e in arena.units.duplicate():
		if e.dead or e.team == u.team or not e.is_targetable() or not (e.kind in ["hero", "camp", "summon", "boss", "beast"] + Skills.MINION_KINDS):
			continue
		var n_r = 0
		for r in rifts:
			if _flat(e.global_position).distance_to(r["pos"]) <= rr + e.radius:
				n_r += 1
		var n_l = 0
		for ln in lines:
			if _seg_dist(e.global_position, ln["a"], ln["b"]) <= lw + e.radius:
				n_l += 1
		if n_r + n_l == 0:
			continue
		var base = cd.get("rift_fx", {}) if n_r > 0 else cd.get("line_fx", {})
		var extra = minf(float(cd.get("multi", 0.25)) * float(n_r + n_l - 1), float(cd.get("multi_cap", 0.75)))
		var inside = tri and _in_tri(e.global_position, rifts[0]["pos"], rifts[1]["pos"], rifts[2]["pos"])
		var m = 1.0 + extra + (float(cd.get("tri", 0.3)) if inside else 0.0)
		var fx = base.duplicate(true)
		for k in ["damage", "atk_ratio"]:
			if fx.has(k):
				fx[k] = float(fx[k]) * m
		var was_hero = e.kind == "hero"
		Skills.apply_enemy_fx(u, fx, e, power, {"origin": cen})
		hits_total += 1
		if inside and was_hero:
			arena.spawn_popup(e.global_position + Vector3(0, 3.0, 0), "坍缩目标", RED)
		if was_hero and e.dead:
			killed = true
	if tri:
		_fx(arena, "g_collapse", RED, {"center": cen, "radius": rr * 1.6})
	var all = arena.get_meta("g_rifts", [])
	for r in rifts_of(u):
		all.erase(r)
	u.passive_state["g_dead_pairs"] = {}
	SkillExt.set_meter(u, 0.0)
	if killed:
		for k in ["Q", "W"]:
			var s = _slot(u, k)
			if s != null:
				s["cd_left"] = 0.0
		_popup(u, "冷却重置", RED)
	_log("collapse", {"rifts": rifts.size(), "hits": hits_total, "kill": killed, "tri": tri})


static func _in_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> bool:
	var pp = Vector2(p.x, p.z)
	var s1 = Vector2(b.x - a.x, b.z - a.z).cross(pp - Vector2(a.x, a.z))
	var s2 = Vector2(c.x - b.x, c.z - b.z).cross(pp - Vector2(b.x, b.z))
	var s3 = Vector2(a.x - c.x, a.z - c.z).cross(pp - Vector2(c.x, c.z))
	return (s1 >= 0 and s2 >= 0 and s3 >= 0) or (s1 <= 0 and s2 <= 0 and s3 <= 0)


# =============================================================================================== ECHO

static func _echo_tick(u, _delta: float) -> void:
	var el = u.arena.elapsed
	var rule = str(u.passive_state.get("g_rule", ""))
	if rule != "" and not u.dead and el - float(u.passive_state.get("g_rule_vfx", -9.0)) >= 1.0:
		u.passive_state["g_rule_vfx"] = el
		_fx(u.arena, "g_rule", VIOLET, {"center": _flat(u.global_position), "mode": rule, "dur": 1.0})
	if u.status.has("g_override") and float(u.status["g_override"]["left"]) <= _delta * 1.5 and not u.status["g_override"].get("done", false):
		var go = u.status["g_override"]
		go["done"] = true
		var c = go["c"]
		_fx(u.arena, "g_glitch", VIOLET, {"center": c, "radius": float(go["r"])})
		var n = 0
		for e in Skills.units_in_circle(u.arena, c, float(go["r"])):
			if e.team != u.team:
				Skills.apply_enemy_fx(u, go.get("fx", {}), e, float(go.get("p", 1.0)), {"origin": c})
				n += 1
		u.passive_state["g_rule"] = ""
		_log("override_end", {"hits": n})


static func _chips(u) -> void:
	var el = u.arena.elapsed
	if el - float(u.passive_state.get("g_chip_t", -9.0)) < 0.3:
		return
	u.passive_state["g_chip_t"] = el
	_fx(u.arena, "g_chips", VIOLET, {"center": _flat(u.global_position)})


static func _cycle_rule(u) -> void:
	var cur = str(u.passive_state.get("g_rule", ""))
	var list = COMBOS if u.status.has("g_override") else RULES
	var i = list.find(cur)
	var nxt = ""
	if u.status.has("g_override"):
		nxt = list[(i + 1) % list.size()]   # in the ultimate it only cycles the three combos
	elif i + 1 < list.size():
		nxt = list[i + 1]   # vector -> area -> return -> off
	u.passive_state["g_rule"] = nxt
	u.passive_state["g_rule_vfx"] = -9.0
	_popup(u, RULE_NAME.get(nxt, "取消改写"), VIOLET)
	_log("rule", {"rule": nxt})


## The PRIMAL CODE dict for an armed rule (or a two-rule combo during SYSTEM OVERRIDE).
static func _rule_skill(u, sk, rule: String) -> Dictionary:
	var rs = sk.get("g_rules", {})
	var v = sk.duplicate(true)
	v.erase("g_rules")
	var pr = v.get("proj", {}).duplicate(true)
	var parts = rule.split("+")
	v["g_rule_name"] = rule
	if "vector" in parts:
		var vc = rs.get("vector", {})
		pr["homing"] = true
		pr["g_seek"] = float(vc.get("seek", 10.0))
		pr["pierce"] = false
		v["range"] = float(vc.get("range", 11.0))
		v["fx"] = v["fx"].duplicate(true)
		v["fx"]["damage"] = float(v["fx"].get("damage", 70.0)) * float(vc.get("mult", 1.1))
	if "area" in parts:
		var ar = rs.get("area", {})
		var zn = ar.get("zone", {}).duplicate(true)
		zn["g_field"] = ar.get("spawn_fx", {})
		zn["bare"] = true
		pr["end_zone"] = zn
		pr["zone_on_hit"] = "vector" in parts
		if not ("vector" in parts):
			pr["pierce"] = true
			pr["g_to_point"] = true
	if "return" in parts:
		var rt = rs.get("return", {})
		pr["g_ret"] = {"mult": float(rt.get("mult", 1.5)), "pull": float(rt.get("pull", 0.8))}
		if "vector" in parts:
			pr["pierce"] = true
			pr["g_ret_on_hit"] = true
		elif "area" in parts:
			pr["g_area_ret"] = true
		else:
			pr["boomerang"] = true
			pr["pierce"] = true
	v["proj"] = pr
	return v


static func _glitch_ghost(u, gg: Dictionary, at: Vector3, power: float) -> void:
	var secs = float(gg.get("delay", 0.6))
	_fx(u.arena, "g_glitch_ghost", VIOLET, {"center": at, "dur": secs})
	Skills.after(u, secs, func():
		if not Unit.valid(u) and not is_instance_valid(u):
			return
		_fx(u.arena, "g_glitch", VIOLET, {"center": at, "radius": float(gg.get("radius", 2.5))})
		var n = 0
		for e in Skills.units_in_circle(u.arena, at, float(gg.get("radius", 2.5))):
			if e.team != u.team:
				Skills.apply_enemy_fx(u, gg.get("fx", {}), e, power, {"origin": at})
				n += 1
		_log("ghost", {"hits": n}))


# =============================================================================================== hooks: projectiles / bolts / zones

static func proj_spawn(p, ctx) -> void:
	if p.pr.has("g_seek") and p.homing_target == null:
		var c = p.caster
		var best = null
		var bs = 1e9
		var aimp = ctx.get("point", c.global_position)
		for e in c.arena.heroes:
			if e.team == c.team or e.dead or not e.is_targetable() or not e.visible_to(c):
				continue
			if c.distance_to(e) > float(p.pr["g_seek"]):
				continue
			var score = e.hp / maxf(e.max_hp, 1.0) - (0.25 if float(e.atk_range) > 3.0 else 0.0) + _flat(e.global_position).distance_to(_flat(aimp)) * 0.03
			if score < bs:
				bs = score
				best = e
		p.homing_target = best
		if best != null:
			p.max_range = maxf(p.max_range, c.distance_to(best) + 2.0)
	if p.pr.get("g_to_point", false):
		p.max_range = clampf(float(ctx.get("dist", p.max_range)), 2.0, p.max_range)
	if p.pr.has("g_rift"):
		p.set_meta("g_rift_done", false)


## SkillProjectile._process: true when the projectile was stopped (an AEGIS shield / dome).
static func proj_blocked(p) -> bool:
	if p.returning and p.pr.has("g_ret"):
		return false
	if not p.arena.has_meta("g_aegis") and not p.arena.has_meta("g_domes"):
		return false
	if _shield_blocks(p, p.global_position):
		p._done = true
		p.queue_free()
		return true
	return false


static func bolt_blocked(b) -> bool:
	if not b.arena.has_meta("g_domes") or b.visual_only or not is_instance_valid(b.attacker):
		return false
	if not b.has_meta("g_from"):
		b.set_meta("g_from", b.global_position)
	return _dome_blocks(b.arena, b.attacker.team, b.get_meta("g_from"), b.global_position)


static func proj_power(p, power: float) -> float:
	if p.returning and p.pr.has("g_ret"):
		return power * float(p.pr["g_ret"].get("mult", 1.5))
	return power


static func proj_hit(p, u) -> void:
	var pr = p.pr
	if pr.has("g_ret") and p.returning and Unit.valid(u) and Unit.valid(p.caster) and not (u.kind in ["boss", "beast"]):
		var to_c = _flat(p.caster.global_position - u.global_position)
		var d = maxf(0.0, to_c.length() - 1.5)
		if d > 0.1:
			u.displace(to_c.normalized() * minf(float(pr["g_ret"].get("pull", 0.8)), d), 0.2)
	if pr.get("g_ret_on_hit", false) and not p.returning and u == p.homing_target:
		p.returning = true
		p.homing_target = null
		p.travelled = 0.0
		var keep = u.get_instance_id()
		p.hit_ids.clear()
		p.hit_ids[keep] = true
	if pr.has("g_rift") and not p.get_meta("g_rift_done", true) and u.kind == "hero":
		p.set_meta("g_rift_done", true)
		add_rift(p.caster, _flat(u.global_position) + p.dir * float(pr["g_rift"].get("behind", 1.5)), p.dir)
		if u.status.has("mark") and u.status["mark"].get("by", null) == p.caster:
			var s = _slot(p.caster, "Q")
			if s != null:
				s["cd_left"] = maxf(0.0, float(s["cd_left"]) - float(pr["g_rift"].get("cd_cut", 1.5)))
	if p.sk.has("g_rule_name") or pr.get("g_code", false):
		_fx(p.arena, "g_data_hit", VIOLET, {"center": _flat(u.global_position)})


static func proj_end(p, pos: Vector3) -> void:
	var pr = p.pr
	if pr.has("g_rift") and not p.get_meta("g_rift_done", true) and Unit.valid(p.caster):
		p.set_meta("g_rift_done", true)
		add_rift(p.caster, pos, p.dir)
	if pr.get("g_area_ret", false) and pr.has("end_zone") and Unit.valid(p.caster):
		var caster = p.caster
		var sk = p.sk.duplicate(true)
		var zd = float(pr["end_zone"].get("duration", 2.0))
		var pw = p.power
		var start = _flat(pos)
		Skills.after(caster, zd, func():
			if not Unit.valid(caster):
				return
			var dir = _flat(caster.global_position - start)
			if dir.length() < 0.5:
				return
			var rs = sk.duplicate(true)
			rs["range"] = dir.length()
			rs["proj"] = {"speed": float(sk.get("proj", {}).get("speed", 20.0)), "pierce": true, "g_ret": pr["g_ret"]}
			var rp = SkillProjectile.spawn(caster.arena, caster, start - dir.normalized() * 0.8, dir.normalized(), rs, {"power": pw})
			rp.returning = true
			_log("area_return", {}))


static func zone_tick(z, delta: float) -> void:
	var zz = z.z
	var arena = z.arena
	if not Unit.valid(z.caster):
		return
	var c = _flat(z.global_position)
	if zz.has("g_grav"):
		var g = zz["g_grav"]
		if z.age <= delta * 1.5:
			_fx(arena, "g_gravity_grid", BLUE, {"center": c, "radius": z.radius, "dur": z.duration, "collapse_at": float(g.get("at", 1.5))})
		for e in _foes(z.caster, c, z.radius, false):
			e.add_status("g_grounded", float(g.get("ground", 0.6)))
		if z.age >= float(g.get("at", 1.5)) and not z.has_meta("g_done"):
			z.set_meta("g_done", true)
			_fx(arena, "g_gravity_pulse", BLUE, {"center": c, "radius": z.radius})
			var n = 0
			for e in _foes(z.caster, c, z.radius, false):
				if not (e.kind in ["boss", "beast"]) and not e.has_status("cc_immune"):
					var to_c = c - _flat(e.global_position)
					if to_c.length() > 0.4:
						e.displace(to_c * 0.85, 0.2)
				var fx = g.get("fx", {}).duplicate(true)
				if g.get("oc", false):
					fx.merge(g.get("oc_fx", {}), true)
				Skills.apply_enemy_fx(z.caster, fx, e, z.power, {"origin": c})
				n += 1
			_log("grav_collapse", {"hits": n, "oc": g.get("oc", false)})
	if zz.has("g_dome"):
		var dm = zz["g_dome"]
		if z.age <= delta * 1.5:
			var list = arena.get_meta("g_domes", []).filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion())
			list.append(z)
			arena.set_meta("g_domes", list)
			_fx(arena, "g_dome", BLUE, {"center": c, "radius": z.radius, "dur": z.duration})
			if dm.get("oc", false):
				_fx(arena, "g_dome_push", BLUE, {"center": c, "radius": z.radius})
				for e in _foes(z.caster, c, z.radius + 1.0, false):
					if not (e.kind in ["boss", "beast"]):
						var away = _flat(e.global_position) - c
						var d = away.length()
						var dirv = away / d if d > 0.05 else Vector3.RIGHT
						e.displace(dirv * maxf(0.5, z.radius + 1.5 - d), 0.25)
				_log("dome_push", {})
		for h in arena.heroes:
			if h.team == z.caster.team and not h.dead and _flat(h.global_position).distance_to(c) <= z.radius:
				h.add_status("g_dome_in", 0.3, {"ten": float(dm.get("tenacity", 0.3))})
	if zz.has("g_field"):
		if z.age <= delta * 1.5:
			_fx(arena, "g_data_field", VIOLET, {"center": c, "radius": z.radius, "dur": z.duration})
			var sf = zz["g_field"]
			for e in _foes(z.caster, c, z.radius, false):
				Skills.apply_enemy_fx(z.caster, sf, e, z.power, {"origin": c})
			_log("field", {})


## Registers an AEGIS for the cheap projectile checks (Unit tick).
static func _reg_aegis(u) -> void:
	var list = u.arena.get_meta("g_aegis", [])
	if not (u in list):
		list = list.filter(func(x): return is_instance_valid(x))
		list.append(u)
		u.arena.set_meta("g_aegis", list)


# =============================================================================================== AI

static func ai(u, i: int, sk: Dictionary, focus) -> int:
	var slot = u.skills[i]
	var key = str(slot["data"].get("key", ""))
	var fight = focus != null and Unit.valid(focus) and focus.kind == "hero"
	var hp_r = u.hp / maxf(u.max_hp, 1.0)
	match _id(u):
		"aegis":
			match key:
				"Q":
					var near = _foes(u, u.global_position, 7.5).size()
					if near == 0 or (hp_r > 0.85 and near < 2 and not u.status.has("g_oc")):
						return -1
					if fight:
						u.face_point(focus.global_position)
					u.cast_skill(i, focus.global_position if fight else u.global_position + _face(u))
					return 1
				"W":
					if not fight or u.distance_to(focus) > float(sk.get("range", 8.0)) + 1.0:
						return -1
					u.cast_skill(i, focus.global_position)
					return 1
				"E":
					var best = null
					var br = 0.6
					for h in u.arena.heroes:
						if h == u or h.dead or h.team != u.team or u.distance_to(h) > 8.0:
							continue
						var r = h.hp / maxf(h.max_hp, 1.0)
						if r < br and _foes(u, h.global_position, 6.0).size() > 0:
							br = r
							best = h
					if best != null:
						u.cast_skill(i, best.global_position)
						return 1
					var mates = 0
					for h in u.arena.heroes:
						if h != u and h.team == u.team and not h.dead and h.distance_to(focus) < 8.0:
							mates += 1
					if fight and mates >= 1 and u.distance_to(focus) > 3.0 and u.distance_to(focus) < 7.5 and hp_r > 0.4:
						u.cast_skill(i, focus.global_position)
						return 1
					return -1
				"R":
					var foes = _foes(u, u.global_position, 6.0).size()
					var allies = 0
					var low = false
					for h in u.arena.heroes:
						if h.team == u.team and not h.dead and u.distance_to(h) <= 5.0:
							allies += 1
							low = low or h.hp / maxf(h.max_hp, 1.0) < 0.4
					if foes >= 1 and (allies >= 3 or (allies >= 2 and low) or foes >= 3):
						u.cast_skill(i, u.global_position)
						return 1
					return -1
		"rift":
			match key:
				"Q":
					if focus == null or u.distance_to(focus) > float(sk.get("range", 7.0)) + 0.5:
						return -1
					u.cast_skill(i, focus.global_position)
					return 1
				"W":
					if float(slot.get("recast_left", 0.0)) > 0.0:
						if hp_r < 0.45 or (fight and focus.hp / maxf(focus.max_hp, 1.0) > hp_r + 0.3):
							u.cast_skill(i, u.global_position)
							return 1
						return -1 if float(slot["recast_left"]) > 0.3 else 0
					if not fight:
						return -1
					var r = _nearest_rift(u, focus.global_position, float(sk.get("range", 16.0)))
					if r == null or _flat(focus.global_position).distance_to(r["pos"]) > 3.5 or u.distance_to(focus) < 2.5:
						return -1
					u.cast_skill(i, r["pos"])
					return 1
				"E":
					if not fight or u.distance_to(focus) > 7.0:
						return -1
					var lines = _lines(u)
					for ln in lines:
						var mid = (ln["a"] + ln["b"]) * 0.5
						var tgt = focus.global_position
						if _seg_cross(_flat(u.global_position), _flat(u.global_position) + _flat(tgt - u.global_position).normalized() * 6.0, ln["a"], ln["b"]) != null:
							u.cast_skill(i, tgt)
							return 1
						if _flat(u.global_position).distance_to(mid) < 5.0:
							u.cast_skill(i, mid + _flat(mid - u.global_position).normalized() * 2.0)
							return 1
					if u.distance_to(focus) > u.atk_range + 1.0 or hp_r < 0.4:
						u.cast_skill(i, focus.global_position if hp_r >= 0.4 else u.global_position + _flat(u.global_position - focus.global_position).normalized() * 6.0)
						return 1
					return -1
				"R":
					var n = 0
					var lw = float(_ps(u).get("rifts", {}).get("line", {}).get("width", 0.6)) + 0.6
					for e in u.arena.heroes:
						if e.team == u.team or e.dead:
							continue
						var hit = false
						for r in _near_rifts(u):
							if _flat(e.global_position).distance_to(r["pos"]) <= 2.6:
								hit = true
						for ln in _lines(u):
							if _seg_dist(e.global_position, ln["a"], ln["b"]) <= lw:
								hit = true
						if hit:
							n += 1
					if n >= 2 or (n >= 1 and fight and focus.hp / maxf(focus.max_hp, 1.0) < 0.55):
						u.cast_skill(i, u.global_position)
						return 1
					return -1
		"echo":
			match key:
				"W":
					if not fight or u.distance_to(focus) > 11.0:
						return -1
					var q = _slot(u, "Q")
					if q == null or float(q["cd_left"]) > 1.0:
						return -1
					var want = _want_rule(u, focus)
					if str(u.passive_state.get("g_rule", "")) == want:
						return -1
					u.cast_skill(i, u.global_position)
					return 1
				"Q":
					var rule = str(u.passive_state.get("g_rule", ""))
					if rule == "" and fight and SkillExt.meter(u) >= 1.0 and Skills.can_cast(u, 1) and not u.status.has("g_override"):
						return -1   # arm a rule first
					if focus == null:
						return -1
					var rng = 11.0 if "vector" in rule else float(sk.get("range", 9.0))
					if u.distance_to(focus) > rng:
						return -1
					var aimp = focus.global_position
					if "area" in rule and not ("vector" in rule):
						aimp = focus.global_position + _flat(focus.velocity) * 0.4
					u.cast_skill(i, aimp)
					return 1
				"E":
					if not fight:
						return -1
					var d = u.distance_to(focus)
					if hp_r < 0.45 and d < 5.0:
						u.cast_skill(i, u.global_position + _flat(u.global_position - focus.global_position).normalized() * 5.0)
						return 1
					if focus.is_casting() or (d < 3.0 and hp_r < 0.8):
						u.cast_skill(i, u.global_position + _flat(u.global_position - focus.global_position).normalized().rotated(Vector3.UP, 0.8) * 5.0)
						return 1
					return -1
				"R":
					var foes = _foes(u, u.global_position, 8.0).size()
					if foes >= 2 or (fight and u.distance_to(focus) < 8.5 and (focus.hp / maxf(focus.max_hp, 1.0) < 0.7 or hp_r > 0.6)):
						u.cast_skill(i, u.global_position)
						return 1
					return -1
	return 0


static func _want_rule(u, focus) -> String:
	var d = u.distance_to(focus)
	var many = _foes(u, focus.global_position, 3.0).size() >= 2
	if u.status.has("g_override"):
		var cur = str(u.passive_state.get("g_rule", ""))
		var i = COMBOS.find(cur)
		return COMBOS[(i + 1) % COMBOS.size()] if cur != "" else ("vector+area" if many else "vector+return")
	if many or focus.has_status("slow") or focus.has_status("root") or focus.stun_left > 0.0:
		return "area"
	if d > 8.0 or focus.hp / maxf(focus.max_hp, 1.0) < 0.35:
		return "vector"
	return "return"
