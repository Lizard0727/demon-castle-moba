class_name MetaButton
extends Button
## Styled button: custom flat boxes per kind, hover sweep + left accent bar, press punch, click / hover audio.
## Kinds: NORMAL, PRIMARY (gold, pulsing), MENU (large, left aligned), DANGER, TAB (toggle).

enum Kind { NORMAL, PRIMARY, MENU, DANGER, TAB }

var kind: int = Kind.NORMAL
var hover_sound: bool = false
var click_sound: bool = true
var accent: Color = MetaUI.GOLD_HI
var _hover: float = 0.0
var _pulse: float = 0.0
var _fx: Control = null
var _tw: Tween = null


func _init(p_text: String = "", p_kind: int = Kind.NORMAL, p_size: Vector2 = Vector2.ZERO) -> void:
	text = p_text
	kind = p_kind
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_text = false
	if p_size != Vector2.ZERO:
		custom_minimum_size = p_size
	hover_sound = kind == Kind.MENU or kind == Kind.PRIMARY
	if kind == Kind.TAB:
		toggle_mode = true


func _ready() -> void:
	apply_kind()
	TouchMode.ensure_target(self)   # 48 unit minimum tap target in touch mode
	_fx = Control.new()
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(_fx)
	add_child(_fx)
	_fx.draw.connect(_draw_fx)
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)
	pressed.connect(_on_pressed)
	resized.connect(func(): pivot_offset = size * 0.5)
	pivot_offset = size * 0.5
	set_process(kind == Kind.PRIMARY)


## Re-applies style boxes after changing `kind` or `accent`.
func apply_kind() -> void:
	var n: StyleBoxFlat
	var h: StyleBoxFlat
	var p: StyleBoxFlat
	var d: StyleBoxFlat
	var fs = 16
	var col = MetaUI.CREAM
	match kind:
		Kind.PRIMARY:
			n = MetaUI.box(Color(0.3, 0.18, 0.08), MetaUI.GOLD_HI, 2, 5, 10)
			h = MetaUI.box(Color(0.46, 0.29, 0.1), Color(1, 0.88, 0.5), 2, 5, 10)
			p = MetaUI.box(Color(0.22, 0.13, 0.06), MetaUI.GOLD, 2, 5, 10)
			fs = 22
		Kind.MENU:
			n = MetaUI.box(Color(0.05, 0.04, 0.085, 0.82), Color(0.4, 0.32, 0.22, 0.85), 1, 3, 10)
			h = MetaUI.box(Color(0.16, 0.115, 0.23, 0.95), MetaUI.GOLD_HI, 1, 3, 10)
			p = MetaUI.box(Color(0.1, 0.07, 0.15, 0.95), MetaUI.GOLD, 1, 3, 10)
			n.content_margin_left = 24
			h.content_margin_left = 24
			p.content_margin_left = 24
			alignment = HORIZONTAL_ALIGNMENT_LEFT
			fs = 20
		Kind.DANGER:
			n = MetaUI.box(Color(0.2, 0.07, 0.09), Color(0.7, 0.25, 0.28), 2, 4, 8)
			h = MetaUI.box(Color(0.36, 0.1, 0.13), Color(1, 0.4, 0.4), 2, 4, 8)
			p = MetaUI.box(Color(0.14, 0.05, 0.07), Color(0.6, 0.2, 0.22), 2, 4, 8)
		Kind.TAB:
			n = MetaUI.box(Color(0.07, 0.055, 0.1, 0.9), Color(0.3, 0.25, 0.2), 1, 3, 8)
			h = MetaUI.box(Color(0.15, 0.11, 0.21), MetaUI.GOLD_DIM, 1, 3, 8)
			p = MetaUI.box(Color(0.26, 0.17, 0.09), MetaUI.GOLD_HI, 2, 3, 8)
		_:
			n = MetaUI.box(Color(0.12, 0.09, 0.17), MetaUI.GOLD_DIM, 2, 4, 8)
			h = MetaUI.box(Color(0.22, 0.16, 0.3), MetaUI.GOLD_HI, 2, 4, 8)
			p = MetaUI.box(Color(0.08, 0.06, 0.12), MetaUI.GOLD, 2, 4, 8)
	d = MetaUI.box(Color(0.08, 0.07, 0.1, 0.8), Color(0.28, 0.25, 0.24), 1, 4, 8)
	add_theme_stylebox_override("normal", n)
	add_theme_stylebox_override("hover", h)
	add_theme_stylebox_override("pressed", p)
	add_theme_stylebox_override("hover_pressed", p)
	add_theme_stylebox_override("disabled", d)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	add_theme_font_size_override("font_size", fs)
	add_theme_color_override("font_color", col)
	add_theme_color_override("font_hover_color", Color(1, 0.97, 0.85))
	add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.75))
	add_theme_color_override("font_hover_pressed_color", Color(1, 0.95, 0.75))
	add_theme_color_override("font_disabled_color", Color(0.48, 0.44, 0.42))


func _process(delta: float) -> void:
	_pulse += delta
	if _fx != null and not disabled:
		_fx.queue_redraw()


func _on_enter() -> void:
	if disabled:
		return
	if hover_sound:
		MetaUI.sfx("click")
	_animate(1.0)


func _on_exit() -> void:
	_animate(0.0)


func _animate(to: float) -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_set_hover, _hover, to, 0.16).set_ease(Tween.EASE_OUT)


func _set_hover(v: float) -> void:
	_hover = v
	scale = Vector2.ONE * (1.0 + 0.02 * v) if kind != Kind.MENU else Vector2.ONE
	if _fx != null:
		_fx.queue_redraw()


func _on_pressed() -> void:
	if click_sound:
		MetaUI.sfx("click")
	var tw = create_tween()
	tw.tween_property(self, "scale", Vector2.ONE * 0.96, 0.05)
	tw.tween_property(self, "scale", Vector2.ONE * (1.0 + 0.02 * _hover), 0.1)


func _draw_fx() -> void:
	var s = _fx.size
	if kind == Kind.MENU or kind == Kind.NORMAL or kind == Kind.PRIMARY:
		if _hover > 0.01:
			var bw = 4.0 * _hover
			_fx.draw_rect(Rect2(0, 3, bw, s.y - 6), accent)
			_fx.draw_rect(Rect2(0, 0, s.x * _hover, s.y), Color(accent.r, accent.g, accent.b, 0.07 * _hover))
	if kind == Kind.PRIMARY and not disabled:
		var a = 0.12 + 0.1 * sin(_pulse * 3.0)
		_fx.draw_rect(Rect2(2, 2, s.x - 4, s.y - 4), Color(1, 0.85, 0.45, a), false, 2.0)
	if kind != Kind.TAB:
		# gold corner ticks
		var c = Color(accent.r, accent.g, accent.b, 0.55 + 0.35 * _hover)
		_fx.draw_line(Vector2(1, 6), Vector2(1, 1), c, 1.5)
		_fx.draw_line(Vector2(1, 1), Vector2(6, 1), c, 1.5)
		_fx.draw_line(Vector2(s.x - 1, s.y - 6), Vector2(s.x - 1, s.y - 1), c, 1.5)
		_fx.draw_line(Vector2(s.x - 1, s.y - 1), Vector2(s.x - 6, s.y - 1), c, 1.5)
