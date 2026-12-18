class_name SkillExt
extends RefCounted
## Skill engine primitives v4 (docs/skill-schema.md "v4 primitives"), added with the batch-D heroes (docs/heroes_ext_d.md,
## 廷达罗斯 / 哈斯塔) but generic and data-driven like the rest of Skills. Everything here runs on the host only, except the
## *_look / bar_ratio / apply_net / on_event helpers, which are cosmetic and also run on online clients (ClientArena).
##
## Hooks (one line each) live in: Skills.cast / _dash / _blink / _burst / _zone / apply_enemy_fx / apply_self_fx / _hit_set /
## find_hero / on_hurt, SkillProjectile (prism bounce, on-hit), SkillZone._apply (disguise absorb), Unit (_process tick,
## displacement clamp, try_attack, attack_interval, deal_damage pen, move_toward_point confusion, visible_to, bars),
## Arena.update_vision (form sight), SummonerSpells flash (prey), HeroAI (hints), NetSnapshot / ClientArena (net state).
##
## Primitives:
##   passive type "meter"   {meter: {max, on_attack?, on_hit?, on_hit_hero?, decay?, decay_delay?, label, color},
##                           forms?: [{at, name, range_mult?, atk_speed?, sight_mult?, attack_pen?, split?: {count, range, speed, width, fx}}],
##                           full_attack?: {fx}  (next basic attack at a full meter: fx lands, meter resets),
##                           active?: {kind: "disguise", ooc, secs, cd, absorb_mult, absorb_min, break_meter, refresh: ["Q"]}}
##   dash.phase {extra, look, haste?}   smart wall phasing (map_terrain obstacles)       dash.leave {summon spec}  puppet left behind
##   blink to "edge" (caster's max attack range from the target) | "behind" (just past the target, fx on it) | "puppet" (swap with own puppet)
##   skill "target_status": only a target carrying that status from the caster is valid;   skill "prey_sense": {radius, secs}
##   skill "lockon": true  (movement only onto a locked target: exempt from the one-dash/blink kit rule)
##   skill "twin": {both_fx}  burst replayed at each own puppet; enemies hit by caster AND puppet also get both_fx
##   zone "prism": {reach, mult, max}  basic-attack bolts with proj.prism entering it bounce between enemy heroes (x mult each)
##   enemy fx: missing_hp (ratio of missing hp, cap 2000), confuse {secs, then?: fx}, curse {secs, ratio, illusion?}
##   self fx: meter {add|set}, reset_cd [keys], barrage {secs, rate, range, speed?, fx, on_hit?}, decoys {count, secs, hp, spread, style},
##            ambush {secs, summon?}, detonate (curses of the caster explode now)

const STRUCTS = ["tower", "seal", "throne"]
const CC_NAMES = ["confuse", "curse"]

## Debug log for tests (prism bounces, detonations, absorbs). Only filled while `debug` is true.
static var debug := false
static var log: Array = []


static func _log(kind: String, d: Dictionary) -> void:
	if debug:
		d["k"] = kind
		log.append(d)


# =============================================================================================== meters / forms

## Meter config of a hero's `meter` passive ({} for any other unit).
static func meter_cfg(u) -> Dictionary:
	if u == null or u.kind != "hero":
		return {}
	var ps = u.hero_data.get("passive", null)
	if ps == null or str(ps.get("type", "")) != "meter":
		return {}
	return ps.get("meter", {})


static func meter(u) -> float:
	return float(u.passive_state.get("x_meter", 0.0))


static func meter_max(u) -> float:
	return float(meter_cfg(u).get("max", 100.0))


static func set_meter(u, v: float) -> void:
	var cfg = meter_cfg(u)
	if cfg.is_empty():
		return
	var old = meter(u)
	var nv = clampf(v, 0.0, float(cfg.get("max", 100.0)))
	u.passive_state["x_meter"] = nv
	if nv > old:
		u.passive_state["x_meter_t"] = u.arena.elapsed
	_check_form(u)


static func add_meter(u, dv: float) -> void:
	set_meter(u, meter(u) + dv)


## Active form (entry of passive.forms with the highest `at` <= meter); {} without forms.
static func form(u) -> Dictionary:
	return form_at(u, meter(u))


static func form_at(u, m: float) -> Dictionary:
	var best = {}
	if u == null or u.kind != "hero":
		return best
	var ps = u.hero_data.get("passive", {})
	if str(ps.get("type", "")) != "meter":
		return best
	if ps.has("dual"):   # v5: switched forms (SkillForm), not meter thresholds
		return SkillForm.form_cfg(u)
	for f in ps.get("forms", []):
		if m >= float(f.get("at", 0.0)) and (best.is_empty() or float(f.get("at", 0.0)) >= float(best.get("at", 0.0))):
			best = f
	return best


static func _check_form(u) -> void:
	var f = form(u)
	if f.is_empty():
		return
	var nm = str(f.get("name", ""))
	u.atk_range = float(u.base_stats.get("range", u.atk_range)) * float(f.get("range_mult", 1.0))
	if u.passive_state.get("x_form", "") == nm:
		return
	var first = not u.passive_state.has("x_form")
	u.passive_state["x_form"] = nm
	if first:
		return
	var col = Color.html(str(meter_cfg(u).get("color", "#c0a0ff")))
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), nm, col)
	PixelFx.play(u.arena, "poof", u.global_position, {"scale": 0.7, "minor": true})


## Extra attack speed of the current form (Unit.attack_interval).
static func atk_speed_bonus(u) -> float:
	if u.kind != "hero" or u.passive_state.is_empty():
		return 0.0
	return float(form(u).get("atk_speed", 0.0))


## Extra armor penetration of basic attacks in the current form (Unit.deal_damage).
static func attack_pen(u, from_skill: bool, dmg_type: String) -> float:
	if from_skill or dmg_type != "phys" or u.kind != "hero" or u.passive_state.is_empty():
		return 0.0
	return float(form(u).get("attack_pen", 0.0))


## Sight radius multiplier (Arena.update_vision): a form can shrink the hero's own sight; allies still share theirs.
static func sight_mult(u) -> float:
	if u.kind != "hero" or u.passive_state.is_empty():
		return 1.0
	return float(form(u).get("sight_mult", 1.0))


# =============================================================================================== per-frame tick (host)

