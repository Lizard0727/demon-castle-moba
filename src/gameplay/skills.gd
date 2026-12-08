class_name Skills
extends RefCounted
## Skill engine v2. Skill dictionaries live in hero_roster.json; the schema is documented in
## docs/skill-schema.md. Actions: burst, line, projectile, dash, blink, zone, summon, channel, buff.
## Everything here is data-driven: a skill is {action, at, range, radius, fx, ally_fx, self_fx, ...}.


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
	if int(s.get("level", 1)) <= 0:
		return false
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
		sk = normalize(sk["recast"]["skill"])
	if sk.get("sanity_cost", 0.0) > 0.0 and caster.sanity <= sk["sanity_cost"] + 1.0:
		return false
	var origin = caster.global_position
	origin.y = 0.0
	var aim = point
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
		target = find_target(caster, point, sk.get("range", 8.0))
		if target == null:
			return false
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
	arena.audio.play(sk.get("sfx", "cast_dark"), origin)
	caster.status.erase("stealth") if sk.get("breaks_stealth", true) and sk.get("action", "") != "buff" else null
	if sk.get("sanity_cost", 0.0) > 0.0:
		caster.change_sanity(-sk["sanity_cost"])
	match sk.get("action", "burst"):
		"burst":
			_burst(ctx)
		"line":
			_line(ctx)
		"projectile":
			_projectile(ctx)
		"dash":
			_dash(ctx)
		"blink":
			_blink(ctx)
		"zone":
			_zone(ctx)
		"channel":
			_channel(ctx)
		"summon":
			_summon(ctx)
		"buff":
			pass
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
		slot["anchor"] = {"origin": origin, "point": ctx["point"]}
		slot["cd_left"] = 0.3
	else:
		slot["cd_left"] = cd
	return true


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


static func _vfx(ctx, args):
	var sk = ctx["sk"]
	var col = Color.html(sk.get("vfx_color", "#ffffff"))
	if sk.get("vfx", "") != "":
		SkillVfx.play(ctx["arena"], sk["vfx"], col, args)
	if sk.has("pfx"):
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
			if fx.is_empty():
				continue
			SkillVfx.hit_spark(ctx["arena"], col, t.global_position)
			if sk.has("pfx_hit"):
				PixelFx.play(ctx["arena"], sk["pfx_hit"], t.global_position, {"height": 1.0, "scale": sk.get("pfx_hit_scale", 0.7)})
			apply_enemy_fx(caster, fx, t, ctx["power"], {"origin": hit_origin})
		elif not afx.is_empty() and t.kind == "hero":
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
	elif at == "target":
		center = ctx["target"].global_position
		center.y = 0.0
	var radius = sk.get("radius", 3.0)
	var targets
	if sk.has("cone"):
		targets = units_in_cone(arena, caster, ctx["origin"], ctx["dir"], radius, sk["cone"])
	else:
		targets = units_in_circle(arena, center, radius)
	var args = {"origin": ctx["origin"], "dir": ctx["dir"], "center": center, "radius": maxf(0.5, radius)}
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
	var dist = float(dd["dist"])
	var dir = ctx["dir"]
	var from = ctx["origin"]
	var to = arena.clamp_point(from + dir * dist)
	if sk.get("at", "dir") == "target" and ctx["target"] != null:
		var tp = ctx["target"].global_position
		to = arena.clamp_point(tp - dir * (ctx["target"].radius + 1.0))
	var speed = float(dd.get("speed", 30.0))
	var total = from.distance_to(to)
	var secs = maxf(total / speed, 0.05)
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
			SkillVfx.play(arena, land.get("vfx", "nova"), Color.html(sk.get("vfx_color", "#ffffff")), {"center": c, "radius": land["radius"], "origin": c, "dir": dir})
			if land.has("pfx"):
				PixelFx.play(arena, land["pfx"], c, {"scale": land.get("pfx_scale", 1.0)})
			_hit_set(sub, units_in_circle(arena, c, land["radius"]), c))


