class_name SkillForm
extends RefCounted
## Skill engine primitives v5 (docs/skill-schema.md "v5 primitives"), added with 傩面武僧·烬 (docs/heroes_ext_e_jin.md) but generic
## and data-driven like Skills / SkillExt. Gameplay runs on the host; `swap_data`, `apply_net`, `visual_tick`, `subtitle`, `vfx`
## and `icon_path` are cosmetic / replicated helpers that also run on online clients (ClientArena).
##
## Hooks (one line each): Skills.can_cast / cast (meter_cost, innate) / _dash (charge, grapple) / _blink (phase, waves) /
## apply_enemy_fx (knockup, suppress, on-hit form rules) / apply_self_fx / on_hurt (brace), Unit (recalc_stats armor, regen,
## current_speed, try_attack, _update_visual), SkillExt (form_at, net_state, apply_net), SkillVfx.play (styles below), HeroAI
## (ai_skip), HUD / touch / skill panel (icon_path), SkillPreview (cone / fx colour of self-fx skills).
##
## Primitives:
##   hero "skills_by_form": {<form>: {"Q": skill, "W": skill, "R": skill}}   alternate skill sets; the hero's own "skills" are the
##        passive.dual.default form. Swapping keeps the slot dicts (levels shared), exchanges data + cooldown per form (independent
##        cooldowns, off-form cooldowns keep ticking), finishes a pending recast first and cancels a channel of a swapped slot.
##   passive type "meter" + "dual": {default, forms: {<id>: {name, at, range_mult?, attack_pen?, armor?, mr?, regen?, speed_mult?,
##        sprite?, portrait?, accent?, black_flash?: {window, crit, heal_missing, meter}, drain?: {attack, skill, attack_missing, skill_missing}}},
##        switch: {shield, shield_secs, reset_attack}, lines: {<id>: ["..."]}}
##   skill "innate": true      castable at skill level 0 (the form-switch key exists from level 1)
##   skill "meter_cost": n     needs >= n meter, consumes n on cast
##   dash.charge {stop: "first"}      charge that stops at the first enemy on the path (heroes first); fx land on that one only;
##                                    skill "hero_refund": r  -> r x cooldown refunded when an enemy hero was hit
##   dash.grapple {suppress}          unstoppable (cc immune) charge onto the target, slams it: suppress secs + fx
##   blink.phase {extra, look}        blink through thin walls (SkillExt.phase_end)
##   blink.waves {count, delay, gap, width, fx}   delayed damage waves along the blink path
##   enemy fx knockup secs (airborne stun) | suppress secs (stun that ignores cc immunity / tenacity, not invulnerability)
##   self fx form_swap: true | brace {secs, reduce, radius, fx, empower} | empower secs | blade_fan {secs, radius, cone, tick, fast, fx, on_hit}
##           | altar {secs, radius, rate, fx}

const STRUCTS = ["tower", "seal", "throne"]

static var debug := false
static var log: Array = []


static func _log(kind: String, d: Dictionary) -> void:
	if debug:
		d["k"] = kind
		log.append(d)


# =============================================================================================== dual forms

static func dual(u) -> Dictionary:
	if u == null or u.kind != "hero":
		return {}
	var ps = u.hero_data.get("passive", null)
	if ps == null or not (ps is Dictionary):
		return {}
	return ps.get("dual", {})


static func has_dual(u) -> bool:
	return not dual(u).is_empty()


## Current form id ("youth" / "asura" for 烬); "" without dual forms.
static func cur(u) -> String:
	var d = dual(u)
	if d.is_empty():
		return ""
	return str(u.passive_state.get("x_dual", d.get("default", "")))


## Config of form `id` (current form when empty). Used by SkillExt.form_at, so range_mult / attack_pen / atk_speed / sight_mult
## of the v4 meter forms work unchanged.
static func form_cfg(u, id := "") -> Dictionary:
	var d = dual(u)
	if d.is_empty():
		return {}
	if id == "":
		id = cur(u)
	return d.get("forms", {}).get(id, {})


static func other(u) -> String:
	var c = cur(u)
	for k in dual(u).get("forms", {}).keys():
		if str(k) != c:
			return str(k)
	return c


static func _slot_idx(u, key: String) -> int:
	for i in u.skills.size():
		if str(u.skills[i]["data"].get("key", "")) == key:
			return i
	return -1


## Swaps the skill bar to form `to` (host): per-key data + cooldown exchange with the stash of the other form.
static func swap(u, to := "") -> bool:
	var d = dual(u)
	if d.is_empty():
		return false
	var from = cur(u)
	if to == "":
		to = other(u)
	if to == from or not d.get("forms", {}).has(to):
		return false
	var stash: Dictionary = u.passive_state.get("x_fstash", {})
	var sets = u.hero_data.get("skills_by_form", {})
	for key in _form_keys(u):
		var i = _slot_idx(u, key)
		if i < 0:
			continue
		var slot = u.skills[i]
		if slot.get("recast_pending", false):
			slot["recast_pending"] = false
			slot["recast_left"] = 0.0
			slot["cd_left"] = Skills.cooldown_of(u, slot)
		if u.channel_slot == slot:
			u.cancel_cast()
		stash[from + ":" + key] = {"data": slot["data"], "cd": float(slot["cd_left"])}
		var nxt = stash.get(to + ":" + key, null)
		if nxt == null:
			var nd = sets.get(to, {}).get(key, null)
			if nd == null:
				continue
			nxt = {"data": nd, "cd": 0.0}
		slot["data"] = nxt["data"]
		slot["cd_left"] = float(nxt["cd"])
		slot["recast_left"] = 0.0
		stash.erase(to + ":" + key)
	u.passive_state["x_fstash"] = stash
	u.passive_state["x_dual"] = to
	u.passive_state["x_dual_n"] = int(u.passive_state.get("x_dual_n", 0)) + 1
	u.recalc_stats()
	SkillExt._check_form(u)
	var sw = d.get("switch", {})
	if sw.get("reset_attack", true):
		u.atk_timer = 0.0
	var sh = float(sw.get("shield", 0.0)) * Skills.power_of(u)
	if sh > 0.0:
		u.shield += sh
		var uu = u
		Skills.after(u, float(sw.get("shield_secs", 2.0)), func():
			if Unit.valid(uu):
				uu.shield = maxf(0.0, uu.shield - sh))
	var f = form_cfg(u)
	var col = Color.html(str(f.get("accent", "#ffb040")))
	var a = u.arena
	SkillVfx.play(a, "form_burst", col, {"center": u.global_position, "radius": 2.4, "accent": Color.html(str(f.get("accent2", "#fff0c0")))})
	PixelFx.play(a, "soul_rise" if to != str(d.get("default", "")) else "level_up", u.global_position, {"scale": 0.6, "minor": true})
	a.audio.play(str(f.get("sfx", "cast_dark")), u.global_position)
	if a.announcer != null:
		a.announcer.hero_voice(u, "switch_" + to)
	subtitle(u, to)
	_log("swap", {"from": from, "to": to, "t": a.elapsed})
	return true


