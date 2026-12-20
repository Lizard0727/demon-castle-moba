class_name SettingsPanel
extends Control
## Reusable settings overlay (main menu and in-match pause menu). Tabs: 声音 / 画面 / 按键 / 游戏.
## Usage: var p = SettingsPanel.new(); parent.add_child(p); p.closed.connect(...); p.open()
## Changes apply immediately and are written with Settings.save() when the panel closes.
## process_mode is ALWAYS so it works while the tree is paused.

signal closed
signal open_update   ## 关于 > 检查更新: the host opens the 更新 screen

const TABS := ["声音", "画面", "按键", "游戏", "关于"]
const CREDIT_SFX := "部分打击音效改编自 \"Oculus Audio Pack 01\"（Oculus VR, LLC），按 CC BY 4.0 授权使用：https://creativecommons.org/licenses/by/4.0/ 。改动：截取击中部分、淡出、转为单声道。"
const AUDIO_KEYS := [["master", "主音量"], ["music", "音乐"], ["sfx", "音效"], ["voice", "语音播报"]]

var _tab: int = 0
var _tab_buttons: Array = []
var _content: VBoxContainer
var _panel: PanelContainer
var _rebinding: String = ""
var _key_buttons: Dictionary = {}
var _message: Label
var _built: bool = false


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 90


func _build() -> void:
	_built = true
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = MetaUI.panel(Color(0.06, 0.045, 0.1, 0.99), MetaUI.GOLD, 2, 8, 18)
	_panel.custom_minimum_size = Vector2(900, 590)
	center.add_child(_panel)
	var v = MetaUI.vbox(10)
	_panel.add_child(v)
	var head = MetaUI.hbox(10)
	v.add_child(head)
	head.add_child(MetaUI.label("设置", 30, MetaUI.GOLD_HI))
	head.add_child(MetaUI.spacer())
	for i in range(TABS.size()):
		var b = MetaButton.new(TABS[i], MetaButton.Kind.TAB, Vector2(96, 38))
		b.pressed.connect(_select_tab.bind(i))
		head.add_child(b)
		_tab_buttons.append(b)
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	_message = MetaUI.label("", 15, MetaUI.GOLD_HI)
	_message.custom_minimum_size = Vector2(0, 20)
	v.add_child(_message)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_content = MetaUI.vbox(10)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_content)
	var foot = MetaUI.hbox(10)
	v.add_child(foot)
	var reset = MetaButton.new("恢复默认", MetaButton.Kind.NORMAL, Vector2(130, 42))
	reset.pressed.connect(_reset_tab)
	foot.add_child(reset)
	foot.add_child(MetaUI.spacer())
	var close_btn = MetaButton.new("保存并关闭", MetaButton.Kind.PRIMARY, Vector2(170, 44))
	close_btn.pressed.connect(close)
	foot.add_child(close_btn)


## Shows the panel (building it on first use).
func open(tab: int = 0) -> void:
	if not _built:
		_build()
	visible = true
	_rebinding = ""
	_select_tab(tab)
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.94, 0.94)
	modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Saves and hides the panel.
func close() -> void:
	if not visible:
		return
	_rebinding = ""
	Settings.save()
	Settings.apply_all()
	visible = false
	closed.emit()


func _select_tab(i: int) -> void:
	_tab = i
	_rebinding = ""
	_message.text = ""
	for k in range(_tab_buttons.size()):
		(_tab_buttons[k] as Button).button_pressed = (k == i)
	for c in _content.get_children():
		c.queue_free()
	_key_buttons.clear()
	match i:
		0: _build_audio()
		1: _build_video()
		2: _build_keys()
		3: _build_game()
		4: _build_about()


# ----------------------------------------------------------------------------- tabs

func _row_label(text: String, width: int = 170) -> Label:
	var l = MetaUI.label(text, 18, MetaUI.CREAM)
	l.custom_minimum_size = Vector2(width, 0)
	return l


