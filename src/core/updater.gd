class_name Updater
extends Node
## In-game update check + download. Config: assets/data/update_config.json, local version: assets/data/version.json.
## Remote manifest (downloads branch, written by tools/make_version_json.py):
##   {"version": "0.7.0", "build": 2, "notes": "中文更新说明", "force": false,
##    "files": {"windows": "MoWangCheng-windows.zip", "macos": "...", "linux": "...", "android": "...apk"},
##    "mails": [ {id, title, body, sender, expires, min_build, max_build, rewards: [...]} ]}   (optional, docs/mailbox.md)
## A file value is either a full URL or a name relative to config.download_base.
## Every failure of the *check* is silent (offline = nothing happens). Downloads report `download_failed`.
## Docs: docs/updates.md.

signal update_found(info: Dictionary)
signal check_finished(found: bool)
signal mails_received(mails: Array)   ## manifest carried a "mails" array (docs/mailbox.md); MetaFlow merges it via Mailbox.merge_remote
signal progress(done: int, total: int)
signal download_done(path: String)
signal download_failed(reason: String)

const CONFIG_PATH := "res://assets/data/update_config.json"
const VERSION_PATH := "res://assets/data/version.json"

## Tests: force a platform key ("windows" / "macos" / "linux" / "android") and a config override.
static var platform_override := ""
static var config_override: Dictionary = {}
static var _last_check_msec := -1000000000

var checking := false
var downloading := false
var _http: HTTPRequest = null
var _dl: HTTPRequest = null
var _dl_path := ""
var _dl_url := ""


# ----------------------------------------------------------------------------- pure helpers (unit tested)

static func _read_json(path: String) -> Dictionary:
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


static func config() -> Dictionary:
	var c = _read_json(CONFIG_PATH)
	for k in config_override.keys():
		c[k] = config_override[k]
	return c


## {"version": "0.6.0", "build": 1} of this install.
static func local_version() -> Dictionary:
	var v = _read_json(VERSION_PATH)
	return {"version": str(v.get("version", "0.0.0")), "build": int(v.get("build", 0))}


static func version_text() -> String:
	var v = local_version()
	return "v%s (build %d)" % [v["version"], v["build"]]


## Parses manifest JSON text; returns {} when it is not a usable manifest (no numeric build).
static func parse_manifest(text: String) -> Dictionary:
	var d = JSON.parse_string(text)
	if not (d is Dictionary) or not d.has("build"):
		return {}
	if not (d["build"] is float or d["build"] is int):
		return {}
	var files = d.get("files", {})
	return {
		"version": str(d.get("version", "")),
		"build": int(d["build"]),
		"notes": str(d.get("notes", "")),
		"force": bool(d.get("force", false)),
		"files": files if files is Dictionary else {},
	}


## The raw "mails" array of manifest JSON text ([] when absent / not an array). Works even when the manifest has no build.
static func parse_mails(text: String) -> Array:
	if not text.strip_edges().begins_with("{"):
		return []
	var d = JSON.parse_string(text)
	if d is Dictionary and d.get("mails") is Array:
		return d["mails"]
	return []


static func is_newer(manifest: Dictionary, local_build: int) -> bool:
	return not manifest.is_empty() and int(manifest["build"]) > local_build


## Should the dialog open? Newer build, and not skipped (a forced update ignores the skip).
static func should_prompt(manifest: Dictionary, local_build: int, skipped_build: int) -> bool:
	if not is_newer(manifest, local_build):
		return false
	if bool(manifest.get("force", false)):
		return true
	return int(manifest["build"]) > skipped_build


static func platform_key() -> String:
	if platform_override != "":
		return platform_override
	match OS.get_name():
		"Windows":
			return "windows"
		"macOS":
			return "macos"
		"Android":
			return "android"
	return "linux"


## Download URL of this platform's file ("" when the manifest has none).
static func file_url(manifest: Dictionary, key: String = "") -> String:
	if key == "":
		key = platform_key()
	var name = str(manifest.get("files", {}).get(key, ""))
	if name == "":
		return ""
	if name.begins_with("http://") or name.begins_with("https://"):
		return name
	return str(config().get("download_base", "")) + name


static func rate_limited(interval_sec: float) -> bool:
	return Time.get_ticks_msec() - _last_check_msec < int(interval_sec * 1000.0)


# ----------------------------------------------------------------------------- check