## Unit._process hook for heroes: meter decay, form range, barrage missiles, disguise expiry, decoy movement.
static func tick(u, delta: float) -> void:
	var cfg = meter_cfg(u)
	if not cfg.is_empty():
		var dec = float(cfg.get("decay", 0.0))
		if dec > 0.0 and meter(u) > 0.0 and u.arena.elapsed - float(u.passive_state.get("x_meter_t", -100.0)) > float(cfg.get("decay_delay", 3.0)):
			set_meter(u, meter(u) - dec * delta)
		elif not u.passive_state.has("x_form"):
			_check_form(u)
		else:
			var f = form(u)
			if f.has("range_mult"):
				u.atk_range = float(u.base_stats.get("range", u.atk_range)) * float(f["range_mult"])
	if u.status.has("barrage"):
		_barrage_tick(u, delta)
	if u.passive_state.get("x_dg_on", false) and not u.status.has("disguise"):
		_disguise_end(u, "expire")
	var dc = u.passive_state.get("x_decoys", null)
	if dc != null:
		_decoy_tick(u, dc, delta)


# =============================================================================================== basic attacks

## Unit.try_attack hook (after the hit): meter gain, form split bolts, ambush, full-meter execute, disguise break.
static func on_attack(u, target) -> void:
	if u.kind != "hero":
		return
	u.passive_state["x_combat_t"] = u.arena.elapsed
	if u.status.has("disguise"):
		break_disguise(u, "attack")
	var ps = u.hero_data.get("passive", {})
	if str(ps.get("type", "")) != "meter":
		return
	var cfg = ps.get("meter", {})
	if u.status.has("ambush") and Unit.valid(target):
		_ambush(u, target)
	if float(cfg.get("on_attack", 0.0)) > 0.0:
		add_meter(u, float(cfg["on_attack"]))
	var f = form(u)
	if f.has("split") and Unit.valid(target):
		_split(u, target, f["split"])
	if ps.has("full_attack") and meter(u) >= meter_max(u) - 0.01 and Unit.valid(target):
		_full_attack(u, target)


## Skills.apply_enemy_fx hook (a damaging skill fx landed on `t`): meter gain on hit, ambush trigger.
static func on_fx_hit(caster, t) -> void:
	if caster == null or caster.kind != "hero" or caster.passive_state.get("x_full", false):
		return
	var cfg = meter_cfg(caster)
	if cfg.is_empty():
		return
	if t.kind == "hero":
		add_meter(caster, float(cfg.get("on_hit_hero", 0.0)))
	elif t.team != caster.team:
		add_meter(caster, float(cfg.get("on_hit", 0.0)))
	if caster.status.has("ambush") and t.kind == "hero" and Unit.valid(t):
		_ambush(caster, t)
		_full_attack(caster, t)


static func _full_attack(u, target) -> void:
	var ps = u.hero_data["passive"]
	u.passive_state["x_full"] = true
	set_meter(u, 0.0)
	var hp0 = target.hp
	Skills.apply_enemy_fx(u, ps["full_attack"].get("fx", {}), target, Skills.power_of(u), {"origin": u.global_position})
	u.passive_state["x_full"] = false
	u.passive_state["x_full_n"] = int(u.passive_state.get("x_full_n", 0)) + 1
	var col = Color.html(str(meter_cfg(u).get("color", "#ffd040")))
	SkillVfx.play(u.arena, "execute", col, {"center": target.global_position, "amount": 1.0, "radius": 1.6})
	u.arena.spawn_popup(target.global_position + Vector3(0, 3.4, 0), "%s斩杀" % str(meter_cfg(u).get("label", "")), col)
	_log("full", {"dmg": hp0 - target.hp, "missing": target.max_hp - hp0})


## Form `split`: `count` auto-aimed void bolts (homing) at the nearest other enemies (heroes first), else at the target.
static func _split(u, target, sp: Dictionary) -> void:
	var rng = float(sp.get("range", 9.0))
	var cands = []
	for e in u.arena.units:
		if e == target or e.dead or e.team == u.team or not e.is_targetable() or not e.visible_to(u) or e.kind in STRUCTS:
			continue
		var d = u.distance_to(e)
		if d <= rng:
			cands.append([d - (100.0 if e.kind == "hero" else 0.0), e])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var power = Skills.power_of(u)
	for i in int(sp.get("count", 2)):
		var t = cands[i][1] if i < cands.size() else target
		bolt(u, t, sp, power, u.global_position, null)


## Spawns one homing bolt (SkillProjectile) from `from` at `t`. `chain` = prism chain state of a bounced bolt.
static func bolt(u, t, sp: Dictionary, power: float, from: Vector3, chain):
	var sk = u.passive_state.get("x_bolt_sk", null)
	if sk == null or sk.get("_src", null) != sp:
		sk = {"_src": sp, "proj": {"speed": float(sp.get("speed", 24.0)), "homing": true, "prism": true}, "fx": sp.get("fx", {}),
			"range": float(sp.get("range", 9.0)) * 1.8, "width": float(sp.get("width", 0.6)), "vfx_color": str(sp.get("color", "#8060ff")),
			"pfx_hit": "hit_spark", "pfx_hit_scale": 0.45}
		u.passive_state["x_bolt_sk"] = sk
	var dir = t.global_position - from
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.05 else Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))
	var o = Vector3(from.x, 0.0, from.z)
	var p = SkillProjectile.spawn(u.arena, u, o - dir * 0.6, dir, sk, {"power": power, "target": t})
	if chain != null:
		p.set_meta("x_chain", chain)
	return p


# =============================================================================================== prism zones

## Skills._zone hook: registers a zone with `prism` so bolts can find it.
static func register_zone(arena, zone) -> void:
	if not zone.z.has("prism"):
		return
	var list = arena.get_meta("x_prisms", [])
	var keep = []
	for z in list:
		if is_instance_valid(z) and not z.is_queued_for_deletion():
			keep.append(z)
	keep.append(zone)
	arena.set_meta("x_prisms", keep)