func _slider_row(text: String, key: String, on_change: Callable = Callable()) -> Control:
	var row = MetaUI.hbox(14)
	row.add_child(_row_label(text))
	var s = HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.01
	s.value = float(Settings.get_value(key))
	s.custom_minimum_size = Vector2(420, 26)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.add_child(s)
	var val = MetaUI.label("%d%%" % int(round(s.value * 100.0)), 18, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_RIGHT)
	val.custom_minimum_size = Vector2(60, 0)
	row.add_child(val)
	s.value_changed.connect(func(v: float):
		Settings.set_value(key, v)
		val.text = "%d%%" % int(round(v * 100.0))
		if on_change.is_valid():
			on_change.call())
	s.drag_ended.connect(func(_changed: bool): MetaUI.sfx("click"))
	return row


func _toggle_row(text: String, key: String, on_change: Callable = Callable()) -> Control:
	var row = MetaUI.hbox(14)
	row.add_child(_row_label(text))
	var b = MetaButton.new("", MetaButton.Kind.TAB, Vector2(96, 38))
	b.button_pressed = bool(Settings.get_value(key))
	b.text = "开" if b.button_pressed else "关"
	b.toggled.connect(func(on: bool):
		b.text = "开" if on else "关"
		Settings.set_value(key, on)
		if on_change.is_valid():
			on_change.call())
	row.add_child(b)
	return row


## Row of exclusive choice buttons for an int setting: options = [[label, value], ...].
func _choice_row(text: String, key: String, options: Array, on_change: Callable = Callable()) -> Control:
	var row = MetaUI.hbox(10)
	row.add_child(_row_label(text))
	var btns = []
	for o in options:
		var txt = o[1] is String
		var b = MetaButton.new(str(o[0]), MetaButton.Kind.TAB, Vector2(200 if txt else 96, 38))
		b.button_pressed = (str(Settings.get_value(key)) == str(o[1])) if txt else is_equal_approx(float(Settings.get_value(key)), float(o[1]))
		btns.append(b)
		row.add_child(b)
	for i in range(options.size()):
		btns[i].pressed.connect(func():
			Settings.set_value(key, options[i][1])
			for k in range(btns.size()):
				(btns[k] as Button).button_pressed = (k == i)
			if on_change.is_valid():
				on_change.call())
	return row


## Slider for a float setting between lo and hi.
func _range_row(text: String, key: String, lo: float, hi: float) -> Control:
	var row = MetaUI.hbox(14)
	row.add_child(_row_label(text))
	var sl = HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = 0.05
	sl.value = float(Settings.get_value(key))
	sl.custom_minimum_size = Vector2(420, 26)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	var val = MetaUI.label("%d%%" % int(round(sl.value * 100.0)), 18, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_RIGHT)
	val.custom_minimum_size = Vector2(60, 0)
	row.add_child(val)
	sl.value_changed.connect(func(v: float):
		Settings.set_value(key, v)
		val.text = "%d%%" % int(round(v * 100.0)))
	return row


func _touch_changed() -> void:
	var loop = Engine.get_main_loop()
	if loop is SceneTree:
		TouchMode.apply_window((loop as SceneTree).root)


func _corner_row() -> Control:
	var row = MetaUI.hbox(10)
	row.add_child(_row_label("小地图位置"))
	var names = ["左上", "右上", "左下", "右下"]
	var btns = []
	for i in range(4):
		var b = MetaButton.new(names[i], MetaButton.Kind.TAB, Vector2(78, 38))
		b.button_pressed = int(Settings.get_value("minimap_corner")) == i
		b.pressed.connect(func():
			Settings.set_value("minimap_corner", i)
			for k in range(4):
				(btns[k] as Button).button_pressed = (k == i))
		btns.append(b)
		row.add_child(b)
	return row


func _build_audio() -> void:
	for a in AUDIO_KEYS:
		_content.add_child(_slider_row(a[1], "volume_" + a[0], func(): Settings.apply_audio()))
	var hint = MetaUI.label("调整后立即生效。音乐与音效分别由 Music / SFX 总线控制。", 14, MetaUI.DIM)
	_content.add_child(hint)