## Keys that differ between forms (union of every skills_by_form set).
static func _form_keys(u) -> Array:
	var out = []
	for f in u.hero_data.get("skills_by_form", {}).values():
		for k in f.keys():
			if not (k in out):
				out.append(k)
	return out


## Client side: slot data of the replicated form (cooldowns come from the snapshot).
static func swap_data(u, to: String) -> void:
	var from = cur(u)
	if to == from:
		return
	var sets = u.hero_data.get("skills_by_form", {})
	var base = u.hero_data.get("skills", [])
	for key in _form_keys(u):
		var i = _slot_idx(u, key)
		if i < 0:
			continue
		var nd = sets.get(to, {}).get(key, null)
		if nd == null:
			for s in base:
				if str(s.get("key", "")) == key:
					nd = s
		if nd != null:
			u.skills[i]["data"] = nd
	u.passive_state["x_dual"] = to
	u.passive_state["x_dual_n"] = int(u.passive_state.get("x_dual_n", 0)) + 1
	u.recalc_stats()
	SkillExt._check_form(u)   # attack range of the new form
	subtitle(u, to)


## Cooldown left of skill `key` of form `form` (current form: the slot itself; other form: the stash).
static func cd_of(u, form: String, key: String) -> float:
	if form == cur(u):
		var i = _slot_idx(u, key)
		return float(u.skills[i]["cd_left"]) if i >= 0 else 0.0
	var st = u.passive_state.get("x_fstash", {}).get(form + ":" + key, null)
	if st != null:
		return float(st["cd"])
	return float(u.passive_state.get("x_fcd_net", {}).get(key, 0.0))


## Unit.recalc_stats hooks.
static func armor_bonus(u) -> float:
	return float(form_cfg(u).get("armor", 0.0)) if u.kind == "hero" and not u.passive_state.is_empty() else 0.0


static func mr_bonus(u) -> float:
	return float(form_cfg(u).get("mr", 0.0)) if u.kind == "hero" and not u.passive_state.is_empty() else 0.0


static func regen_bonus(u) -> float:
	return float(form_cfg(u).get("regen", 0.0)) if u.kind == "hero" and not u.passive_state.is_empty() else 0.0


static func speed_mult(u) -> float:
	return float(form_cfg(u).get("speed_mult", 1.0)) if u.kind == "hero" and not u.passive_state.is_empty() else 1.0


# =============================================================================================== host tick

static func tick(u, delta: float) -> void:
	if u.passive_state.is_empty():
		return
	var stash = u.passive_state.get("x_fstash", null)
	if stash != null and not stash.is_empty():
		var rate = 1.0 + minf(u.item_bonus["cdr"], float(u.arena.balance["hero"].get("cdr_cap", 0.4))) + (0.12 if u.status.has("clarity") else 0.0)
		for k in stash.keys():
			stash[k]["cd"] = maxf(0.0, float(stash[k]["cd"]) - delta * rate)
	if u.passive_state.has("x_brace") and not u.status.has("brace"):
		_brace_end(u)
	if u.status.has("blade_fan"):
		_fan_tick(u, delta)
	var al = u.passive_state.get("x_altars", null)
	if al != null and not al.is_empty():
		_altar_tick(u, al, delta)


# =============================================================================================== casting rules

## Skills.can_cast hook: false when the skill's meter cost is not met.
static func can_cast(caster, s: Dictionary) -> bool:
	var c = float(s.get("meter_cost", 0.0))
	return c <= 0.0 or SkillExt.meter(caster) >= c - 0.01


# =============================================================================================== on-hit rules

## Skills.apply_enemy_fx hook (a damaging skill fx landed on `t`): youth black-flash window, asura drain bonus.
static func on_fx_hit(caster, t) -> void:
	if caster == null or caster.kind != "hero" or t.team == caster.team or caster.passive_state.get("x_in", false):
		return
	var f = form_cfg(caster)
	if f.is_empty():
		return
	if f.has("black_flash"):
		var w = float(f["black_flash"].get("window", 0.5))
		caster.passive_state["x_bf_until"] = maxf(float(caster.passive_state.get("x_bf_until", -1.0)), caster.arena.elapsed + w)
	if f.has("drain"):
		_drain(caster, t, float(f["drain"].get("skill", 2.0)), float(f["drain"].get("skill_missing", 0.04)))


