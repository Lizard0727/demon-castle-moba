class_name MetaUpdateScreen
extends MetaScreen
## 更新 screen (docs/updates.md): current / latest version, release notes (scrollable), 检查更新, 立即更新 (download with progress,
## speed, size, cancel / retry, size + sha256 check, self-replace restart), 稍后 / 跳过此版本, history of older versions' notes.
## Opened from the main-menu 更新 button, Settings > 关于, and automatically when the launch check finds a newer build
## (MetaFlow._on_update_found). A forced update has no 稍后 / 跳过 / back. Esc / back: cancels a running download and leaves.
## Android opens the apk link (system installer), after a mobile-data warning (setting update_mobile_warn).

enum S { IDLE, CHECKING, UP_TO_DATE, AVAILABLE, SKIPPED, DOWNLOADING, DONE, FAILED, CHECK_FAILED, NO_PLATFORM }

var state: int = S.IDLE
var info: Dictionary = {}
var updater: Updater = null
var btn_check: MetaButton
var btn_update: MetaButton
var btn_later: MetaButton
var btn_skip: MetaButton
var btn_cancel: MetaButton
var btn_copy: MetaButton
var bar: ProgressBar
var status: Label
var speed_label: Label
var last_label: Label
var latest_label: Label
var notes_label: Label
var history_box: VBoxContainer
var opened_urls: Array = []     # tests read this instead of launching a browser
var suppress_os := false        # tests: never open URLs / folders / helpers
var _cur_label: Label
var _link_label: Label
var _link_row: Control
var _url := ""
var _warned := false
var _retry := false
var _spin := 0.0
var _t0 := 0
var _b0 := 0
var _speed := 0.0
var _notes_title: Label
var _hist_title: Label


## Tests / launch popup: builds the screen into `host` with an already fetched manifest.
static func show_for(host: Node, upd: Updater, manifest: Dictionary) -> MetaUpdateScreen:
	var s = MetaUpdateScreen.new()
	s.updater = upd
	s.info = manifest
	host.add_child(s)
	return s


func is_force() -> bool:
	return bool(info.get("force", false)) and Updater.is_newer(info, int(Updater.local_version()["build"])) and Updater.has_platform_file(info)


