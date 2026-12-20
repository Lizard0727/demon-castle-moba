class_name Skills
extends RefCounted
## Skill engine v2. Skill dictionaries live in hero_roster.json; the schema is documented in
## docs/skill-schema.md. Actions: burst, line, projectile, dash, blink, zone, summon, channel, buff.
## Everything here is data-driven: a skill is {action, at, range, radius, fx, ally_fx, self_fx, ...}.
## Engine primitives v3 (docs/skill-schema.md "v3 primitives"): at ally|any, echo, blink to swap, summon taunt/zone,
## enemy fx taunt/tether/soul_link/brand/wound/cull/steal/banish/vs_structure, ally fx pull_to/guard/shield_burst/
## reflect/objective, skill flag ally_minions. Unit hooks call on_hurt / consume_brand / taunt_update below.
## Engine primitives v4 (meters/forms, wall phasing, prism bounces, puppets, curse, disguise, barrage...) live in
## SkillExt (src/gameplay/skill_ext.gd); this file only calls its hooks.

const MINION_KINDS = ["minion", "ranged_minion", "super_minion", "cannon"]
const STRUCTURE_KINDS = ["tower", "seal", "throne"]
const BUFF_STATUSES = ["haste", "reduce", "atk_speed", "lifesteal", "reflect", "objective", "clarity", "fury"]


# ------------------------------------------------------------------ helpers

## Converts legacy v1 skill dictionaries (shape/damage/stun...) to the v2 layout (cached in place).
static func normalize(sk):
	if sk.has("action") or not sk.has("shape"):
		return sk
	var fx = {}
	for k in ["damage", "stun", "sanity_enemy", "low_sanity_bonus"]:
		if sk.has(k):
			fx[k] = sk[k]
	var ally = {}
	if sk.has("heal"):
		ally["heal"] = sk["heal"]
	if sk.has("shield"):
		ally["shield"] = sk["shield"]
	if sk.has("sanity_ally"):
		ally["sanity"] = sk["sanity_ally"]
	var selfx = {}
	if sk.has("buff"):
		var b = sk["buff"]
		if b.has("dmg_mult"):
			selfx["dmg"] = {"mult": b["dmg_mult"], "secs": b["secs"]}
		if b.has("speed_mult"):
			selfx["speed"] = {"mult": b["speed_mult"], "secs": b["secs"]}
	if sk.has("sanity_self"):
		selfx["sanity"] = sk["sanity_self"]
	sk["fx"] = fx
	sk["ally_fx"] = ally
	sk["self_fx"] = selfx
	match sk["shape"]:
		"self":
			sk["action"] = "burst"
			sk["at"] = "self"
		"circle":
			sk["action"] = "burst"
			sk["at"] = "point"
		"line":
			sk["action"] = "line"
			sk["at"] = "dir"
		"dash":
			sk["action"] = "dash"
			sk["at"] = "dir"
			sk["dash"] = {"dist": sk["dash"], "speed": 30.0}
	return sk


## Max distance at which casting makes sense (used by the AI and range indicators).
static func reach(sk):
	sk = normalize(sk)
	match sk.get("action", "burst"):
		"burst":
			return sk.get("radius", 3.0) if sk.get("at", "self") == "self" else sk.get("range", 6.0)
		"dash":
			return absf(sk["dash"]["dist"]) + sk.get("radius", 1.5)
		"channel", "buff":
			return sk.get("radius", 0.0)
		"zone":
			return sk.get("range", 0.0) if sk.get("at", "point") == "point" else sk["zone"].get("radius", 3.0)
		"summon":
			return sk.get("range", 4.0)
		_:
			return sk.get("range", 6.0)


## Coarse role of a skill for the AI: damage, cc, heal, shield, engage, escape, buff, summon, zone, ult.
static func ai_role(sk):
	sk = normalize(sk)
	if sk.has("ai"):
		return sk["ai"]
	var act = sk.get("action", "burst")
	if act == "dash":
		return "escape" if sk["dash"]["dist"] < 0 else "engage"
	if act == "blink":
		return "escape" if sk.get("ai_escape", false) else "engage"
	if act == "summon":
		return "summon"
	var ally = sk.get("ally_fx", {})
	if (ally.has("heal") or ally.has("shield") or ally.has("sanity") or ally.has("haste")) and sk.get("fx", {}).is_empty():
		return "heal" if ally.has("heal") else "shield"
	if act == "buff":
		return "buff"
	return "damage"


## Projectile speed of a skill (0 for instant skills); used by the AI for target leading.
static func speed_of(sk):
	sk = normalize(sk)
	if sk.get("action", "") == "projectile":
		return sk.get("proj", {}).get("speed", 20.0)
	return 0.0


static func can_cast(caster, idx):
	if caster.stun_left > 0.0 or caster.madness_left > 0.0 or caster.has_status("silence") or caster.has_status("fear"):
		return false
	if idx < 0 or idx >= caster.skills.size():
		return false
	var s = caster.skills[idx]
	if int(s.get("level", 1)) <= 0 and not s["data"].get("innate", false):   # v5 innate: e.g. the form-switch key
		return false
	if not SkillForm.can_cast(caster, s["data"]):   # v5 meter_cost
		return false
	if not SkillExtG.can_cast(caster, s):   # G: rifts / data fragments needed, grounded, error pause
		return false
	var xe = SkillExtE.can_cast(caster, idx)   # E: fusion unlock window, evolved-variant cooldown, stasis (skill_ext_e.gd)
	if xe >= 0:
		return xe == 1
	if s.get("recast_left", 0.0) > 0.0 and s["data"].has("recast"):
		return true
	return s["cd_left"] <= 0.0


static func power_of(caster, sk = null, slot = null):
	var arena = caster.arena
	var lvl_mult = 1.0 + arena.balance["hero"]["stat_per_level"] * (caster.level - 1)
	var dt = caster.default_dmg_type()
	if sk != null and sk.has("dmg_type"):
		dt = sk["dmg_type"]
	var gear = 1.0 + caster.item_bonus["skill_dmg"]
	if dt == "phys":
		gear = 1.0 + 0.5 * caster.item_bonus["atk"] / maxf(float(caster.base_stats.get("atk", 40.0)), 30.0)
	var scale = 1.0
	if slot != null and sk != null:
		scale = 1.0 + skill_per_level(caster, sk, slot) * float(maxi(int(slot.get("level", 1)) - 1, 0))
	return lvl_mult * gear * scale


## `power` with the hero-level and gear factors divided out (what is left: the skill-level scale), for atk_ratio damage.
static func ratio_power(caster, fx, power):
	var lvl_mult = 1.0 + caster.arena.balance["hero"]["stat_per_level"] * (caster.level - 1)
	var gear = 1.0 + caster.item_bonus["skill_dmg"]
	if str(fx.get("dmg_type", caster.default_dmg_type())) == "phys":
		gear = 1.0 + 0.5 * caster.item_bonus["atk"] / maxf(float(caster.base_stats.get("atk", 40.0)), 30.0)
	return power / maxf(lvl_mult * gear, 0.01)


