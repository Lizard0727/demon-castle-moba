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
	if key == "relay_url" and user_relay_url() != "":
		return user_relay_url()
	return _data().get("room", {}).get(key, default)


## Player-set relay server (联机对战 -> 中继服务器), stored in user://net_user.json; wins over net_config.json so a
## shipped build can use a self-deployed relay without rebuilding. "" = use room.relay_url from the json.
const USER_PATH := "user://net_user.json"
static var _user: Dictionary = {}
static var _user_loaded: bool = false


static func user_relay_url() -> String:
	if not _user_loaded:
		_user_loaded = true
		if FileAccess.file_exists(USER_PATH):
			var j = JSON.parse_string(FileAccess.get_file_as_string(USER_PATH))
			if typeof(j) == TYPE_DICTIONARY:
				_user = j
	return str(_user.get("relay_url", "")).strip_edges()


## Saves the player's relay URL ("" clears it). Returns "" or an error text (must be ws:// or wss://).
static func set_user_relay_url(url: String) -> String:
	url = url.strip_edges()
	if url != "" and not (url.begins_with("ws://") or url.begins_with("wss://")):
		return "中继地址必须以 ws:// 或 wss:// 开头"
	user_relay_url()
	_user["relay_url"] = url
	var f = FileAccess.open(USER_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_user))
		f.close()
	return ""