## Unit.try_attack hook (after the basic attack hit).
static func on_attack(u, target) -> void:
	var f = form_cfg(u)
	if f.is_empty() or not Unit.valid(target):
		return
	if f.has("black_flash") and u.arena.elapsed <= float(u.passive_state.get("x_bf_until", -1.0)):
		_black_flash(u, target, f["black_flash"])
	if f.has("drain"):
		var col = Color.html(str(f.get("accent", "#c01818")))
		var dir = target.global_position - u.global_position
		dir.y = 0.0
		SkillVfx.play(u.arena, "crescent", col, {"origin": u.global_position, "dir": dir.normalized() if dir.length() > 0.05 else Vector3.FORWARD,
			"center": target.global_position, "radius": 1.3, "minor": true})
		_drain(u, target, float(f["drain"].get("attack", 8.0)), float(f["drain"].get("attack_missing", 0.08)))


## 破邪黑闪: guaranteed crit (+crit x atk), heals a share of missing hp, +meter.
static func _black_flash(u, target, bf: Dictionary) -> void:
	u.passive_state["x_bf_until"] = -1.0
	var hp0 = target.hp
	u.passive_state["x_in"] = true
	u.deal_damage(target, u.atk * float(bf.get("crit", 0.75)), false, "phys", false)
	u.passive_state["x_in"] = false
	var heal = (u.max_hp - u.hp) * float(bf.get("heal_missing", 0.12))
	u.heal(heal)
	SkillExt.add_meter(u, float(bf.get("meter", 25.0)))
	u.passive_state["x_bf_n"] = int(u.passive_state.get("x_bf_n", 0)) + 1
	var col = Color.html(str(bf.get("color", "#ffc030")))
	SkillVfx.play(u.arena, "lightning", col, {"center": target.global_position, "radius": 1.6, "accent": Color(1.0, 0.25, 0.1)})
	PixelFx.play(u.arena, "crit", target.global_position, {"height": 1.2, "scale": 0.8})
	u.arena.spawn_popup(target.global_position + Vector3(0, 3.4, 0), "破邪黑闪", col)
	if u.is_player:
		CombatFx.hit_stop(u.arena, 0.06, target)
	_log("black_flash", {"dmg": hp0 - target.hp, "heal": heal, "meter": SkillExt.meter(u)})


## Asura rule: each hit drains meter and, while meter remains, adds damage from the target's missing hp.
static func _drain(u, t, cost: float, ratio: float) -> void:
	if SkillExt.meter(u) <= 0.0 or not Unit.valid(t):
		return
	SkillExt.add_meter(u, -cost)
	var dmg = ratio * minf(t.max_hp - t.hp, 2000.0)
	if dmg > 0.5:
		u.passive_state["x_in"] = true
		u.deal_damage(t, dmg * Skills.power_of(u) / maxf(1.0 + float(u.arena.balance["hero"]["stat_per_level"]) * (u.level - 1), 0.01), false, "phys", true)
		u.passive_state["x_in"] = false
	_log("drain", {"cost": cost, "bonus": dmg, "meter": SkillExt.meter(u)})


# =============================================================================================== enemy fx

## Skills.apply_enemy_fx hook for knockup / suppress (after damage). `cc_ok` false = cc immune or warded.
static func apply_enemy(caster, fx: Dictionary, t, cc_ok: bool, cc_scale: float) -> void:
	if fx.has("suppress") and t.kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon", "camp"] and not t.has_status("invuln"):
		var s = float(fx["suppress"]) * (0.3 if t.kind in ["boss", "beast"] else 1.0)
		t.stun_left = maxf(t.stun_left, s)
		t.status["suppressed"] = {"left": s, "by": caster}
		t.move_target = null
		SkillVfx.play(t.arena, "cc", Color(1.0, 0.45, 0.15), {"center": t.global_position, "kind": "stun"})
	if fx.has("knockup") and cc_ok:
		var k = float(fx["knockup"]) * cc_scale
		t.stun_left = maxf(t.stun_left, k)
		t.add_status("airborne", k)
		SkillVfx.play(t.arena, "cc", Color(1.0, 0.75, 0.25), {"center": t.global_position, "kind": "stun", "minor": true})
		PixelFx.play(t.arena, "ground_slam", t.global_position, {"scale": 0.55, "minor": true})


# =============================================================================================== self fx

static func apply_self(t, fx: Dictionary, power: float, giver) -> void:
	if fx.get("form_swap", false):
		swap(t)
	if fx.has("empower"):
		t.passive_state["x_bf_until"] = t.arena.elapsed + float(fx["empower"])
	if fx.has("brace"):
		var b = fx["brace"]
		var secs = float(b.get("secs", 1.2))
		t.add_status("reduce", secs, {"pct": float(b.get("reduce", 0.5))})
		t.add_status("cc_immune", secs)
		t.add_status("brace", secs)
		t.passive_state["x_brace"] = {"cfg": b, "power": _slot_power(t, fx, power), "hit": false, "pos": t.global_position}
		var col = Color.html(str(b.get("color", "#ffc040")))
		SkillVfx.play(t.arena, "bell", col, {"center": t.global_position, "radius": 1.6, "dur": secs})
	if fx.has("blade_fan"):
		var bf = fx["blade_fan"].duplicate()
		bf["power"] = _slot_power(t, fx, power)
		bf["dir"] = Vector3(sin(t.rotation.y), 0, cos(t.rotation.y))
		bf["acc"] = {}
		bf["hits"] = 0
		t.add_status("blade_fan", float(bf.get("secs", 1.5)), bf)
		t.add_status("channel_root", float(bf.get("secs", 1.5)))
		t.move_target = null
		t.attack_target = null
		var col2 = Color.html(str(bf.get("color", "#c01818")))
		SkillVfx.play(t.arena, "tele", col2, {"center": t.global_position, "origin": t.global_position, "dir": bf["dir"], "shape": "cone",
			"radius": float(bf.get("radius", 5.5)), "half": float(bf.get("cone", 70.0)) * 0.5, "dur": float(bf.get("secs", 1.5))})
	if fx.has("altar"):
		var al = fx["altar"].duplicate()
		al["power"] = _slot_power(t, fx, power)
		al["center"] = Vector3(t.global_position.x, 0, t.global_position.z)
		al["left"] = float(al.get("secs", 4.0))
		al["acc"] = 0.0
		al["rr"] = 0
		al["inside"] = []
		al["got"] = {}
		var r = float(al.get("radius", 8.0))
		for e in t.arena.units:
			if e.kind == "hero" and e.team != t.team and not e.dead and _flat_dist(e.global_position, al["center"]) <= r:
				al["inside"].append(e)
		var l = t.passive_state.get("x_altars", [])
		l.append(al)
		t.passive_state["x_altars"] = l
		var col3 = Color.html(str(al.get("color", "#b01020")))
		SkillVfx.play(t.arena, "altar", col3, {"center": al["center"], "radius": r, "dur": al["left"], "accent": Color(1.0, 0.22, 0.14)})
		_log("altar", {"inside": al["inside"].size(), "r": r})


