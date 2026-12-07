class_name MetaHeroCard
extends Control
## Clickable hero card: portrait, name and a sub line (price / owned). Hover lift, selected frame, locked / disabled states.
## Used by the hero collection (large) and champion select (compact).

signal pressed(hero_id: String)
signal hovered(hero_id: String)
signal blocked(hero_id: String)

var hero_id: String = ""
var compact: bool = false
var locked: bool = false          # not owned: padlock overlay
var disabled: bool = false        # unavailable (taken by a teammate): dimmed, not clickable
var selected: bool = false : set = set_selected
var sub_text: String = ""
var sub_color: Color = MetaUI.DIM
var tag_text: String = ""         # corner tag such as "免费"
var _portrait: MetaPortrait
var _name: Label
var _sub: Label
var _hover: float = 0.0
var _tw: Tween = null


func _init(p_hero: String = "", p_compact: bool = false) -> void:
	hero_id = p_hero
	compact = p_compact
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var w = 88.0 if compact else 150.0
	var ph = w - 8.0
	custom_minimum_size = Vector2(w, ph + (30.0 if compact else 48.0))
	size = custom_minimum_size
	_portrait = MetaPortrait.new(hero_id, Vector2(ph, ph))
	_portrait.position = Vector2(4, 4)
	add_child(_portrait)
	_name = MetaUI.label(MetaData.hero_short_name(hero_id), 13 if compact else 16, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	_name.position = Vector2(0, ph + 5)
	_name.size = Vector2(w, 20)
	_name.clip_text = true
	add_child(_name)
	_sub = MetaUI.label("", 13, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_sub.position = Vector2(0, ph + 26)
	_sub.size = Vector2(w, 18)
	_sub.visible = not compact
	add_child(_sub)
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)
	pivot_offset = size * 0.5


## Refreshes portrait and labels after changing locked / disabled / sub_text.
func refresh() -> void:
	_portrait.locked = locked
	_portrait.dim = 0.55 if disabled else 0.0
	_portrait.selected = selected
	_sub.text = sub_text
	_sub.add_theme_color_override("font_color", sub_color)
	_name.add_theme_color_override("font_color", MetaUI.DIM if (locked or disabled) else MetaUI.CREAM)
	_portrait.queue_redraw()
	queue_redraw()


func set_selected(v: bool) -> void:
	selected = v
	if _portrait != null:
		_portrait.selected = v
		_portrait.queue_redraw()
	queue_redraw()


func _on_enter() -> void:
	if disabled:
		return
	hovered.emit(hero_id)
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_set_hover, _hover, 1.0, 0.12)


func _on_exit() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_set_hover, _hover, 0.0, 0.18)


func _set_hover(v: float) -> void:
	_hover = v
	scale = Vector2.ONE * (1.0 + 0.04 * v)
	queue_redraw()


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	var bg = Color(0.08, 0.06, 0.12, 0.95).lerp(Color(0.16, 0.12, 0.23, 0.98), _hover)
	draw_rect(r, bg)
	if selected:
		draw_rect(r, Color(0.95, 0.78, 0.4, 0.12))
	var edge = MetaUI.GOLD_HI if selected else MetaUI.GOLD_DIM.lerp(MetaUI.GOLD_HI, _hover)
	draw_rect(r, edge, false, 2.0 if not selected else 3.0)
	if tag_text != "":
		var f = MetaUI.font()
		var sz = f.get_string_size(tag_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
		var tr = Rect2(size.x - sz.x - 12.0, 4.0, sz.x + 8.0, 17.0)
		draw_rect(tr, Color(0.15, 0.4, 0.2, 0.95))
		draw_string(f, Vector2(tr.position.x + 4.0, tr.position.y + 13.0), tag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 1.0, 0.85))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if disabled:
			blocked.emit(hero_id)
			return
		MetaUI.sfx("click")
		pressed.emit(hero_id)
