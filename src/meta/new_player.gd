class_name NewPlayer
extends RefCounted
## 新手保护 (检讨会改革 P24). Config: meta_config.json `new_player`; ranked level gate: ranked_config.json entry.min_level.
##   * the first `protect_games` matches of an account (stats.matches, every mode counts): in 匹配 (5v5) and 练习 the
##     AI opponents (team 1) get one of `enemy_levels` (the lowest two real AI levels, 菜鸟 / 普通), weighted like
##     ai_levels.json. Practice slots whose level the player set by hand are left alone; teammates are not touched.
##   * 排位赛 opens at account Lv.`min_level` (Ranked.gate).

const TEAM_SIZE = 5


static func cfg() -> Dictionary:
	var c = MetaData.config().get("new_player", {})
	return c if c is Dictionary else {}


## True while the account is still in its protected first matches.
static func protected(matches_played: int) -> bool:
	return matches_played < int(cfg().get("protect_games", 3))


## The AI level ids opponents may get during protection (only ids that exist in ai_levels.json).
static func enemy_levels() -> Array:
	var out = []
	for id in cfg().get("enemy_levels", ["noob", "normal"]):
		if not MetaData.ai_level(str(id)).is_empty():
			out.append(str(id))
	return out


## `overrides` for MatchBuilder.make_lobby with the opponents' levels filled in when the account is protected and
## `mode` is one of cfg.modes. Returns `overrides` itself when nothing applies (a copy otherwise).
static func protect_overrides(overrides: Dictionary, mode: String, matches_played: int, seed_value: int) -> Dictionary:
	if not protected(matches_played) or not (cfg().get("modes", ["5v5", "practice"]) as Array).has(mode):
		return overrides
	var pool = enemy_levels()
	if pool.is_empty():
		return overrides
	var out = overrides.duplicate(true)
	var levels: Dictionary = out.get("levels", {})
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x5eed
	var total = 0.0
	for id in pool:
		total += maxf(float(MetaData.ai_level(id).get("weight", 1.0)), 0.0)
	for slot in range(TEAM_SIZE, TEAM_SIZE * 2):
		if levels.has(slot) and not MetaData.ai_level(str(levels[slot])).is_empty():
			continue          # practice: the player chose this one
		var pick = str(pool[0])
		var r = rng.randf() * total
		for id in pool:
			r -= maxf(float(MetaData.ai_level(id).get("weight", 1.0)), 0.0)
			if r <= 0.0:
				pick = str(id)
				break
		levels[slot] = pick
	out["levels"] = levels
	return out


# ----------------------------------------------------------------------------- 难度星级 (hero_roster `difficulty`, 1..3)

## Difficulty 1..3 of a hero dictionary (missing / out of range values are clamped; default 2).
static func difficulty(h: Dictionary) -> int:
	return clampi(int(h.get("difficulty", 2)), 1, 3)


## "★☆☆" .. "★★★".
static func difficulty_stars(h: Dictionary) -> String:
	var d = difficulty(h)
	return "★".repeat(d) + "☆".repeat(3 - d)


## Short word for the difficulty: 简单 / 中等 / 较难.
static func difficulty_word(h: Dictionary) -> String:
	return ["简单", "中等", "较难"][difficulty(h) - 1]


## Colour of the stars: green for 1, gold for 2, red for 3.
static func difficulty_color(h: Dictionary) -> Color:
	return [MetaUI.GREEN, MetaUI.GOLD_HI, Color(0.95, 0.5, 0.42)][difficulty(h) - 1]