## True when the game should check on its own (a real game run, not a headless test / --script run).
func auto_enabled() -> bool:
	if "--no-update-check" in OS.get_cmdline_args() or "--no-update-check" in OS.get_cmdline_user_args():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return get_tree() != null and get_tree().current_scene != null


## Fetches the manifest. `force_now` ignores the 30 min limit. Emits update_found, then check_finished.
func check(force_now: bool = false) -> void:
	if checking:
		return
	var cfg = config()
	if not force_now and rate_limited(float(cfg.get("check_interval_sec", 1800))):
		return
	var url = str(cfg.get("manifest_url", ""))
	if url == "":
		return
	_last_check_msec = Time.get_ticks_msec()
	checking = true
	_http = HTTPRequest.new()
	_http.timeout = float(cfg.get("manifest_timeout_sec", 6.0))
	add_child(_http)
	_http.request_completed.connect(_on_manifest)
	if _http.request(url) != OK:
		_finish_check(false)


func _on_manifest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish_check(false)
		return
	var text = body.get_string_from_utf8()
	var mails = parse_mails(text)
	if not mails.is_empty():
		mails_received.emit(mails)
	var m = parse_manifest(text)
	var local = local_version()
	if not should_prompt(m, int(local["build"]), int(Settings.get_value("skipped_build"))):
		_finish_check(false)
		return
	m["current_version"] = local["version"]
	update_found.emit(m)
	_finish_check(true)


func _finish_check(found: bool) -> void:
	checking = false
	if _http != null:
		_http.queue_free()
		_http = null
	check_finished.emit(found)


# ----------------------------------------------------------------------------- download (desktop)

static func download_dir() -> String:
	return str(config().get("download_dir", "user://updates"))


## Starts downloading `url` to download_dir()/<file name>. Signals: progress, download_done(path), download_failed(reason).
func start_download(url: String) -> void:
	if downloading:
		return
	var cfg = config()
	DirAccess.make_dir_recursive_absolute(download_dir())
	_dl_url = url
	var fname = url.get_file().get_slice("?", 0)
	if fname == "":
		fname = "update.zip"
	_dl_path = download_dir().path_join(fname)
	_dl = HTTPRequest.new()
	_dl.download_file = _dl_path + ".part"
	_dl.timeout = float(cfg.get("download_timeout_sec", 30.0))
	_dl.use_threads = true
	add_child(_dl)
	_dl.request_completed.connect(_on_download)
	downloading = true
	if _dl.request(url) != OK:
		_fail_download("request")
		return
	set_process(true)


func cancel_download() -> void:
	if _dl != null:
		_dl.cancel_request()
		DirAccess.remove_absolute(_dl_path + ".part")
		_dl.queue_free()
		_dl = null
	downloading = false
	set_process(false)


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	if downloading and _dl != null:
		progress.emit(_dl.get_downloaded_bytes(), _dl.get_body_size())


func _fail_download(reason: String) -> void:
	downloading = false
	set_process(false)
	if _dl != null:
		DirAccess.remove_absolute(_dl_path + ".part")
		_dl.queue_free()
		_dl = null
	download_failed.emit(reason)