func _build() -> void:
	add_background(Color(0.3, 0.12, 0.4), Color(0.08, 0.25, 0.32), 0.35)
	add_content(true, "更新")
	if info.is_empty():
		info = Updater.latest
	state = _state_for(info) if not info.is_empty() else (S.CHECK_FAILED if Updater.last_error != "" else S.IDLE)
	var row = MetaUI.hbox(14)
	_content.add_child(row)
	var left = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	left.custom_minimum_size = Vector2(430, 0)
	row.add_child(left)
	var lsc = ScrollContainer.new()
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(lsc)
	var lv = MetaUI.vbox(10)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(lv)
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 6)
	lv.add_child(grid)
	_cur_label = _grid_row(grid, "当前版本")
	latest_label = _grid_row(grid, "最新版本")
	last_label = _grid_row(grid, "上次检查")
	lv.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	status = MetaUI.label("", 18, MetaUI.GOLD_HI)
	status.name = "Status"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(390, 0)
	lv.add_child(status)
	bar = MetaUI.bar(MetaUI.GOLD, 16)
	bar.custom_minimum_size = Vector2(390, 16)
	bar.visible = false
	lv.add_child(bar)
	speed_label = MetaUI.label("", 14, MetaUI.DIM)
	speed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speed_label.custom_minimum_size = Vector2(390, 0)
	lv.add_child(speed_label)
	btn_update = MetaButton.new("立即更新", MetaButton.Kind.PRIMARY, Vector2(390, 52))
	btn_update.name = "UpdateNow"
	btn_update.pressed.connect(update_now)
	lv.add_child(btn_update)
	btn_cancel = MetaButton.new("取消下载", MetaButton.Kind.NORMAL, Vector2(390, 48))
	btn_cancel.name = "CancelDownload"
	btn_cancel.pressed.connect(cancel_download)
	lv.add_child(btn_cancel)
	btn_check = MetaButton.new("检查更新", MetaButton.Kind.NORMAL, Vector2(390, 48))
	btn_check.name = "CheckUpdate"
	btn_check.pressed.connect(check_now)
	lv.add_child(btn_check)
	var r2 = MetaUI.hbox(10)
	lv.add_child(r2)
	btn_later = MetaButton.new("稍后", MetaButton.Kind.NORMAL, Vector2(190, 48))
	btn_later.name = "Later"
	btn_later.pressed.connect(later)
	r2.add_child(btn_later)
	btn_skip = MetaButton.new("跳过此版本", MetaButton.Kind.NORMAL, Vector2(190, 48))
	btn_skip.name = "SkipVersion"
	btn_skip.pressed.connect(skip_version)
	r2.add_child(btn_skip)
	_link_row = MetaUI.vbox(6)
	lv.add_child(_link_row)
	_link_label = MetaUI.label("", 12, MetaUI.DIM)
	_link_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_link_label.custom_minimum_size = Vector2(390, 0)
	_link_row.add_child(_link_label)
	btn_copy = MetaButton.new("复制下载链接", MetaButton.Kind.NORMAL, Vector2(390, 44))
	btn_copy.name = "CopyLink"
	btn_copy.pressed.connect(copy_link)
	_link_row.add_child(btn_copy)
	var right = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var rv = MetaUI.vbox(8)
	right.add_child(rv)
	_notes_title = MetaUI.label("更新说明", 22, MetaUI.GOLD_HI)
	rv.add_child(_notes_title)
	var sc = ScrollContainer.new()
	sc.name = "NotesScroll"
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(sc)
	var nv = MetaUI.vbox(10)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(nv)
	notes_label = MetaUI.label("", 17, MetaUI.CREAM)
	notes_label.name = "Notes"
	notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.add_child(notes_label)
	_hist_title = MetaUI.label("历史版本", 20, MetaUI.GOLD_HI)
	nv.add_child(_hist_title)
	history_box = MetaUI.vbox(8)
	history_box.name = "History"
	nv.add_child(history_box)
	rv.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var tg = MetaUI.hbox(10)
	rv.add_child(tg)
	tg.add_child(_toggle("启动时自动检查更新", "auto_update_check"))
	if Updater.platform_key() == "android" or TouchMode.is_mobile_os():
		tg.add_child(_toggle("下载前提醒流量", "update_mobile_warn"))
	_refresh()


func _grid_row(grid: GridContainer, title: String) -> Label:
	grid.add_child(MetaUI.label(title, 16, MetaUI.DIM))
	var v = MetaUI.label("", 17, MetaUI.CREAM)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(v)
	return v


func _toggle(text: String, key: String) -> MetaButton:
	var b = MetaButton.new("", MetaButton.Kind.TAB, Vector2(240, 44))
	b.name = "Toggle_" + key
	b.button_pressed = bool(Settings.get_value(key))
	b.text = "%s：%s" % [text, "开" if b.button_pressed else "关"]
	b.toggled.connect(func(on: bool):
		b.text = "%s：%s" % [text, "开" if on else "关"]
		Settings.set_value(key, on)
		Settings.save())
	return b


func _state_for(m: Dictionary) -> int:
	var lb = int(Updater.local_version()["build"])
	if not Updater.is_newer(m, lb):
		return S.UP_TO_DATE
	if not Updater.has_platform_file(m):   # the release did not include this platform
		return S.NO_PLATFORM
	return S.AVAILABLE if Updater.should_prompt(m, lb, int(Settings.get_value("skipped_build"))) else S.SKIPPED


# ----------------------------------------------------------------------------- view