## SkillProjectile._process hook for `proj.prism` bolts: entering an own prism zone refracts the bolt onto the nearest
## enemy hero around the prism (first bounce, power x mult). Later hits chain on (prism_hit).
static func prism_check(p) -> void:
	if p.has_meta("x_chain") or not p.arena.has_meta("x_prisms"):
		return
	var pos = Vector3(p.global_position.x, 0, p.global_position.z)
	var prev: Vector3 = p.get_meta("x_ppos", pos)   # swept test: a fast bolt on a long frame must not skip the zone
	p.set_meta("x_ppos", pos)
	for z in p.arena.get_meta("x_prisms"):
		if not is_instance_valid(z) or z.is_queued_for_deletion() or z.caster != p.caster:
			continue
		var c = Vector3(z.global_position.x, 0, z.global_position.z)
		if Geometry3D.get_closest_point_to_segment(c, prev, pos).distance_to(c) > z.radius:
			continue
		var pr = z.z["prism"]
		var chain = {"c": Vector3(z.global_position.x, 0, z.global_position.z), "reach": float(pr.get("reach", 7.0)),
			"mult": float(pr.get("mult", 1.2)), "max": int(pr.get("max", 4)), "n": 0, "hit": {}}
		p.set_meta("x_chain", chain)
		var t = _prism_next(p.arena, p.caster, chain, pos)
		if t == null:
			return
		chain["n"] = 1
		p.power *= chain["mult"]
		p.homing_target = t
		p.travelled = 0.0
		p.hit_ids.clear()
		p.arena.spawn_beam(pos + Vector3(0, 1.0, 0), t.global_position + Vector3(0, 1.0, 0), p._color)
		PixelFx.play(p.arena, "hit_spark", pos, {"height": 1.0, "scale": 0.6, "minor": true})
		_log("bounce", {"n": 1, "power": p.power, "to": t.get_instance_id()})
		return


## SkillProjectile._hit_enemy hook: a bolt in a prism chain that hits a hero bounces on to the next enemy hero (x mult).
static func prism_hit(p, u) -> void:
	if not p.has_meta("x_chain"):
		return
	var chain = p.get_meta("x_chain")
	chain["hit"][u.get_instance_id()] = true
	if int(chain["n"]) <= 0 or int(chain["n"]) >= int(chain["max"]) or not Unit.valid(p.caster):
		return
	var t = _prism_next(p.arena, p.caster, chain, Vector3(u.global_position.x, 0, u.global_position.z))
	if t == null:
		return
	var nc = chain.duplicate()
	nc["hit"] = chain["hit"]
	nc["n"] = int(chain["n"]) + 1
	var sp = p.caster.passive_state.get("x_bolt_sk", {}).get("_src", {})
	var nb = bolt(p.caster, t, sp, p.power * float(chain["mult"]), u.global_position, nc)
	nb.hit_ids[u.get_instance_id()] = true
	p.arena.spawn_beam(u.global_position + Vector3(0, 1.0, 0), t.global_position + Vector3(0, 1.0, 0), p._color)
	_log("bounce", {"n": nc["n"], "power": nb.power, "to": t.get_instance_id()})


static func _prism_next(arena, caster, chain: Dictionary, from: Vector3):
	var best = null
	var bd = 1e9
	for h in arena.heroes:
		if h.dead or h.team == caster.team or not h.is_targetable() or not h.visible_to(caster) or chain["hit"].has(h.get_instance_id()):
			continue
		if Vector3(h.global_position.x, 0, h.global_position.z).distance_to(chain["c"]) > float(chain["reach"]):
			continue
		var d = Vector3(h.global_position.x, 0, h.global_position.z).distance_to(from)
		if d < bd:
			bd = d
			best = h
	return best


## SkillProjectile._hit_enemy hook for `proj.on_hit` (barrage missiles): basic-attack on-hit item effects trigger.
static func proj_on_hit(p, u) -> void:
	if p.pr.get("on_hit", false) and Unit.valid(p.caster) and not p.caster.item_passives.is_empty() and Unit.valid(u):
		ItemPassives.on_attack(p.caster, u)


# =============================================================================================== movement primitives

## Skills._dash hook for `dash.phase`: the end point of a dash that passes through walls. When the path, or the ground
## just past the end point (`look` metres), hits an obstacle, the dash is extended until it comes out on the far side
## (at most `extra` metres more). Returns {to, phased}.
static func phase_end(arena, from: Vector3, dir: Vector3, dist: float, ph: Dictionary) -> Dictionary:
	var raw = _bounds(arena, from + dir * dist)
	var terr = arena.terrain
	if terr == null:
		return {"to": arena.clamp_point(raw), "phased": false}
	var look = float(ph.get("look", 1.6))
	var extra = float(ph.get("extra", 10.0))
	var hit_at = -1.0
	var s = 0.3
	while s <= dist + look:
		if terr.is_blocked(from + dir * s, 0.05):
			hit_at = s
			break
		s += 0.3
	if hit_at < 0.0:
		return {"to": arena.clamp_point(raw), "phased": false}
	var t = maxf(hit_at, 0.3)
	while t <= dist + extra:
		var p = from + dir * t
		if not terr.is_blocked(p, 0.1):
			var end = _bounds(arena, from + dir * maxf(t + 0.5, dist))
			if terr.is_blocked(end, 0.05):
				end = _bounds(arena, from + dir * (t + 0.5))
			return {"to": end, "phased": true}
		t += 0.3
	return {"to": arena.clamp_point(raw), "phased": false}


static func _bounds(arena, p: Vector3) -> Vector3:
	var h = arena._half()
	return Vector3(clampf(p.x, -h[0], h[0]), 0.0, clampf(p.z, -h[1], h[1]))


## Unit displacement clamp: a phasing unit ignores obstacles (map bounds still apply).
static func disp_clamp(u, p: Vector3) -> Vector3:
	if u.status.has("phasing"):
		return _bounds(u.arena, p)
	return u.arena.clamp_point(p)


## Blink end points for `to: edge | behind | puppet`. Returns null when the blink has no valid destination.
static func blink_to(ctx: Dictionary):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var t = ctx["target"]
	match str(sk.get("to", "")):
		"edge":
			if t == null:
				return null
			var m = meter(caster)
			var sf = sk.get("self_fx", {}).get("meter", {})
			if sf.has("set"):
				m = float(sf["set"])
			var f = form_at(caster, m)
			var rng = float(caster.base_stats.get("range", caster.atk_range)) * float(f.get("range_mult", 1.0)) - 0.4
			var away = ctx["origin"] - t.global_position
			away.y = 0.0
			away = away.normalized() if away.length() > 0.05 else -ctx["dir"]
			return Vector3(t.global_position.x, 0, t.global_position.z) + away * maxf(rng, 1.5)
		"behind":
			if t == null:
				return null
			return Vector3(t.global_position.x, 0, t.global_position.z) + ctx["dir"] * (t.radius + 1.0)
		"puppet":
			var pp = newest_puppet(caster)
			if pp == null:
				return null
			var to = Vector3(pp.global_position.x, 0, pp.global_position.z)
			pp.global_position = caster.arena.clamp_point(ctx["origin"])
			if not (caster.arena.has_method("_kit_poof") and caster.arena._kit_poof("_summon", caster, pp.global_position)):
				PixelFx.play(caster.arena, "poof", pp.global_position, {"scale": 0.7})
			caster.arena.spawn_beam(ctx["origin"] + Vector3(0, 1, 0), to + Vector3(0, 1, 0), Color.html(sk.get("vfx_color", "#e0c040")))
			return to
	return null