func _on_download(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail_download("http %d/%d" % [result, code])
		return
	var size = _dl.get_downloaded_bytes()
	progress.emit(size, size)
	DirAccess.rename_absolute(_dl_path + ".part", _dl_path)
	downloading = false
	set_process(false)
	_dl.queue_free()
	_dl = null
	if not zip_ok(_dl_path):
		DirAccess.remove_absolute(_dl_path)
		download_failed.emit("bad zip")
		return
	download_done.emit(_dl_path)


# ----------------------------------------------------------------------------- unzip + self-replace helper

static func zip_ok(path: String) -> bool:
	var z = ZIPReader.new()
	if z.open(path) != OK:
		return false
	var n = z.get_files().size()
	z.close()
	return n > 0


## Extracts every file of the zip into `dest_dir` (created). Returns the relative file names extracted ([] on failure).
static func extract_zip(zip_path: String, dest_dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var z = ZIPReader.new()
	if z.open(zip_path) != OK:
		return out
	DirAccess.make_dir_recursive_absolute(dest_dir)
	for f in z.get_files():
		if f.ends_with("/"):
			continue
		if f.contains("..") or f.begins_with("/"):   # zip-slip guard
			continue
		DirAccess.make_dir_recursive_absolute(dest_dir.path_join(f).get_base_dir())
		var w = FileAccess.open(dest_dir.path_join(f), FileAccess.WRITE)
		if w == null:
			z.close()
			return PackedStringArray()
		w.store_buffer(z.read_file(f))
		w.close()
		out.append(f)
	z.close()
	return out


## Where the running game lives, when it can be replaced in place: exported build whose folder is writable
## and (Windows / Linux) a single-file binary. "" otherwise (editor run, macOS .app, read-only install dir).
static func replaceable_exe() -> String:
	if not OS.has_feature("template") and not OS.has_feature("standalone"):
		return ""
	if OS.has_feature("editor"):
		return ""
	var key = platform_key()
	if key != "windows" and key != "linux":
		return ""
	var exe = OS.get_executable_path()
	var probe = exe.get_base_dir().path_join(".update_probe")
	var f = FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return ""
	f.close()
	DirAccess.remove_absolute(probe)
	return exe


static func _sq(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"


## POSIX shell helper: waits for process `pid` to exit, installs `stage/<name>` over `target`, relaunches it.
static func linux_helper_script(pid: int, stage_dir: String, name: String, target: String, relaunch: bool = true) -> String:
	var s = "#!/bin/sh\n"
	s += "PID=%d\nSTAGE=%s\nNAME=%s\nTARGET=%s\n" % [pid, _sq(stage_dir), _sq(name), _sq(target)]
	s += "alive() { [ \"$PID\" -gt 0 ] && kill -0 \"$PID\" 2>/dev/null && ! grep -q '^State:.*Z' \"/proc/$PID/status\" 2>/dev/null; }\n"
	s += "n=0\nwhile alive && [ $n -lt 240 ]; do sleep 0.5; n=$((n+1)); done\n"
	s += "cp -f \"$STAGE/$NAME\" \"$TARGET.new\" && chmod +x \"$TARGET.new\" && mv -f \"$TARGET.new\" \"$TARGET\" || exit 1\n"
	s += "rm -rf \"$STAGE\"\n"
	if relaunch:
		s += "nohup \"$TARGET\" >/dev/null 2>&1 &\n"
	s += "rm -f \"$0\"\n"
	return s


## Windows batch helper (retries the move until the running exe has exited and released its file lock).
static func windows_helper_script(stage_dir: String, name: String, target: String) -> String:
	var st = stage_dir.replace("/", "\\")
	var tg = target.replace("/", "\\")
	var s = "@echo off\r\nchcp 65001 >nul\r\nset n=0\r\n:retry\r\n"
	s += "move /Y \"%s\\%s\" \"%s\" >nul 2>&1\r\n" % [st, name, tg]
	s += "if not errorlevel 1 goto done\r\nset /a n+=1\r\nif %n% GEQ 120 goto fail\r\n"
	s += "ping -n 2 127.0.0.1 >nul\r\ngoto retry\r\n:done\r\nrmdir /S /Q \"" + st + "\" >nul 2>&1\r\n"
	s += "start \"\" \"" + tg + "\"\r\n:fail\r\n(goto) 2>nul & del \"%~f0\"\r\n"
	return s


## Stages the extracted binary and launches the helper; the caller then quits the game.
## Returns "" on success or an error text (caller falls back to showing the folder).
static func launch_self_update(zip_path: String) -> String:
	var exe = replaceable_exe()
	if exe == "":
		return "not replaceable"
	var key = platform_key()
	var name = exe.get_file()
	var stage = ProjectSettings.globalize_path(download_dir()).path_join("stage")
	var files = extract_zip(zip_path, stage)
	var want = "MoWangCheng.exe" if key == "windows" else "MoWangCheng.x86_64"
	if not (want in files):
		return "binary missing in zip"
	var staged_name = want
	if key == "windows":
		var p = ProjectSettings.globalize_path(download_dir()).path_join("apply_update.cmd")
		var f = FileAccess.open(p, FileAccess.WRITE)
		if f == null:
			return "cannot write helper"
		f.store_string(windows_helper_script(stage, staged_name, exe))
		f.close()
		OS.create_process("cmd.exe", ["/c", p.replace("/", "\\")])
	else:
		var p2 = ProjectSettings.globalize_path(download_dir()).path_join("apply_update.sh")
		var f2 = FileAccess.open(p2, FileAccess.WRITE)
		if f2 == null:
			return "cannot write helper"
		f2.store_string(linux_helper_script(OS.get_process_id(), stage, staged_name, exe))
		f2.close()
		OS.create_process("/bin/sh", [p2])
	return ""