func _refresh() -> void:
	if status == null:
		return
	var local = Updater.local_version()
	_cur_label.text = "v%s（build %d）" % [local["version"], local["build"]]
	if info.is_empty():
		latest_label.text = "—"
	else:
		latest_label.text = "v%s（build %d）" % [info.get("version", "?"), int(info.get("build", 0))]
	last_label.text = Updater.time_text(Updater.last_check_unix)
	var dl = state == S.DOWNLOADING
	var avail = state == S.AVAILABLE or state == S.SKIPPED or state == S.FAILED
	var force = is_force() and state != S.DONE
	bar.visible = dl or state == S.DONE
	speed_label.visible = dl
	btn_cancel.visible = dl
	btn_update.visible = avail
	btn_update.disabled = false
	btn_update.text = "重试下载" if state == S.FAILED else ("继续下载" if _retry else "立即更新")
	btn_check.visible = not dl
	btn_check.disabled = state == S.CHECKING
	btn_check.text = "检查中…" if state == S.CHECKING else ("重新检查" if state == S.CHECK_FAILED else "检查更新")
	btn_later.visible = not dl and not force and (avail or state == S.DONE)
	btn_later.text = "关闭" if state == S.DONE else "稍后"
	btn_skip.visible = not force and (state == S.AVAILABLE or state == S.SKIPPED)
	btn_skip.text = "取消跳过" if state == S.SKIPPED else "跳过此版本"
	if _header != null and _header.get_child_count() > 0:
		(_header.get_child(0) as Control).visible = not force
	var url = Updater.file_url(info) if not info.is_empty() else ""
	_link_row.visible = avail and url != ""
	_link_label.text = "下载地址：" + url
	match state:
		S.IDLE:
			_set_status("还没有检查过更新。", false)
		S.CHECKING:
			_set_status("正在检查更新…", false)
		S.UP_TO_DATE:
			_set_status("已是最新版本。", false, MetaUI.GREEN)
		S.NO_PLATFORM:
			_set_status("此平台暂未提供新版。", false, MetaUI.DIM)
		S.AVAILABLE:
			_set_status("发现新版本！" + ("此版本为必须更新。" if is_force() else ""), is_force())
		S.SKIPPED:
			_set_status("你已跳过此版本。仍可随时更新。", false)
		S.CHECK_FAILED:
			_set_status("检查失败：" + Updater.last_error, true)
		_:
			pass   # DOWNLOADING / DONE / FAILED set their own text
	_refresh_notes()


