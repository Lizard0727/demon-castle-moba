class_name TrailerPlayer
extends Control
## Full-screen event trailer (docs/events.md, event `trailer` = {path, label, length}): plays an Ogg Theora video over
## the hub with a top bar (title, 关闭) and a bottom bar (暂停/继续, time). Click / Space pauses; Esc, 关闭 or the end
## of the video closes. The menu music (Music bus) is muted while it plays and restored on close.
## Usage: TrailerPlayer.open(host, path, title).closed.connect(...)

signal closed

var path: String = ""
var title: String = ""
var player: VideoStreamPlayer
var _pause_btn: MetaButton
var _time: Label
var _music_was_muted := false
var _music_bus := -1
var _done := false


static func open(host: Node, p_path: String, p_title: String = "") -> TrailerPlayer:
	var t = TrailerPlayer.new()
	t.path = p_path
	t.title = p_title
	host.add_child(t)
	t.build()
	return t


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 104
	name = "TrailerPlayer"


func build() -> void:
	var bg = ColorRect.new()
	bg.color = Color(0, 0, 0, 1)
	MetaUI.fill(bg)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	player = VideoStreamPlayer.new()
	player.name = "Video"
	player.expand = true
	MetaUI.fill(player)
	player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(player)
	var stream = load(path) if path != "" and ResourceLoader.exists(path) else null
	if stream is VideoStream:
		player.stream = stream
		player.finished.connect(close_player)
	_build_bars(stream is VideoStream)
	_music_bus = AudioServer.get_bus_index("Music")
	if _music_bus != -1:
		_music_was_muted = AudioServer.is_bus_mute(_music_bus)
		AudioServer.set_bus_mute(_music_bus, true)
	if player.stream != null:
		player.play()


func _build_bars(ok: bool) -> void:
	var top = MetaUI.hbox(12)
	top.anchor_right = 1.0
	top.offset_left = 20
	top.offset_right = -20
	top.offset_top = 12
	top.offset_bottom = 60
	add_child(top)
	var tl = MetaUI.label(title, 20, MetaUI.GOLD_HI)
	tl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tl.add_theme_constant_override("outline_size", 6)
	top.add_child(tl)
	top.add_child(MetaUI.spacer())
	var close = MetaButton.new("关闭", MetaButton.Kind.NORMAL, Vector2(110, 44))
	close.name = "TrailerClose"
	close.pressed.connect(close_player)
	top.add_child(close)
	if not ok:
		var msg = MetaUI.label("宣传片暂时无法播放", 22, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		msg.name = "TrailerMissing"
		MetaUI.fill(msg)
		msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(msg)
		return
	var bot = MetaUI.hbox(12)
	bot.anchor_top = 1.0
	bot.anchor_bottom = 1.0
	bot.anchor_right = 1.0
	bot.offset_left = 20
	bot.offset_right = -20
	bot.offset_top = -60
	bot.offset_bottom = -12
	add_child(bot)
	_pause_btn = MetaButton.new("暂停", MetaButton.Kind.NORMAL, Vector2(100, 44))
	_pause_btn.name = "TrailerPause"
	_pause_btn.pressed.connect(toggle_pause)
	bot.add_child(_pause_btn)
	_time = MetaUI.label("", 16, MetaUI.CREAM)
	_time.name = "TrailerTime"
	_time.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_time.add_theme_constant_override("outline_size", 4)
	bot.add_child(_time)


func toggle_pause() -> void:
	if player == null or player.stream == null:
		return
	player.paused = not player.paused
	_pause_btn.text = "继续" if player.paused else "暂停"


func _process(_d: float) -> void:
	if _time == null or player == null or player.stream == null:
		return
	var len = player.get_stream_length()
	_time.text = "%s / %s" % [_fmt(player.stream_position), _fmt(len) if len > 0.0 else "--:--"]


static func _fmt(sec: float) -> String:
	var s = maxi(0, int(sec))
	return "%d:%02d" % [s / 60, s % 60]


func close_player() -> void:
	if _done:
		return
	_done = true
	if player != null:
		player.stop()
	if _music_bus != -1:
		AudioServer.set_bus_mute(_music_bus, _music_was_muted)
	closed.emit()
	queue_free()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		toggle_pause()
		accept_event()


func _input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		get_viewport().set_input_as_handled()
		close_player()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		toggle_pause()
