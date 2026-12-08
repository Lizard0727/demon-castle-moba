class_name MetaPauseMenu
extends CanvasLayer
## In-match pause menu. Esc toggles; pauses the SceneTree while open (this node runs with PROCESS_MODE_ALWAYS).
## Buttons: 继续 / 设置 / 投降 / 回到大厅. Signals: resumed, surrender_requested, quit_requested.
## Usage: var pm = MetaPauseMenu.new(); add_child(pm); pm.surrender_requested.connect(...); pm.quit_requested.connect(...)

signal resumed
signal surrender_requested
signal quit_requested

## When false the Esc key does not toggle the menu (call open()/close() yourself).
var handle_escape: bool = true
## Hides the surrender button (e.g. practice mode may still want it; default shown).
var allow_surrender: bool = true
## Online matches never pause the world: the menu just overlays the (still running) game.
var online: bool = false

var _root: Control
var _panel: PanelContainer
var _settings: SettingsPanel
var _open: bool = false
var _was_paused: bool = false
var _surrender_btn: MetaButton


func _init() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _ready() -> void:
	_root = Control.new()
	_root.theme = MetaUI.theme()
	MetaUI.fill(_root)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var dim = ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.02, 0.66)
	MetaUI.fill(dim)
	_root.add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	_panel = MetaUI.panel(Color(0.06, 0.045, 0.1, 0.98), MetaUI.GOLD, 2, 8, 24)
	center.add_child(_panel)
	var v = MetaUI.vbox(12)
	v.custom_minimum_size = Vector2(300, 0)
	_panel.add_child(v)
	v.add_child(MetaUI.label("暂停", 34, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var resume = MetaButton.new("继续", MetaButton.Kind.PRIMARY, Vector2(0, 52))
	resume.pressed.connect(close)
	v.add_child(resume)
	var st = MetaButton.new("设置", MetaButton.Kind.NORMAL, Vector2(0, 44))
	st.pressed.connect(func(): _settings.open())
	v.add_child(st)
	_surrender_btn = MetaButton.new("投降", MetaButton.Kind.DANGER, Vector2(0, 44))
	_surrender_btn.pressed.connect(_on_surrender)
	v.add_child(_surrender_btn)
	var quit = MetaButton.new("回到大厅", MetaButton.Kind.NORMAL, Vector2(0, 44))
	quit.pressed.connect(_on_quit)
	v.add_child(quit)
	_settings = SettingsPanel.new()
	_root.add_child(_settings)


## Opens the menu and pauses the game.
func open() -> void:
	if _open:
		return
	_open = true
	_was_paused = get_tree().paused
	if not online:
		get_tree().paused = true
	_surrender_btn.visible = allow_surrender
	visible = true
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.92, 0.92)
	_root.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Closes the menu and restores the previous pause state.
func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	if not online:
		get_tree().paused = _was_paused
	resumed.emit()


func is_open() -> bool:
	return _open


## Toggle (Esc).
func toggle() -> void:
	if _open:
		close()
	else:
		open()


func _on_surrender() -> void:
	var d = MetaDialog.ask(_root, "投降", "确定要投降吗？这局将判负。", "投降", "继续战斗", true)
	d.confirmed.connect(func():
		close()
		surrender_requested.emit())


func _on_quit() -> void:
	var d = MetaDialog.ask(_root, "回到大厅", "离开本局并回到大厅？本局不会结算。", "离开", "取消", true)
	d.confirmed.connect(func():
		close()
		quit_requested.emit())


## True while the settings sub-panel is shown on top of the menu.
func is_settings_open() -> bool:
	return _settings != null and _settings.visible


func _unhandled_input(event: InputEvent) -> void:
	if not TouchMode.is_cancel_key(event):
		return
	if is_settings_open():
		return
	# an open menu always closes with Esc / Android back; opening with the key only when handle_escape (the HUD
	# opens it itself otherwise, after closing any panel that is in the way)
	if _open or (handle_escape and event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		toggle()