## Power of the skill whose self_fx is `fx` (Skills.cast applies self_fx without the slot's skill-level scale).
static func _slot_power(t, fx: Dictionary, power: float) -> float:
	for s in t.skills:
		if is_same(s["data"].get("self_fx", null), fx):
			return Skills.power_of(t, s["data"], s)
	return power


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# =============================================================================================== brace (W youth)

## Skills.on_hurt hook: an enemy hero hit the bracing unit.
static func brace_hit(u, source) -> void:
	var st = u.passive_state.get("x_brace", null)
	if st == null or source == null or not is_instance_valid(source):
		return
	var src = source
	if source.kind == "summon" and Unit.valid(source.summon_owner):
		src = source.summon_owner
	if src.kind == "hero" and src.team != u.team:
		st["hit"] = true


static func _brace_end(u) -> void:
	var st = u.passive_state["x_brace"]
	u.passive_state.erase("x_brace")
	_log("brace_end", {"hit": st["hit"]})
	if not st["hit"] or u.dead:
		return
	var b = st["cfg"]
	var r = float(b.get("radius", 3.5))
	var col = Color.html(str(b.get("color", "#ffc040")))
	SkillVfx.play(u.arena, "nova", col, {"center": u.global_position, "radius": r, "accent": Color(1.0, 0.95, 0.7)})
	PixelFx.play(u.arena, "ground_slam", u.global_position, {"scale": 0.8})
	u.arena.audio.play("hit_heavy", u.global_position)
	for e in Skills.units_in_circle(u.arena, u.global_position, r):
		if Skills._valid_enemy(u, e):
			Skills.apply_enemy_fx(u, b.get("fx", {}), e, float(st["power"]), {"origin": u.global_position})
	u.passive_state["x_bf_until"] = u.arena.elapsed + float(b.get("empower", 3.0))
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), "金刚震", col)


# =============================================================================================== charge / grapple (Q / R youth)

## Skills._dash hook for dash.charge / dash.grapple. Returns true when handled.
static func dash(ctx: Dictionary) -> bool:
	var sk = ctx["sk"]
	var dd = sk["dash"]
	if dd.has("grapple"):
		_grapple(ctx)
		return true
	if not dd.has("charge"):
		return false
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var from: Vector3 = ctx["origin"]
	var dir: Vector3 = ctx["dir"]
	var to = arena.clamp_point(from + dir * float(dd["dist"]))
	var rad = float(sk.get("radius", 1.2))
	var first = null
	var best = 1e9
	for pass_heroes in [true, false]:
		for e in Skills.units_along_segment(arena, caster, from, to, rad):
			if not Skills._valid_enemy(caster, e) or (pass_heroes and e.kind != "hero") or e.kind in STRUCTS:
				continue
			var along = (e.global_position - from).dot(dir)
			if along < best:
				best = along
				first = e
		if first != null:
			break
	if first != null:
		to = arena.clamp_point(from + dir * maxf(0.0, best - first.radius - 0.6))
	var secs = maxf(from.distance_to(to) / float(dd.get("speed", 26.0)), 0.06)
	caster.displace(to - from, secs)
	Skills._vfx(ctx, {"origin": from, "dir": dir, "center": to, "radius": 1.6, "from": from, "to": to})
	SkillVfx.play(arena, "tele", Color.html(str(sk.get("vfx_color", "#ffb040"))), {"shape": "line", "from": from, "to": to, "width": rad * 2.0, "dur": secs, "center": to, "minor": true})
	if first == null:
		return true
	var tgt_id = first.get_instance_id()   # the lambda keeps the id, not the unit: a minion freed meanwhile is just skipped
	var slot = null
	for s in caster.skills:
		if is_same(s["data"], ctx.get("slot_data", null)) or str(s["data"].get("key", "")) == str(sk.get("key", "")):
			slot = s
	Skills.after(caster, secs, func():
		var tgt = instance_from_id(tgt_id)
		if not Unit.valid(caster) or tgt == null or not Unit.valid(tgt):
			return
		Skills._hit_set(ctx, [tgt], caster.global_position)
		PixelFx.play(arena, "hit_blunt", tgt.global_position, {"height": 1.0, "scale": 0.9})
		if tgt.kind == "hero" and slot != null and sk.has("hero_refund"):
			slot["cd_left"] = float(slot["cd_left"]) * (1.0 - float(sk["hero_refund"]))
			arena.spawn_popup(caster.global_position + Vector3(0, 3.0, 0), "冷却 -%d%%" % int(float(sk["hero_refund"]) * 100.0), Color(1.0, 0.8, 0.4))
		_log("charge", {"hit": tgt.kind, "cd": float(slot["cd_left"]) if slot != null else -1.0}))
	return true


