class_name MetaDialog
extends Control
## Modal confirm dialog. Usage: MetaDialog.ask(host, "标题", "内容", "确认", "取消").confirmed.connect(...)
## Esc cancels, Enter confirms. Frees itself after a choice.

signal confirmed
signal cancelled

var _panel: PanelContainer


## Creates the dialog under `host` and returns it. Pass cancel_text = "" for a single-button notice.
static func ask(host: Node, title: String, message: String, confirm_text: String = "确认", cancel_text: String = "取消", danger: bool = false) -> MetaDialog:
	var d = MetaDialog.new()
	host.add_child(d)
	d.build(title, message, confirm_text, cancel_text, danger)
	return d


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100


func build(title: String, message: String, confirm_text: String, cancel_text: String, danger: bool) -> void:
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = MetaUI.panel(Color(0.07, 0.05, 0.11, 0.99), MetaUI.GOLD, 2, 6, 22)
	_panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(_panel)
	var v = MetaUI.vbox(14)
	_panel.add_child(v)
	v.add_child(MetaUI.label(title, 26, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var m = MetaUI.label(message, 18, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m.custom_minimum_size = Vector2(400, 0)
	v.add_child(m)
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var ok = MetaButton.new(confirm_text, MetaButton.Kind.DANGER if danger else MetaButton.Kind.PRIMARY, Vector2(150, 44))
	ok.pressed.connect(_choose.bind(true))
	row.add_child(ok)
	if cancel_text != "":
		var no = MetaButton.new(cancel_text, MetaButton.Kind.NORMAL, Vector2(130, 44))
		no.pressed.connect(_choose.bind(false))
		row.add_child(no)
	_panel.pivot_offset = Vector2(220, 80)
	_panel.scale = Vector2(0.92, 0.92)
	modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _choose(yes: bool) -> void:
	if yes:
		confirmed.emit()
	else:
		cancelled.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_BACK:
			get_viewport().set_input_as_handled()
			_choose(false)
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_choose(true)