## Skill `target_kind`: the enemy of that kind (e.g. "hero") closest to `point` within `rng` (visible, targetable).
static func find_kind_target(caster, point: Vector3, rng: float, kind: String):
	var best = null
	var bd = 1e9
	for e in caster.arena.units:
		if e.dead or e.team == caster.team or e.kind != kind or not e.is_targetable() or not e.visible_to(caster):
			continue
		if caster.distance_to(e) > rng + e.radius:
			continue
		var d = Vector3(e.global_position.x - point.x, 0, e.global_position.z - point.z).length()
		if d < bd:
			bd = d
			best = e
	return best


## Skill `target_status`: the enemy closest to `point` within `rng` that carries `sname` applied by the caster.
static func find_status_target(caster, point: Vector3, rng: float, sname: String):
	var best = null
	var bd = 1e9
	for e in caster.arena.units:
		if e.dead or e.team == caster.team or not e.is_targetable() or not e.status.has(sname):
			continue
		if e.status[sname].get("by", null) != caster or caster.distance_to(e) > rng + e.radius:
			continue
		var d = Vector3(e.global_position.x - point.x, 0, e.global_position.z - point.z).length()
		if d < bd:
			bd = d
			best = e
	return best


## Prey sense: called when `mover` dashes / blinks / flashes. Enemy heroes owning a learned skill with `prey_sense`
## within its radius mark the mover as their prey ("prey" status, by that hero).
static func on_mobility(mover) -> void:
	SkillExtF.on_mobility(mover)   # F: a choked mover bursts the bubble (stun)
	if mover == null or mover.kind != "hero" or mover.arena == null:
		return
	for h in mover.arena.heroes:
		if h.dead or h.team == mover.team:
			continue
		for s in h.skills:
			var ps = s["data"].get("prey_sense", null)
			if ps == null or int(s.get("level", 1)) <= 0:
				continue
			if h.distance_to(mover) <= float(ps.get("radius", 12.0)):
				mover.add_status("prey", float(ps.get("secs", 3.0)), {"by": h})
				mover.arena.spawn_popup(mover.global_position + Vector3(0, 3.6, 0), "猎物", Color(0.65, 0.45, 1.0))
				SkillVfx.play(mover.arena, "cc", Color(0.65, 0.45, 1.0), {"center": mover.global_position, "kind": "mark", "minor": true})
			break


# =============================================================================================== summons: puppets / decoys

## Puppets of `u` that are still alive (newest last).
static func puppets(u) -> Array:
	var out = []
	for p in u.passive_state.get("x_puppets", []):
		if Unit.valid(p):
			out.append(p)
	u.passive_state["x_puppets"] = out
	return out


static func newest_puppet(u):
	var l = puppets(u)
	return l[l.size() - 1] if not l.is_empty() else null


## Spawns a puppet (dash.leave / ambush.summon spec) at `pos` for `u`.
static func spawn_puppet(u, spec: Dictionary, pos: Vector3, power: float):
	var p = u.arena.spawn_summon(u, spec, pos, power)
	p.set_meta("x_puppet", true)
	var l = puppets(u)
	l.append(p)
	u.passive_state["x_puppets"] = l
	return p


## Skill `twin`: the burst is replayed at every puppet of the caster; enemies hit by both also receive `both_fx`.
static func twin_burst(ctx: Dictionary, first_hits: Array) -> void:
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var radius = float(sk.get("radius", 3.0))
	var col = Color.html(sk.get("vfx_color", "#ffffff"))
	var mine = {}
	for t in first_hits:
		if t.team != caster.team:
			mine[t.get_instance_id()] = true
	var both = sk["twin"].get("both_fx", {})
	for pp in puppets(caster):
		var c = Vector3(pp.global_position.x, 0, pp.global_position.z)
		SkillVfx.play(arena, sk.get("vfx", "slash"), col, VfxStyle.decorate({"origin": c, "dir": ctx["dir"], "center": c, "radius": radius}, caster, col))
		pp._swing = 0.3
		for t in Skills.units_in_circle(arena, c, radius):
			if t.team == caster.team or t.team < -1:
				continue
			Skills.apply_enemy_fx(caster, sk.get("fx", {}), t, ctx["power"], {"origin": c})
			if mine.has(t.get_instance_id()) and not both.is_empty() and Unit.valid(t):
				Skills.apply_enemy_fx(caster, both, t, ctx["power"], {"origin": c})
				arena.spawn_beam(caster.global_position + Vector3(0, 1, 0), pp.global_position + Vector3(0, 1, 0), col)
				PixelFx.play(arena, "crit", t.global_position, {"height": 1.0, "scale": 0.8})
				_log("twin", {"t": t.get_instance_id()})


static func _decoys(u, d: Dictionary, power: float) -> void:
	var n = int(d.get("count", 3))
	var spread = deg_to_rad(float(d.get("spread", 120.0)))
	var fwd = Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))
	var spec = {"hp": float(d.get("hp", 1.0)), "atk": 0.0, "range": -5.0, "atk_cd": 99.0, "speed": u.current_speed(), "secs": float(d.get("secs", 3.0)),
		"style": str(d.get("style", "decoy")), "ai": "turret", "name": u.unit_name}
	var list = []
	for i in n:
		var ang = 0.0 if n == 1 else spread * (float(i) / float(n - 1) - 0.5) * 2.0
		if n == 3:
			ang = [-spread, 0.0, spread][i]
		var dir = fwd.rotated(Vector3.UP, ang)
		var dc = u.arena.spawn_summon(u, spec, u.global_position + dir * 0.8, 1.0)
		dc.max_hp = float(d.get("hp", 1.0))
		dc.hp = dc.max_hp
		dc.set_meta("x_decoy", true)
		list.append({"u": dc, "ang": ang, "dir": dir})
	u.passive_state["x_decoys"] = list


