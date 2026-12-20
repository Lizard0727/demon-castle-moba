class_name MetaQueueScreen
extends MetaScreen
## Matchmaking queue: animated eldritch loader, elapsed timer, estimate, rotating tips, cancel.
## Emits `match_found` after a randomized wait (queue.min_wait..max_wait in meta_config.json).

signal match_found
signal cancelled
signal map_changed(map_id: String)   # map picker (经典 / 峡谷)

var mode_text: String = "5v5 匹配对战"
var map_id: String = "classic"
## 组队 queue (MetaFlow party flow): the leader's screen finds the match, members only watch (auto_find false).
var auto_find: bool = true
var show_map: bool = true
var cancel_text: String = "取消排队"
var party_line: String = ""        ## "队伍：A、B" under the title
var party_size: int = 0            ## counted as already gathered
var _elapsed: float = 0.0
var _wait: float = 6.0
var _done: bool = false
var _timer_label: Label
var _status: Label
var _found_label: Label
var _tip_label: Label
var _tip_idx: int = 0
var _tip_time: float = 0.0
var _fill: float = 0.0
var _rng := RandomNumberGenerator.new()


func _build() -> void:
	_rng.randomize()
	var q = MetaData.config().get("queue", {})
	_wait = _rng.randf_range(float(q.get("min_wait", 4.0)), float(q.get("max_wait", 8.0)))
	add_background(Color(0.3, 0.1, 0.4), Color(0.05, 0.28, 0.35), 0.5)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	add_child(center)
	var v = MetaUI.vbox(10)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)
	v.add_child(MetaUI.label(mode_text, 30, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	if party_line != "":
		var pl = MetaUI.label(party_line, 16, MetaUI.GREEN, HORIZONTAL_ALIGNMENT_CENTER)
		pl.name = "PartyLine"
		v.add_child(pl)
	var loader = MetaEyeLoader.new(230)
	loader.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(loader)
	_status = MetaUI.label("正在寻找对局…", 22, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_status)
	_timer_label = MetaUI.label("00:00", 44, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_timer_label)
	v.add_child(MetaUI.label("预计等待 " + str(q.get("estimated", "约 0:20")), 16, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_found_label = MetaUI.label("已集结 0 / 10", 16, MetaUI.ESSENCE, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_found_label)
	var map_row = MetaUI.hbox(8)
	map_row.alignment = BoxContainer.ALIGNMENT_CENTER
	map_row.visible = show_map
	v.add_child(map_row)
	var map_label = MetaUI.label("地图：", 16, MetaUI.DIM)
	map_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	map_row.add_child(map_label)
	var map_cycler = MetaCycler.new(120)
	map_row.add_child(map_cycler)
	var map_opts = []
	for m in MapData.list_maps():
		map_opts.append({"id": str(m["id"]), "text": str(m["name"])})
	map_cycler.set_options(map_opts, map_id)
	map_cycler.changed.connect(func(id: String):
		map_id = id
		map_changed.emit(id))
	var cancel = MetaButton.new(cancel_text, MetaButton.Kind.NORMAL, Vector2(180, 44))
	cancel.name = "QueueCancel"
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cancel.pressed.connect(func(): cancelled.emit())
	v.add_child(cancel)
	var tipbox = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.85), MetaUI.GOLD_DIM, 1, 4, 12)
	tipbox.anchor_left = 0.5
	tipbox.anchor_right = 0.5
	tipbox.anchor_top = 1.0
	tipbox.anchor_bottom = 1.0
	tipbox.offset_left = -330
	tipbox.offset_right = 330
	tipbox.offset_top = -92
	tipbox.offset_bottom = -26
	add_child(tipbox)
	var tv = MetaUI.vbox(2)
	tipbox.add_child(tv)
	tv.add_child(MetaUI.label("小提示", 14, MetaUI.ESSENCE))
	_tip_label = MetaUI.label("", 17, MetaUI.CREAM)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(_tip_label)
	var tips = MetaData.config().get("tips", [])
	if not tips.is_empty():
		_tip_idx = _rng.randi() % tips.size()
		_tip_label.text = MetaData.tip(_tip_idx)


func on_escape() -> void:
	if not _done:
		cancelled.emit()


func _process(delta: float) -> void:
	if _timer_label == null:
		return
	_elapsed += delta
	_timer_label.text = MetaData.fmt_time(_elapsed)
	var frac = clampf(_elapsed / _wait, 0.0, 1.0)
	var n = maxi(party_size, int(round(10.0 * frac * frac)))
	_found_label.text = "已集结 %d / 10" % n
	_tip_time += delta
	if _tip_time > 4.0:
		_tip_time = 0.0
		var tips = MetaData.config().get("tips", [])
		if not tips.is_empty():
			_tip_idx = (_tip_idx + 1) % tips.size()
			var tw = create_tween()
			tw.tween_property(_tip_label, "modulate:a", 0.0, 0.25)
			tw.tween_callback(func(): _tip_label.text = MetaData.tip(_tip_idx))
			tw.tween_property(_tip_label, "modulate:a", 1.0, 0.25)
	if not _done and auto_find and _elapsed >= _wait:
		_done = true
		_status.text = "已找到对局！"
		_status.add_theme_color_override("font_color", MetaUI.GOLD_HI)
		MetaUI.sfx("horn")
		match_found.emit()