## Damage/heal/shield growth per extra skill level (ult grows faster; skill "scale" overrides).
static func skill_per_level(caster, sk, slot):
	var cfg = caster.arena.balance["hero"]
	var is_ult = caster.skills.size() > 3 and caster.skills[3] == slot
	var per = float(cfg["ult_per_level"] if is_ult else cfg["skill_per_level"])
	return float(sk.get("scale", {}).get("per_level", per))


## Cooldown (seconds) of a skill at its current level.
static func cooldown_of(caster, slot):
	var cfg = caster.arena.balance["hero"]
	var sk = slot["data"]
	var is_ult = caster.skills.size() > 3 and caster.skills[3] == slot
	var per = float(sk.get("scale", {}).get("cd_per_level", cfg["ult_cd_per_level"] if is_ult else cfg["cd_per_level"]))
	return float(sk["cd"]) * (1.0 - per * float(maxi(int(slot.get("level", 1)) - 1, 0)))


# -------------------------------------------------------------------- cast

static func cast(caster, idx, point):
	if not can_cast(caster, idx):
		return false
	var slot = caster.skills[idx]
	var sk = normalize(slot["data"])
	var arena = caster.arena
	var recasting = false
	if slot.get("recast_left", 0.0) > 0.0 and sk.has("recast"):
		recasting = true
		var parent_key = str(sk.get("key", ""))
		sk = normalize(sk["recast"]["skill"])
		if not sk.has("key") and not sk.has("fx_key"):   # unnamed recasts get their own effect recipe "<hero>.<key>.再施放"
			sk = sk.duplicate()
			sk["fx_key"] = parent_key + ".再施放"
	else:
		sk = SkillExtE.variant(caster, slot, sk)   # E: evolved skill at full souls
		sk = SkillExtG.variant(caster, slot, sk)   # G: AEGIS overclock, ECHO rewritten rule
	var cost = SkillExtE.cost(caster, sk)   # E: passive cost_mult, free_cast
	if cost > 0.0 and caster.sanity <= cost + 1.0:
		return false
	var origin = caster.global_position
	origin.y = 0.0
	var aim = point if recasting else SkillExtG.aim(caster, sk, point)   # G: AEGIS ally lock, RIFT rift pick
	var sanity_cfg = arena.balance["sanity"]
	if caster.sanity < sanity_cfg["low_threshold"]:
		var err = deg_to_rad(randf_range(-1.0, 1.0) * sanity_cfg["aim_error_deg"])
		aim = origin + (point - origin).rotated(Vector3.UP, err)
	var to_aim = aim - origin
	to_aim.y = 0.0
	var dir = Vector3(sin(caster.rotation.y), 0, cos(caster.rotation.y))
	var aim_dist = to_aim.length()
	if aim_dist > 0.01:
		dir = to_aim / aim_dist
	var at = sk.get("at", "self")
	var target = null
	if at == "target":
		if sk.has("target_status"):   # v4: only a target marked by the caster (e.g. prey)
			target = SkillExt.find_status_target(caster, point, sk.get("range", 8.0), str(sk["target_status"]))
		elif sk.has("target_kind"):   # v4: e.g. only enemy heroes
			target = SkillExt.find_kind_target(caster, point, sk.get("range", 8.0), str(sk["target_kind"]))
		else:
			target = find_target(caster, point, sk.get("range", 8.0))
		if target == null:
			return false
	elif at == "ally" or at == "any":
		target = SkillExtF.mark_target(caster, sk, point) if sk.has("to_mark") else find_hero(caster, point, sk.get("range", 8.0), at == "any")   # F: marked ally only
		if target == null:
			return false
	if target != null:
		var td = target.global_position - origin
		td.y = 0.0
		if td.length() > 0.01:
			dir = td.normalized()
		aim_dist = td.length()
	var ctx = {"caster": caster, "arena": arena, "origin": origin, "dir": dir, "point": origin + dir * aim_dist,
		"sk": sk, "power": power_of(caster, sk, slot), "target": target, "dist": aim_dist,
		"anchor": slot.get("anchor", {"origin": origin, "point": point})}
	caster.face_point(origin + dir)
	if sk.has("dmg_type"):
		for fk in ["fx", "explode_fx"]:
			if sk.has(fk) and sk[fk] is Dictionary and not sk[fk].has("dmg_type"):
				sk[fk]["dmg_type"] = sk["dmg_type"]
	var cue = sk.get("sfx", "cast_dark")
	if float(sk.get("delay", 0.0)) > 0.0 and cue in ["hit", "hit_heavy", "hit_wet"]:
		cue = "swing"   # telegraphed skill: the wind-up whooshes now, the impact sound plays when it lands (Juice.on_vfx)
	arena.audio.play(cue, origin)
	SkillExt.on_cast(caster)   # v4: casting drops a disguise
	caster.status.erase("stealth") if sk.get("breaks_stealth", true) and sk.get("action", "") != "buff" else null
	if cost > 0.0:
		caster.change_sanity(-cost)
	if sk.has("meter_cost"):   # v5: e.g. 伏魔·血月屠场 needs and burns 50 业火
		SkillExt.add_meter(caster, -float(sk["meter_cost"]))
	_run_action(ctx)
	if sk.get("action", "") in ["dash", "blink"]:
		SkillExt.on_mobility(caster)   # v4 prey sense
	if sk.has("echo"):
		# the skill replays from the same origin / aim `delay` seconds later at `mult` power (no cost, no cooldown)
		var ec = ctx.duplicate()
		ec["power"] = ctx["power"] * float(sk["echo"].get("mult", 0.5))
		ec["echo"] = true
		after(caster, float(sk["echo"].get("delay", 1.0)), func():
			if Unit.valid(caster) and arena.running:
				_run_action(ec))
	# self effects always apply (for buff-only skills this is the whole skill)
	if sk.has("self_fx"):
		apply_self_fx(caster, sk["self_fx"])
	var cd = cooldown_of(caster, slot)
	if sk.get("action", "") == "channel":
		caster.channel_slot = slot
	if recasting:
		slot["recast_left"] = 0.0
		slot["recast_pending"] = false
		slot["cd_left"] = cd
	elif slot["data"].has("recast"):
		slot["recast_left"] = slot["data"]["recast"]["window"]
		slot["recast_pending"] = true
		slot["anchor"] = {"origin": origin, "point": arena.clamp_point(origin + dir * minf(aim_dist, float(sk.get("range", aim_dist))))}
		slot["cd_left"] = 0.3
	else:
		slot["cd_left"] = cd
	SkillExtE.after_cast(caster, slot, sk, ctx)   # E: fusion window, cooldown cuts, evolved cd, ink pool
	ctx["recast"] = recasting
	SkillExtG.after_cast(caster, slot, sk, ctx)   # G: overclock spent, intercept landing, rift swap / step, rule spent, ghost
	return true