## Decoys mimic the real hero: each moves like the hero (its velocity rotated by the decoy's angle); a standing hero
## leaves them drifting along their own heading.
static func _decoy_tick(u, list: Array, delta: float) -> void:
	var v = Vector3(u.velocity.x, 0, u.velocity.z)
	var alive = []
	for e in list:
		var dc = e["u"]
		if not Unit.valid(dc):
			continue
		alive.append(e)
		var step = v.rotated(Vector3.UP, e["ang"]) if v.length() > 1.0 else e["dir"] * u.speed * 0.7
		if v.length() > 1.0:
			e["dir"] = step.normalized()
		dc.global_position = dc.arena.clamp_point(dc.global_position + step * delta)
		dc.face_point(dc.global_position + e["dir"])
	if alive.is_empty():
		u.passive_state.erase("x_decoys")
	else:
		u.passive_state["x_decoys"] = alive


static func _ambush(u, target) -> void:
	var st = u.status.get("ambush", {})
	u.status.erase("ambush")
	set_meter(u, meter_max(u))
	var spec = st.get("summon", {})
	if not spec.is_empty() and Unit.valid(target):
		var off = target.global_position - u.global_position
		off.y = 0.0
		var side = off.normalized().rotated(Vector3.UP, PI * 0.5) if off.length() > 0.05 else Vector3.RIGHT
		spawn_puppet(u, spec, target.global_position + side * 1.3, Skills.power_of(u))
	_log("ambush", {"t": target.get_instance_id()})


# =============================================================================================== fx blocks

## Skills.apply_enemy_fx hook for the v4 enemy fx keys (called after the classic ones; cc_ok / cc_scale as computed there).
static func apply_enemy(caster, fx: Dictionary, t, power: float, cc_ok: bool, cc_scale: float) -> void:
	if fx.has("confuse") and cc_ok and t.kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon"]:
		var cf = fx["confuse"]
		var secs = float(cf.get("secs", 1.0)) * cc_scale
		t.add_status("confuse", secs, {"by": caster})
		SkillVfx.play(t.arena, "cc", Color(0.7, 0.4, 1.0), {"center": t.global_position, "kind": "fear", "minor": true})
		var then = cf.get("then", {})
		if not then.is_empty():
			var tt = t
			Skills.after(t, secs, func():
				if Unit.valid(tt) and Unit.valid(caster):
					Skills.apply_enemy_fx(caster, then, tt, power, {"origin": tt.global_position}))
	if fx.has("curse") and t.kind == "hero":
		var cu = fx["curse"]
		var secs2 = float(cu.get("secs", 4.0))
		var tok = randi()
		t.status.erase("curse")
		t.add_status("curse", secs2, {"by": caster, "rec": 0.0, "ratio": float(cu.get("ratio", 0.35)), "tok": tok, "power": power})
		var l = caster.passive_state.get("x_curses", [])
		l.append(t)
		caster.passive_state["x_curses"] = l
		if cu.get("illusion", false):
			illusion(t.arena, t, caster, secs2)
		var tt2 = t
		Skills.after(t, secs2 - 0.02, func():
			if Unit.valid(tt2) and tt2.status.has("curse") and int(tt2.status["curse"].get("tok", -1)) == tok:
				detonate(tt2))


## Skills.on_hurt hook: damage the curse caster (or its summons) deals to a cursed hero is recorded.
static func record_curse(u, amount: float, source) -> void:
	var st = u.status["curse"]
	if source == null or not is_instance_valid(source):
		return
	var src = source
	if source.kind == "summon" and Unit.valid(source.summon_owner):
		src = source.summon_owner
	if src == st.get("by", null):
		st["rec"] = float(st.get("rec", 0.0)) + amount


## Ends a curse now: the recorded damage x ratio lands as physical damage from the curse caster.
static func detonate(t) -> void:
	var st = t.status.get("curse", null)
	if st == null:
		return
	t.status.erase("curse")
	var by = st.get("by", null)
	var raw = float(st.get("rec", 0.0)) * float(st.get("ratio", 0.35))
	illusion(t.arena, t, by, 0.0)
	_log("detonate", {"rec": float(st.get("rec", 0.0)), "raw": raw, "hp0": t.hp})
	if not Unit.valid(by):
		return
	SkillVfx.play(t.arena, "execute", Color(0.95, 0.8, 0.2), {"center": t.global_position, "amount": 1.0, "radius": 1.8})
	PixelFx.play(t.arena, "dark_explosion", t.global_position, {"scale": 0.8})
	if raw > 0.5:
		t.arena.spawn_popup(t.global_position + Vector3(0, 3.6, 0), "谢幕 %d" % int(raw), Color(0.95, 0.8, 0.2))
		by.passive_state["x_full"] = true   # no meter gain from the detonation itself
		Skills.apply_enemy_fx(by, {"damage": raw, "dmg_type": "phys"}, t, 1.0, {"origin": t.global_position})
		by.passive_state["x_full"] = false


## Skills.apply_self_fx hook for the v4 self fx keys.
static func apply_self(t, fx: Dictionary, power: float, giver) -> void:
	if fx.has("meter"):
		var m = fx["meter"]
		if m.has("set"):
			set_meter(t, float(m["set"]))
		if m.has("add"):
			add_meter(t, float(m["add"]))
	if fx.has("reset_cd"):
		for s in t.skills:
			if str(s["data"].get("key", "")) in fx["reset_cd"]:
				s["cd_left"] = 0.0
		t.arena.spawn_popup(t.global_position + Vector3(0, 3.0, 0), "冷却重置", Color(0.7, 0.6, 1.0))
	if fx.has("barrage"):
		var b = fx["barrage"].duplicate()
		b["power"] = power
		b["acc"] = 0.0
		b["rr"] = 0
		b["fired"] = 0
		t.add_status("barrage", float(b.get("secs", 4.0)), b)
	if fx.has("decoys"):
		_decoys(t, fx["decoys"], power)
	if fx.has("ambush"):
		t.add_status("ambush", float(fx["ambush"].get("secs", 2.0)), fx["ambush"].duplicate())
	if fx.get("detonate", false):
		for c in t.passive_state.get("x_curses", []):
			if Unit.valid(c) and c.status.has("curse") and c.status["curse"].get("by", null) == t:
				detonate(c)
		t.passive_state["x_curses"] = []


# =============================================================================================== barrage (moving turret)