static func _blink(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var arena = ctx["arena"]
	var from = ctx["origin"]
	var to = from + ctx["dir"] * minf(ctx["dist"], sk.get("range", 6.0))
	match sk.get("to", "point"):
		"origin":
			to = ctx["anchor"]["origin"]
		"mark":
			to = ctx["anchor"]["point"]
	to = arena.clamp_point(to)
	PixelFx.play(arena, sk.get("pfx_out", "poof"), from, {"scale": 0.8})
	caster.global_position = to
	var args = {"origin": from, "dir": ctx["dir"], "center": to, "radius": maxf(1.0, sk.get("radius", 1.0)), "from": from, "to": to}
	_vfx(ctx, args)
	if sk.get("radius", 0.0) > 0.0:
		_hit_set(ctx, units_in_circle(arena, to, sk["radius"]), to)


static func _zone(ctx):
	var sk = ctx["sk"]
	var z = sk["zone"]
	var center = ctx["origin"]
	if sk.get("at", "point") == "point":
		center = ctx["origin"] + ctx["dir"] * minf(ctx["dist"], sk.get("range", 6.0))
	elif sk.get("at", "") == "target" and ctx["target"] != null:
		center = ctx["target"].global_position
	center.y = 0.0
	SkillZone.spawn(ctx["arena"], ctx["caster"], center, z, sk, ctx["power"])
	_vfx(ctx, {"origin": ctx["origin"], "dir": ctx["dir"], "center": center, "radius": z.get("radius", 3.0)})


static func _channel(ctx):
	var sk = ctx["sk"]
	var caster = ctx["caster"]
	var z = sk["zone"].duplicate()
	z["follow"] = true
	z["channel"] = true
	var zone = SkillZone.spawn(ctx["arena"], caster, ctx["origin"], z, sk, ctx["power"])
	caster.channel_zone = zone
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
		arena.spawn_summon(caster, sm, pos, ctx["power"])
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
	if t.kind in ["boss", "beast"]:
		cc_ok = true
		cc_scale = 0.3
	var dmg = fx.get("damage", 0.0) + fx.get("atk_ratio", 0.0) * caster.atk + fx.get("hp_ratio", 0.0) * minf(t.max_hp, 2000.0)
	if dmg > 0.0:
		dmg *= power
		if fx.has("low_sanity_bonus") and t.kind == "hero" and t.sanity < t.arena.balance["sanity"]["low_threshold"]:
			dmg *= fx["low_sanity_bonus"]
		if fx.has("execute") and t.hp / t.max_hp < fx["execute"]["below"]:
			dmg *= fx["execute"]["mult"]
		if fx.has("vs_marked") and t.has_status("mark"):
			dmg *= fx["vs_marked"]
		if fx.has("vs_low_hp"):
			dmg *= 1.0 + fx["vs_low_hp"] * (1.0 - t.hp / t.max_hp)
		if fx.has("vs_monster") and t.team == -1:
			dmg *= fx["vs_monster"]
		if fx.has("vs_minion") and t.kind in ["minion", "ranged_minion", "super_minion", "cannon"]:
			dmg *= fx["vs_minion"]
		caster.deal_damage(t, dmg, fx.get("true", false), str(fx.get("dmg_type", caster.default_dmg_type())), true)
	if t.dead:
		return
	if cc_ok:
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
		if fx.has("knock") and t.kind != "boss" and t.kind != "beast":
			var o = ctx.get("origin", caster.global_position)
			var away = t.global_position - o
			away.y = 0.0
			if away.length() < 0.05:
				away = Vector3(sin(caster.rotation.y), 0, cos(caster.rotation.y))
			t.displace(away.normalized() * fx["knock"], 0.25)
		if fx.has("pull") and t.kind != "boss" and t.kind != "beast":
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
	if fx.has("sanity_enemy"):
		t.change_sanity(-fx["sanity_enemy"])
	if fx.get("reveal", false):
		t.status.erase("stealth")
	if fx.has("heal_self"):
		caster.heal(fx["heal_self"] * power)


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