func _build_video() -> void:
	var qrow = MetaUI.hbox(14)
	qrow.add_child(_row_label("特效品质"))
	var q = int(Settings.get_value("vfx_quality"))
	var btns = []
	for i in range(3):
		var b = MetaButton.new(["低", "中", "高"][i], MetaButton.Kind.TAB, Vector2(96, 38))
		b.button_pressed = (i == q)
		btns.append(b)
		qrow.add_child(b)
	for i in range(3):
		btns[i].pressed.connect(func():
			Settings.set_value("vfx_quality", i)
			for k in range(3):
				(btns[k] as Button).button_pressed = (k == i))
	_content.add_child(qrow)
	_content.add_child(_slider_row("屏幕震动", "screen_shake"))
	_content.add_child(_toggle_row("显示伤害数字", "show_damage_numbers"))
	_content.add_child(_toggle_row("显示 FPS", "show_fps"))
	_content.add_child(_toggle_row("击杀播报", "kill_banner"))
	_content.add_child(_choice_row("击杀播报大小", "kill_banner_size", [["小", 0.8], ["中", 1.0], ["大", 1.25]]))
	_content.add_child(_choice_row("击杀播报位置", "kill_banner_pos", [["更上", 0.07], ["上", 0.09]]))
	_content.add_child(_toggle_row("全屏", "fullscreen", func(): Settings.apply_display()))
	_content.add_child(_choice_row("帧率上限", "max_fps", [["自动", 0], ["30", 30], ["60", 60], ["120", 120]], func(): Settings.apply_fps()))


func _build_about() -> void:
	_content.add_child(MetaUI.label("魔王城 · Demon Castle", 26, MetaUI.GOLD_HI))
	_content.add_child(MetaUI.label("当前版本：" + Updater.version_text(), 20, MetaUI.CREAM))
	var latest = Updater.latest
	var lt = "尚未检查" if latest.is_empty() else ("发现新版本 v%s（build %d）" % [latest.get("version", "?"), int(latest.get("build", 0))] if Updater.has_update() else "已是最新版本")
	if not latest.is_empty() and Updater.newer_elsewhere(latest, int(Updater.local_version()["build"])):
		lt = "此平台暂未提供新版"
	var l = MetaUI.label("更新状态：%s    上次检查：%s" % [lt, Updater.time_text(Updater.last_check_unix)], 16, MetaUI.GOLD_HI if Updater.has_update() else MetaUI.DIM)
	l.name = "AboutStatus"
	_content.add_child(l)
	var b = MetaButton.new("打开更新界面 / 检查更新", MetaButton.Kind.PRIMARY, Vector2(300, 48))
	b.name = "OpenUpdate"
	b.pressed.connect(func(): open_update.emit())
	b.visible = not get_signal_connection_list("open_update").is_empty()   # the in-match pause menu has no 更新 screen
	_content.add_child(b)
	_content.add_child(_toggle_row("启动时自动检查更新", "auto_update_check"))
	_content.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_content.add_child(MetaUI.label("音效素材", 17, MetaUI.GOLD_HI))
	var cr = MetaUI.label(CREDIT_SFX, 14, MetaUI.DIM)   # CC BY 4.0 requires this credit (assets/audio/CREDITS.md)
	cr.name = "AboutCredits"
	cr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(cr)