static func _run_action(ctx):
	match ctx["sk"].get("action", "burst"):
		"burst":
			_burst(ctx)
		"line":
			_line(ctx)
		"projectile":
			_projectile(ctx)
		"dash":
			if not ctx.get("echo", false):
				_dash(ctx)
		"blink":
			if not ctx.get("echo", false):
				_blink(ctx)
		"zone":
			_zone(ctx)
		"channel":
			_channel(ctx)
		"summon":
			_summon(ctx)
		"buff":
			if FxKit.has_recipe(fx_key(ctx["caster"], ctx["sk"])) or str(ctx["sk"].get("vfx", "")) != "" or ctx["sk"].has("pfx"):
				# a buff shows its recipe, or else the skill's own vfx / pfx fields (奈亚 R/W, 哈斯塔 R, 墨渊 E had none)
				var o = ctx["origin"]
				_vfx(ctx, {"origin": o, "dir": ctx["dir"], "center": o, "radius": maxf(1.2, float(ctx["sk"].get("radius", 1.2))),
					"from": o, "to": o + ctx["dir"] * 2.0})


## Hero nearest to `point` within `rng` of the caster: an ally (not the caster) or, with `any`, any hero.
static func find_hero(caster, point, rng, any = false):
	var best = null
	var best_d = 1.0e9
	for h in caster.arena.heroes:
		if h == caster or h.dead or not h.is_targetable():
			continue
		if h.team != caster.team and (not any or not h.visible_to(caster)) and not SkillExt.fooled(h, caster):
			continue
		if caster.distance_to(h) > rng + h.radius:
			continue
		var d = Vector3(h.global_position.x - point.x, 0, h.global_position.z - point.z).length()
		if d < best_d:
			best = h
			best_d = d
	return best


static func find_target(caster, point, rng):
	var arena = caster.arena
	var best = null
	var best_d = 3.0
	for e in arena.units:
		if e.dead or e.team == caster.team or not e.is_targetable() or not e.visible_to(caster):
			continue
		if caster.distance_to(e) > rng + e.radius:
			continue
		var d = Vector3(e.global_position.x - point.x, 0, e.global_position.z - point.z).length()
		if d < best_d:
			best = e
			best_d = d
	if best == null:
		# fall back: nearest enemy hero (else any) to the caster
		var bd = rng
		for e in arena.units:
			if e.dead or e.team == caster.team or not e.is_targetable() or not e.visible_to(caster):
				continue
			var d = caster.distance_to(e)
			if d < bd:
				bd = d
				best = e
	return best


## "<hero id>.<skill key>" of a hero's skill (FxKit recipe key), "" for non-heroes.
static func fx_key(caster, sk) -> String:
	if caster == null or not is_instance_valid(caster) or caster.kind != "hero":
		return ""
	var k = "%s.%s" % [str(caster.hero_data.get("id", "")), str(sk.get("fx_key", sk.get("key", "")))]
	var named = k + "." + str(sk.get("name", ""))   # recasts and form-swapped skills share a key: "bram.Q.反向回摆"
	return named if FxKit.has_recipe(named) else k


static func _vfx(ctx, args):
	var sk = ctx["sk"]
	var col = Color.html(sk.get("vfx_color", "#ffffff"))
	var fxk = fx_key(ctx["caster"], sk)
	var kit = fxk != "" and FxKit.has_recipe(fxk)
	if kit:
		args["fxk"] = fxk   # SkillVfx.play draws this skill's own recipe (assets/data/fx_kit.json) instead of the generic style
	if sk.get("vfx", "") != "" or kit:
		SkillVfx.play(ctx["arena"], sk.get("vfx", "nova") if sk.get("vfx", "") != "" else "nova", col, VfxStyle.decorate(args, ctx["caster"], col))
	if sk.has("pfx") and (not kit or FxKit.keeps_pfx(fxk)):
		var opt = {"scale": sk.get("pfx_scale", 1.0)}
		match sk.get("pfx_mode", "center"):
			"center":
				PixelFx.play(ctx["arena"], sk["pfx"], args.get("center", ctx["origin"]), opt)
			"origin":
				PixelFx.play(ctx["arena"], sk["pfx"], ctx["origin"], opt)
			"line":
				opt["from"] = args.get("from", ctx["origin"])
				opt["to"] = args.get("to", ctx["origin"] + ctx["dir"] * 6.0)
				PixelFx.play(ctx["arena"], sk["pfx"], opt["from"], opt)
			"dir":
				opt["dir"] = ctx["dir"]
				PixelFx.play(ctx["arena"], sk["pfx"], args.get("center", ctx["origin"]), opt)


static func _hit_set(ctx, targets, hit_origin):
	var caster = ctx["caster"]
	var sk = ctx["sk"]
	var col = Color.html(sk.get("vfx_color", "#ffffff"))
	var fx = sk.get("fx", {})
	var afx = sk.get("ally_fx", {})
	for t in targets:
		if t.team != caster.team:
			if not afx.is_empty() and SkillExt.fooled(t, caster) and SkillExt.absorb(t, afx, ctx["power"], caster):
				continue   # v4: a disguised enemy soaks the buff meant for "an ally"
			if fx.is_empty():
				continue
			var khit = FxKit.hit(ctx["arena"], fx_key(caster, sk), col, VfxStyle.accent_of(caster, col), t.global_position, ctx.get("origin", hit_origin))
			if not khit:
				SkillVfx.hit_spark(ctx["arena"], col, t.global_position)
			if sk.has("pfx_hit") and not khit:
				PixelFx.play(ctx["arena"], sk["pfx_hit"], t.global_position, {"height": 1.0, "scale": sk.get("pfx_hit_scale", 0.7)})
			if caster.is_player and sk.get("key", "") == "R" and t.kind == "hero":
				CombatFx.hit_stop(ctx["arena"], 0.05, t)
			apply_enemy_fx(caster, fx, t, ctx["power"], {"origin": hit_origin})
		elif not afx.is_empty() and (t.kind == "hero" or (sk.get("ally_minions", false) and t.kind in MINION_KINDS)):
			apply_self_fx(t, afx, ctx["power"], caster)


# ------------------------------------------------------------------ actions

