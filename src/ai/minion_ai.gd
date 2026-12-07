class_name MinionAI
extends RefCounted
## Lane minion brain: attack the nearest enemy in reach, otherwise march on the enemy throne.

static func update(u, delta):
	var arena = u.arena
	var target = arena.nearest_enemy(u, u.atk_range + arena.balance["ai"]["minion_aggro_extra"], false)
	if target != null:
		if u.in_reach(target):
			u.try_attack(target)
		else:
			u.move_toward_point(target.global_position, delta)
		return
	u.move_toward_point(arena.throne_point(1 - u.team), delta)