func _build_game() -> void:
	_content.add_child(_toggle_row("语音播报（解说）", "announcer"))
	_content.add_child(_toggle_row("自动加点（关闭后由你自己选择技能）", "auto_learn"))
	_content.add_child(_choice_row("操作方式", "control_scheme", [["左键移动 / 右键攻击", "lol"], ["经典（右键移动与攻击）", "classic"]]))
	_content.add_child(_choice_row("显示普攻范围", "show_attack_range", [["瞄准目标时 / 按住 V", "target"], ["常显", "always"]]))
	_content.add_child(_toggle_row("智能施法（开：按键立即释放；关：按键先瞄准，左键确认，右键 / Esc 取消）", "smart_cast"))
	_content.add_child(_toggle_row("长按瞄准（按住技能键显示范围，松开释放；Esc / X / S / 右键取消；轻按保持原样）", "hold_aim"))
	_content.add_child(_toggle_row("快速购买提示（钱够时在物品栏上方弹出下一件装备，点击或按卡片左上角显示的数字键购买；钱不够不显示）", "quick_buy"))
	_content.add_child(_corner_row())
	_content.add_child(_toggle_row("命中停顿（自己命中时，只让自己和目标的画面顿一下，游戏不会变慢）", "hit_stop"))
	_content.add_child(_toggle_row("镜头贴边滚动（鼠标移到窗口边缘时移动镜头；空格回到英雄，锁定视角时不滚动）", "cam_edge_pan"))
	_content.add_child(_range_row("视角灵敏度（拖动 / 中键 / 贴边移动镜头）", "cam_sensitivity", 0.5, 3.0))
	_content.add_child(_range_row("界面大小（战局 HUD）", "hud_scale", 0.8, 1.2))
	_content.add_child(_range_row("范围指示透明度（技能 / 普攻范围）", "guide_opacity", 0.5, 1.5))
	_content.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_content.add_child(MetaUI.label("触控（手机 / 平板）", 17, MetaUI.GOLD_HI))
	_content.add_child(_choice_row("触控按键", "touch_controls", [["自动", 0], ["开启", 1], ["关闭", 2]], func(): _touch_changed()))
	_content.add_child(_choice_row("按键大小", "touch_scale", [["小", 0.85], ["中", 1.0], ["大", 1.15]]))
	_content.add_child(_range_row("按键透明度", "touch_opacity", 0.25, 1.0))
	_content.add_child(_toggle_row("左手布局（按键在左，摇杆在右）", "touch_left_hand"))
	_content.add_child(MetaUI.label("自动：在手机 / 平板上显示虚拟摇杆和技能键。改动在下一局开始时生效。", 14, MetaUI.DIM))
	_content.add_child(MetaUI.label("关闭后仍保留音效，仅关闭战局语音提示。", 14, MetaUI.DIM))


