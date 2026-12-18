class_name MetaTitleScreen
extends MetaScreen
## Title screen after the boot screen (灯塔守夜): lighthouse backdrop, the 魔王城 logo, the entry buttons
## (进入魔王城 / 加入房间 / 设置 / 退出) and the local account name with a 改名 button.
## Enter = 进入魔王城. 加入房间 asks for a room code and hands it to MetaFlow (same path as the 联机 screen).

signal enter_game
signal join_room(code: String)
signal open_settings
signal quit_game

var _scene: LighthouseScene
var _logo: TextureRect
var _sub: Label
var _line: ColorRect
var _buttons: Array = []
var _name_label: Label
var _hint: Label
var _modal: Control = null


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
	var specs = [["进入魔王城", true, func(): enter_game.emit()], ["加入房间", false, _ask_room_code],
			["设置", false, func(): open_settings.emit()], ["退出", false, func(): quit_game.emit()]]
	var y = 344.0
	for s in specs:
		var b = _make_button(str(s[0]), bool(s[1]))
		b.position = Vector2(230, y)
		b.pressed.connect(s[2])
		add_child(b)
		_buttons.append(b)
		y += 60.0 if bool(s[1]) else 52.0
	var acc = MetaUI.hbox(14)
	acc.alignment = BoxContainer.ALIGNMENT_CENTER
	acc.position = Vector2(200, 562)
	acc.size = Vector2(320, 30)
	add_child(acc)
	_name_label = MetaUI.label("", 16, Color(0.72, 0.64, 0.55))
	_name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	acc.add_child(_name_label)
	var rename = LinkButton.new()
	rename.text = "改名"
	rename.name = "TitleRename"
	rename.add_theme_color_override("font_color", MetaUI.GOLD)
	rename.add_theme_color_override("font_hover_color", MetaUI.GOLD_HI)
	rename.add_theme_font_size_override("font_size", 16)
	rename.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	rename.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rename.pressed.connect(_ask_name)
	acc.add_child(rename)
	_hint = MetaUI.label("按 Enter 进入魔王城", 14, Color(0.55, 0.5, 0.46))
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = 20
	_hint.offset_right = 400
	_hint.offset_top = -30
	_hint.offset_bottom = -10
	add_child(_hint)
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
	_refresh_name()
	_intro()


func _make_button(text: String, main: bool) -> MetaButton:
	var b = MetaButton.new(text, MetaButton.Kind.PRIMARY if main else MetaButton.Kind.NORMAL, Vector2(260, 48 if main else 44))
	b.size = b.custom_minimum_size
	b.name = "Title_" + text
	if not main:
		b.add_theme_stylebox_override("normal", MetaUI.box(Color(0.05, 0.04, 0.08, 0.82), Color(0.47, 0.37, 0.25), 1, 2, 8))
		b.add_theme_stylebox_override("hover", MetaUI.box(Color(0.16, 0.11, 0.21, 0.95), MetaUI.GOLD_HI, 1, 2, 8))
		b.add_theme_stylebox_override("pressed", MetaUI.box(Color(0.1, 0.07, 0.14, 0.95), MetaUI.GOLD, 1, 2, 8))
		b.add_theme_font_size_override("font_size", 18)
	# small diamond ornaments on both ends
	var orn = Control.new()
	orn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(orn)
	orn.draw.connect(func():
		var h = b.size.y * 0.5
		for x in [0.0, b.size.x]:
			orn.draw_colored_polygon(PackedVector2Array([Vector2(x - 6, h), Vector2(x, h - 6), Vector2(x + 6, h), Vector2(x, h + 6)]), MetaUI.GOLD_HI if main else MetaUI.GOLD))
	b.add_child(orn)
	return b


## Fade from black: logo first, then the line, then the buttons one after another.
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
	for i in range(_buttons.size()):
		var b: Control = _buttons[i]
		b.modulate.a = 0.0
		var x0 = b.position.x
		b.position.x -= 24
		tl.tween_property(b, "modulate:a", 1.0, 0.35).set_delay(1.4 + 0.09 * i)
		tl.tween_property(b, "position:x", x0, 0.45).set_delay(1.4 + 0.09 * i).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# the hint breathes slowly
	var th = create_tween().set_loops()
	th.tween_property(_hint, "modulate:a", 0.35, 1.6).set_trans(Tween.TRANS_SINE)
	th.tween_property(_hint, "modulate:a", 1.0, 1.6).set_trans(Tween.TRANS_SINE)