static func _burst(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var at = sk.get("at", "self")
	var center = ctx["origin"]
	if at == "point":
		center = ctx["origin"] + ctx["dir"] * minf(ctx["dist"], sk.get("range", 6.0))
	elif at in ["target", "ally", "any"]:
		center = ctx["target"].global_position
		center.y = 0.0
	if sk.get("center", "") == "anchor":   # E: recast burst at the first cast's aim point
		center = ctx["anchor"]["point"]
	var radius = sk.get("radius", 3.0)
	var targets
	if sk.has("cone"):
		targets = units_in_cone(arena, caster, ctx["origin"], ctx["dir"], radius, sk["cone"])
	else:
		targets = units_in_circle(arena, center, radius)
	var args = {"origin": ctx["origin"], "dir": ctx["dir"], "center": center, "radius": maxf(0.5, radius)}
	if sk.get("delay", 0.0) > 0.0:
		# telegraph fills up over the delay (shape follows the skill), the blast visuals play when it resolves
		var tele = {"center": center, "radius": maxf(0.5, radius), "origin": ctx["origin"], "dir": ctx["dir"], "dur": float(sk["delay"]), "shape": "circle"}
		if sk.has("cone"):
			tele["shape"] = "cone"
			tele["half"] = float(sk["cone"]) * 0.5
		SkillVfx.play(arena, "tele", Color.html(sk.get("vfx_color", "#ffffff")), VfxStyle.decorate(tele, caster, Color.html(sk.get("vfx_color", "#ffffff"))))
		var cvx = ctx
		var avx = args
		arena.get_tree().create_timer(sk["delay"]).timeout.connect(func():
			if is_instance_valid(caster) and not caster.dead:
				_vfx(cvx, avx))
	else:
		_vfx(ctx, args)
	if sk.get("delay", 0.0) > 0.0:
		# telegraphed: resolve after the delay against whoever is still inside
		var c = center
		var cx = ctx
		arena.get_tree().create_timer(sk["delay"]).timeout.connect(func():
			if is_instance_valid(caster) and not caster.dead:
				_hit_set(cx, units_in_circle(arena, c, radius), c))
		return
	_hit_set(ctx, targets, ctx["origin"] if at == "self" else center)
	if sk.has("twin"):
		SkillExt.twin_burst(ctx, targets)   # v4: puppets replay the burst
	if sk.get("shake", 0.0) > 0.0 and caster.is_player:
		arena.shake(sk["shake"])


static func _line(ctx):
	var sk = ctx["sk"]
	var o = ctx["origin"]
	var d = ctx["dir"]
	var length = sk.get("range", 10.0)
	var targets = units_in_line(ctx["arena"], ctx["caster"], o, d, length, sk.get("width", 1.5))
	_vfx(ctx, {"origin": o, "dir": d, "center": o + d * length * 0.5, "radius": 1.0, "from": o, "to": o + d * length, "width": sk.get("width", 1.5)})
	_hit_set(ctx, targets, o)


static func _projectile(ctx):
	var sk = ctx["sk"]
	var pr = sk.get("proj", {})
	var count = int(pr.get("count", 1))
	var spread = deg_to_rad(pr.get("spread", 0.0))
	var base = ctx["dir"]
	for i in count:
		var ang = 0.0
		if count > 1:
			ang = spread * (float(i) / float(count - 1) - 0.5)
		var d = base.rotated(Vector3.UP, ang)
		SkillProjectile.spawn(ctx["arena"], ctx["caster"], ctx["origin"], d, sk, ctx)
	_vfx(ctx, {"origin": ctx["origin"], "dir": base, "center": ctx["origin"], "radius": 1.2, "from": ctx["origin"], "to": ctx["origin"] + base * 1.5})


static func _dash(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var dd = sk["dash"]
	if SkillForm.dash(ctx):   # v5 charge (first enemy on the path) / grapple (unstoppable slam)
		return
	var dist = float(dd["dist"])
	var dir = ctx["dir"]
	var from = ctx["origin"]
	var to = arena.clamp_point(from + dir * dist)
	var phased = false
	if dd.has("phase"):   # v4: smart wall phasing
		var ph = SkillExt.phase_end(arena, from, dir, dist, dd["phase"])
		to = ph["to"]
		phased = ph["phased"]
	if sk.get("at", "dir") == "target" and ctx["target"] != null:
		var tp = ctx["target"].global_position
		to = arena.clamp_point(tp - dir * (ctx["target"].radius + 1.0))
	var speed = float(dd.get("speed", 30.0))
	var total = from.distance_to(to)
	var secs = maxf(total / speed, 0.05)
	if phased:
		caster.add_status("phasing", secs + 0.05)
		var hs = dd["phase"].get("haste", {})
		if not hs.is_empty():
			caster.add_status("haste", secs + float(hs.get("secs", 1.5)), {"pct": float(hs.get("pct", 0.3))})
		if not FxKit.has_recipe(fx_key(caster, sk)):
			PixelFx.play(arena, "blinkin_lila", to, {"scale": 0.7})
	if dd.has("leave"):   # v4: a puppet stays where the dash started
		SkillExt.spawn_puppet(caster, dd["leave"], from, ctx["power"])
	caster.displace(to - from, secs)
	if dd.get("untargetable", false):
		caster.add_status("invuln", secs)
	var radius = sk.get("radius", 0.0)
	_vfx(ctx, {"origin": from, "dir": dir, "center": to, "radius": maxf(1.0, radius), "from": from, "to": to})
	if radius > 0.0:
		var hits = units_along_segment(arena, caster, from, to, radius)
		_hit_set(ctx, hits, from)
	if dd.has("land"):
		var land = dd["land"]
		arena.get_tree().create_timer(secs).timeout.connect(func():
			if not is_instance_valid(caster) or caster.dead:
				return
			var c = caster.global_position
			var sub = {"sk": {"fx": land.get("fx", {}), "ally_fx": land.get("ally_fx", {}), "vfx_color": sk.get("vfx_color", "#ffffff"),
				"pfx_hit": land.get("pfx_hit", sk.get("pfx_hit", ""))}, "caster": caster, "arena": arena, "power": ctx["power"]}
			if not sub["sk"]["pfx_hit"]:
				sub["sk"].erase("pfx_hit")
			var lp = {"center": c, "radius": land["radius"], "origin": c, "dir": dir}
			var lk = fx_key(caster, sk) + ".land"
			if FxKit.has_recipe(lk):   # the hero's own landing look
				lp["fxk"] = lk
				lp = VfxStyle.decorate(lp, caster, Color.html(sk.get("vfx_color", "#ffffff")))
			SkillVfx.play(arena, land.get("vfx", "nova"), Color.html(sk.get("vfx_color", "#ffffff")), lp)
			if land.has("pfx") and not lp.has("fxk"):
				PixelFx.play(arena, land["pfx"], c, {"scale": land.get("pfx_scale", 1.0)})
			_hit_set(sub, units_in_circle(arena, c, land["radius"]), c))


static func _blink(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var from = ctx["origin"]
	var kit = FxKit.has_recipe(fx_key(caster, sk))   # the hero's own recipe draws the blink; skip the old pixel puffs
	var to = from + ctx["dir"] * minf(ctx["dist"], sk.get("range", 6.0))
	match sk.get("to", "point"):
		"origin":
			to = ctx["anchor"]["origin"]
		"mark":
			to = ctx["anchor"]["point"]
		"swap":
			# trade places with the targeted hero (at: target | ally | any); bosses never move
			var other = ctx["target"]
			if other != null and Unit.valid(other) and not (other.kind in ["boss", "beast"]):
				to = Vector3(other.global_position.x, 0, other.global_position.z)
				other.global_position = arena.clamp_point(from)
				other.move_target = null
				if not kit:
					PixelFx.play(arena, sk.get("pfx_out", "poof"), other.global_position, {"scale": 0.8})
					arena.spawn_beam(from, to, Color.html(sk.get("vfx_color", "#ffffff")))
		"edge", "behind", "puppet":   # v4 (SkillExt.blink_to)
			var bt = SkillExt.blink_to(ctx)
			to = bt if bt != null else from
	to = arena.clamp_point(SkillForm.blink_end(ctx, to))   # v5 blink.phase: through thin walls
	if not kit:
		PixelFx.play(arena, sk.get("pfx_out", "poof"), from, {"scale": 0.8})
	caster.global_position = to
	SkillForm.waves(ctx, from, to)   # v5 blink.waves: delayed slash waves along the path
	var args = {"origin": from, "dir": ctx["dir"], "center": to, "radius": maxf(1.0, sk.get("radius", 1.0)), "from": from, "to": to}
	_vfx(ctx, args)
	if sk.get("to", "") == "behind" and ctx["target"] != null and Unit.valid(ctx["target"]):
		caster.face_point(ctx["target"].global_position)
		_hit_set(ctx, [ctx["target"]], to)
	elif sk.get("radius", 0.0) > 0.0:
		_hit_set(ctx, units_in_circle(arena, to, sk["radius"]), to)


static func _zone(ctx):
	var sk = ctx["sk"]
	var z = sk["zone"]
	var center = ctx["origin"]
	if sk.get("at", "point") == "point":
		center = ctx["origin"] + ctx["dir"] * minf(ctx["dist"], sk.get("range", 6.0))
	elif sk.get("at", "") in ["target", "ally", "any"] and ctx["target"] != null:
		center = ctx["target"].global_position
	center.y = 0.0
	var zn = SkillZone.spawn(ctx["arena"], ctx["caster"], center, z, sk, ctx["power"])
	SkillExt.register_zone(ctx["arena"], zn)
	_vfx(ctx, {"origin": ctx["origin"], "dir": ctx["dir"], "center": center, "radius": z.get("radius", 3.0)})


static func _channel(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var z = sk["zone"].duplicate()
	z["follow"] = true
	z["channel"] = true
	var zone = SkillZone.spawn(ctx["arena"], caster, ctx["origin"], z, sk, ctx["power"])
	caster.channel_zone = zone
	if FxKit.has_recipe(fx_key(caster, sk)):   # opening look of the channel (the zone's ".tick" recipe carries the rest)
		_vfx(ctx, {"origin": ctx["origin"], "dir": ctx["dir"], "center": ctx["origin"], "radius": float(z.get("radius", 3.0))})
	if not z.get("movable", false):
		caster.add_status("channel_root", z["duration"])
		caster.move_target = null
		caster.attack_target = null


static func _summon(ctx):
	var sk = ctx["sk"]
	var sm = sk["summon"]
	var arena = ctx["arena"]
	var caster = ctx["caster"]
	var n = int(sm.get("count", 1))
	for i in n:
		var off = Vector3(cos(TAU * i / maxf(n, 1.0)), 0, sin(TAU * i / maxf(n, 1.0))) * (1.2 if n > 1 else 0.0)
		var pos = ctx["origin"] + ctx["dir"] * minf(ctx["dist"], sk.get("range", 3.0)) + off
		var u = arena.spawn_summon(caster, sm, pos, ctx["power"])
		SkillExtE.on_summon(caster, u, sm, ctx["power"])   # E: walls, cc immunity, damage share, cleave
		if sm.has("taunt"):
			# the summon draws aggro: enemies near it are forced to attack it
			var tr = float(sm["taunt"].get("radius", 3.0))
			for e in units_in_circle(arena, u.global_position, tr):
				if e.team != caster.team and e.team >= 0 and e.kind in ["hero", "summon"] + MINION_KINDS and not e.has_status("cc_immune"):
					e.add_status("taunt", float(sm["taunt"].get("secs", 1.0)) * (1.0 - clampf(e.item_bonus.get("tenacity", 0.0), 0.0, 0.6)), {"by": u})
			SkillVfx.play(arena, "nova", Color.html(sk.get("vfx_color", "#ffffff")), {"center": u.global_position, "radius": tr, "origin": u.global_position, "dir": ctx["dir"]})
		if sm.has("zone"):
			var zn = SkillZone.spawn(arena, caster, u.global_position, sm["zone"], sk, ctx["power"])
			zn.anchor = u
	_vfx(ctx, {"origin": ctx["origin"], "dir": ctx["dir"], "center": ctx["origin"] + ctx["dir"] * minf(ctx["dist"], sk.get("range", 3.0)), "radius": 1.5})


# ---------------------------------------------------------------- effects

## Applies an enemy-facing effect block (damage, crowd control, marks...) to `t`.
static func apply_enemy_fx(caster, fx, t, power, ctx = {}):
	if t.dead or not t.is_targetable():
		return
	var cc_ok = t.kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon", "camp"]
	var cc_scale = 1.0
	if t.has_status("cc_immune"):
		cc_ok = false
	cc_scale *= 1.0 - clampf(t.item_bonus.get("tenacity", 0.0), 0.0, 0.6)
	cc_scale *= SkillExtG.cc_mult(t)   # G: tenacity inside the AEGIS dome
	if t.kind in ["boss", "beast"]:
		cc_ok = true
		cc_scale = 0.3
	if fx.has("steal"):
		_steal(caster, t)   # before the hit: the stolen shield does not soak this skill
	SkillExtE.on_fx(caster, t, fx)   # E: area / beam hits break a star barrier
	# v0.8.2: `caster.atk` already carries the level multiplier and item attack, so the atk_ratio part only takes the
	# skill-level scale of `power` (before: ratio x atk x level x gear = quadratic item scaling, one skill one-shot squishies).
	var dmg = fx.get("damage", 0.0) + fx.get("hp_ratio", 0.0) * minf(t.max_hp, 2000.0) \
		+ fx.get("missing_hp", 0.0) * minf(t.max_hp - t.hp, 2000.0)
	dmg = dmg * power + fx.get("atk_ratio", 0.0) * caster.atk * ratio_power(caster, fx, power)
	if dmg > 0.0:
		if fx.has("low_sanity_bonus") and t.kind == "hero" and t.sanity < t.arena.balance["sanity"]["low_threshold"]:
			dmg *= fx["low_sanity_bonus"]
		if fx.has("execute") and t.hp / t.max_hp < fx["execute"]["below"]:
			dmg *= fx["execute"]["mult"]
			if t.kind == "hero":
				SkillVfx.play(t.arena, "execute", Color(0.95, 0.12, 0.18), {"center": t.global_position, "amount": 0.8, "radius": 1.4})
		if fx.has("vs_marked") and t.has_status("mark"):
			dmg *= fx["vs_marked"]
		if fx.has("vs_low_hp"):
			dmg *= 1.0 + fx["vs_low_hp"] * (1.0 - t.hp / t.max_hp)
		if fx.has("vs_monster") and t.team == -1:
			dmg *= fx["vs_monster"]
		if fx.has("vs_minion") and t.kind in ["minion", "ranged_minion", "super_minion", "cannon"]:
			dmg *= fx["vs_minion"]
		if fx.has("vs_structure") and t.kind in STRUCTURE_KINDS:
			dmg *= fx["vs_structure"]
		if fx.has("mix"):
			SkillExtE.mix_damage(caster, t, dmg, fx)   # E: part true, part magic with extra pen
		else:
			caster.deal_damage(t, dmg, fx.get("true", false), str(fx.get("dmg_type", caster.default_dmg_type())), true)
		SkillExt.on_fx_hit(caster, t)
		SkillForm.on_fx_hit(caster, t)   # v5 dual-form rules (black-flash window / asura drain)
		SkillExtG.on_fx_hit(caster, t)   # G: ECHO data chips
	if t.dead:
		return
	if fx.has("cull") and t.kind == "hero" and t.hp / t.max_hp < float(fx["cull"]):
		# execute threshold: a hero left under `cull` of max hp after the hit dies outright
		t.arena.spawn_popup(t.global_position + Vector3(0, 3.0, 0), "处决", Color(0.9, 0.15, 0.2))
		SkillVfx.play(t.arena, "execute", Color(0.95, 0.12, 0.18), {"center": t.global_position, "amount": 1.0, "radius": 1.8})
		caster.deal_damage(t, t.hp + t.shield + 10.0, true, "true", true)
		return
	if cc_ok and t.kind == "hero" and ItemPassives.ward_blocks(t, fx):
		cc_ok = false   # item passive cc_ward (docs/items.md)
	if cc_ok:
		if fx.has("taunt"):
			t.add_status("taunt", fx["taunt"] * cc_scale, {"by": caster})
		if fx.has("tether") and t.kind == "hero":
			SkillLink.spawn(caster.arena, caster, t, fx["tether"], power, Color.html(str(fx["tether"].get("color", "#c0c0d0"))))
		if fx.has("banish") and t.kind == "hero":
			_banish(caster, t, fx["banish"], power)
		if fx.has("stun"):
			t.stun_left = maxf(t.stun_left, fx["stun"] * cc_scale)
		if fx.has("slow"):
			t.add_status("slow", fx["slow"]["secs"] * cc_scale, {"pct": fx["slow"]["pct"]})
		if fx.has("root"):
			t.add_status("root", fx["root"] * cc_scale)
		if fx.has("silence"):
			t.add_status("silence", fx["silence"] * cc_scale)
		if fx.has("fear"):
			t.add_status("fear", fx["fear"] * cc_scale, {"from": ctx.get("origin", caster.global_position)})
		if fx.has("knock") and fx.has("wall_stun") and t.kind != "boss" and t.kind != "beast":
			SkillExtE.wall_knock(caster, t, fx, ctx.get("origin", caster.global_position), power, cc_scale)   # E: knockback into walls stuns
		elif fx.has("knock") and t.kind != "boss" and t.kind != "beast" and not SkillExtG.unmovable(t):
			var o = ctx.get("origin", caster.global_position)
			var away = t.global_position - o
			away.y = 0.0
			if away.length() < 0.05:
				away = Vector3(sin(caster.rotation.y), 0, cos(caster.rotation.y))
			t.displace(away.normalized() * fx["knock"], 0.25)
		if fx.has("pull") and t.kind != "boss" and t.kind != "beast" and not SkillExtG.unmovable(t):
			var o2 = ctx.get("origin", caster.global_position)
			var toward = o2 - t.global_position
			toward.y = 0.0
			var dist = maxf(0.0, toward.length() - 1.2)
			t.displace(toward.normalized() * minf(fx["pull"], dist), 0.25)
	if fx.has("mark"):
		t.add_status("mark", fx["mark"]["secs"], {"bonus": fx["mark"]["bonus"], "by": caster})
	if fx.has("bleed"):
		t.add_status("bleed", fx["bleed"]["secs"], {"dps": fx["bleed"]["dps"] * power, "by": caster})
	if fx.has("shred"):
		t.add_status("shred", fx["shred"]["secs"], {"flat": fx["shred"]["flat"]})
	if fx.has("vulnerable"):
		t.add_status("vulnerable", fx["vulnerable"]["secs"], {"pct": fx["vulnerable"]["pct"]})
	if fx.has("wound"):
		t.add_status("wound", fx["wound"]["secs"], {"pct": fx["wound"]["pct"]})
	if fx.has("soul_link") and t.kind == "hero":
		t.add_status("soul_link", fx["soul_link"]["secs"], {"pct": fx["soul_link"]["pct"], "by": caster, "key": caster.get_instance_id()})
	if fx.has("brand"):
		var bd = fx["brand"]
		t.add_status("brand", bd["secs"], {"by": caster, "team": caster.team, "fx": bd.get("fx", {}), "ally_fx": bd.get("ally_fx", {}), "power": power})
		if t.status.has("brand"):
			t.status["brand"]["charges"] = int(bd.get("charges", 3))
	if fx.has("sanity_enemy"):
		t.change_sanity(-fx["sanity_enemy"])
	if fx.get("reveal", false):
		t.status.erase("stealth")
		if t.arena.terrain != null and t.kind == "hero":
			t.arena.terrain.reveal(t)   # also flushes a hero out of a bush
	if fx.has("heal_self"):
		caster.heal(fx["heal_self"] * power)
	if fx.has("confuse") or fx.has("curse"):
		SkillExt.apply_enemy(caster, fx, t, power, cc_ok, cc_scale)
	if fx.has("stasis") or fx.has("airborne"):
		SkillExtE.apply_enemy(caster, fx, t, power, cc_ok, cc_scale)   # E: domain hard lock, giant knock-up
	if fx.has("knockup") or fx.has("suppress"):
		SkillForm.apply_enemy(caster, fx, t, cc_ok, cc_scale)
	if fx.has("choke") or fx.has("if_slowed") or fx.has("devour"):
		SkillExtF.apply_enemy(caster, fx, t, power, cc_ok, cc_scale)   # F: choke, slowed-target pull, devour
	if fx.has("g_pause") or fx.has("g_defdown"):
		SkillExtG.apply_enemy(caster, fx, t, power, cc_ok, cc_scale)   # G: error pause, armor/mr down


## Applies a beneficial effect block to `t` (the caster itself or an ally hero).
static func apply_self_fx(t, fx, power = -1.0, source = null):
	if t.dead:
		return
	if power < 0.0:
		power = power_of(t)
	var giver = source if source != null else t
	var hp_mult = 1.0 + giver.item_bonus.get("heal_power", 0.0)
	if fx.has("heal"):
		t.heal(fx["heal"] * power * hp_mult)
		t.arena.spawn_popup(t.global_position + Vector3(0, 2.6, 0), "+" + str(int(fx["heal"] * power * hp_mult)), Color(0.4, 1.0, 0.5))
		PixelFx.play(t.arena, "heal", t.global_position, {"height": 0.2, "scale": 0.6, "minor": true})
	if fx.has("heal_pct"):
		t.heal(t.max_hp * fx["heal_pct"])
	if fx.has("shield"):
		t.shield += fx["shield"] * power * hp_mult
	if fx.has("sanity"):
		t.change_sanity(fx["sanity"])
	if fx.has("dmg"):
		t.dmg_buff_mult = fx["dmg"]["mult"]
		t.dmg_buff_left = fx["dmg"]["secs"]
	if fx.has("speed"):
		t.speed_buff_mult = fx["speed"]["mult"]
		t.speed_buff_left = fx["speed"]["secs"]
	if fx.has("haste"):
		t.add_status("haste", fx["haste"]["secs"], {"pct": fx["haste"]["pct"]})
	if fx.has("reduce"):
		t.add_status("reduce", fx["reduce"]["secs"], {"pct": fx["reduce"]["pct"]})
	if fx.has("atk_speed"):
		t.add_status("atk_speed", fx["atk_speed"]["secs"], {"pct": fx["atk_speed"]["pct"]})
	if fx.has("lifesteal"):
		t.add_status("lifesteal", fx["lifesteal"]["secs"], {"pct": fx["lifesteal"]["pct"]})
	if fx.has("stealth"):
		t.add_status("stealth", fx["stealth"])
	if fx.has("invuln"):
		t.add_status("invuln", fx["invuln"])
	if fx.get("cleanse", false):
		t.clear_status()
	if fx.has("cd_refund"):
		for sk in t.skills:
			sk["cd_left"] = maxf(0.0, sk["cd_left"] - fx["cd_refund"])
	if fx.has("next_attack"):
		t.next_attack = {"n": int(fx["next_attack"]["n"]), "fx": fx["next_attack"]["fx"]}
	if fx.has("hp_cost"):
		t.hp = maxf(1.0, t.hp - t.hp * fx["hp_cost"])
	if fx.has("reflect"):
		t.add_status("reflect", fx["reflect"]["secs"], {"pct": fx["reflect"]["pct"]})
	if fx.has("objective"):
		t.add_status("objective", fx["objective"]["secs"], {"pct": fx["objective"]["pct"]})
	if fx.has("guard") and giver != t:
		t.add_status("guard", fx["guard"]["secs"], {"pct": fx["guard"]["pct"], "by": giver})
		SkillLink.spawn(t.arena, giver, t, {"secs": fx["guard"]["secs"], "range": 99.0, "visual_only": true}, power, Color(0.85, 0.85, 0.6))
	if fx.has("pull_to") and giver != t and t.kind == "hero":
		var to_g = giver.global_position - t.global_position
		to_g.y = 0.0
		var dist = maxf(0.0, to_g.length() - 1.4)
		if dist > 0.05:
			t.displace(to_g.normalized() * minf(float(fx["pull_to"]), dist), 0.3)
			t.move_target = null
	if fx.has("shield_burst"):
		_arm_shield_burst(t, fx, power * hp_mult, giver)
	if fx.has("meter") or fx.has("reset_cd") or fx.has("barrage") or fx.has("decoys") or fx.has("ambush") or fx.has("detonate"):
		SkillExt.apply_self(t, fx, power, giver)
	if fx.has("dive") or fx.has("free_cast") or fx.has("shatter"):
		SkillExtE.apply_self(t, fx, power)   # E: shadow dive, free casting
	if fx.has("form_swap") or fx.has("brace") or fx.has("empower") or fx.has("blade_fan") or fx.has("altar"):
		SkillForm.apply_self(t, fx, power, giver)
	if fx.has("frenzy") or fx.has("rlyeh") or fx.has("husk") or fx.has("shoggoth"):
		SkillExtF.apply_self(t, fx, power, giver)   # F: deep frenzy, R'lyeh, husk, giant form
	if fx.has("g_brace") or fx.has("g_rule") or fx.has("g_collapse") or fx.has("g_override"):
		SkillExtG.apply_self(t, fx, power, giver)   # G: pulse barrier, rule rewrite, void collapse, system override


# ------------------------------------------------------------ v3 primitives

## Runs `fn` after `secs` on a one-shot Timer owned by `owner` (freed with it, so a delayed effect never fires
## into a freed unit or arena).
static func after(owner, secs, fn):
	var tm = Timer.new()
	tm.one_shot = true
	tm.wait_time = maxf(secs, 0.01)
	owner.add_child(tm)
	tm.timeout.connect(fn)
	tm.timeout.connect(tm.queue_free)
	tm.start()

## shield_burst {secs, radius, ratio, fx?}: after `secs` whatever is left of the shield this block granted is consumed
## and dealt (x ratio) to enemies around the holder, credited to the giver.
static func _arm_shield_burst(t, fx, mult, giver):
	var sb = fx["shield_burst"]
	var granted = float(fx.get("shield", 0.0)) * mult
	var arena = t.arena
	after(t, float(sb.get("secs", 3.0)), func():
		if not Unit.valid(t) or not arena.running:
			return
		var left = minf(t.shield, granted)
		if left <= 1.0:
			return
		t.shield -= left
		var c = Vector3(t.global_position.x, 0, t.global_position.z)
		var r = float(sb.get("radius", 3.0))
		SkillVfx.play(arena, "nova", Color(1.0, 0.75, 0.35), {"center": c, "radius": r, "origin": c, "dir": Vector3.FORWARD})
		var src = giver if Unit.valid(giver) else t
		var efx = sb.get("fx", {}).duplicate()
		efx["damage"] = left * float(sb.get("ratio", 1.0))
		for e in units_in_circle(arena, c, r):
			if e.team != t.team:
				apply_enemy_fx(src, efx, e, 1.0, {"origin": c}))


## Takes the target's shield (capped at 250) and positive statuses (haste, reduce, ...) for the caster.
static func _steal(caster, t):
	var took = minf(t.shield, 250.0)
	if took > 0.0:
		t.shield -= took
		caster.shield += took
	for n in BUFF_STATUSES:
		if t.status.has(n):
			var st = t.status[n].duplicate()
			t.status.erase(n)
			caster.add_status(n, float(st.get("left", 1.0)), st)
	if t.dmg_buff_left > 0.0:
		caster.dmg_buff_mult = t.dmg_buff_mult
		caster.dmg_buff_left = t.dmg_buff_left
		t.dmg_buff_left = 0.0
	caster.arena.spawn_beam(t.global_position, caster.global_position, Color(0.7, 0.9, 0.4))


## Removes a hero from the fight: stunned and untargetable for `secs`, then `fx` lands on it.
static func _banish(caster, t, bd, power):
	var secs = float(bd.get("secs", 1.5))
	var arena = t.arena
	t.stun_left = maxf(t.stun_left, secs)
	t.add_status("invuln", secs)
	t.add_status("banished", secs)
	t.move_target = null
	t.attack_target = null
	if not (arena.has_method("_kit_poof") and arena._kit_poof("_unsummon", caster, t.global_position)):
		PixelFx.play(arena, "poof", t.global_position, {"scale": 1.0})
	var after_fx = bd.get("fx", {})
	Skills.after(t, secs + 0.05, func():
		if Unit.valid(t) and Unit.valid(caster) and arena.running and not after_fx.is_empty():
			t.status.erase("invuln")
			SkillVfx.play(arena, "vortex", Color(0.6, 0.3, 1.0), {"center": t.global_position, "radius": 1.6, "origin": t.global_position, "dir": Vector3.FORWARD})
			apply_enemy_fx(caster, after_fx, t, power, {"origin": t.global_position}))


## Unit.take_damage hook (after armor/reductions, before shields): bodyguard redirect, soul links, reflection.
## Returns the damage this unit still takes. Silent (secondary) damage is never re-shared, so links cannot loop.
static func on_hurt(u, amount, source, silent):
	if amount <= 0.0 or u.status.is_empty():
		return amount
	if u.status.has("curse"):
		SkillExt.record_curse(u, amount, source)   # v4: curse records the caster's damage
	if u.status.has("brace"):
		SkillForm.brace_hit(u, source)   # v5: an enemy hero hit the bracing hero -> shockwave at the end
	if u.status.has("guard"):
		var g = u.status["guard"].get("by", null)
		if Unit.valid(g) and g != u:
			var part = amount * clampf(float(u.status["guard"].get("pct", 0.3)), 0.0, 0.9)
			amount -= part
			# the guardian's own damage reduction applies to the share it takes
			g.take_damage(part * (1.0 - clampf(g.status_val("reduce", "pct", 0.0), 0.0, 0.9)), source, true, true)
	if silent:
		return amount
	if u.status.has("soul_link"):
		var key = u.status["soul_link"].get("key", 0)
		var pct = float(u.status["soul_link"].get("pct", 0.3))
		for o in u.arena.heroes:
			if o != u and not o.dead and o.team == u.team and o.status.has("soul_link") and o.status["soul_link"].get("key", -1) == key:
				o.take_damage(amount * pct, source, true, true)
				u.arena.spawn_beam(u.global_position, o.global_position, Color(0.75, 0.2, 0.35))
	if u.status.has("reflect") and source != null and is_instance_valid(source) and source.team != u.team and not (source.kind in STRUCTURE_KINDS):
		source.take_damage(amount * float(u.status["reflect"].get("pct", 0.2)), u, true, true)
	return amount


## Unit.try_attack hook: an allied hero's basic attack consumes one charge of a brand left by its team.
static func consume_brand(attacker, target):
	var st = target.status.get("brand", null)
	if st == null or attacker.kind != "hero" or attacker.team != int(st.get("team", -9)):
		return
	var by = st.get("by", null)
	var src = by if Unit.valid(by) else attacker
	st["charges"] = int(st.get("charges", 1)) - 1
	if st["charges"] <= 0:
		target.status.erase("brand")
	if not st.get("fx", {}).is_empty():
		apply_enemy_fx(src, st["fx"], target, float(st.get("power", 1.0)), {"origin": attacker.global_position})
	if not st.get("ally_fx", {}).is_empty() and Unit.valid(attacker):
		apply_self_fx(attacker, st["ally_fx"], float(st.get("power", 1.0)), src)
	PixelFx.play(attacker.arena, "hit_spark", target.global_position, {"height": 1.4, "scale": 0.6, "minor": true})


## Unit._process hook: a taunted unit walks to / attacks its taunter instead of acting. True while taunted.
static func taunt_update(u, delta):
	var by = u.status["taunt"].get("by", null)
	if not Unit.valid(by) or by.team == u.team:
		u.status.erase("taunt")
		return false
	u.attack_target = by
	u.move_target = null
	if u.in_reach(by):
		u.face_point(by.global_position)
		u.try_attack(by)
	else:
		u.move_toward_point(by.global_position, delta)
	return true


# ---------------------------------------------------------------- queries

static func _valid_enemy(caster, u):
	return not u.dead and u.team != caster.team and u.is_targetable() and u.visible_to(caster)


static func units_in_circle(arena, center, radius):
	var out = []
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var d = u.global_position - center
		d.y = 0.0
		if d.length() <= radius + u.radius:
			out.append(u)
	return out


static func units_in_cone(arena, caster, origin, dir, radius, angle_deg):
	var out = []
	var half = deg_to_rad(angle_deg * 0.5)
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var rel = u.global_position - origin
		rel.y = 0.0
		var d = rel.length()
		if d > radius + u.radius:
			continue
		if d < 0.6 or absf(dir.angle_to(rel)) <= half + 0.15:
			out.append(u)
	return out


static func units_in_line(arena, caster, origin, dir, length, width):
	var out = []
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var rel = u.global_position - origin
		rel.y = 0.0
		var along = rel.dot(dir)
		if along < 0.0 or along > length + u.radius:
			continue
		var perp = (rel - dir * along).length()
		if perp <= width * 0.5 + u.radius:
			out.append(u)
	return out


static func units_along_segment(arena, caster, a, b, radius):
	var out = []
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var p = Vector3(u.global_position.x, 0, u.global_position.z)
		var ab = b - a
		var len2 = ab.length_squared()
		var t = 0.0
		if len2 > 0.0001:
			t = clamp((p - a).dot(ab) / len2, 0.0, 1.0)
		if (a + ab * t).distance_to(p) <= radius + u.radius:
			out.append(u)
	return out