func _build_keys() -> void:
	var intro = MetaUI.label("点击按键后按下新的键位即可修改，Esc 取消。已被占用的按键会与对方交换。", 14, MetaUI.DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(800, 0)
	_content.add_child(intro)
	for action in Settings.ACTIONS.keys():
		var row = MetaUI.hbox(12)
		row.add_child(_row_label(str(Settings.ACTIONS[action][0]), 230))
		var b = MetaButton.new(Settings.key_name(action), MetaButton.Kind.NORMAL, Vector2(180, 38))
		b.pressed.connect(_start_rebind.bind(action))
		row.add_child(b)
		_key_buttons[action] = b
		var r = MetaButton.new("重置", MetaButton.Kind.NORMAL, Vector2(80, 38))
		r.pressed.connect(_reset_action.bind(action))
		row.add_child(r)
		var def = MetaUI.label("默认：%s" % OS.get_keycode_string(int(Settings.ACTIONS[action][1])), 13, MetaUI.DIM)
		row.add_child(def)
		_content.add_child(row)
	_content.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_content.add_child(MetaUI.label("固定的鼠标操作（不可修改）", 17, MetaUI.GOLD_HI))
	for m in [["鼠标左键 / 右键 点击地面", "移动（按住持续向鼠标移动）"], ["鼠标左键 / 右键 点击敌人", "攻击目标"], ["Shift + 右键 点击地面", "攻击移动（走 A）"], ["技能键 (Q W E R)", "向鼠标指向位置释放"]]:
		var row = MetaUI.hbox(12)
		row.add_child(_row_label(m[0], 340))
		var p = MetaUI.panel(Color(0.08, 0.06, 0.11), MetaUI.GOLD_DIM, 1, 3, 6)
		p.add_child(MetaUI.label(m[1], 16, MetaUI.DIM))
		row.add_child(p)
		_content.add_child(row)


# ----------------------------------------------------------------------------- rebinding

func _start_rebind(action: String) -> void:
	if _rebinding != "" and _key_buttons.has(_rebinding):
		(_key_buttons[_rebinding] as Button).text = Settings.key_name(_rebinding)
	_rebinding = action
	_message.text = "为「%s」按下新的按键…（Esc 取消）" % str(Settings.ACTIONS[action][0])
	_message.add_theme_color_override("font_color", MetaUI.GOLD_HI)
	var b: Button = _key_buttons[action]
	b.text = "请按下按键…"
	b.add_theme_color_override("font_color", MetaUI.GOLD_HI)


func _end_rebind() -> void:
	if _rebinding != "" and _key_buttons.has(_rebinding):
		var b: Button = _key_buttons[_rebinding]
		b.text = Settings.key_name(_rebinding)
		b.remove_theme_color_override("font_color")
	_rebinding = ""


func _reset_action(action: String) -> void:
	var def = int(Settings.ACTIONS[action][1])
	_apply_rebind(action, def)


func _apply_rebind(action: String, keycode: int) -> void:
	var before = {}
	for a in Settings.ACTIONS.keys():
		before[a] = Settings.key_for(a)
	Settings.rebind(action, keycode)
	var swapped = ""
	for a in Settings.ACTIONS.keys():
		if a != action and Settings.key_for(a) != int(before[a]):
			swapped = a
	for a in _key_buttons.keys():
		(_key_buttons[a] as Button).text = Settings.key_name(a)
	if swapped != "":
		_message.text = "「%s」已绑定到 %s，与「%s」交换了按键" % [Settings.ACTIONS[action][0], Settings.key_name(action), Settings.ACTIONS[swapped][0]]
		_message.add_theme_color_override("font_color", MetaUI.ESSENCE)
	else:
		_message.text = "「%s」已绑定到 %s" % [Settings.ACTIONS[action][0], Settings.key_name(action)]
		_message.add_theme_color_override("font_color", MetaUI.GREEN)
	MetaUI.sfx("click")


func _reset_tab() -> void:
	match _tab:
		0:
			for k in ["volume_master", "volume_music", "volume_sfx", "volume_voice"]:
				Settings.set_value(k, Settings.DEFAULTS[k])
			Settings.apply_audio()
		1:
			for k in ["vfx_quality", "screen_shake", "show_damage_numbers", "show_fps", "kill_banner", "kill_banner_size", "kill_banner_pos", "fullscreen", "max_fps"]:
				Settings.set_value(k, Settings.DEFAULTS[k])
			Settings.apply_display()
		2:
			Settings.reset_keys()
		4:
			Settings.set_value("auto_update_check", true)
		3:
			for k in ["announcer", "auto_learn", "show_recommend", "quick_buy", "minimap_corner", "touch_controls", "touch_scale", "touch_opacity", "touch_left_hand", "smart_cast", "hold_aim", "hit_stop", "cam_edge_pan", "control_scheme", "show_attack_range", "cam_sensitivity", "hud_scale"]:
				Settings.set_value(k, Settings.DEFAULTS[k])
	_select_tab(_tab)
	_message.text = "已恢复默认"
	_message.add_theme_color_override("font_color", MetaUI.GREEN)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _rebinding != "":
			get_viewport().set_input_as_handled()
			if event.keycode == KEY_ESCAPE:
				_end_rebind()
				_message.text = "已取消"
				_message.add_theme_color_override("font_color", MetaUI.DIM)
				return
			var kc = int(event.keycode) if int(event.keycode) != 0 else int(event.physical_keycode)
			if kc in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK] and _rebinding != "cam_drag":
				return
			var action = _rebinding
			_end_rebind()
			_apply_rebind(action, kc)
			return
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_BACK:
			get_viewport().set_input_as_handled()
			close()
