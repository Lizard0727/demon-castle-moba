extends SceneTree
## Room-code netplay test (STUN + PeerJS-style signaling + UDP hole punching -> ENet), all on localhost against the
## local stub in tools/dev_signaling.gd (the sandbox cannot reach the real public PeerJS server, so real-internet
## signaling and real NAT traversal are NOT covered here).
## Run: godot --headless --path . --script res://tests/integration/net_code_test.gd
## Orchestrator runs the stub and spawns a host and a client process (`-- --role=host|client --ws=N --stun=N --out=file`).
## Checks: STUN works, room code issued, a wrong code is rejected with a clear message, client joins by code, lobby
## roster sync (2 humans), ping measured, host sees the client, no script errors in either log.

var role := ""
var ws_port := 0
var stun_port := 0
var out_path := ""
var results: Array = []
var net: NetSession = null
var _t := 0.0
var _phase := "init"
var _finished := false
var _code := ""
var _phases: Array = []
var _fail_msg := ""
# orchestrator
var srv: DevSignaling = null
var _pids := []
var _started := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			role = a.get_slice("=", 1)
		elif a.begins_with("--ws="):
			ws_port = int(a.get_slice("=", 1))
		elif a.begins_with("--stun="):
			stun_port = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			out_path = a.get_slice("=", 1)
	if role != "":
		NetConfig.overrides = {"signaling_url": "ws://127.0.0.1:%d/peerjs" % ws_port, "stun_servers": ["127.0.0.1:%d" % stun_port], "prefer_public": true, "punch_secs": 8.0}
		net = NetSession.shared(self)
		net.room_phase.connect(func(t): _phases.append(t))
		net.room_failed.connect(func(m): _fail_msg = m)
		net.connect_failed.connect(func(m): _fail_msg = m)


func ok(name: String, cond: bool, info := "") -> void:
	results.append("%s %s %s" % ["PASS" if cond else "FAIL", name, info])
	print(("  ok   " if cond else "  FAIL ") + name + " " + info)


func finish() -> void:
	if _finished:
		return
	_finished = true
	var f = FileAccess.open(out_path, FileAccess.WRITE)
	for r in results:
		f.store_line(r)
	f.store_line("END")
	f.close()
	if net != null:
		net.leave()
	quit()


func _process(delta: float) -> bool:
	_t += delta
	if role == "host":
		_host()
	elif role == "client":
		_client()
	else:
		_orchestrate()
	return false


func _host() -> void:
	match _phase:
		"init":
			_phase = "wait_room"
			var err = net.host_room(0, "房主", "classic")
			ok("host_room starts", err == "", err)
			net.room_ready.connect(func(c): _code = c)
		"wait_room":
			if _code != "":
				ok("room code issued (5 chars)", _code.length() == 5, _code)
				ok("phases reported", _phases.size() >= 1, str(_phases))
				var f = FileAccess.open(out_path + ".code", FileAccess.WRITE)
				f.store_string(_code)
				f.close()
				_phase = "wait_client"
				_t = 0.0
			elif _fail_msg != "" or _t > 15.0:
				ok("room created", false, _fail_msg)
				finish()
		"wait_client":
			if net.human_count() >= 2:
				ok("host sees client in roster", true)
				_phase = "wait_done"
				_t = 0.0
			elif _t > 30.0:
				ok("client joined via room code", false)
				finish()
		"wait_done":
			if FileAccess.file_exists(out_path + ".clientdone") or _t > 15.0:
				ok("client verified ping and left", FileAccess.file_exists(out_path + ".clientdone"))
				finish()