func _refresh_name() -> void:
	var n = profile.account_name() if profile != null else ProfileStore.shared().account_name()
	_name_label.text = "账号：%s" % n


func _unhandled_input(event: InputEvent) -> void:
	if _modal != null:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
		get_viewport().set_input_as_handled()
		enter_game.emit()


func on_escape() -> void:
	if _modal != null:
		_close_modal()
		return
	MetaDialog.ask(self, "退出游戏", "确定要退出魔王城吗？", "退出", "取消", true).confirmed.connect(func(): quit_game.emit())


# ----------------------------------------------------------------------------- input dialogs

func _ask_room_code() -> void:
	var n = int(NetConfig.room("code_length", 5))
	_input_dialog("加入房间", "输入朋友给你的 %d 位房间码" % n, "例如 K7Q2M", n, "加入", func(txt: String) -> String:
		var code = RoomLink.normalize_code(txt)
		if code.length() != n:
			return "房间码是 %d 位字母或数字" % n
		join_room.emit(code)
		return "")


func _ask_name() -> void:
	var cur = profile.account_name() if profile != null else ""
	_input_dialog("修改名字", "最多 12 个字，其他玩家会看到这个名字", cur, 12, "保存", func(txt: String) -> String:
		if txt.strip_edges() == "":
			return "名字不能是空的"
		var p = profile if profile != null else ProfileStore.shared()
		p.set_account_name(txt)
		_refresh_name()
		return ""
	, cur)


## Small modal with one text field. `on_ok(text)` returns "" to close or an error message to show.
func _input_dialog(title: String, message: String, placeholder: String, max_len: int, ok_text: String, on_ok: Callable, initial: String = "") -> void:
	_close_modal()
	var m = Control.new()
	m.name = "TitleDialog"
	MetaUI.fill(m)
	m.mouse_filter = Control.MOUSE_FILTER_STOP
	m.z_index = 100
	add_child(m)
	_modal = m
	var dimr = ColorRect.new()
	dimr.color = Color(0, 0, 0, 0.62)
	MetaUI.fill(dimr)
	m.add_child(dimr)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(center)
	var panel = MetaUI.panel(Color(0.07, 0.05, 0.11, 0.99), MetaUI.GOLD, 2, 6, 22)
	panel.custom_minimum_size = Vector2(420, 0)
	center.add_child(panel)
	var v = MetaUI.vbox(12)
	panel.add_child(v)
	v.add_child(MetaUI.label(title, 24, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	v.add_child(MetaUI.label(message, 16, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER))
	var e = LineEdit.new()
	e.name = "TitleDialogEdit"
	e.placeholder_text = placeholder
	e.text = initial
	e.max_length = max_len
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(0, 46)
	e.add_theme_font_size_override("font_size", 22)
	v.add_child(e)
	var err = MetaUI.label("", 14, MetaUI.RED, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(err)
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var ok = MetaButton.new(ok_text, MetaButton.Kind.PRIMARY, Vector2(140, 44))
	ok.name = "TitleDialogOk"
	row.add_child(ok)
	var no = MetaButton.new("取消", MetaButton.Kind.NORMAL, Vector2(120, 44))
	row.add_child(no)
	var submit = func(_t = ""):
		var msg: String = on_ok.call(e.text)
		if msg == "":
			_close_modal()
		else:
			err.text = msg
			MetaUI.shake(panel)
	ok.pressed.connect(submit)
	e.text_submitted.connect(submit)
	no.pressed.connect(_close_modal)
	e.grab_focus.call_deferred()
	MetaUI.fade_in(m, 0.15)


func _close_modal() -> void:
	if _modal != null and is_instance_valid(_modal):
		_modal.queue_free()
	_modal = null
