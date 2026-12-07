class_name Skills
extends RefCounted
## Generic skill resolution driven by the skill dictionaries in hero_roster.json.
## Shapes: self, circle (at cursor), line (skillshot), dash.


static func can_cast(caster, idx):
	if caster.stun_left > 0.0 or caster.madness_left > 0.0:
		return false
	if idx < 0 or idx >= caster.skills.size():
		return false
	return caster.skills[idx]["cd_left"] <= 0.0


static func cast(caster, idx, point):
	if not can_cast(caster, idx):
		return false
	var sk = caster.skills[idx]["data"]
	var arena = caster.arena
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
	caster.face_point(origin + dir)

	arena.audio.play(sk.get("sfx", "cast_dark"), origin)
	var power = 1.0 + arena.balance["hero"]["stat_per_level"] * (caster.level - 1)
	power *= 1.0 + caster.item_bonus["skill_dmg"]
	var shape = sk["shape"]
	var targets = []
	var center = origin
	var vfx_args = {}
	match shape:
		"self":
			center = origin
			targets = _in_circle(arena, center, sk.get("radius", 0.0))
			vfx_args = {"origin": origin, "dir": dir, "center": center, "radius": max(0.5, sk.get("radius", 0.0))}
		"circle":
			center = origin + dir * min(aim_dist, sk["range"])
			targets = _in_circle(arena, center, sk["radius"])
			vfx_args = {"origin": origin, "dir": dir, "center": center, "radius": sk["radius"]}
		"line":
			var end_point = origin + dir * sk["range"]
			targets = _in_line(arena, origin, dir, sk["range"], sk["width"])
			vfx_args = {"origin": origin, "dir": dir, "center": origin + dir * sk["range"] * 0.5, "radius": 1.0, "from": origin, "to": end_point, "width": sk["width"]}
		"dash":
			var dist = sk["dash"]
			var from = origin
			var to = arena.clamp_point(origin + dir * dist)
			caster.global_position = to
			targets = _along_segment(arena, from, to, sk.get("radius", 0.0))
			center = to
			vfx_args = {"origin": origin, "dir": dir, "center": to, "radius": max(1.0, sk.get("radius", 1.0)), "from": from, "to": to}

	var vcol = Color.html(sk.get("vfx_color", "#ffffff"))
	SkillVfx.play(arena, sk.get("vfx", "nova"), vcol, vfx_args)
	for t in targets:
		if t.team != caster.team:
			SkillVfx.hit_spark(arena, vcol, t.global_position)
		if t.team == caster.team:
			_apply_ally(caster, sk, t)
		elif t.team != caster.team:
			_apply_enemy(caster, sk, t, power)
	_apply_self(caster, sk)
	caster.skills[idx]["cd_left"] = sk["cd"]
	return true


static func _apply_enemy(caster, sk, t, power):
	if sk.get("damage", 0.0) > 0.0:
		var dmg = sk["damage"] * power
		if sk.has("low_sanity_bonus") and t.kind == "hero" and t.sanity < t.arena.balance["sanity"]["low_threshold"]:
			dmg *= sk["low_sanity_bonus"]
		caster.deal_damage(t, dmg)
	if sk.has("sanity_enemy"):
		t.change_sanity(-sk["sanity_enemy"])
	if sk.has("stun") and t.is_targetable():
		t.stun_left = max(t.stun_left, sk["stun"])


static func _apply_ally(caster, sk, t):
	if t.kind != "hero":
		return
	if sk.has("heal"):
		t.heal(sk["heal"])
		t.arena.spawn_popup(t.global_position + Vector3(0, 2.6, 0), "+" + str(int(sk["heal"])), Color(0.4, 1.0, 0.5))
	if sk.has("shield"):
		t.shield += sk["shield"]
	if sk.has("sanity_ally"):
		t.change_sanity(sk["sanity_ally"])


static func _apply_self(caster, sk):
	if sk.has("buff"):
		var b = sk["buff"]
		if b.has("dmg_mult"):
			caster.dmg_buff_mult = b["dmg_mult"]
			caster.dmg_buff_left = b["secs"]
		if b.has("speed_mult"):
			caster.speed_buff_mult = b["speed_mult"]
			caster.speed_buff_left = b["secs"]
	if sk.has("sanity_self"):
		caster.change_sanity(sk["sanity_self"])


static func _in_circle(arena, center, radius):
	var out = []
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var d = u.global_position - center
		d.y = 0.0
		if d.length() <= radius + u.radius:
			out.append(u)
	return out


static func _in_line(arena, origin, dir, length, width):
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


static func _along_segment(arena, a, b, radius):
	var out = []
	if radius <= 0.0:
		return out
	for u in arena.units:
		if u.dead or not u.is_targetable():
			continue
		var p = Vector3(u.global_position.x, 0, u.global_position.z)
		var ab = b - a
		var len2 = ab.length_squared()
		var t = 0.0
		if len2 > 0.0001:
			t = clamp((p - a).dot(ab) / len2, 0.0, 1.0)
		var closest = a + ab * t
		if closest.distance_to(p) <= radius + u.radius:
			out.append(u)
	return out