static func _barrage_tick(u, delta: float) -> void:
	var st = u.status["barrage"]
	st["acc"] = float(st.get("acc", 0.0)) + delta * float(st.get("rate", 4.0))
	while st["acc"] >= 1.0:
		st["acc"] -= 1.0
		var rng = float(st.get("range", 8.0))
		var targets = []
		for e in u.arena.units:
			if e.dead or e.team == u.team or not e.is_targetable() or not e.visible_to(u) or e.kind in STRUCTS:
				continue
			if u.distance_to(e) <= rng + e.radius:
				targets.append(e)
		if targets.is_empty():
			continue
		targets.sort_custom(func(a, b): return (0 if a.kind == "hero" else 1) < (0 if b.kind == "hero" else 1))
		var heroes = targets.filter(func(e): return e.kind == "hero")
		var pool = heroes if not heroes.is_empty() else targets
		var t = pool[int(st["rr"]) % pool.size()]
		st["rr"] = int(st["rr"]) + 1
		st["fired"] = int(st.get("fired", 0)) + 1
		var sk = st.get("_sk", null)
		if sk == null:
			sk = {"proj": {"speed": float(st.get("speed", 26.0)), "homing": true, "on_hit": st.get("on_hit", true)}, "fx": st.get("fx", {}),
				"range": rng * 1.8, "width": float(st.get("width", 0.5)), "vfx_color": str(st.get("color", "#8a5cff")), "pfx_hit": "hit_spark", "pfx_hit_scale": 0.5}
			st["_sk"] = sk
		var dir = t.global_position - u.global_position
		dir.y = 0.0
		var o = Vector3(u.global_position.x, 0, u.global_position.z)
		SkillProjectile.spawn(u.arena, u, o, dir.normalized() if dir.length() > 0.05 else Vector3.FORWARD, sk, {"power": float(st.get("power", 1.0)), "target": t})
		_log("missile", {"t": u.arena.elapsed})


# =============================================================================================== disguise (passive active key)

static func active_cfg(u) -> Dictionary:
	if u == null or u.kind != "hero":
		return {}
	return u.hero_data.get("passive", {}).get("active", {})


## True when the passive's active key can be pressed now (out of combat for `ooc` s, not on cooldown, alive).
static func passive_ready(u) -> bool:
	var a = active_cfg(u)
	if a.is_empty() or u.dead or u.stun_left > 0.0 or u.status.has("disguise"):
		return false
	if u.passive_state.has("x_pw_net"):   # online client: the host's wait, counted down locally
		return passive_wait(u) <= 0.0
	var el = u.arena.elapsed
	if el < float(u.passive_state.get("x_dg_cd", 0.0)):
		return false
	var last = maxf(float(u.last_hit_time), float(u.passive_state.get("x_combat_t", -100.0)))
	return el - last >= float(a.get("ooc", 3.0))


## Seconds until the passive key is ready (0 = ready; -1 = no active passive / disguised).
static func passive_wait(u) -> float:
	var a = active_cfg(u)
	if a.is_empty() or u.status.has("disguise"):
		return -1.0
	if u.passive_state.has("x_pw_net"):
		return maxf(0.0, float(u.passive_state["x_pw_net"]) - (u.arena.elapsed - float(u.passive_state.get("x_pw_t", 0.0))))
	var el = u.arena.elapsed
	var last = maxf(float(u.last_hit_time), float(u.passive_state.get("x_combat_t", -100.0)))
	return maxf(maxf(0.0, float(u.passive_state.get("x_dg_cd", 0.0)) - el), maxf(0.0, float(a.get("ooc", 3.0)) - (el - last)))


## Presses the passive's active key (Unit.cast_passive). Disguise: pick an enemy hero that is dead or unseen by our team
## (supports / mid laners first, random among the best) and take its look for `secs`.
static func activate_passive(u, point = null) -> bool:
	if str(active_cfg(u).get("kind", "")) == "mark":   # F: 达贡 moves the abyss mark (SkillExtF)
		return passive_ready(u) and SkillExtF.activate_mark(u, point)
	if u.status.has("disguise") and str(active_cfg(u).get("kind", "")) == "disguise":
		break_disguise(u, "manual")   # the key toggles: T again drops the disguise (DisguiseView toast "拟态解除")
		return true
	if not passive_ready(u):
		return false
	var a = active_cfg(u)
	if str(a.get("kind", "")) != "disguise":
		return false
	var best = []
	var best_w = -1
	for h in u.arena.heroes:
		if h.team == u.team or h == u:
			continue
		if not h.dead and _seen_by_team(u.arena, h, u.team):
			continue
		var w = 2 if (str(h.hero_data.get("lane", "")) in ["support", "mid"] or u.arena.is_support_hero(h)) else 1
		if w > best_w:
			best_w = w
			best = [h]
		elif w == best_w:
			best.append(h)
	if best.is_empty():
		u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), "无可伪装的对象", Color(0.8, 0.8, 0.8))
		return false
	var as_h = best[randi() % best.size()]
	u.add_status("disguise", float(a.get("secs", 15.0)), {"as": as_h.slot})
	u.passive_state["x_dg_on"] = true
	u.attack_target = null
	PixelFx.play(u.arena, "poof", u.global_position, {"scale": 1.0})
	SkillVfx.play(u.arena, "veil", Color(0.9, 0.78, 0.25), {"center": u.global_position, "radius": 1.4, "origin": u.global_position, "dir": Vector3.FORWARD})
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), "千面剧场", Color(0.95, 0.82, 0.3))
	_log("disguise", {"as": as_h.slot})
	return true


static func _seen_by_team(arena, h, team: int) -> bool:
	var sight = float(arena.balance["map"].get("vision", 15.0))
	if arena.terrain != null and arena.terrain.hides(h, team):
		return false
	for o in arena.units:
		if o.dead or o.team != team:
			continue
		if o.distance_to(h) <= sight:
			return true
	return false


## True when `h` is disguised and `viewer` is on the fooled (other) team.
static func fooled(h, viewer) -> bool:
	return h != null and viewer != null and h.team != viewer.team and h.status.has("disguise")


## Disguise ends (attack, cast, absorbed buff): the meter gains `break_meter`, cooldown starts.
static func break_disguise(u, why: String) -> void:
	if not u.status.has("disguise"):
		return
	u.status.erase("disguise")
	_disguise_end(u, why)


