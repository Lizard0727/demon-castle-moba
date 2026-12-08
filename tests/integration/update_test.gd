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

	# ---- stub server
	srv_dir = ProjectSettings.globalize_path("user://update_test_srv")
	DirAccess.make_dir_recursive_absolute(srv_dir)
	_w("newer.json", _manifest(local_build + 1))
	_w("same.json", _manifest(local_build))
	_w("older.json", _manifest(local_build - 1))
	_w("force.json", _manifest(local_build + 1, true))
	_w("garbage.json", "not json at all")
	_w("android.json", _manifest(local_build + 1))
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

	# ---- dialog
	var layer = CanvasLayer.new()
	root.add_child(layer)
	var host = Control.new()
	MetaUI.fill(host)
	layer.add_child(host)
	var info = await _check(u, "newer.json")
	var d = UpdateDialog.show_for(host, u, info)
	d.suppress_os = true
	await process_frame
	ok("dialog has 3 buttons", d.btn_update != null and d.btn_later != null and d.btn_skip != null)
	ok("dialog button labels", d.btn_update.text == "立即更新" and d.btn_later.text == "稍后" and d.btn_skip.text == "跳过此版本")
	ok("buttons are touch-sized (>=48)", d.btn_update.custom_minimum_size.y >= 48 and d.btn_skip.custom_minimum_size.y >= 48)
	await _shot("dialog")
	d.btn_skip.pressed.emit()
	await process_frame
	ok("skip remembers the build", int(Settings.get_value("skipped_build")) == local_build + 1)
	ok("skip closes dialog", not is_instance_valid(d) or d.is_queued_for_deletion())
	Settings.set_value("skipped_build", 0)
	d = UpdateDialog.show_for(host, u, info)
	d.suppress_os = true
	d.btn_later.pressed.emit()
	await process_frame
	ok("later closes without remembering", not is_instance_valid(d) and int(Settings.get_value("skipped_build")) == 0)

	var finfo = await _check(u, "force.json")
	var df = UpdateDialog.show_for(host, u, finfo)
	df.suppress_os = true
	await process_frame
	ok("force: no skip / later button", df.btn_skip == null and df.btn_later == null and df.btn_update != null)
	df.later()
	df.skip_version()
	ok("force: cannot be dismissed", not df.is_queued_for_deletion())
	await _shot("dialog_force")

	# ---- download (linux) with progress, unzip
	var seen := [0, false]
	var pcb = func(done, total):
		seen[0] += 1
		if total > 0 and done > 0:
			seen[1] = true
	u.progress.connect(pcb)
	df.update_now()
	ok("download starts", df.state == UpdateDialog.S.DOWNLOADING and df.bar.visible)
	await u.download_done
	await process_frame
	u.progress.disconnect(pcb)
	var zpath = Updater.download_dir().path_join("test.zip")
	ok("zip downloaded and valid", FileAccess.file_exists(zpath) and Updater.zip_ok(zpath))
	ok("progress reported", bool(seen[1]) or seen[0] > 0, "events=%d" % seen[0])
	ok("dialog reaches DONE with folder text", df.state == UpdateDialog.S.DONE and df.status.text.contains("下载完成") and df.bar.value == df.bar.max_value)
	await _shot("dialog_done")
	df.queue_free()
	var out_dir = ProjectSettings.globalize_path("user://update_test_out")
	var files = Updater.extract_zip(zpath, out_dir)
	ok("unzip extracts files", "MoWangCheng.x86_64" in files and "sub/README.txt" in files, str(files))
	ok("unzip skips zip-slip entry", not ("../evil.txt" in files) and not FileAccess.file_exists(out_dir.get_base_dir().path_join("evil.txt")))
	ok("unzip content", FileAccess.get_file_as_string(out_dir.path_join("MoWangCheng.x86_64")).contains("echo new"))

	# ---- download error -> raw URL fallback
	var binfo = info.duplicate(true)
	binfo["files"] = {"linux": "http://127.0.0.1:%d/nope.zip" % port}
	var db = UpdateDialog.show_for(host, u, binfo)
	db.suppress_os = true
	db.update_now()
	await u.download_failed
	await process_frame
	ok("download error -> state FAILED", db.state == UpdateDialog.S.FAILED)
	ok("download error -> opens raw URL", db.opened_urls == ["http://127.0.0.1:%d/nope.zip" % port], str(db.opened_urls))
	db.queue_free()
	# corrupt zip (a .json served as the zip)
	binfo["files"] = {"linux": "http://127.0.0.1:%d/garbage.json" % port}
	var dc = UpdateDialog.show_for(host, u, binfo)
	dc.suppress_os = true
	dc.update_now()
	await u.download_failed
	ok("corrupt download rejected", dc.state == UpdateDialog.S.FAILED and not FileAccess.file_exists(Updater.download_dir().path_join("garbage.json")))
	dc.queue_free()
	# ---- android: URL only
	Updater.platform_override = "android"
	var da = UpdateDialog.show_for(host, u, info)
	da.suppress_os = true
	da.update_now()
	ok("android opens apk url, no download", da.opened_urls == ["http://127.0.0.1:%d/app.apk" % port] and not u.downloading, str(da.opened_urls))
	da.queue_free()
	Updater.platform_override = "linux"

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

	# ---- MetaFlow integration: dialog opens on the main menu
	var flow = MetaFlow.new()
	root.add_child(flow)
	await process_frame
	await process_frame
	ok("main menu shows version label", flow._screen.find_child("VersionLabel", true, false) != null)
	flow._on_update_found(info)
	await process_frame
	ok("MetaFlow shows update dialog", flow._update_dialog != null and is_instance_valid(flow._update_dialog))
	flow._update_dialog.suppress_os = true
	await _shot("menu_with_dialog")
	flow._update_dialog.btn_later.pressed.emit()

	# ---- cleanup
	Settings.set_value("skipped_build", saved_skip)
	if pid > 0:
		OS.kill(pid)
	OS.execute("rm", ["-rf", srv_dir, out_dir, hd, ProjectSettings.globalize_path(Updater.download_dir())])
	print("update_test: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	var suffix = "_touch" if TouchMode.enabled() else ""
	root.get_viewport().get_texture().get_image().save_png(shots.path_join("update_%s%s.png" % [name, suffix]))
