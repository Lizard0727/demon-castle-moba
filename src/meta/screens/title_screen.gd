class_name MetaTitleScreen
extends MetaScreen
## Title screen shown at launch (灯塔守夜): lighthouse backdrop, the 魔王城 logo and one prompt, 点击开始.
## A click (or tap, Enter, Space) starts loading the game in place: the prompt gives way to a thin gold progress
## line driven by MetaPreloader's real progress, and once everything is loaded the screen fades out and emits
## `enter_game` (MetaFlow then opens the lobby). No other buttons, no loading text.

signal enter_game

## Shortest loading time (seconds), so the line does not flash by on fast machines.
var min_secs: float = 1.6

var _scene: LighthouseScene
var _logo: TextureRect
var _sub: Label
var _line: ColorRect
var _hint: Label
var _bar: Control
var _hint_tween: Tween
var _loader: MetaPreloader
var _started: bool = false
var _leaving: bool = false
var _ready_at: float = 1.6     # clicks during the fade-in are ignored
var _t: float = 0.0
var _load_t: float = 0.0
var _shown: float = 0.0

const BAR_POS := Vector2(200, 392)
const BAR_W := 320.0


func _build() -> void:
	_scene = LighthouseScene.new()
	add_child(_scene)
	_logo = TextureRect.new()
	_logo.texture = MetaUI.tex("res://assets/ui/title/logo.png")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.position = Vector2(360 - 310, 82)
	_logo.size = Vector2(620, 230)
	add_child(_logo)
	_line = ColorRect.new()
	_line.color = Color(0.78, 0.6, 0.32, 0.9)
	_line.position = Vector2(200, 288)
	_line.size = Vector2(320, 1)
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_line)
	_sub = MetaUI.label("DEMON KING CASTLE", 18, Color(0.68, 0.56, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	_sub.position = Vector2(200, 296)
	_sub.size = Vector2(320, 24)
	add_child(_sub)
	_hint = MetaUI.label("点击开始", 24, Color(0.96, 0.86, 0.64), HORIZONTAL_ALIGNMENT_CENTER)
	_hint.name = "TitleHint"
	_hint.position = Vector2(BAR_POS.x, BAR_POS.y - 18)
	_hint.size = Vector2(BAR_W, 36)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)
	_bar = Control.new()
	_bar.name = "TitleProgress"
	_bar.position = BAR_POS - Vector2(12, 12)
	_bar.size = Vector2(BAR_W + 24, 24)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.modulate.a = 0.0
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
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
	_intro()


## Fade from black: logo first, then the line and subtitle, then the prompt starts breathing.
func _intro() -> void:
	var black = ColorRect.new()
	black.color = Color(0, 0, 0, 1)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(black)
	add_child(black)
	var tw = create_tween()
	tw.tween_property(black, "color:a", 0.0, 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(black.queue_free)
	_logo.modulate.a = 0.0
	_logo.position.y += 14
	var tl = create_tween().set_parallel()
	tl.tween_property(_logo, "modulate:a", 1.0, 1.2).set_delay(0.4)
	tl.tween_property(_logo, "position:y", _logo.position.y - 14, 1.4).set_delay(0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_line.scale.x = 0.0
	_line.pivot_offset = Vector2(160, 0)
	tl.tween_property(_line, "scale:x", 1.0, 0.7).set_delay(1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_sub.modulate.a = 0.0
	tl.tween_property(_sub, "modulate:a", 1.0, 0.6).set_delay(1.2)
	_hint.modulate.a = 0.0
	tl.tween_property(_hint, "modulate:a", 1.0, 0.6).set_delay(1.5)
	tl.chain().tween_callback(_breathe)


func _breathe() -> void:
	if _started:
		return
	_hint_tween = create_tween().set_loops()
	_hint_tween.tween_property(_hint, "modulate:a", 0.35, 1.4).set_trans(Tween.TRANS_SINE)
	_hint_tween.tween_property(_hint, "modulate:a", 1.0, 1.4).set_trans(Tween.TRANS_SINE)


## Any click, tap, Enter or Space starts loading (once the logo is in).
func _input(event: InputEvent) -> void:
	if _started:
		return
	var go = false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		go = true
	elif event is InputEventScreenTouch and event.pressed:
		go = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		go = true
	if go and _t >= _ready_at:
		get_viewport().set_input_as_handled()
		start_loading()


## Swaps the prompt for the progress line and starts the preloader.
func start_loading() -> void:
	if _started:
		return
	_started = true
	if _hint_tween != null:
		_hint_tween.kill()
	var tw = create_tween().set_parallel()
	tw.tween_property(_hint, "modulate:a", 0.0, 0.25)
	tw.tween_property(_bar, "modulate:a", 1.0, 0.35).set_delay(0.15)
	_loader = MetaPreloader.new()
	add_child(_loader)
	_loader.start()


func _process(delta: float) -> void:
	_t += delta
	if not _started:
		return
	_load_t += delta
	var target = minf(_loader.progress, _load_t / min_secs)
	_shown = move_toward(_shown, target, delta * 1.8)
	_bar.queue_redraw()
	if not _leaving and _loader.done and _shown >= 0.999:
		_leaving = true
		_leave()


## Brief brightening of the full line, then fade to black and hand over to the lobby.
func _leave() -> void:
	var black = ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(black)
	add_child(black)
	var tw = create_tween()
	tw.tween_interval(0.25)
	tw.tween_property(black, "color:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): enter_game.emit())


## Thin gold line: dim track, filled part, soft glowing head, small diamonds at both ends.
func _draw_bar() -> void:
	var o = Vector2(12, 12)
	var w = BAR_W
	_bar.draw_line(o, o + Vector2(w, 0), Color(0.55, 0.43, 0.27, 0.35), 1.0)
	var fx = w * _shown
	if fx > 0.5:
		_bar.draw_line(o, o + Vector2(fx, 0), Color(0.95, 0.76, 0.42, 0.95), 2.0)
		var head = o + Vector2(fx, 0)
		for i in range(4):
			var r = 2.0 + i * 2.2
			_bar.draw_circle(head, r, Color(1.0, 0.85, 0.55, 0.22 - i * 0.05))
		_bar.draw_circle(head, 1.8, Color(1.0, 0.95, 0.82, 1.0))
	for x in [0.0, w]:
		var c = o + Vector2(x, 0)
		var lit = _shown >= (0.999 if x > 0.0 else 0.0)
		_bar.draw_colored_polygon(PackedVector2Array([c + Vector2(-4, 0), c + Vector2(0, -4), c + Vector2(4, 0), c + Vector2(0, 4)]),
				MetaUI.GOLD_HI if lit else Color(0.55, 0.43, 0.27, 0.6))


## Nothing to back out of on the title screen.
func on_escape() -> void:
	pass