static func _disguise_end(u, why: String) -> void:
	u.passive_state["x_dg_on"] = false
	u.passive_state["x_dg_n"] = int(u.passive_state.get("x_dg_n", 0)) + 1   # end counter + reason: owner HUD toast (net "dn"/"dw")
	u.passive_state["x_dg_why"] = why
	var a = active_cfg(u)
	u.passive_state["x_dg_cd"] = u.arena.elapsed + float(a.get("cd", 8.0))
	add_meter(u, float(a.get("break_meter", 0.0)))
	PixelFx.play(u.arena, "poof", u.global_position, {"scale": 0.9})
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), "现形", Color(0.95, 0.82, 0.3))
	_log("unmask", {"why": why})


## Buff theft: an enemy's heal / shield / buff aimed at the disguised hero is absorbed as a big shield, the disguise
## drops and the `refresh` skills come off cooldown. Returns true when absorbed.
static func absorb(t, afx: Dictionary, power: float, giver) -> bool:
	var a = active_cfg(t)
	if a.is_empty() or afx.is_empty():
		return false
	var amt = float(afx.get("heal", 0.0)) * power + float(afx.get("shield", 0.0)) * power + float(afx.get("heal_pct", 0.0)) * t.max_hp
	var sh = maxf(float(a.get("absorb_min", 60.0)), amt * float(a.get("absorb_mult", 1.5)))
	t.shield += sh
	t.arena.spawn_popup(t.global_position + Vector3(0, 3.6, 0), "骗招！+%d护盾" % int(sh), Color(0.95, 0.82, 0.3))
	if giver != null and is_instance_valid(giver):
		t.arena.spawn_beam(giver.global_position + Vector3(0, 1, 0), t.global_position + Vector3(0, 1, 0), Color(0.95, 0.82, 0.3))
	for s in t.skills:
		if str(s["data"].get("key", "")) in a.get("refresh", []):
			s["cd_left"] = 0.0
			s["recast_left"] = 0.0
	break_disguise(t, "absorb")
	_log("absorb", {"shield": sh})
	return true


## Skills.cast hook (before the action): casting drops the disguise and counts as combat.
static func on_cast(caster) -> void:
	if caster.kind != "hero":
		return
	caster.passive_state["x_combat_t"] = caster.arena.elapsed
	if caster.status.has("disguise"):
		break_disguise(caster, "cast")


## Unit.visible_to hook: towers, minions and AI heroes of the fooled team do not see through a disguise.
static func hidden_by_disguise(u, viewer) -> bool:
	if viewer == null or viewer.team == u.team or viewer.team < 0 or not u.status.has("disguise"):
		return false
	if viewer.kind == "hero":
		return not (viewer.is_player or viewer.remote_human)
	return true


# =============================================================================================== cosmetic (host + clients)

## Illusion (curse): the victim's own screen shows its hp bar and the caster's mirrored. Host: stored when the victim is the
## local player and sent to clients as game_event "illusion" (ClientArena -> on_event). secs 0 clears it.
static func illusion(arena, victim, caster, secs: float) -> void:
	if victim == null or caster == null or not is_instance_valid(caster):
		return
	var d = {"victim": int(victim.slot), "caster": int(caster.slot), "secs": secs}
	on_event(arena, "illusion", d)
	arena.game_event.emit("illusion", d)


## Client / host side of the illusion event: only the cursed player's own view is affected.
static func on_event(arena, type: String, d) -> void:
	if type != "illusion" or not (d is Dictionary) or arena.player == null:
		return
	if int(d.get("victim", -1)) != int(arena.player.slot):
		return
	if float(d.get("secs", 0.0)) <= 0.0:
		if arena.has_meta("x_illusion"):
			arena.remove_meta("x_illusion")
		return
	arena.set_meta("x_illusion", {"v": int(d["victim"]), "c": int(d.get("caster", -1)), "until": float(arena.elapsed) + float(d["secs"])})


## Hp ratio drawn on a unit's bar for the local viewer: a disguise shows the impersonated hero's hp; an illusion mirrors
## the victim's and the caster's bars (1 - ratio).
static func bar_ratio(u, ratio: float) -> float:
	if u.kind != "hero" or u.arena == null:
		return ratio
	if u.status.has("disguise") and u.team != u.arena.player_team:
		var as_h = u.arena.hero_by_slot.get(int(u.status["disguise"].get("as", -1)), null)
		if as_h != null and is_instance_valid(as_h):
			ratio = clampf(as_h.hp / maxf(as_h.max_hp, 1.0), 0.05, 1.0) if not as_h.dead else 1.0
	if u.arena.has_meta("x_illusion"):
		var il = u.arena.get_meta("x_illusion")
		if float(u.arena.elapsed) > float(il["until"]):
			u.arena.remove_meta("x_illusion")
		elif int(u.slot) == int(il["v"]) or int(u.slot) == int(il["c"]):
			ratio = clampf(1.0 - ratio, 0.03, 1.0)
	return ratio


## HP the HUD shows for the local player (illusion-aware).
static func shown_hp(u) -> float:
	return bar_ratio(u, clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)) * u.max_hp


## The hero a disguised unit appears as for the local viewer (minimap, bars), or null.
static func look_hero(u):
	if u.kind != "hero" or not u.status.has("disguise") or u.arena == null or u.team == u.arena.player_team:
		return null
	var h = u.arena.hero_by_slot.get(int(u.status["disguise"].get("as", -1)), null)
	return h if h != null and is_instance_valid(h) else null


## Unit._update_visual hook: applies / removes a disguise look (sprite, bar colour, name) for the local viewer.
static func visual_tick(u) -> void:
	if u.kind != "hero" or u.arena == null:
		return
	var want = -1
	if u.status.has("disguise") and u.team != u.arena.player_team:
		want = int(u.status["disguise"].get("as", -1))
	DisguiseView.sync_marker(u)   # owner / ally-only "拟态" marker (src/ui/disguise_view.gd)
	if want == int(u.get_meta("x_look", -1)):
		return
	u.set_meta("x_look", want)
	_apply_look(u, want)