static func _grapple(ctx: Dictionary) -> void:
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var tgt = ctx["target"]
	if tgt == null or not Unit.valid(tgt):
		return
	var from: Vector3 = ctx["origin"]
	var dir: Vector3 = ctx["dir"]
	var dd = sk["dash"]
	var to = arena.clamp_point(tgt.global_position - dir * (tgt.radius + 0.9))
	var secs = maxf(from.distance_to(to) / float(dd.get("speed", 26.0)), 0.06)
	caster.add_status("cc_immune", secs + 0.15)
	caster.add_status("unstoppable", secs + 0.15)
	caster.displace(to - from, secs)
	Skills._vfx(ctx, {"origin": from, "dir": dir, "center": to, "radius": 1.6, "from": from, "to": to})
	var g = dd["grapple"]
	var tgt_id = tgt.get_instance_id()   # captured instead of the unit (it can be freed before the landing)
	Skills.after(caster, secs, func():
		var t = instance_from_id(tgt_id)
		if not Unit.valid(caster) or t == null or not Unit.valid(t):
			return
		var fx = sk.get("fx", {}).duplicate()
		fx["suppress"] = float(g.get("suppress", 1.0))
		var hp0 = t.hp
		Skills.apply_enemy_fx(caster, fx, t, ctx["power"], {"origin": caster.global_position})
		var col = Color.html(str(sk.get("vfx_color", "#ff7020")))
		var sp = {"center": t.global_position, "radius": 2.6, "accent": Color(1.0, 0.85, 0.4)}
		var lk = Skills.fx_key(caster, sk) + ".land"
		if FxKit.has_recipe(lk):   # the hero's own slam look
			sp["fxk"] = lk
			sp["origin"] = t.global_position
			sp["dir"] = dir
		SkillVfx.play(arena, "slam", col, sp)
		PixelFx.play(arena, "ground_slam", t.global_position, {"scale": 1.0})
		arena.audio.play("hit_heavy", t.global_position)
		if caster.is_player:
			CombatFx.hit_stop(arena, 0.08, t)
		_log("grapple", {"dmg": hp0 - t.hp, "stun": t.stun_left}))


# =============================================================================================== blink waves (Q asura)

## Skills._blink hook (before the move): wall phasing end point.
static func blink_end(ctx: Dictionary, to: Vector3) -> Vector3:
	var sk = ctx["sk"]
	if not sk.has("phase"):
		return to
	var from: Vector3 = ctx["origin"]
	var dist = from.distance_to(to)
	var ph = SkillExt.phase_end(ctx["arena"], from, ctx["dir"], dist, sk["phase"])
	if ph["phased"]:
		_log("phase", {"from": from, "to": ph["to"]})
	return ph["to"]


