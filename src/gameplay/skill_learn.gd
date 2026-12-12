class_name SkillLearn
extends RefCounted
## Keyboard skill-point helpers: the "learn all" plan (honours hero_data["skill_order"], ult first when it is learnable).
## Pure functions over a hero Unit; works for puppets too because it only simulates levels locally and the caller
## sends one learn command per planned index (the host validates each).

const KEYS := ["Q", "W", "E", "R"]


## Whether a point could go into skill `idx` given hypothetical skill levels `lv` (Array of int).
static func _can(u, idx: int, lv: Array) -> bool:
	var cfg = u.arena.balance["hero"]
	var cur = int(lv[idx])
	if idx == 3:
		return cur < int(cfg["skill_ult_max"]) and u.level >= int(cfg["ult_unlock_levels"][cur])
	return cur < int(cfg["skill_normal_max"]) and u.level >= cur * int(cfg["normal_unlock_step"]) + 1


## Skill indices to learn, in order, spending every free point that can be spent right now.
static func plan(u) -> Array:
	var out: Array = []
	if u == null or u.kind != "hero" or u.dead:
		return out
	var lv: Array = []
	for s in u.skills:
		lv.append(int(s.get("level", 0)))
	var pts: int = u.skill_points()
	var order = u.hero_data.get("skill_order", ["Q", "W", "E"])
	while pts > 0 and out.size() < 20:
		var pick := -1
		if lv.size() > 3 and _can(u, 3, lv):
			pick = 3
		if pick < 0:
			for k in order:
				var i = KEYS.find(str(k))
				if i >= 0 and i < lv.size() and _can(u, i, lv):
					pick = i
					break
		if pick < 0:
			for i in range(mini(3, lv.size())):
				if _can(u, i, lv):
					pick = i
					break
		if pick < 0:
			break
		lv[pick] += 1
		pts -= 1
		out.append(pick)
	return out


## Learns skill `idx` (arena SFX on success). Returns true when a point was spent / the command was sent.
static func learn_one(u, idx: int) -> bool:
	if u == null or u.dead or not u.learn_skill(idx):
		return false
	u.arena.sfx("level_up")
	return true


## Spends all points following the build order. Returns how many were learned.
static func learn_all(u) -> int:
	var n := 0
	for idx in plan(u):
		if u.learn_skill(idx):
			n += 1
	if n > 0:
		u.arena.sfx("level_up")
	return n
