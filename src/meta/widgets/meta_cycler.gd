class_name MetaCycler
extends HBoxContainer
## Left / right option picker: ◀ [label] ▶. Options are dictionaries {id, text, color(optional)}.

signal changed(id: String)

var options: Array = []
var index: int = 0
var _label: Label
var _left: MetaButton
var _right: MetaButton


func _init(p_width: float = 200.0) -> void:
	add_theme_constant_override("separation", 4)
	_left = MetaButton.new("◀", MetaButton.Kind.NORMAL, Vector2(32, 32))
	_left.add_theme_font_size_override("font_size", 14)
	_left.pressed.connect(_step.bind(-1))
	add_child(_left)
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", MetaUI.box(Color(0.04, 0.03, 0.07), MetaUI.GOLD_DIM, 1, 3, 4))
	pc.custom_minimum_size = Vector2(p_width, 32)
	add_child(pc)
	_label = MetaUI.label("", 15, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.clip_text = true
	pc.add_child(_label)
	_right = MetaButton.new("▶", MetaButton.Kind.NORMAL, Vector2(32, 32))
	_right.add_theme_font_size_override("font_size", 14)
	_right.pressed.connect(_step.bind(1))
	add_child(_right)


func set_options(opts: Array, selected_id: String = "") -> void:
	options = opts
	index = 0
	for i in range(opts.size()):
		if str(opts[i]["id"]) == selected_id:
			index = i
	_refresh()


func current_id() -> String:
	return str(options[index]["id"]) if not options.is_empty() else ""


func select_id(id: String, emit: bool = false) -> void:
	for i in range(options.size()):
		if str(options[i]["id"]) == id:
			index = i
	_refresh()
	if emit:
		changed.emit(current_id())


func _step(d: int) -> void:
	if options.is_empty():
		return
	index = (index + d + options.size()) % options.size()
	_refresh()
	changed.emit(current_id())


func _refresh() -> void:
	if options.is_empty():
		return
	var o: Dictionary = options[index]
	_label.text = str(o["text"])
	_label.add_theme_color_override("font_color", o["color"] if o.has("color") else MetaUI.CREAM)