func _refresh_notes() -> void:
	if info.is_empty():
		_notes_title.text = "更新说明"
		notes_label.text = "点击「检查更新」获取最新版本与更新说明。"
	else:
		_notes_title.text = "更新说明 · v%s" % info.get("version", "?")
		var n = str(info.get("notes", "")).strip_edges()
		notes_label.text = n if n != "" else "常规更新。"
	for c in history_box.get_children():
		history_box.remove_child(c)
		c.queue_free()
	var hist = info.get("history", []) as Array
	_hist_title.visible = not hist.is_empty()
	for e in hist:
		history_box.add_child(MetaUI.label("v%s  ·  build %d" % [e["version"], int(e["build"])], 16, MetaUI.GOLD))
		var l = MetaUI.label(str(e["notes"]) if str(e["notes"]) != "" else "常规更新。", 15, MetaUI.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		history_box.add_child(l)


func _set_status(t: String, warn: bool = false, col: Color = MetaUI.GOLD_HI) -> void:
	status.text = t
	status.add_theme_color_override("font_color", MetaUI.RED if warn else col)


func _process(delta: float) -> void:
	if state == S.CHECKING and status != null:
		_spin += delta * 10.0
		status.text = "%s 正在检查更新…" % "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"[int(_spin) % 10]


# ----------------------------------------------------------------------------- actions

func check_now() -> void:
	if state == S.DOWNLOADING or updater == null:
		return
	state = S.CHECKING
	_refresh()
	updater.check_finished.connect(_on_check_done, CONNECT_ONE_SHOT)
	updater.check(true)


func _on_check_done(_found: bool) -> void:
	if not is_inside_tree():
		return
	if Updater.last_error != "":
		state = S.CHECK_FAILED
	else:
		info = Updater.latest
		state = _state_for(info) if not info.is_empty() else S.IDLE
	_retry = false
	_refresh()


func later() -> void:
	if is_force() and state != S.DONE:
		return
	back_requested.emit()


func on_escape() -> void:
	later()


func skip_version() -> void:
	if is_force():
		return
	if state == S.SKIPPED:
		Settings.set_value("skipped_build", 0)
		Settings.save()
		state = S.AVAILABLE
		_refresh()
		return
	Settings.set_value("skipped_build", int(info.get("build", 0)))
	Settings.save()
	back_requested.emit()


func copy_link() -> void:
	var u = Updater.file_url(info)
	if u == "":
		return
	if not suppress_os:
		DisplayServer.clipboard_set(u)
	MetaUI.toast(self, "下载链接已复制", MetaUI.GOLD_HI)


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
		if bool(Settings.get_value("update_mobile_warn")) and not _warned:
			_warned = true
			btn_update.text = "仍然下载"
			_set_status("安装包较大，使用移动数据下载可能消耗流量。建议连接 Wi-Fi；再次点击确认下载。", true)
			return
		_open_url(_url)   # system browser / download manager downloads and installs the apk
		state = S.DONE
		_refresh()
		_set_status("已在浏览器中打开下载链接，下载完成后点击安装。")
		return
	state = S.DOWNLOADING
	_speed = 0.0
	_t0 = Time.get_ticks_msec()
	_b0 = 0
	_refresh()
	bar.value = 0
	_set_status("正在下载…")
	updater.progress.connect(_on_progress)
	updater.download_done.connect(_on_done, CONNECT_ONE_SHOT)
	updater.download_failed.connect(_on_failed, CONNECT_ONE_SHOT)
	updater.start_download(_url, Updater.expected_size(info), Updater.expected_sha(info))


func cancel_download() -> void:
	if state != S.DOWNLOADING:
		return
	_disconnect_dl()
	updater.cancel_download()
	_retry = true
	state = S.AVAILABLE
	_refresh()
	_set_status("已取消下载。")


func _disconnect_dl() -> void:
	if updater.progress.is_connected(_on_progress):
		updater.progress.disconnect(_on_progress)
	if updater.download_done.is_connected(_on_done):
		updater.download_done.disconnect(_on_done)
	if updater.download_failed.is_connected(_on_failed):
		updater.download_failed.disconnect(_on_failed)


func _exit_tree() -> void:
	if state == S.DOWNLOADING and updater != null and is_instance_valid(updater):
		_disconnect_dl()
		updater.cancel_download()


static func speed_text(bps: float) -> String:
	return "%.1f MB/s" % (bps / 1048576.0) if bps >= 1048576.0 else "%.0f KB/s" % (bps / 1024.0)


func _on_progress(done: int, total: int) -> void:
	var now = Time.get_ticks_msec()
	if now - _t0 >= 500:
		var inst = float(done - _b0) / (float(now - _t0) / 1000.0)
		_speed = inst if _speed <= 0.0 else _speed * 0.6 + inst * 0.4
		_t0 = now
		_b0 = done
	var txt = "%.1f MB" % (done / 1048576.0)
	if total > 0:
		bar.value = bar.max_value * float(done) / float(total)
		txt = "%.1f / %.1f MB（%d%%）" % [done / 1048576.0, total / 1048576.0, int(100.0 * float(done) / float(total))]
	_set_status("正在下载…")
	var extra = ""
	if _speed > 0.0:
		extra = "  ·  " + speed_text(_speed)
		if total > done:
			extra += "  ·  剩余约 %d 秒" % ceili(float(total - done) / _speed)
	speed_label.text = txt + extra


func _on_done(path: String) -> void:
	state = S.DONE
	_disconnect_dl()
	_refresh()
	bar.value = bar.max_value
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


func _on_failed(reason: String) -> void:
	_disconnect_dl()
	state = S.FAILED
	_refresh()
	_open_url(_url)   # fallback: let the browser download it
	var why = {"size mismatch": "文件大小与清单不符", "hash mismatch": "文件校验失败", "bad zip": "压缩包损坏"}.get(reason, reason)
	_set_status("下载失败（%s），已在浏览器中打开下载链接。" % why, true)
