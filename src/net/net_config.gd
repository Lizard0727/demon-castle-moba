class_name NetConfig
extends RefCounted
## Loader for assets/data/net_config.json (ports, snapshot rate, interpolation delay, timeouts, anti-cheat limits).

const PATH := "res://assets/data/net_config.json"
static var _cache: Dictionary = {}


static func _data() -> Dictionary:
	if _cache.is_empty():
		_cache = GameData.load_json(PATH)
	return _cache


static func net() -> Dictionary:
	return _data().get("net", {})


static func anticheat() -> Dictionary:
	return _data().get("anticheat", {})


static func value(key: String, default = 0.0):
	return net().get(key, default)


static func ac(key: String, default = 0.0):
	return anticheat().get(key, default)


## Test / dev overrides for the room-code settings (e.g. a local signaling stub): key -> value, wins over the json.
static var overrides: Dictionary = {}


static func room(key: String, default = null):
	if overrides.has(key):
		return overrides[key]
	return _data().get("room", {}).get(key, default)
