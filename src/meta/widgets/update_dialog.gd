class_name UpdateDialog
extends Control
## Modal 更新 dialog: version, changelog, 立即更新 / 稍后 / 跳过此版本 (force: only 立即更新).
## Usage: UpdateDialog.show_for(host, updater, manifest). Android opens the apk URL in the browser; desktop
## downloads the zip with a progress bar, then restarts through a helper (Windows / Linux, if the install dir
## is writable) or reveals the folder (macOS / read-only installs). Any download error opens the raw URL.

signal closed

enum S { PROMPT, DOWNLOADING, DONE, FAILED }

var state: int = S.PROMPT
var info: Dictionary = {}
var updater: Updater = null
var btn_update: MetaButton
var btn_later: MetaButton
var btn_skip: MetaButton
var bar: ProgressBar
var status: Label
var _panel: PanelContainer
var _row: HBoxContainer
var _url := ""
var _zip := ""
var opened_urls: Array = []     # tests read this instead of launching a browser
var suppress_os := false        # tests: never open URLs / folders / helpers


static func show_for(host: Node, upd: Updater, manifest: Dictionary) -> UpdateDialog:
	var d = UpdateDialog.new()
	d.updater = upd
	d.info = manifest
	host.add_child(d)
	d.build()
	return d


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 110


func is_force() -> bool:
	return bool(info.get("force", false))


func build() -> void:
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = MetaUI.panel(Color(0.07, 0.05, 0.11, 0.99), MetaUI.GOLD, 2, 6, 22)
	_panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(_panel)
	var v = MetaUI.vbox(12)
	_panel.add_child(v)
	v.add_child(MetaUI.label("发现新版本 · 更新", 26, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var ver = "v%s  →  v%s  (build %d)" % [info.get("current_version", Updater.local_version()["version"]), info.get("version", "?"), int(info.get("build", 0))]
	v.add_child(MetaUI.label(ver, 18, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER))
	var notes = str(info.get("notes", "")).strip_edges()
	if notes == "":
		notes = "常规更新。"
	var sc = ScrollContainer.new()
	sc.custom_minimum_size = Vector2(520, 150)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var nl = MetaUI.label(notes, 16, MetaUI.DIM)
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nl.custom_minimum_size = Vector2(500, 0)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(nl)
	if is_force():
		v.add_child(MetaUI.label("此版本为必须更新。", 14, MetaUI.RED, HORIZONTAL_ALIGNMENT_CENTER))
	bar = MetaUI.bar(MetaUI.GOLD, 16)
	bar.custom_minimum_size = Vector2(520, 16)
	bar.visible = false
	v.add_child(bar)
	status = MetaUI.label("", 15, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(500, 0)
	status.visible = false
	v.add_child(status)
	_row = MetaUI.hbox(12)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_row)
	btn_update = MetaButton.new("立即更新", MetaButton.Kind.PRIMARY, Vector2(160, 48))
	btn_update.pressed.connect(update_now)
	_row.add_child(btn_update)
	if not is_force():
		btn_later = MetaButton.new("稍后", MetaButton.Kind.NORMAL, Vector2(120, 48))
		btn_later.pressed.connect(later)
		_row.add_child(btn_later)
		btn_skip = MetaButton.new("跳过此版本", MetaButton.Kind.NORMAL, Vector2(160, 48))
		btn_skip.pressed.connect(skip_version)
		_row.add_child(btn_skip)
	_panel.pivot_offset = Vector2(280, 150)
	_panel.scale = Vector2(0.94, 0.94)
	modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func later() -> void:
	if is_force():
		return
	if state == S.DOWNLOADING:
		updater.cancel_download()
	closed.emit()
	queue_free()


func skip_version() -> void:
	if is_force():
		return
	Settings.set_value("skipped_build", int(info.get("build", 0)))
	Settings.save()
	closed.emit()
	queue_free()


func _open_url(url: String) -> void:
	opened_urls.append(url)
	if not suppress_os:
		OS.shell_open(url)


func update_now() -> void:
	_url = Updater.file_url(info)
	if _url == "":
		_set_status("此平台暂无下载文件。", true)
		return
	if Updater.platform_key() == "android":
		_open_url(_url)   # system browser / download manager downloads and installs the apk
		_set_status("已在浏览器中打开下载链接，下载完成后点击安装。")
		_finish_buttons()
		return
	state = S.DOWNLOADING
	btn_update.disabled = true
	if btn_skip:
		btn_skip.visible = false
	if btn_later:
		btn_later.text = "取消"
	bar.visible = true
	bar.value = 0
	_set_status("正在下载……")
	updater.progress.connect(_on_progress)
	updater.download_done.connect(_on_done, CONNECT_ONE_SHOT)
	updater.download_failed.connect(_on_failed, CONNECT_ONE_SHOT)
	updater.start_download(_url)


func _set_status(t: String, warn: bool = false) -> void:
	status.visible = true
	status.text = t
	status.add_theme_color_override("font_color", MetaUI.RED if warn else MetaUI.GOLD_HI)


func _finish_buttons() -> void:
	btn_update.visible = false
	if btn_later:
		btn_later.text = "关闭"
		btn_later.visible = true
	if btn_skip:
		btn_skip.visible = false
	if is_force() and btn_later == null:
		btn_update.visible = true
		btn_update.disabled = false


func _on_progress(done: int, total: int) -> void:
	if total > 0:
		bar.value = 100.0 * float(done) / float(total)
		_set_status("正在下载…… %.1f / %.1f MB" % [done / 1048576.0, total / 1048576.0])
	else:
		_set_status("正在下载…… %.1f MB" % (done / 1048576.0))


func _on_done(path: String) -> void:
	state = S.DONE
	_zip = path
	bar.value = bar.max_value
	if updater.progress.is_connected(_on_progress):
		updater.progress.disconnect(_on_progress)
	if not suppress_os and Updater.replaceable_exe() != "":
		var err = Updater.launch_self_update(path)
		if err == "":
			_set_status("下载完成，游戏将关闭并自动更新、重启……")
			await get_tree().create_timer(1.0).timeout
			get_tree().quit()
			return
	var folder = ProjectSettings.globalize_path(path.get_base_dir())
	if not suppress_os:
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))
	_set_status("下载完成：\n%s\n请退出游戏，解压该压缩包并替换旧版本后重新打开。" % folder)
	_finish_buttons()


func _on_failed(reason: String) -> void:
	state = S.FAILED
	if updater.progress.is_connected(_on_progress):
		updater.progress.disconnect(_on_progress)
	bar.visible = false
	_open_url(_url)   # fallback: let the browser download it
	_set_status("下载失败（%s），已在浏览器中打开下载链接。" % reason, true)
	_finish_buttons()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not is_force() or state == S.DONE:
			later()
