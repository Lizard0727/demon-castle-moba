class_name MetaPreloader
extends Node
## Loads what the lobby needs before it opens, so it appears without hitches: game data is parsed and the menu
## textures (hero concept art and portraits, skill and item icons, menu shaders) are loaded in the background
## with ResourceLoader.load_threaded_request and put into MetaUI's texture cache. Add it to the tree, call
## start(), read `progress` (0..1, real), and wait for `finished`. Used by the title screen.

signal finished

var progress: float = 0.0
var done: bool = false

var _paths: Array = []
var _pending: Array = []
var _total: int = 1
var _count: int = 0
var _running: bool = false


func start() -> void:
	if _running or done:
		return
	_running = true
	# data files are small: parse them now (MetaData / GameData cache them)
	MetaData.config()
	var heroes = MetaData.heroes()
	MetaData.items()
	for m in ["res://assets/data/map_classic.json", "res://assets/data/map_canyon.json"]:
		if FileAccess.file_exists(m):
			GameData.load_json(m)
	for h in heroes:
		var id = str(h["id"])
		_paths.append(MetaUI.ART + "concept_%s.png" % id)
		_paths.append(MetaUI.ART + "portrait_%s.png" % id)
	for h in heroes:
		var id = str(h["id"])
		for k in ["P", "Q", "W", "E", "R"]:
			_paths.append(MetaUI.ART + "skill_%s_%s.png" % [id, k])
	for it in MetaData.items():
		_paths.append(MetaUI.ART + "item_%s.png" % str(it.get("id", "")))
	_paths.append_array(["res://assets/shaders/ui_meta_bg.gdshader", "res://assets/shaders/ui_feather.gdshader",
			"res://assets/icon/icon.png", "res://assets/ui/events/banner_ancient.jpg"])
	_paths = _paths.filter(func(p): return ResourceLoader.exists(str(p)))
	_total = maxi(_paths.size(), 1)
	for p in _paths:
		var path = str(p)
		if MetaUI._tex_cache.has(path) or ResourceLoader.load_threaded_request(path) != OK:
			_count += 1
		else:
			_pending.append(path)


func _process(_delta: float) -> void:
	if not _running or done:
		return
	var still: Array = []
	for path in _pending:
		var st = ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
			continue
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			var res = ResourceLoader.load_threaded_get(path)
			if res is Texture2D:
				MetaUI._tex_cache[path] = res
		_count += 1
	_pending = still
	progress = float(_count) / float(_total)
	if _pending.is_empty():
		progress = 1.0
		done = true
		finished.emit()