## Skills._blink hook (after the move): delayed slash waves along the path.
static func waves(ctx: Dictionary, from: Vector3, to: Vector3) -> void:
	var sk = ctx["sk"]
	if not sk.has("waves"):
		return
	var wv = sk["waves"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var col = Color.html(str(wv.get("color", sk.get("vfx_color", "#ffc040"))))
	var width = float(wv.get("width", 1.6))
	var n = int(wv.get("count", 3))
	var d0 = float(wv.get("delay", 0.35))
	var gap = float(wv.get("gap", 0.22))
	SkillVfx.play(arena, "tele", col, {"shape": "line", "from": from, "to": to, "width": width * 2.0, "dur": d0 + gap * (n - 1), "center": to})
	var power = float(ctx["power"])
	for i in n:
		Skills.after(caster, d0 + gap * i, func():
			if not Unit.valid(caster) or not arena.running:
				return
			SkillVfx.play(arena, "wave", col, {"from": from, "to": to, "width": width, "center": (from + to) * 0.5})
			var hits = 0
			for e in Skills.units_along_segment(arena, caster, from, to, width):
				if Skills._valid_enemy(caster, e):
					Skills.apply_enemy_fx(caster, wv.get("fx", {}), e, power, {"origin": from})
					SkillVfx.hit_spark(arena, col, e.global_position)
					hits += 1
			_log("wave", {"i": i, "hits": hits}))


# =============================================================================================== blade fan (W asura)

static func _fan_tick(u, delta: float) -> void:
	var st = u.status["blade_fan"]
	if u.stun_left > 0.0 or u.has_status("silence") or u.dead:
		u.status.erase("blade_fan")
		u.status.erase("channel_root")
		return
	var r = float(st.get("radius", 5.5))
	var half = float(st.get("cone", 70.0)) * 0.5
	var dir: Vector3 = st["dir"]
	var tick = float(st.get("tick", 0.3))
	var fast = float(st.get("fast", 0.4))
	var acc: Dictionary = st["acc"]
	var col = Color.html(str(st.get("color", "#c01818")))
	st["vt"] = float(st.get("vt", 0.0)) - delta
	if st["vt"] <= 0.0:
		st["vt"] = 0.18
		SkillVfx.play(u.arena, "crescent", col, {"origin": u.global_position, "dir": dir.rotated(Vector3.UP, randf_range(-0.5, 0.5)),
			"center": u.global_position + dir * r * 0.55, "radius": r * 0.6, "minor": true})
	for e in Skills.units_in_cone(u.arena, u, u.global_position, dir, r, half * 2.0):
		if not Skills._valid_enemy(u, e) or e.kind in STRUCTS:
			continue
		var id = e.get_instance_id()
		# interval shrinks with the target's hp: full hp -> tick, 0 hp -> tick x fast
		var hr = clampf(e.hp / maxf(e.max_hp, 1.0), 0.0, 1.0)
		var iv = tick * (fast + (1.0 - fast) * hr)
		acc[id] = float(acc.get(id, iv)) + delta
		if acc[id] < iv:
			continue
		acc[id] = 0.0
		Skills.apply_enemy_fx(u, st.get("fx", {}), e, float(st["power"]), {"origin": u.global_position})
		if st.get("on_hit", false) and not u.item_passives.is_empty() and Unit.valid(e):
			ItemPassives.on_attack(u, e)
		SkillVfx.hit_spark(u.arena, col, e.global_position)
		st["hits"] = int(st["hits"]) + 1
		_log("fan", {"iv": iv, "hr": hr, "id": id})


# =============================================================================================== altar (R asura)

static func _altar_tick(u, list: Array, delta: float) -> void:
	for al in list.duplicate():
		al["left"] = float(al["left"]) - delta
		if al["left"] <= 0.0 or u.dead:
			list.erase(al)
			_log("altar_end", {"got": al["got"].duplicate()})
			continue
		var c: Vector3 = al["center"]
		var r = float(al.get("radius", 8.0))
		# no walls, but nobody who was inside gets out: pulled back to the rim (blinks / flashes included)
		for e in (al["inside"] as Array).duplicate():
			if not Unit.valid(e):
				al["inside"].erase(e)   # died inside: forgotten, so the respawned hero is not dragged back from the fountain
				continue
			var off = e.global_position - c
			off.y = 0.0
			if off.length() > r:
				e.global_position = u.arena.clamp_point(c + off.normalized() * (r - 0.3))
				e.move_target = null
				_log("leash", {"id": e.get_instance_id()})
		al["acc"] = float(al["acc"]) + delta * float(al.get("rate", 10.0))
		if al["acc"] < 1.0:
			continue
		var targets = []
		for e in u.arena.units:
			if e.dead or e.team == u.team or not e.is_targetable():
				continue
			if not (e.kind == "hero" or e.team == -1 or e.kind in STRUCTS):
				continue
			if _flat_dist(e.global_position, c) <= r + e.radius:
				targets.append(e)
		if targets.is_empty():
			al["acc"] = minf(float(al["acc"]), 1.0)
			continue
		var col = Color.html(str(al.get("color", "#b01020")))
		# fixed slashes per second shared round-robin: fewer enemies -> each one is cut more often
		while al["acc"] >= 1.0:
			al["acc"] = float(al["acc"]) - 1.0
			var t = targets[int(al["rr"]) % targets.size()]
			al["rr"] = int(al["rr"]) + 1
			if not Unit.valid(t):
				continue
			Skills.apply_enemy_fx(u, al.get("fx", {}), t, float(al["power"]), {"origin": t.global_position})
			SkillVfx.play(u.arena, "skyfall", col, {"center": t.global_position, "radius": 1.0, "minor": true})
			var id = t.get_instance_id()
			al["got"][id] = int(al["got"].get(id, 0)) + 1
		al["n"] = targets.size()


# =============================================================================================== AI

## HeroAI hook: true = do not cast skill `i` now. Form switch: youth -> asura at >= 50 meter in a fight or to finish a low target;
## asura -> youth when the meter is spent, when jungling, or when low on hp. Brace only with an enemy hero close.
static func ai_skip(u, i: int, sk: Dictionary, focus) -> bool:
	if not has_dual(u):
		return false
	var mode = str(u.brain.get("mode", ""))
	var m = SkillExt.meter(u)
	var fhero = focus != null and Unit.valid(focus) and focus.kind == "hero" and focus.team != u.team
	var dist = u.distance_to(focus) if focus != null and Unit.valid(focus) else 99.0
	if sk.get("self_fx", {}).get("form_swap", false):
		var def = str(dual(u).get("default", ""))
		if cur(u) == def:
			if mode in ["jungle", "objective"] and not fhero:
				return true
			if fhero and dist < 9.0 and (m >= 50.0 or (focus.hp / focus.max_hp < 0.35 and m >= 20.0)):
				return false
			return true
		if m < 10.0 or (mode in ["jungle", "objective"] and not fhero) or u.hp / u.max_hp < 0.3:
			return false
		return true
	if sk.get("self_fx", {}).has("brace"):
		return not (fhero and dist < 6.0)
	if sk.get("self_fx", {}).has("altar"):
		return not (fhero and dist < float(sk["self_fx"]["altar"].get("radius", 8.0)) * 0.75)
	return false


# =============================================================================================== net / visuals

## SkillExt.net_state hook: form + off-form cooldowns.
static func net_state(h, d: Dictionary) -> void:
	if not has_dual(h):
		return
	d["fm"] = cur(h)
	var o = other(h)
	var fc = {}
	for key in _form_keys(h):
		var v = cd_of(h, o, key)
		if v > 0.0:
			fc[key] = snappedf(v, 0.1)
	if not fc.is_empty():
		d["fc"] = fc


static func apply_net(h, d: Dictionary) -> void:
	if not d.has("fm") or not has_dual(h):
		return
	swap_data(h, str(d["fm"]))
	h.passive_state["x_fcd_net"] = d.get("fc", {})


## Unit._update_visual hook: sprite of the current form (unit_models <id> / form "model" key).
static func visual_tick(u) -> void:
	if u.kind != "hero" or u._sprite_mat == null or u.passive_state.is_empty():
		return
	var d = dual(u)
	if d.is_empty():
		return
	var n = int(u.passive_state.get("x_dual_n", 0))
	if int(u.get_meta("x_fvis", 0)) == n:
		return
	u.set_meta("x_fvis", n)
	var key = str(form_cfg(u).get("model", u.hero_data.get("id", "")))
	var spec = GameData.models().get(key, {})
	if spec.has("sprite") and ResourceLoader.exists(spec["sprite"]):
		u._sprite_mat.set_shader_parameter("tex", load(spec["sprite"]))


## Icon of a skill dict for the HUD / touch / skill panel (forms carry their own "icon" suffix).
static func icon_path(hero_id: String, sk: Dictionary) -> String:
	return "res://assets/art/skill_%s_%s.png" % [hero_id, str(sk.get("icon", sk.get("key", "Q")))]


## Portrait for the current form (HUD portrait).
static func portrait_path(u) -> String:
	var p = str(form_cfg(u).get("portrait", ""))
	return p if p != "" else "res://assets/art/portrait_%s.png" % str(u.hero_data.get("id", ""))


## Voice line subtitle above the hero (local, also run by clients from apply_net).
static func subtitle(u, to: String) -> void:
	var lines = dual(u).get("lines", {}).get(to, [])
	if lines.is_empty() or u.arena == null or not u.is_inside_tree():
		return
	var n = int(u.passive_state.get("x_dual_n", 0))
	var text = str(lines[n % lines.size()])
	u.passive_state["x_last_line"] = text
	if u.arena.has_method("fx_hidden") and u.arena.fx_hidden(u.global_position):
		return
	var sub_key = "x_sub_%s_%d" % [str(u.hero_data.get("id", "")), int(u.team)]   # one line per hero at a time: a quick re-switch replaces it
	var old = u.arena.get_meta(sub_key) if u.arena.has_meta(sub_key) else null
	if old != null and is_instance_valid(old):
		old.queue_free()
	var l = Label3D.new()
	u.arena.set_meta(sub_key, l)
	l.text = text
	l.font = u.arena._font
	l.font_size = 34
	l.pixel_size = 0.011
	l.modulate = Color.html(str(form_cfg(u).get("accent", "#ffd070"))).lightened(0.25)
	l.outline_size = 9
	l.outline_modulate = Color(0.05, 0.02, 0.02, 0.9)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	u.arena.add_child(l)
	l.global_position = u.global_position + Vector3(0, 4.3, 0)
	var tw = l.create_tween()
	tw.tween_interval(1.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)


# =============================================================================================== VFX styles (SkillVfx.play)

## Extra SkillVfx styles: form_burst, lightning, crescent, bell, slam, wave, altar, skyfall. Built from SkillVfx's ground / shell /
## particle primitives so the VfxStyle caps and the quality setting apply.
static func vfx(arena, style: String, color: Color, acc: Color, p: Dictionary) -> void:
	var c: Vector3 = p.get("center", p.get("origin", Vector3.ZERO))
	var r = float(p.get("radius", 2.0))
	match style:
		"form_burst":
			SkillVfx._ground(arena, c, r, color, acc, {"mode": 1, "life": 0.55, "alpha": 0.9, "r0": 0.15, "y": 0.14})
			SkillVfx._ground(arena, c, r * 0.8, color.darkened(0.2), acc, {"mode": 0, "life": 0.8, "alpha": 0.45, "runes": 8, "spin": 1.6, "soft": 0.3, "y": 0.1})
			SkillVfx._particles(arena, c + Vector3(0, 0.3, 0), color.lerp(acc, 0.3), 30, 0.8, {"emit_radius": 0.8, "dir": Vector3(0, 1, 0), "spread": 25.0, "speed": 5.0, "size": 0.22, "explosiveness": 0.6})
			SkillVfx._flare(arena, c + Vector3(0, 1.4, 0), color, 2.6, 0.35)
			SkillVfx._flash_light(arena, color, c, 2.2, 0.5)
		"lightning":
			_bolt(arena, c, color, acc)
			SkillVfx._ground(arena, c, r, color, acc, {"mode": 1, "life": 0.35, "alpha": 0.95, "r0": 0.1, "y": 0.15})
			SkillVfx._particles(arena, c + Vector3(0, 1.0, 0), color.lerp(Color.WHITE, 0.3), 18, 0.35, {"speed": 7.0, "gravity": Vector3(0, -6, 0), "size": 0.14})
			SkillVfx._flare(arena, c + Vector3(0, 1.2, 0), color, 2.2, 0.22)
			SkillVfx._flash_light(arena, color, c, 3.0, 0.3)
		"crescent":
			var dir: Vector3 = p.get("dir", Vector3.FORWARD)
			var yaw = atan2(dir.x, dir.z)
			var pos = Vector3(c.x, 1.0, c.z) - dir * (r * 0.5)
			SkillVfx._arc_swipe(arena, pos, yaw, r, color, false, 0.0, 0.0, 1.1, 0.2, 0.9)
			SkillVfx._arc_swipe(arena, pos, yaw, r * 1.03, acc.lerp(Color(1, 0.6, 0.5), 0.4), true, 0.0, 0.0, 1.1, 0.18, 0.8)
			SkillVfx._particles(arena, Vector3(c.x, 0.9, c.z), color, 6, 0.3, {"speed": 3.5, "size": 0.14, "gravity": Vector3(0, -5, 0)})
		"bell":
			var dur = float(p.get("dur", 1.2))
			var d = SkillVfx._shell(arena, SkillVfx._hemi, Vector3(c.x, 0.0, c.z), Vector3(r, r * 1.25, r), color, acc, {"mode": 0, "life": dur, "alpha": 0.55, "fade": 0.3})
			SkillVfx._ground(arena, c, r * 1.3, color, acc, {"mode": 0, "life": dur, "alpha": 0.5, "runes": 8, "spin": 0.9, "soft": 0.25, "y": 0.1})
			SkillVfx._particles(arena, c + Vector3(0, 0.2, 0), acc, 20, dur, {"emit_radius": r, "dir": Vector3(0, 1, 0), "spread": 10.0, "speed": 1.6, "size": 0.16, "explosiveness": 0.1})
			if d == null:
				return
		"slam":
			SkillVfx._ground(arena, c, r, color, acc, {"mode": 1, "life": 0.5, "alpha": 1.0, "r0": 0.1, "y": 0.15})
			SkillVfx._ground(arena, c, r * 0.7, color.darkened(0.3), acc, {"mode": 0, "life": 1.0, "alpha": 0.55, "runes": 0, "soft": 0.5, "y": 0.1})
			SkillVfx._particles(arena, c + Vector3(0, 0.2, 0), color.lerp(Color(0.4, 0.3, 0.2), 0.4), 30, 0.7, {"emit_radius": r * 0.5, "dir": Vector3(0, 1, 0), "spread": 40.0, "speed": 6.0, "gravity": Vector3(0, -12, 0), "size": 0.25})
			_bolt(arena, c, acc, color)
			SkillVfx._flash_light(arena, color, c, 3.2, 0.5)
		"wave":
			var a: Vector3 = p.get("from", c)
			var b: Vector3 = p.get("to", c)
			var dv = Vector3(b.x - a.x, 0, b.z - a.z)
			if dv.length() < 0.2:
				return
			var yaw2 = atan2(dv.x, dv.z)
			var mid = (a + b) * 0.5
			SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.4, mid.z), Vector3(float(p.get("width", 1.6)), 1.0, dv.length() * 0.5), color, acc, {"mode": 2, "life": 0.35, "alpha": 1.0, "yaw": yaw2, "head": 0.5, "fade": 0.3})
			SkillVfx._afterimages(arena, a, b, yaw2, color, acc)
			var steps = 3 if Settings.vfx_quality() >= 1 else 1
			for k in steps:
				var q = a.lerp(b, (k + 0.5) / steps)
				SkillVfx._arc_swipe(arena, Vector3(q.x, 0.9, q.z), yaw2 + PI * 0.5, 1.5, color, true, 0.03 * k, 0.0, 1.2, 0.2, 0.9)
		"altar":
			var dur2 = float(p.get("dur", 4.0))
			SkillVfx._ground(arena, c, r, color, acc, {"mode": 0, "life": dur2, "alpha": 0.5, "runes": 12, "spin": 0.25, "soft": 0.06, "rim": 0.05, "pulse": 1.5, "y": 0.09, "prio": -4})
			SkillVfx._ground(arena, c, r, color.darkened(0.35), acc, {"mode": 1, "life": 0.9, "alpha": 0.9, "r0": 0.05, "y": 0.13})
			SkillVfx._ground(arena, c, r * 0.35, acc, color, {"mode": 0, "life": dur2, "alpha": 0.35, "runes": 6, "spin": -0.8, "soft": 0.4, "y": 0.11, "deco": true})
			var moon = SkillVfx._flare(arena, c + Vector3(0, 9.0, 0), Color(0.85, 0.08, 0.1), 7.0, dur2)
			if moon != null:
				moon.scale = Vector3.ONE * 7.0
			SkillVfx._particles(arena, c + Vector3(0, 0.3, 0), color, 40, 2.0, {"emit_radius": r * 0.9, "dir": Vector3(0, 1, 0), "spread": 8.0, "speed": 1.4, "size": 0.22, "explosiveness": 0.05})
			SkillVfx._flash_light(arena, color, c, 2.5, dur2 * 0.5)
		"skyfall":
			var top = c + Vector3(randf_range(-0.6, 0.6), 7.0, randf_range(-0.6, 0.6))
			_streak(arena, top, Vector3(c.x, 0.6, c.z), color, acc)
			SkillVfx._ground(arena, c, r, color, acc, {"mode": 1, "life": 0.28, "alpha": 0.85, "r0": 0.2, "y": 0.14})
			SkillVfx._arc_swipe(arena, Vector3(c.x, 1.0, c.z), randf() * TAU, 1.2, color, true, 0.08, 0.0, 1.3, 0.18, 0.9)


