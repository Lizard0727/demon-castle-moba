extends SceneTree
## In-game update prompt test (src/core/updater.gd, src/meta/widgets/update_dialog.gd) against a local stub HTTP
## server (python3 -m http.server started by the test) and a silent TCP server (timeout case).
##   godot --headless --path . --script res://tests/integration/update_test.gd
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/update_test.gd -- [--touch] --shots=production/qa/evidence/update
## Covers: newer -> found, same / older -> silent, offline / timeout / garbage / 404 -> silent, skipped version ->
## silent, force beats skip, dialog buttons (force: only 立即更新), skip is remembered, rate limit, download with
## progress + zip verification + unzip (zip-slip guarded), download error -> URL fallback, Android -> URL only,
## Linux self-replace helper script run for real with sh, MetaFlow shows the dialog.

var fails := 0
var port := 18765
var srv_dir := ""
var pid := -1
var shots := ""
var _started := false
var saved_skip := 0


func ok(name: String, cond: bool, info := "") -> void:
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + name + " " + info)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.get_slice("=", 1)


func _process(_d: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _manifest(build: int, force := false, version := "0.9.0", files := {}) -> String:
	if files.is_empty():
		files = {"windows": "http://127.0.0.1:%d/test.zip" % port, "macos": "http://127.0.0.1:%d/test.zip" % port,
			"linux": "http://127.0.0.1:%d/test.zip" % port, "android": "http://127.0.0.1:%d/app.apk" % port}
	return JSON.stringify({"version": version, "build": build, "notes": "新增：更新提示\n修复：若干问题", "force": force, "files": files})


func _w(name: String, text: String) -> void:
	var f = FileAccess.open(srv_dir.path_join(name), FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _check(u: Updater, name: String) -> Dictionary:
	Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/%s" % [port, name], "manifest_timeout_sec": 3.0}
	var got := {"info": {}}
	var cb = func(i): got["info"] = i
	u.update_found.connect(cb)
	u.check(true)
	await u.check_finished
	u.update_found.disconnect(cb)
	return got["info"]


func _wait_server() -> bool:
	for i in 50:
		var c = StreamPeerTCP.new()
		c.connect_to_host("127.0.0.1", port)
		for j in 20:
			c.poll()
			if c.get_status() != StreamPeerTCP.STATUS_CONNECTING:
				break
			OS.delay_msec(10)
		var up = c.get_status() == StreamPeerTCP.STATUS_CONNECTED
		c.disconnect_from_host()
		if up:
			return true
		OS.delay_msec(100)
	return false


func _run() -> void:
	var local_build = int(Updater.local_version()["build"])
	ok("local version.json readable", local_build >= 1, Updater.version_text())
	# ---- pure helpers
	var m = Updater.parse_manifest(_manifest(local_build + 1))
	ok("parse manifest", m["build"] == local_build + 1 and m["files"].has("linux"))
	ok("parse garbage -> {}", Updater.parse_manifest("<html>").is_empty() and Updater.parse_manifest("{\"build\":\"x\"}").is_empty())
	ok("newer / same / older", Updater.is_newer(m, local_build) and not Updater.is_newer(m, local_build + 1) and not Updater.is_newer(m, local_build + 5))
	ok("skip logic", not Updater.should_prompt(m, local_build, local_build + 1) and Updater.should_prompt(m, local_build, local_build))
	var mf = Updater.parse_manifest(_manifest(local_build + 1, true))
	ok("force ignores skip", Updater.should_prompt(mf, local_build, local_build + 1))
	ok("relative file url joins download_base", Updater.file_url({"files": {"linux": "a.zip"}}, "linux") == str(Updater.config()["download_base"]) + "a.zip")
	ok("config url is not the stub", str(Updater.config()["manifest_url"]).contains("raw.githubusercontent.com"))
	# a release that was only built for some platforms (P47): the others get no prompt
	var mw = Updater.parse_manifest(_manifest(local_build + 1, true, "0.9.0", {"windows": "w.zip", "linux": "l.zip"}))
	ok("platform without a package: no prompt (even forced)", Updater.should_prompt(mw, local_build, 0, "linux") and not Updater.should_prompt(mw, local_build, 0, "macos")
		and not Updater.should_prompt(mw, local_build, 0, "android") and Updater.newer_elsewhere(mw, local_build, "macos") and not Updater.newer_elsewhere(mw, local_build, "windows"))
	ok("full url (GitHub Release attachment) used as is", Updater.file_url({"files": {"windows": "https://github.com/o/r/releases/download/v1/MoWangCheng-windows.zip"}}, "windows")
		== "https://github.com/o/r/releases/download/v1/MoWangCheng-windows.zip")

	# ---- stub server
	srv_dir = ProjectSettings.globalize_path("user://update_test_srv")
	DirAccess.make_dir_recursive_absolute(srv_dir)
	_w("newer.json", _manifest(local_build + 1))
	_w("same.json", _manifest(local_build))
	_w("older.json", _manifest(local_build - 1))
	_w("force.json", _manifest(local_build + 1, true))
	_w("garbage.json", "not json at all")
	_w("android.json", _manifest(local_build + 1))
	_w("winlinux.json", _manifest(local_build + 1, false, "0.9.0", {"windows": "http://127.0.0.1:%d/test.zip" % port, "linux": "http://127.0.0.1:%d/test.zip" % port}))
	var zp = ZIPPacker.new()
	zp.open(srv_dir.path_join("test.zip"))
	zp.start_file("MoWangCheng.x86_64")
	zp.write_file("#!/bin/sh\necho new\n".to_utf8_buffer())
	zp.close_file()
	zp.start_file("../evil.txt")
	zp.write_file("x".to_utf8_buffer())
	zp.close_file()
	zp.start_file("sub/README.txt")
	zp.write_file(PackedByteArray([1, 2, 3]))
	zp.close_file()
	zp.close()
	var big = FileAccess.open(srv_dir.path_join("big.bin"), FileAccess.WRITE)
	big.store_buffer(PackedByteArray())
	big.close()
	pid = OS.create_process("python3", ["-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", srv_dir])
	ok("stub server up", _wait_server())

	var u = Updater.new()
	root.add_child(u)
	saved_skip = int(Settings.get_value("skipped_build"))
	Settings.set_value("skipped_build", 0)
	Updater.platform_override = "linux"

	var r = await _check(u, "newer.json")
	ok("newer -> update_found", r.get("build", 0) == local_build + 1 and r.get("current_version", "") == Updater.local_version()["version"])
	r = await _check(u, "same.json")
	ok("same build -> silent", r.is_empty())
	r = await _check(u, "older.json")
	ok("older build -> silent", r.is_empty())
	r = await _check(u, "garbage.json")
	ok("garbage manifest -> silent", r.is_empty())
	r = await _check(u, "missing.json")
	ok("404 -> silent", r.is_empty())
	# rate limit: a non-forced check right after must not start a request
	u.check(false)
	ok("rate limited (30 min)", not u.checking)
	# offline: nothing listens on this port
	Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/newer.json" % (port + 7), "manifest_timeout_sec": 3.0}
	var fired := [false]
	var cb2 = func(_i): fired[0] = true
	u.update_found.connect(cb2)
	u.check(true)
	await u.check_finished
	ok("offline (connection refused) -> silent", not fired[0])
	# timeout: a TCP server that accepts and never answers
	var silent = TCPServer.new()
	silent.listen(port + 9, "127.0.0.1")
	Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/newer.json" % (port + 9), "manifest_timeout_sec": 1.0}
	var t0 = Time.get_ticks_msec()
	u.check(true)
	await u.check_finished
	var dt = Time.get_ticks_msec() - t0
	ok("timeout -> silent and bounded", not fired[0] and dt < 4000, "%d ms" % dt)
	silent.stop()
	u.update_found.disconnect(cb2)
	# skipped version
	Settings.set_value("skipped_build", local_build + 1)
	r = await _check(u, "newer.json")
	ok("skipped version -> silent", r.is_empty())
	r = await _check(u, "force.json")
	ok("force overrides skipped version", r.get("force", false) == true)
	Settings.set_value("skipped_build", 0)
	# release built only for Windows + Linux: a macOS / Android install is not prompted, no red dot
	Updater.platform_override = "macos"
	r = await _check(u, "winlinux.json")
	ok("macOS, release without a macOS package -> silent, no red dot", r.is_empty() and not Updater.has_update() and int(Updater.latest.get("build", 0)) == local_build + 1)
	Updater.platform_override = "android"
	r = await _check(u, "winlinux.json")
	ok("Android, release without an apk -> silent", r.is_empty() and not Updater.has_update())
	Updater.platform_override = "linux"
	r = await _check(u, "winlinux.json")
	ok("Linux, same release -> update_found", r.get("build", 0) == local_build + 1 and Updater.has_update())

	# ---- 更新 screen
	var layer = CanvasLayer.new()
	root.add_child(layer)
	var host = Control.new()
	MetaUI.fill(host)
	layer.add_child(host)
	Updater.forget_checks()
	var scr0 = MetaUpdateScreen.show_for(host, u, {})
	scr0.suppress_os = true
	await process_frame
	ok("screen idle state", scr0.state == MetaUpdateScreen.S.IDLE and not scr0.btn_update.visible and scr0.btn_check.visible and scr0.status.text.contains("还没有检查"), "%s %s %s %s" % [scr0.state, scr0.btn_update.visible, scr0.btn_check.visible, scr0.status.text])
	ok("idle shows the current version", scr0._cur_label.text.contains("build %d" % local_build))
	await _shot("idle")
	# checking -> up to date
	var rs = [false]
	scr0.back_requested.connect(func(): rs[0] = true)
	_w("current.json", _manifest(local_build))
	Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/current.json" % port, "manifest_timeout_sec": 3.0}
	scr0.check_now()
	ok("checking state: button disabled", scr0.state == MetaUpdateScreen.S.CHECKING and scr0.btn_check.disabled)
	await u.check_finished
	await process_frame
	ok("up-to-date state", scr0.state == MetaUpdateScreen.S.UP_TO_DATE and scr0.status.text.contains("已是最新") and Updater.last_check_unix > 0 and Updater.last_error == "")
	ok("last-checked time shown", scr0.last_label.text != "从未")
	# failed check (offline = nothing listens on that port)
	Updater.config_override = {"manifest_url": "http://127.0.0.1:1/nope.json", "manifest_timeout_sec": 2.0}
	scr0.check_now()
	await u.check_finished
	await process_frame
	ok("check failed state shows the error", scr0.state == MetaUpdateScreen.S.CHECK_FAILED and scr0.status.text.contains("无法连接") and scr0.btn_check.text == "重新检查", scr0.status.text)
	scr0.on_escape()
	ok("ESC / later leaves the screen", rs[0])
	scr0.queue_free()
	# newer build on the server, but not for this platform: one line, nothing to download
	Updater.platform_override = "macos"
	var np_info = await _check(u, "winlinux.json")
	var np = MetaUpdateScreen.show_for(host, u, {})
	np.suppress_os = true
	await process_frame
	ok("no-platform state: one line, no download", np_info.is_empty() and np.state == MetaUpdateScreen.S.NO_PLATFORM and np.status.text == "此平台暂未提供新版。"
		and not np.btn_update.visible and not np.btn_skip.visible and not np._link_row.visible and np.btn_check.visible and np.latest_label.text.contains("0.9.0"), np.status.text)
	await _shot("no_platform")
	np.queue_free()
	Updater.platform_override = "linux"
	Updater.forget_checks()
	# update available (history, sizes)
	var hm = JSON.parse_string(_manifest(local_build + 1))
	hm["history"] = [{"version": "0.8.0", "build": local_build, "notes": "旧版说明一\n旧版说明二"}, {"version": "0.7.0", "build": local_build - 1, "notes": "更旧"}]
	_w("hist.json", JSON.stringify(hm))
	var info = await _check(u, "hist.json")
	ok("manifest history parsed", info["history"].size() == 2 and info["history"][0]["version"] == "0.8.0")
	ok("red dot logic: has_update", Updater.has_update() and Updater.latest["build"] == local_build + 1)
	var d = MetaUpdateScreen.show_for(host, u, info)
	d.suppress_os = true
	await process_frame
	ok("available state buttons", d.state == MetaUpdateScreen.S.AVAILABLE and d.btn_update.visible and d.btn_later.visible and d.btn_skip.visible and d.btn_check.visible)
	ok("button labels", d.btn_update.text == "立即更新" and d.btn_later.text == "稍后" and d.btn_skip.text == "跳过此版本")
	ok("buttons are touch-sized (>=44)", d.btn_update.custom_minimum_size.y >= 44 and d.btn_skip.custom_minimum_size.y >= 44 and d.btn_check.custom_minimum_size.y >= 44 and d.btn_later.custom_minimum_size.y >= 44)
	ok("notes rendered multi-line + scrollable", d.notes_label.text.contains("\n") and d.find_child("NotesScroll", true, false) is ScrollContainer)
	ok("history rendered", d.history_box.get_child_count() == 4 and d.history_box.get_child(1).text.contains("旧版说明二"))
	ok("latest version shown", d.latest_label.text.contains("0.9.0") and d.latest_label.text.contains("build %d" % (local_build + 1)))
	ok("link row shown for copy", d._link_row.visible and d._link_label.text.contains("test.zip"))
	await _shot("available")
	# skip -> remembered, screen closes, state SKIPPED on reopen, unskip
	var closed = [0]
	d.back_requested.connect(func(): closed[0] += 1)
	d.btn_skip.pressed.emit()
	ok("skip remembers the build and leaves", int(Settings.get_value("skipped_build")) == local_build + 1 and closed[0] == 1)
	ok("skipped: no red dot", not Updater.has_update())
	d.queue_free()
	var dsk = MetaUpdateScreen.show_for(host, u, info)
	dsk.suppress_os = true
	await process_frame
	ok("skipped state", dsk.state == MetaUpdateScreen.S.SKIPPED and dsk.btn_skip.text == "取消跳过" and dsk.btn_update.visible)
	dsk.btn_skip.pressed.emit()
	ok("unskip returns to available", dsk.state == MetaUpdateScreen.S.AVAILABLE and int(Settings.get_value("skipped_build")) == 0 and Updater.has_update())
	dsk.btn_later.pressed.emit()
	ok("later leaves without remembering", int(Settings.get_value("skipped_build")) == 0)
	dsk.queue_free()
	var finfo = await _check(u, "force.json")
	var df = MetaUpdateScreen.show_for(host, u, finfo)
	df.suppress_os = true
	await process_frame
	ok("force: no skip / later / back", not df.btn_skip.visible and not df.btn_later.visible and df.btn_update.visible and not (df._header.get_child(0) as Control).visible)
	var fc = [0]
	df.back_requested.connect(func(): fc[0] += 1)
	df.later()
	df.skip_version()
	df.on_escape()
	ok("force: cannot be dismissed", fc[0] == 0)
	await _shot("force")

	# ---- download (linux) with progress, unzip, size + hash check
	var seen := [0, false]
	var pcb = func(done, total):
		seen[0] += 1
		if total > 0 and done > 0:
			seen[1] = true
	u.progress.connect(pcb)
	df.update_now()
	ok("download starts", df.state == MetaUpdateScreen.S.DOWNLOADING and df.bar.visible and df.btn_cancel.visible and not df.btn_update.visible)
	await u.download_done
	await process_frame
	u.progress.disconnect(pcb)
	var zpath = Updater.download_dir().path_join("test.zip")
	ok("zip downloaded and valid", FileAccess.file_exists(zpath) and Updater.zip_ok(zpath))
	ok("progress reported", bool(seen[1]) or seen[0] > 0, "events=%d" % seen[0])
	ok("screen reaches DONE with folder text", df.state == MetaUpdateScreen.S.DONE and df.status.text.contains("下载完成") and df.bar.value == df.bar.max_value)
	await _shot("done")
	df.queue_free()
	ok("verify_file ok / size / hash", Updater.verify_file(zpath, FileAccess.get_file_as_bytes(zpath).size(), FileAccess.get_sha256(zpath)) == "" and Updater.verify_file(zpath, 5, "") == "size mismatch" and Updater.verify_file(zpath, 0, "00") == "hash mismatch")
	var out_dir = ProjectSettings.globalize_path("user://update_test_out")
	var files = Updater.extract_zip(zpath, out_dir)
	ok("unzip extracts files", "MoWangCheng.x86_64" in files and "sub/README.txt" in files, str(files))
	ok("unzip skips zip-slip entry", not ("../evil.txt" in files) and not FileAccess.file_exists(out_dir.get_base_dir().path_join("evil.txt")))
	ok("unzip content", FileAccess.get_file_as_string(out_dir.path_join("MoWangCheng.x86_64")).contains("echo new"))
	# manifest hash: matching passes, wrong one fails with the URL fallback
	var hinfo = info.duplicate(true)
	hinfo["sizes"] = {"linux": FileAccess.get_file_as_bytes(zpath).size()}
	hinfo["sha256"] = {"linux": "00" + FileAccess.get_sha256(zpath).substr(2)}
	hinfo["files"] = {"linux": "http://127.0.0.1:%d/test.zip" % port}
	var dh = MetaUpdateScreen.show_for(host, u, hinfo)
	dh.suppress_os = true
	dh.update_now()
	await u.download_failed
	await process_frame
	ok("wrong sha256 -> FAILED, file removed", dh.state == MetaUpdateScreen.S.FAILED and dh.status.text.contains("校验失败") and not FileAccess.file_exists(zpath), dh.status.text)
	ok("failed state offers retry", dh.btn_update.text == "重试下载" and dh.btn_update.visible)
	dh.queue_free()
	# cancel mid-download
	var dcn = MetaUpdateScreen.show_for(host, u, info)
	dcn.suppress_os = true
	dcn.update_now()
	dcn.btn_cancel.pressed.emit()
	await process_frame
	ok("cancel -> AVAILABLE, offers 继续下载, nothing left", dcn.state == MetaUpdateScreen.S.AVAILABLE and dcn.btn_update.text == "继续下载" and not u.downloading and not FileAccess.file_exists(zpath + ".part"))
	dcn.queue_free()

	# downloading look (state forced, no real transfer): progress bar, size, speed
	var dsh = MetaUpdateScreen.show_for(host, u, info)
	dsh.suppress_os = true
	await process_frame
	dsh.state = MetaUpdateScreen.S.DOWNLOADING
	dsh._refresh()
	dsh._on_progress(8000000, 40000000)
	await create_timer(0.6).timeout
	dsh._on_progress(20000000, 40000000)
	ok("downloading shows size, speed and ETA", dsh.speed_label.text.contains("19.1 / 38.1 MB") and dsh.speed_label.text.contains("/s") and dsh.speed_label.text.contains("剩余") and absf(dsh.bar.value / dsh.bar.max_value - 0.5) < 0.01, dsh.speed_label.text)
	await _shot("downloading")
	dsh.state = MetaUpdateScreen.S.AVAILABLE
	dsh.queue_free()

	# ---- download error -> raw URL fallback
	var binfo = info.duplicate(true)
	binfo["files"] = {"linux": "http://127.0.0.1:%d/nope.zip" % port}
	var db = MetaUpdateScreen.show_for(host, u, binfo)
	db.suppress_os = true
	db.update_now()
	await u.download_failed
	await process_frame
	ok("download error -> state FAILED", db.state == MetaUpdateScreen.S.FAILED)
	ok("download error -> opens raw URL", db.opened_urls == ["http://127.0.0.1:%d/nope.zip" % port], str(db.opened_urls))
	await _shot("failed")
	db.queue_free()
	# corrupt zip (a .json served as the zip)
	binfo["files"] = {"linux": "http://127.0.0.1:%d/garbage.json" % port}
	var dc = MetaUpdateScreen.show_for(host, u, binfo)
	dc.suppress_os = true
	dc.update_now()
	await u.download_failed
	ok("corrupt download rejected", dc.state == MetaUpdateScreen.S.FAILED and not FileAccess.file_exists(Updater.download_dir().path_join("garbage.json")))
	dc.queue_free()
	# ---- android: URL only, mobile data warning first
	Updater.platform_override = "android"
	var da = MetaUpdateScreen.show_for(host, u, info)
	da.suppress_os = true
	await process_frame
	da.update_now()
	ok("android warns about mobile data first", da.opened_urls.is_empty() and da.status.text.contains("流量") and da.btn_update.text == "仍然下载")
	da.update_now()
	ok("android opens apk url, no download", da.opened_urls == ["http://127.0.0.1:%d/app.apk" % port] and not u.downloading, str(da.opened_urls))
	da.queue_free()
	Settings.set_value("update_mobile_warn", false)
	var da2 = MetaUpdateScreen.show_for(host, u, info)
	da2.suppress_os = true
	da2.update_now()
	ok("android warning can be turned off", da2.opened_urls.size() == 1)
	da2.queue_free()
	Settings.set_value("update_mobile_warn", true)
	Updater.platform_override = "linux"
	ok("speed text", MetaUpdateScreen.speed_text(2097152.0) == "2.0 MB/s" and MetaUpdateScreen.speed_text(51200.0) == "50 KB/s")

	# ---- self-replace helper (Linux sh), run for real
	var hd = ProjectSettings.globalize_path("user://update_test_helper")
	OS.execute("rm", ["-rf", hd])
	DirAccess.make_dir_recursive_absolute(hd.path_join("stage"))
	var target = hd.path_join("game it's.bin")
	var fa = FileAccess.open(target, FileAccess.WRITE)
	fa.store_string("OLD")
	fa.close()
	var fb = FileAccess.open(hd.path_join("stage/MoWangCheng.x86_64"), FileAccess.WRITE)
	fb.store_string("#!/bin/sh\necho NEW\n")
	fb.close()
	var sleeper = OS.create_process("sleep", ["1"])   # becomes a zombie when it exits; the helper must treat that as gone
	var script = Updater.linux_helper_script(sleeper, hd.path_join("stage"), "MoWangCheng.x86_64", target, false)
	var sp = hd.path_join("apply.sh")
	var fs = FileAccess.open(sp, FileAccess.WRITE)
	fs.store_string(script)
	fs.close()
	var t1 = Time.get_ticks_msec()
	OS.execute("/bin/sh", [sp])
	var waited = Time.get_ticks_msec() - t1
	ok("helper waited for the old process to exit", waited >= 500, "%d ms" % waited)
	ok("helper replaced the binary (odd path)", FileAccess.get_file_as_string(target).contains("NEW"))
	ok("helper removed stage + itself", not DirAccess.dir_exists_absolute(hd.path_join("stage")) and not FileAccess.file_exists(sp))
	ok("windows helper script shape", Updater.windows_helper_script("C:/a/stage", "x.exe", "C:/g/x.exe").contains("move /Y \"C:\\a\\stage\\x.exe\" \"C:\\g\\x.exe\""))

	# ---- MetaFlow integration: launch prompt = the 更新 screen, menu button + red dot, settings 关于
	Settings.set_value("skipped_build", 0)
	Updater.forget_checks()
	var flow = MetaFlow.new()
	root.add_child(flow)
	await process_frame
	await process_frame
	ok("main menu shows version label", flow._screen.find_child("VersionLabel", true, false) != null)
	var ub = flow._screen.find_child("UpdateButton", true, false)
	var dot = flow._screen.find_child("UpdateDot", true, false)
	ok("menu has 更新 button, no red dot yet", ub != null and ub.text == "更新" and dot != null and not dot.visible, "%s %s %s" % [ub, dot, Updater.latest.size()])
	Updater.latest = info.duplicate(true)
	flow._screen.refresh_update_dot()
	ok("red dot when a newer build is known", dot.visible)
	ok("menu button is >= 40 high", ub.custom_minimum_size.y >= 40)
	await _shot("menu_dot")
	flow._on_update_found(info)
	await process_frame
	ok("launch prompt opens the 更新 screen", flow._screen is MetaUpdateScreen and flow.state == MetaFlow.State.UPDATE and flow._screen.state == MetaUpdateScreen.S.AVAILABLE)
	flow._screen.suppress_os = true
	flow._unhandled_input(_esc())
	await process_frame
	ok("Esc closes the screen back to the menu", flow.state == MetaFlow.State.MAIN_MENU and flow._screen is MetaMainMenu)
	ub = flow._screen.find_child("UpdateButton", true, false)
	ub.pressed.emit()
	await process_frame
	ok("menu 更新 button opens the screen with the last manifest", flow._screen is MetaUpdateScreen and flow._screen.state == MetaUpdateScreen.S.AVAILABLE)
	flow._screen.later()
	await process_frame
	flow._settings.open(4)
	await process_frame
	var oub = flow._settings.find_child("OpenUpdate", true, false)
	ok("settings 关于 shows version + open button", oub != null and oub.visible and flow._settings.find_child("AboutStatus", true, false).text.contains("发现新版本"))
	oub.pressed.emit()
	await process_frame
	ok("关于 > 更新 opens the screen and closes settings", flow._screen is MetaUpdateScreen and not flow._settings.visible)
	flow._screen.later()
	await process_frame
	Settings.set_value("auto_update_check", false)
	ok("auto check can be turned off", not flow._updater.auto_enabled())
	Settings.set_value("auto_update_check", true)
	flow.queue_free()

	ok("manifest events array parsed (docs/events.md)", Updater.parse_events('{"build":9,"events":[{"id":"a"}]}').size() == 1 and Updater.parse_events("<html>").is_empty())

	# ---- cleanup
	Settings.set_value("skipped_build", saved_skip)
	if pid > 0:
		OS.kill(pid)
	OS.execute("rm", ["-rf", srv_dir, out_dir, hd, ProjectSettings.globalize_path(Updater.download_dir())])
	print("update_test: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


func _esc() -> InputEventKey:
	var ev = InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	return ev


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	var suffix = "_touch" if TouchMode.enabled() else ""
	root.get_viewport().get_texture().get_image().save_png(shots.path_join("update_%s%s.png" % [name, suffix]))