func _client() -> void:
	match _phase:
		"init":
			if not FileAccess.file_exists(out_path + ".hostcode"):
				if _t > 20.0:
					ok("host code file", false)
					finish()
				return
			_code = FileAccess.get_file_as_string(out_path + ".hostcode").strip_edges()
			_phase = "bad_code"
			_t = 0.0
			ok("start join with wrong code", net.join_room("ZZZZZ", "客人") == "")
		"bad_code":
			if _fail_msg != "" or _t > 15.0:
				ok("wrong code rejected with clear message", _fail_msg.find("不存在") != -1, _fail_msg)
				_fail_msg = ""
				_phase = "join"
				_t = 0.0
				ok("start join with real code", net.join_room(_code.to_lower(), "客人") == "")
		"join":
			if net.my_slot > 0 and net.human_count() >= 2:
				ok("joined via room code, slot assigned", true, "slot %d" % net.my_slot)
				ok("connected phase reported", _phases.has("已连接"), str(_phases))
				_phase = "ping"
				_t = 0.0
			elif _fail_msg != "" or _t > 25.0:
				ok("joined via room code", false, _fail_msg)
				finish()
		"ping":
			if net.ping_ms >= 0:
				ok("ping measured over punched link", true, "%d ms" % net.ping_ms)
				var f = FileAccess.open(out_path + ".clientdone", FileAccess.WRITE)
				f.close()
				finish()
			elif _t > 8.0:
				ok("ping measured", false)
				finish()


func _orchestrate() -> void:
	if not _started:
		_started = true
		ws_port = 25000 + randi() % 3000
		stun_port = ws_port + 3000
		srv = DevSignaling.new()
		ok("stub started", srv.start(ws_port, stun_port))
		var base = ["--headless", "--path", ProjectSettings.globalize_path("res://")]
		var h = "/tmp/net_code_host.txt"
		var c = "/tmp/net_code_client.txt"
		for p in [h, c, h + ".code", h + ".clientdone", c + ".hostcode", c + ".clientdone"]:
			DirAccess.remove_absolute(p)
		var common = ["--script", "res://tests/integration/net_code_test.gd", "--", "--ws=%d" % ws_port, "--stun=%d" % stun_port]
		_pids.append(OS.create_process(OS.get_executable_path(), base + ["--log-file", "/tmp/net_code_host.log"] + common + ["--role=host", "--out=" + h]))
		_pids.append(OS.create_process(OS.get_executable_path(), base + ["--log-file", "/tmp/net_code_client.log"] + common + ["--role=client", "--out=" + c]))
		_t = 0.0
	srv.poll()
	# relay the host's code file to the client's name (client reads <out>.hostcode)
	if FileAccess.file_exists("/tmp/net_code_host.txt.code") and not FileAccess.file_exists("/tmp/net_code_client.txt.hostcode"):
		var code = FileAccess.get_file_as_string("/tmp/net_code_host.txt.code")
		var f = FileAccess.open("/tmp/net_code_client.txt.hostcode", FileAccess.WRITE)
		f.store_string(code)
		f.close()
	# host and client share the "done" marker via different prefixes: mirror it
	if FileAccess.file_exists("/tmp/net_code_client.txt.clientdone") and not FileAccess.file_exists("/tmp/net_code_host.txt.clientdone"):
		FileAccess.open("/tmp/net_code_host.txt.clientdone", FileAccess.WRITE).close()
	var running = false
	for pid in _pids:
		if OS.is_process_running(pid):
			running = true
	if not running or _t > 90.0:
		for pid in _pids:
			if OS.is_process_running(pid):
				OS.kill(pid)
		_evaluate()


func _evaluate() -> void:
	var fails = 0
	var total = 0
	for r in ["host", "client"]:
		var path = "/tmp/net_code_%s.txt" % r
		var complete = false
		if FileAccess.file_exists(path):
			for line in FileAccess.get_file_as_string(path).split("\n"):
				if line == "":
					continue
				if line == "END":
					complete = true
					continue
				total += 1
				print("[%s] %s" % [r, line])
				if line.begins_with("FAIL"):
					fails += 1
		if not complete:
			print("FAIL %s: result file missing/incomplete" % r)
			fails += 1
		var errs = 0
		for line in FileAccess.get_file_as_string("/tmp/net_code_%s.log" % r).split("\n"):
			if line.find("SCRIPT ERROR") != -1 or line.begins_with("ERROR:"):
				errs += 1
				print("[%s log] %s" % [r, line])
		total += 1
		if errs > 0:
			fails += 1
	print("net_code_test: %d checks, %d failures" % [total, fails])
	srv.stop()
	quit(1 if fails > 0 else 0)