static func _apply_look(u, slot: int) -> void:
	if u._sprite_mat == null:
		return
	if not u.has_meta("x_tex0"):
		u.set_meta("x_tex0", u._sprite_mat.get_shader_parameter("tex"))
		u.set_meta("x_col0", u._bar_mat.get_shader_parameter("team_col"))
		if u.has_meta("x_disc"):
			u.set_meta("x_disc0", u.get_meta("x_disc").albedo_color)
	var label = null
	for c in u._bar_root.get_children():
		if c is Label3D and c != u._level_label:
			label = c
	if label != null and not u.has_meta("x_name0"):
		u.set_meta("x_name0", label.text)
	var as_h = u.arena.hero_by_slot.get(slot, null) if slot >= 0 else null
	if as_h == null or not is_instance_valid(as_h):
		u._sprite_mat.set_shader_parameter("tex", u.get_meta("x_tex0"))
		u._bar_mat.set_shader_parameter("team_col", u.get_meta("x_col0"))
		if u.has_meta("x_disc0"):
			u.get_meta("x_disc").albedo_color = u.get_meta("x_disc0")
		if label != null:
			label.text = str(u.get_meta("x_name0", label.text))
		return
	var spec = GameData.models().get(str(as_h.hero_data.get("id", "")), {})
	if spec.has("sprite") and ResourceLoader.exists(spec["sprite"]):
		u._sprite_mat.set_shader_parameter("tex", load(spec["sprite"]))
	var friendly = as_h.team == u.arena.player_team
	u._bar_mat.set_shader_parameter("team_col", Color(0.3, 0.8, 0.45) if friendly else Color(0.9, 0.22, 0.22))
	if u.has_meta("x_disc"):   # same colours as Unit._build's team disc
		u.get_meta("x_disc").albedo_color = Color(0.35, 0.6, 1.0, 0.5) if friendly else Color(1.0, 0.3, 0.3, 0.5)
	if label != null:
		label.text = as_h.unit_name


## Net state of a hero (NetSnapshot.hero_detail "pz"): meter, disguise look slot.
static func net_state(h) -> Dictionary:
	var d = {}
	if h.passive_state.has("x_meter"):
		d["m"] = snappedf(float(h.passive_state["x_meter"]), 0.5)
	if h.status.has("disguise"):
		d["dg"] = int(h.status["disguise"].get("as", -1))
	# passive HUD state of the other stateful passives (stacks / n-th attack counter / low-hp cooldown) and the passive key wait
	var ps = h.passive_state
	if int(ps.get("stacks", 0)) > 0:
		d["ps"] = int(ps["stacks"])
	if int(ps.get("n", 0)) > 0:
		d["pn"] = int(ps["n"])
	if float(ps.get("cd", 0.0)) > 0.0:
		d["pc"] = snappedf(float(ps["cd"]), 0.5)
	var w = passive_wait(h)
	if w >= 0.0:
		d["pw"] = snappedf(w, 0.5)
	if ps.has("x_dg_n"):
		d["dn"] = int(ps["x_dg_n"])
		d["dw"] = str(ps.get("x_dg_why", ""))
	SkillForm.net_state(h, d)   # v5 dual form + off-form cooldowns
	return d


## Client side of net_state (ClientArena._apply_hero_detail, after the statuses were copied).
static func apply_net(h, d) -> void:
	if not (d is Dictionary):
		return
	if d.has("m"):
		h.passive_state["x_meter"] = float(d["m"])
		var f = form(h)
		if f.has("range_mult"):
			h.atk_range = float(h.base_stats.get("range", h.atk_range)) * float(f["range_mult"])
	var ps = h.passive_state
	ps["stacks"] = int(d.get("ps", 0))
	ps["n"] = int(d.get("pn", 0))
	ps["cd"] = float(d.get("pc", 0.0))
	if d.has("pw"):
		ps["x_pw_net"] = float(d["pw"])
		ps["x_pw_t"] = h.arena.elapsed
	else:
		ps.erase("x_pw_net")
	if d.has("dg") and h.status.has("disguise"):
		h.status["disguise"]["as"] = int(d["dg"])
	if d.has("dn"):
		ps["x_dg_n"] = int(d["dn"])
		ps["x_dg_why"] = str(d.get("dw", ""))
	SkillForm.apply_net(h, d)   # v5 dual form


# =============================================================================================== AI hints

static func hints(u) -> Dictionary:
	if not u.arena.has_meta("x_hints"):
		u.arena.set_meta("x_hints", GameData.load_json("res://assets/data/ai_roles.json").get("hero_hints", {}))
	return u.arena.get_meta("x_hints")


## HeroAI hook (each skill think): presses the passive key when it makes sense (disguise: no enemy hero close, not fighting).
static func ai_passive(u) -> void:
	if active_cfg(u).is_empty() or not passive_ready(u):
		return
	var h = hints(u).get("passive_active", {})
	var r = float(h.get("enemy_radius", 10.0))
	for e in u.arena.heroes:
		if e.team != u.team and not e.dead and u.distance_to(e) < r:
			return
	if randf() < float(h.get("chance", 0.5)):
		u.cast_passive(u.global_position)


## HeroAI hook: true when skill `i` should NOT be cast now (prey leap without prey, puppet swap / curse detonation timing).
static func ai_skip(u, i: int, sk: Dictionary, focus) -> bool:
	var slot = u.skills[i]
	if sk.has("target_status"):
		return find_status_target(u, focus.global_position if focus != null else u.global_position, float(sk.get("range", 8.0)), str(sk["target_status"])) == null
	if float(slot.get("recast_left", 0.0)) > 0.0 and sk.has("recast"):
		var rs = sk["recast"]["skill"]
		var h = hints(u)
		if str(rs.get("to", "")) == "mark":
			# targeted anchor (isabeau hourglass): only blink back to flee - low hp and the anchor is farther from the enemy
			var foe = focus if focus != null else u.arena.nearest_enemy(u, 12.0, false, "hero")
			if foe == null or u.hp / u.max_hp > 0.4:
				return true
			var anc = u.skills[i].get("anchor", {}).get("point", u.global_position)
			return anc.distance_to(foe.global_position) <= u.distance_to(foe) + 1.0
		if str(rs.get("to", "")) == "puppet":
			var pp = newest_puppet(u)
			if pp == null:
				return true
			if u.hp / u.max_hp < float(h.get("puppet_swap", {}).get("hp", 0.35)):
				return false
			return not (focus != null and pp.distance_to(focus) + float(h.get("puppet_swap", {}).get("closer", 3.0)) < u.distance_to(focus))
		if rs.get("self_fx", {}).get("detonate", false):
			for c in u.passive_state.get("x_curses", []):
				if Unit.valid(c) and c.status.has("curse"):
					var st = c.status["curse"]
					if float(st.get("rec", 0.0)) * float(st.get("ratio", 0.35)) * float(h.get("curse_detonate", {}).get("margin", 0.9)) >= c.hp:
						return false
			return true
	return false
