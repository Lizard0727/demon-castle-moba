class_name HeroAI
extends RefCounted
## Simple scripted hero brain: farm the lane, fight nearby enemies, cast skills when
## they make sense, retreat when low, shop at base.

static func update(u, delta):
	if u.madness_left > 0.0:
		u.madness_move(delta)
		return
	var arena = u.arena
	var cfg = arena.balance["ai"]
	if arena.near_base(u):
		_shop(u)
	if u.hp / u.max_hp < cfg["retreat_hp_ratio"]:
		u.move_toward_point(arena.base_point(u.team), delta)
		return
	var enemy = arena.nearest_enemy(u, cfg["aggro_radius"], false, "hero")
	if enemy == null:
		u.move_toward_point(arena.lane_goal(u), delta)
		return
	for i in range(u.skills.size()):
		_try_skill(u, i, enemy)
	if u.in_reach(enemy):
		u.try_attack(enemy)
	else:
		u.move_toward_point(enemy.global_position, delta)


static func _try_skill(u, idx, enemy):
	if not Skills.can_cast(u, idx):
		return
	var sk = u.skills[idx]["data"]
	var d = u.distance_to(enemy)
	var shape = sk["shape"]
	var support = sk.has("heal") or sk.has("shield") or sk.has("sanity_ally")
	if support:
		var needy = _needy_ally(u, sk)
		if needy != null:
			u.cast_skill(idx, needy.global_position)
		return
	if shape == "self":
		if d <= sk.get("radius", 0.0) + enemy.radius:
			u.cast_skill(idx, enemy.global_position)
	elif shape == "circle" or shape == "line":
		if d <= sk["range"]:
			u.cast_skill(idx, enemy.global_position)
	elif shape == "dash":
		var dash = sk["dash"]
		if dash > 0.0 and sk.get("damage", 0.0) > 0.0:
			if d > u.atk_range + 1.0 and d <= dash + u.atk_range:
				u.cast_skill(idx, enemy.global_position)
		elif dash < 0.0 and u.hp / u.max_hp < u.arena.balance["ai"]["escape_hp_ratio"]:
			u.cast_skill(idx, enemy.global_position)


static func _needy_ally(u, sk):
	var reach = sk.get("range", 0.0)
	if sk["shape"] == "self":
		reach = sk.get("radius", 0.0)
	var cfg = u.arena.balance["ai"]
	var low_sanity = u.arena.balance["sanity"]["low_threshold"] * cfg["support_sanity_mult"]
	for a in u.arena.units:
		if a.dead or a.kind != "hero" or a.team != u.team:
			continue
		if u.distance_to(a) > reach:
			continue
		if a.hp / a.max_hp < cfg["support_hp_ratio"] or a.sanity < low_sanity:
			return a
	return null


static func _shop(u):
	if u.items.size() >= 6:
		return
	var best = null
	for item in u.arena.items_data:
		if item["cost"] <= u.gold and (best == null or item["cost"] > best["cost"]):
			best = item
	if best != null:
		u.buy_item(best)
