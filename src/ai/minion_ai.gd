class_name MinionAI
extends RefCounted
## Lane minion brain (walks its lane's waypoints toward the enemy base, fights what it meets)
## and summon brain (melee / turret / follow the owner).

const SCAN_EVERY = 0.25


static func update(u, delta):
	var arena = u.arena
	var b = u.brain
	b["scan"] = b.get("scan", randf() * SCAN_EVERY) - delta
	if b["scan"] <= 0.0:
		b["scan"] = SCAN_EVERY
		b["target"] = arena.nearest_enemy(u, u.atk_range + arena.balance["ai"]["minion_aggro_extra"], false)
	var target = b.get("target", null)
	if target != null and (not is_instance_valid(target) or target.dead or not target.is_targetable()):
		target = null
		b["target"] = null
	if target != null:
		if u.in_reach(target):
			u.try_attack(target)
		else:
			u.move_toward_point(target.global_position, delta)
		return
	var path = arena.geo.path_for(u.team, u.lane)
	var idx = clampi(u.wp_index, 0, path.size() - 1)
	var wp = path[idx]
	if Vector2(u.global_position.x - wp.x, u.global_position.z - wp.z).length() < 2.5 and idx < path.size() - 1:
		u.wp_index = idx + 1
		wp = path[u.wp_index]
	# Latch: once the last waypoint is reached, keep heading for the throne. (Without the latch a minion that stepped
	# >3 m away from that waypoint on its way to the throne turned back to the waypoint and oscillated forever.)
	if b.get("to_throne", false) or (u.wp_index >= path.size() - 1 and Vector2(u.global_position.x - wp.x, u.global_position.z - wp.z).length() < 3.0):
		b["to_throne"] = true
		wp = arena.throne_point(1 - u.team)
	u.move_toward_point(wp, delta)


static func update_summon(u, delta):
	if u.summon_ai == "none":
		return   # E: walls / steles never act
	var arena = u.arena
	var owner_unit = u.summon_owner
	var b = u.brain
	b["scan"] = b.get("scan", 0.0) - delta
	if b["scan"] <= 0.0:
		b["scan"] = SCAN_EVERY
		var radius = 9.0 if u.summon_ai != "turret" else u.atk_range + 0.5
		b["target"] = arena.nearest_enemy(u, radius, true, "hero")
	var target = b.get("target", null)
	if target != null and (not is_instance_valid(target) or target.dead or not target.is_targetable()):
		target = null
	if target != null:
		if u.in_reach(target):
			u.try_attack(target)
			return
		if u.summon_ai != "turret":
			u.move_toward_point(target.global_position, delta)
			return
	if u.summon_ai == "turret":
		return
	if is_instance_valid(owner_unit) and not owner_unit.dead and u.distance_to(owner_unit) > 3.0:
		u.move_toward_point(owner_unit.global_position, delta)
