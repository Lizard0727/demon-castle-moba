class_name MetaScreen
extends Control
## Base class for meta screens: full-rect, shared theme, animated background, optional header bar
## (back button + title). Subclasses override `_build()`; Esc handling via `on_escape()`.

signal back_requested

var profile: ProfileStore = null
var _bg: MetaBackground = null
var _content: MarginContainer = null
var _header: HBoxContainer = null
var _title_label: Label = null
var _built: bool = false


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	if not _built:
		_built = true
		_build()


## Override: construct the UI.
func _build() -> void:
	pass


## Esc pressed while this screen is active. Default: emit back_requested.
func on_escape() -> void:
	back_requested.emit()


## Adds the animated background as the bottom-most child.
func add_background(tint: Color = Color(0.38, 0.14, 0.5), tint2: Color = Color(0.08, 0.35, 0.4), motes: float = 0.6) -> MetaBackground:
	_bg = MetaBackground.new(tint, tint2, motes)
	add_child(_bg)
	move_child(_bg, 0)
	return _bg


## Adds a margin container for content, below an optional header (title + back button).
func add_content(with_header: bool, title: String = "", top: int = 70) -> MarginContainer:
	if with_header:
		_header = MetaUI.hbox(14)
		_header.anchor_right = 1.0
		_header.offset_left = 24
		_header.offset_right = -24
		_header.offset_top = 14
		_header.offset_bottom = 58
		add_child(_header)
		var back = MetaButton.new("◀  返回", MetaButton.Kind.NORMAL, Vector2(110, 40))
		back.pressed.connect(func(): back_requested.emit())
		_header.add_child(back)
		_title_label = MetaUI.label(title, 30, MetaUI.GOLD_HI)
		_header.add_child(_title_label)
		_header.add_child(MetaUI.spacer())
	_content = MarginContainer.new()
	MetaUI.fill(_content)
	_content.offset_left = 24
	_content.offset_right = -24
	_content.offset_top = top
	_content.offset_bottom = -18
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	return _content


## Currency chip: icon + amount label. Returns {box, label}.
func make_currency(kind: String, amount: int) -> Dictionary:
	var row = MetaUI.hbox(6)
	row.add_child(MetaIcon.new(kind, 22))
	var l = MetaUI.label(str(amount), 20, MetaUI.GOLD_HI if kind == "gold" else MetaUI.ESSENCE)
	row.add_child(l)
	return {"box": row, "label": l}
