class_name MetaBootScreen
extends MetaScreen
## Boot screen shown once at launch (before MetaTitleScreen): lighthouse backdrop, a lens-shaped progress ring and
## four loading steps. The progress is real: game data is parsed and the menu textures (hero art, skill and item
## icons) are loaded in the background with ResourceLoader.load_threaded_request and put into MetaUI's texture
## cache, so the lobby opens without hitches. Emits `finished` once everything is loaded and `min_secs` passed.

signal finished

const STEPS := ["基础设置", "英雄数据", "装备与技能", "地图与音效"]

## Shortest time the screen stays up (seconds), so it does not flash by on fast machines.
var min_secs: float = 2.2

var _scene: LighthouseScene
var _ring: MetaLensRing
var _pct: Label
var _status: Label
var _step_names: Array = []
var _step_states: Array = []
var _tip: Label
var _jobs: Array = []          # each: {step, label, paths:[...]}
var _job: int = 0
var _pending: Array = []       # texture paths requested for the current job
var _total: int = 1
var _done_count: int = 0
var _shown: float = 0.0
var _elapsed: float = 0.0
var _finished: bool = false
var _hero_total: int = 0
var _hero_done: int = 0


func _build() -> void:
	_scene = LighthouseScene.new()
	_scene.dim = 0.8
	_scene.castle_x = 1010.0
	_scene.lightning_every = Vector2(10.0, 18.0)
	add_child(_scene)
	_ring = MetaLensRing.new()
	_ring.position = Vector2(640 - 130, 330 - 130)
	_ring.size = Vector2(260, 260)
	add_child(_ring)
	_pct = MetaUI.label("0%", 40, Color(1.0, 0.9, 0.66), HORIZONTAL_ALIGNMENT_CENTER)
	_pct.position = Vector2(540, 296)
	_pct.size = Vector2(200, 48)
	add_child(_pct)
	var small = MetaUI.label("灯塔正在点亮", 16, Color(0.75, 0.65, 0.52), HORIZONTAL_ALIGNMENT_CENTER)
	small.position = Vector2(540, 346)
	small.size = Vector2(200, 24)
	add_child(small)
	_status = MetaUI.label("正在读取基础设置", 18, Color(0.9, 0.82, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	_status.position = Vector2(340, 458)
	_status.size = Vector2(600, 26)
	add_child(_status)
	var row = MetaUI.hbox(0)
	row.position = Vector2(340, 500)
	row.size = Vector2(600, 44)
	add_child(row)
	for s in STEPS:
		var v = MetaUI.vbox(2)
		v.custom_minimum_size = Vector2(150, 0)
		row.add_child(v)
		var n = MetaUI.label(s, 15, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		var st = MetaUI.label("等待", 13, Color(0.45, 0.4, 0.36), HORIZONTAL_ALIGNMENT_CENTER)
		v.add_child(n)
		v.add_child(st)
		_step_names.append(n)
		_step_states.append(st)
	var tips = MetaData.config().get("tips", [])
	_tip = MetaUI.label("", 16, Color(0.7, 0.62, 0.52), HORIZONTAL_ALIGNMENT_CENTER)
	_tip.anchor_right = 1.0
	_tip.offset_top = 628
	_tip.offset_bottom = 652
	add_child(_tip)
	if not tips.is_empty():
		_tip.text = "提示：" + str(tips[randi() % tips.size()])
	var ver = MetaUI.label(Updater.version_text(), 13, Color(0.55, 0.5, 0.48), HORIZONTAL_ALIGNMENT_RIGHT)
	ver.anchor_left = 1.0
	ver.anchor_right = 1.0
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = -260
	ver.offset_right = -20
	ver.offset_top = -30
	ver.offset_bottom = -10
	add_child(ver)
	_plan_jobs()
	_start_job()


## Builds the list of things to load per step. Data files are parsed right away (they are small); textures go
## through the threaded loader and are what the progress counts.
func _plan_jobs() -> void:
	MetaData.config()
	var heroes = MetaData.heroes()
	_hero_total = heroes.size()
	var hero_paths: Array = []
	for h in heroes:
		var id = str(h["id"])
		for p in [MetaUI.ART + "concept_%s.png" % id, MetaUI.ART + "portrait_%s.png" % id]:
			hero_paths.append(p)
	var skill_paths: Array = []
	for h in heroes:
		var id = str(h["id"])
		for k in ["P", "Q", "W", "E", "R"]:
			skill_paths.append(MetaUI.ART + "skill_%s_%s.png" % [id, k])
	for it in MetaData.items():
		skill_paths.append(MetaUI.ART + "item_%s.png" % str(it.get("id", "")))
	var misc: Array = ["res://assets/shaders/ui_meta_bg.gdshader", "res://assets/shaders/ui_feather.gdshader",
			"res://assets/icon/icon.png", "res://assets/ui/events/banner_ancient.jpg"]
	_jobs = [
		{"step": 0, "label": "正在读取基础设置", "paths": ["res://assets/ui/title/logo.png"]},
		{"step": 1, "label": "正在读取英雄数据", "paths": hero_paths, "heroes": true},
		{"step": 2, "label": "正在读取装备与技能", "paths": skill_paths},
		{"step": 3, "label": "正在读取地图与音效", "paths": misc, "maps": true},
	]
	_total = 0
	for j in _jobs:
		j["paths"] = (j["paths"] as Array).filter(func(p): return ResourceLoader.exists(str(p)))
		_total += (j["paths"] as Array).size() + 1
	_total = maxi(_total, 1)


func _start_job() -> void:
	if _job >= _jobs.size():
		return
	var j: Dictionary = _jobs[_job]
	_set_step(int(j["step"]), 1)
	_status.text = str(j["label"])
	if j.get("maps", false):
		for m in ["res://assets/data/map_classic.json", "res://assets/data/map_canyon.json"]:
			if FileAccess.file_exists(m):
				GameData.load_json(m)
	_pending.clear()
	for p in j["paths"]:
		var path = str(p)
		if MetaUI._tex_cache.has(path):
			_done_count += 1
			continue
		if ResourceLoader.load_threaded_request(path) == OK:
			_pending.append(path)
		else:
			_done_count += 1


## state: 0 waiting, 1 loading, 2 done
func _set_step(i: int, state: int) -> void:
	var names = ["等待", "读取中", "完成"]
	var cols = [Color(0.45, 0.4, 0.36), MetaUI.GOLD_HI, MetaUI.GREEN]
	(_step_states[i] as Label).text = names[state]
	(_step_states[i] as Label).add_theme_color_override("font_color", cols[state])
	(_step_names[i] as Label).add_theme_color_override("font_color", MetaUI.CREAM if state > 0 else MetaUI.DIM)


func _process(delta: float) -> void:
	_elapsed += delta
	if _job < _jobs.size():
		_poll_job()
	var target = float(_done_count) / float(_total)
	# the displayed value eases towards the real one and never runs ahead of the minimum time
	target = minf(target, _elapsed / min_secs)
	_shown = move_toward(_shown, target, delta * 1.6)
	_ring.value = _shown
	_pct.text = "%d%%" % int(round(_shown * 100.0))
	if _job >= _jobs.size():
		_status.text = "读取完成，正在进入"
	elif bool(_jobs[_job].get("heroes", false)):
		_status.text = "正在读取英雄数据  （%d / %d）" % [_hero_done, _hero_total]
	if not _finished and _job >= _jobs.size() and _shown >= 0.999:
		_finished = true
		var tw = create_tween()
		tw.tween_interval(0.35)
		tw.tween_callback(func(): finished.emit())


func _poll_job() -> void:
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
		_done_count += 1
	_pending = still
	var j: Dictionary = _jobs[_job]
	if j.get("heroes", false):
		var n = (j["paths"] as Array).size()
		var left = _pending.size()
		_hero_done = int(floor(float(n - left) / maxf(1.0, float(n)) * _hero_total))
	if _pending.is_empty():
		_done_count += 1
		_set_step(int(j["step"]), 2)
		_job += 1
		_start_job()


## The boot screen cannot be skipped with Esc.
func on_escape() -> void:
	pass
