class_name MetaMatchFound
extends Control
## "对局已找到" modal: 10-person accept ring, 10 s countdown, accept / decline. Bots accept after random delays.
## Emits `accepted` when everyone accepted, `declined(reason)` on decline or timeout.

signal accepted
signal declined(reason: String)

var player_slot: int = 0
var _accept_secs: float = 10.0
var _left: float = 10.0
var _states: Array = []          # accept time per slot (seconds), -1 = player decision pending
var _accepted: Array = []
var _player_accepted: bool = false
var _finished: bool = false
var _ring: Control
var _count_label: Label
var _accept_btn: MetaButton
var _title: Label
var _t: float = 0.0
var _panel: PanelContainer


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 50


func _ready() -> void:
	var q = MetaData.config().get("queue", {})
	_accept_secs = float(q.get("accept_secs", 10.0))
	_left = _accept_secs
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	for i in range(10):
		_accepted.append(false)
		if i == player_slot:
			_states.append(-1.0)
		else:
			_states.append(rng.randf_range(float(q.get("bot_accept_min", 0.5)), minf(float(q.get("bot_accept_max", 7.0)), _accept_secs - 1.5)))
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = MetaUI.panel(Color(0.06, 0.04, 0.1, 0.99), MetaUI.GOLD_HI, 2, 8, 24)
	center.add_child(_panel)
	var v = MetaUI.vbox(8)
	v.custom_minimum_size = Vector2(520, 0)
	_panel.add_child(v)
	_title = MetaUI.label("对局已找到", 38, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_title)
	_ring = Control.new()
	_ring.custom_minimum_size = Vector2(300, 290)
	_ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.draw.connect(_draw_ring)
	v.add_child(_ring)
	_count_label = MetaUI.label("已接受 0 / 10", 18, MetaUI.ESSENCE, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_count_label)
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	_accept_btn = MetaButton.new("接  受", MetaButton.Kind.PRIMARY, Vector2(230, 56))
	_accept_btn.pressed.connect(_on_accept)
	row.add_child(_accept_btn)
	var decline = MetaButton.new("拒绝", MetaButton.Kind.NORMAL, Vector2(110, 56))
	decline.pressed.connect(func(): _finish_declined("已拒绝对局"))
	row.add_child(decline)
	_panel.pivot_offset = Vector2(280, 250)
	_panel.scale = Vector2(0.85, 0.85)
	modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.15)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_accept() -> void:
	if _player_accepted:
		return
	_player_accepted = true
	_accepted[player_slot] = true
	_accept_btn.disabled = true
	_accept_btn.text = "已接受，等待其他玩家…"
	_accept_btn.custom_minimum_size = Vector2(230, 56)
	MetaUI.sfx("buy")


func _process(delta: float) -> void:
	if _finished or _ring == null:
		return
	_t += delta
	_left -= delta
	var elapsed = _accept_secs - _left
	for i in range(10):
		if i != player_slot and not _accepted[i] and elapsed >= float(_states[i]):
			_accepted[i] = true
	var n = 0
	for a in _accepted:
		if a:
			n += 1
	_count_label.text = "已接受 %d / 10" % n
	_ring.queue_redraw()
	_title.modulate = Color(1, 1, 1).lerp(Color(1.0, 0.9, 0.6), 0.5 + 0.5 * sin(_t * 5.0))
	if n >= 10:
		_finished = true
		_count_label.text = "全员就绪，进入英雄选择…"
		var tw = create_tween()
		tw.tween_interval(0.8)
		tw.tween_callback(func(): accepted.emit())
		return
	if _left <= 0.0:
		_finish_declined("未在时限内接受对局")


func _finish_declined(reason: String) -> void:
	if _finished:
		return
	_finished = true
	declined.emit(reason)


func _draw_ring() -> void:
	var c = Vector2(150, 145)
	var R = 112.0
	var f = MetaUI.font()
	# countdown arc
	_ring.draw_arc(c, R + 22.0, 0.0, TAU, 72, Color(0.14, 0.11, 0.2), 6.0, true)
	var frac = clampf(_left / _accept_secs, 0.0, 1.0)
	var col = MetaUI.GOLD_HI.lerp(MetaUI.RED, 1.0 - clampf(frac / 0.35, 0.0, 1.0))
	_ring.draw_arc(c, R + 22.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 72, col, 6.0, true)
	# player dots
	for i in range(10):
		var a = -PI * 0.5 + TAU * i / 10.0
		var p = c + Vector2(cos(a), sin(a)) * R * 0.78
		var ok: bool = _accepted[i]
		var mine = i == player_slot
		var team_col = MetaUI.TEAM_COLORS[0] if i < 5 else MetaUI.TEAM_COLORS[1]
		_ring.draw_circle(p, 17.0, Color(0.05, 0.03, 0.08))
		if ok:
			_ring.draw_circle(p, 13.0, MetaUI.GREEN)
			_ring.draw_line(p + Vector2(-6, 0), p + Vector2(-2, 5), Color(0.05, 0.2, 0.08), 3.0)
			_ring.draw_line(p + Vector2(-2, 5), p + Vector2(7, -5), Color(0.05, 0.2, 0.08), 3.0)
		else:
			var pulse = 0.5 + 0.5 * sin(_t * 4.0 + i)
			_ring.draw_circle(p, 13.0, Color(0.16, 0.12, 0.2))
			_ring.draw_arc(p, 13.0, 0.0, TAU, 20, Color(0.5, 0.4, 0.3, 0.4 + 0.4 * pulse), 2.0, true)
		_ring.draw_arc(p, 17.0, 0.0, TAU, 24, MetaUI.GOLD_HI if mine else team_col, 3.0 if mine else 2.0, true)
	var txt = str(int(ceil(maxf(_left, 0.0))))
	var sz = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 64)
	_ring.draw_string(f, Vector2(c.x - sz.x * 0.5, c.y + sz.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 64, col)
