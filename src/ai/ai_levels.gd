class_name AiLevels
extends RefCounted
## AI skill levels (assets/data/ai_levels.json): lookup and weighted random pick for matchmaking.

static var _cache: Dictionary = {}


static func all() -> Array:
	if _cache.is_empty():
		_cache = GameData.load_json("res://assets/data/ai_levels.json")
	return _cache["levels"]


static func get_level(id: String) -> Dictionary:
	for l in all():
		if l["id"] == id:
			return l
	return all()[3]


static func params(id: String) -> Dictionary:
	return get_level(id)["params"]


static func display_name(id: String) -> String:
	return get_level(id)["name"]


## Weighted random level id. `rng` optional RandomNumberGenerator for reproducible matches.
static func pick(rng = null) -> String:
	var total = 0.0
	for l in all():
		total += l["weight"]
	var r = (rng.randf() if rng != null else randf()) * total
	for l in all():
		r -= l["weight"]
		if r <= 0.0:
			return l["id"]
	return "normal"