## Jagged golden-red bolt from the sky onto `c` (thin glowing boxes along a jittered polyline).
static func _bolt(arena, c: Vector3, color: Color, acc: Color) -> void:
	var pts = [c + Vector3(randf_range(-0.8, 0.8), 7.5, randf_range(-0.8, 0.8))]
	var segs = 6 if Settings.vfx_quality() >= 1 else 3
	for i in range(1, segs):
		var k = float(i) / segs
		var base = pts[0].lerp(c + Vector3(0, 0.4, 0), k)
		pts.append(base + Vector3(randf_range(-0.55, 0.55), 0, randf_range(-0.55, 0.55)))
	pts.append(c + Vector3(0, 0.4, 0))
	for i in range(pts.size() - 1):
		_streak(arena, pts[i], pts[i + 1], color if i % 2 == 0 else acc.lerp(color, 0.5), Color.WHITE, 0.09, 0.22)


static func _streak(arena, a: Vector3, b: Vector3, color: Color, acc: Color, th := 0.12, life := 0.3) -> void:
	var len = a.distance_to(b)
	if len < 0.05:
		return
	var m = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(th, th, len)
	m.mesh = bm
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if Settings.vfx_quality() >= 1 else BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = Color(color.lerp(acc, 0.2).r, color.lerp(acc, 0.2).g, color.lerp(acc, 0.2).b, 0.95)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arena.add_child(m)
	m.global_position = (a + b) * 0.5
	if absf((b - a).normalized().dot(Vector3.UP)) > 0.999:
		m.look_at(b, Vector3.FORWARD)
	else:
		m.look_at(b, Vector3.UP)
	var tw = arena.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, life).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(m, "scale", Vector3(0.3, 0.3, 1.0), life)
	tw.tween_callback(m.queue_free)
