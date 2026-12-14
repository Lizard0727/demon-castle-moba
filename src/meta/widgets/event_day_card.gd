class_name EventDayCard
extends PanelContainer
## One day of an event calendar (docs/events.md): 第N天, reward icon, reward text and a state: claimed (check, dim),
## available (pulsing gold frame), waiting (next day, "明日可领"), locked. The last day is the highlighted grand prize.

var day: int = 1
var state: String = "locked"
var grand: bool = false
var _icon: TextureRect
var _name: Label
var _text: Label
var _badge: Label
var _pulse: float = 0.0


func _init(p_day: int, reward: Dictionary, p_grand: bool) -> void:
	day = p_day
	grand = p_grand
	custom_minimum_size = Vector2(110, 150)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = 1.5 if grand else 1.0
	mouse_filter = Control.MOUSE_FILTER_PASS
	var v = MetaUI.vbox(3)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	v.add_child(MetaUI.label("第 %d 天" % day, 16, MetaUI.GOLD_HI if grand else MetaUI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	_icon = TextureRect.new()
	_icon.texture = MetaUI.tex(LiveEvents.icon_path(reward))
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var s = 76.0 if grand else 60.0
	_icon.custom_minimum_size = Vector2(s, s)
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_icon)
	_name = MetaUI.label(str(reward.get("label", "")), 14, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_name)
	var parts = []
	for it in reward.get("items", []):
		parts.append(LiveEvents.item_label(it))
	_text = MetaUI.label("\n".join(parts), 13, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_text)
	_badge = MetaUI.label("", 14, MetaUI.GREEN, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_badge)
	set_state("locked")


func set_state(s: String) -> void:
	state = s
	var bg = Color(0.06, 0.045, 0.1, 0.92)
	var border = MetaUI.GOLD_DIM
	var bw = 2
	_icon.modulate = Color(1, 1, 1, 1)
	match s:
		"claimed":
			bg = Color(0.05, 0.09, 0.07, 0.92)
			border = Color(0.3, 0.6, 0.4)
			_icon.modulate = Color(0.6, 0.7, 0.62, 0.8)
			_badge.text = "✔ 已领取"
			_badge.add_theme_color_override("font_color", MetaUI.GREEN)
		"available":
			bg = Color(0.16, 0.11, 0.06, 0.95)
			border = MetaUI.GOLD_HI
			bw = 3
			_badge.text = "可领取"
			_badge.add_theme_color_override("font_color", MetaUI.GOLD_HI)
		"waiting":
			border = MetaUI.GOLD
			_badge.text = "明日可领"
			_badge.add_theme_color_override("font_color", MetaUI.ESSENCE)
		_:
			_icon.modulate = Color(0.55, 0.52, 0.6, 0.75)
			_badge.text = "未解锁"
			_badge.add_theme_color_override("font_color", MetaUI.DIM)
	if grand and s != "claimed":
		border = Color(1.0, 0.82, 0.35)
		bw = 3
		if s == "locked":
			bg = Color(0.12, 0.08, 0.14, 0.95)
	add_theme_stylebox_override("panel", MetaUI.box(bg, border, bw, 6, 8))
	set_process(s == "available")
	if s != "available":
		modulate = Color(1, 1, 1, 1)


func _process(delta: float) -> void:
	_pulse += delta * 3.0
	modulate = Color(1, 1, 1, 1).lerp(Color(1.12, 1.06, 0.9, 1), 0.5 + 0.5 * sin(_pulse))


## Reward pop: scale punch + a few stars flying out.
func play_claim_fx() -> void:
	pivot_offset = size * 0.5
	var tw = create_tween()
	tw.tween_property(self, "scale", Vector2(1.16, 1.16), 0.14).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in range(10):
		var st = MetaUI.label("✦", 18 + (i % 3) * 4, MetaUI.GOLD_HI)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st.top_level = true
		add_child(st)
		var c = global_position + size * 0.5
		st.global_position = c
		var a = TAU * i / 10.0
		var tw2 = st.create_tween()
		tw2.tween_property(st, "global_position", c + Vector2(cos(a), sin(a)) * (60 + (i % 2) * 30), 0.6).set_ease(Tween.EASE_OUT)
		tw2.parallel().tween_property(st, "modulate:a", 0.0, 0.6)
		tw2.tween_callback(st.queue_free)
