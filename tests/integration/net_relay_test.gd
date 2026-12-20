extends SceneTree
## Relay + connection-ladder test, all on 127.0.0.1 against the REAL relay server (node tools/relay/server.js) plus the
## local PeerJS/STUN stub (tools/dev_signaling.gd). Needs `node` (>= 18) on PATH.
## Run: godot --headless --path . --script res://tests/integration/net_relay_test.gd
## The orchestrator starts relay + a 100 ms latency proxy + stub, one host process (room with password, relay
## attached) and then one client process per scenario (simulated failures via NetConfig "sim_fail"):
##   relay          direct path blocked        -> auto relay fallback well before 8 s, lobby RPCs, hero pick, chat, ping
##   relay_latency  same through +100 ms/way   -> works, ping reflects the latency
##   sig_relay      public PeerJS down         -> signaling over the relay socket, still a DIRECT connection
##   stun_fail      STUN unreachable           -> still connects (LAN / peer-reflexive / relay)
##   no_relay       direct blocked, no relay   -> clear failure that names the missing relay
##   bad_pass       wrong room password        -> "密码错误"
##   no_room        unknown code               -> "不存在"
## RELAY_PORT=<n> uses an already running relay on 127.0.0.1:<n> instead (e.g. tools/relay-cf under wrangler dev).
## Then friend codes / requests / presence / invites against the same relay (two PresenceClients in-process).

const DIR := "/tmp/net_relay_test"
const SCENARIOS := ["relay", "relay_latency", "sig_relay", "stun_fail", "no_relay", "bad_pass", "no_room"]

var role := ""
var scenario := ""
var ws_port := 0
var stun_port := 0
var relay_port := 0
var proxy_port := 0
var srv_ip := "127.0.0.1"            ## lab mode (tools/netlab/nat_lab.sh): services on another network namespace
var stun2_port := 0
var results: Array = []
var net: NetSession = null
var _t := 0.0
var _phase := "init"
var _finished := false
var _fail_msg := ""
var _chat_got := false
var _t_connected := -1.0
var _max_relay_peers := 0
var _code := ""
# orchestrator
var srv: DevSignaling = null
var _bg_pids := []
var _host_pid := -1
var _client_pid := -1
var _scen_i := -1
var _all_lines: Array = []
var _friends: Dictionary = {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var k = a.get_slice("=", 0)
		var v = a.get_slice("=", 1)
		match k:
			"--role": role = v
			"--scenario": scenario = v
			"--ws": ws_port = int(v)
			"--stun": stun_port = int(v)
			"--relay": relay_port = int(v)
			"--proxy": proxy_port = int(v)
			"--srv": srv_ip = v
			"--stun2": stun2_port = int(v)
	if role != "":
		var ov = {"signaling_url": "ws://%s:%d/peerjs" % [srv_ip, ws_port], "stun_servers": ["%s:%d" % [srv_ip, stun_port]],
			"prefer_public": srv_ip == "127.0.0.1", "relay_url": "ws://%s:%d/" % [srv_ip, relay_port], "upnp": false}
		if stun2_port > 0:
			ov["stun_servers"].append("%s:%d" % [srv_ip, stun2_port])
		match scenario:
			"relay": ov["sim_fail"] = ["direct"]
			"relay_latency":
				ov["sim_fail"] = ["direct"]
				ov["relay_url"] = "ws://127.0.0.1:%d/" % proxy_port
			"sig_relay": ov["sim_fail"] = ["peerjs"]
			"stun_fail": ov["sim_fail"] = ["stun"]
			"no_relay": ov["sim_fail"] = ["direct", "relay"]
			"lab_norelay": ov["sim_fail"] = ["relay"]
		NetConfig.overrides = ov
		net = NetSession.shared(self)
		net.room_failed.connect(func(m): _fail_msg = m)
		net.connect_failed.connect(func(m): _fail_msg = m)
		net.session_closed.connect(func(m): _fail_msg = m)
		net.lobby_chat.connect(
			func(_w, t):
				if t == "relay-chat":
					_chat_got = true
		)


func ok(name: String, cond: bool, info := "") -> void:
	var line = "%s %s%s %s" % ["PASS" if cond else "FAIL", ("[%s] " % scenario) if scenario != "" else "", name, info]
	results.append(line)
	print("  " + line)


func finish() -> void:
	if _finished:
		return
	_finished = true
	if scenario.begins_with("lab"):
		var mf = FileAccess.open(DIR + "/%s_%s.method" % [role, scenario], FileAccess.WRITE)
		mf.store_string("%s|%.1f|%s|%s" % [str(net.diag.fact("method")) if net != null else "", _t_connected, str(net.diag.fact("nat")) if net != null else "", _fail_msg])
		mf.close()
	var f = FileAccess.open(DIR + "/%s_%s.txt" % [role, scenario if scenario != "" else "x"], FileAccess.WRITE)
	for r in results:
		f.store_line(r)
	f.store_line("END")
	f.close()
	if net != null:
		var d = FileAccess.open(DIR + "/%s_%s.diag" % [role, scenario if scenario != "" else "x"], FileAccess.WRITE)
		d.store_string(net.diag.to_text())
		d.close()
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


# ---------------------------------------------------------------------------------------------- host

func _host() -> void:
	match _phase:
		"init":
			ok("host_room starts", net.host_room(0, "房主", "classic", "pw1") == "")
			net.room_ready.connect(func(c): _code = c)
			_phase = "wait_room"
		"wait_room":
			if _code != "":
				ok("room created with relay attached", net.room != null and net.room.can_relay(), _code)
				var f = FileAccess.open(DIR + "/code", FileAccess.WRITE)
				f.store_string(_code)
				f.close()
				_phase = "serve"
			elif _fail_msg != "" or _t > 15.0:
				ok("room created", false, _fail_msg)
				finish()
		"serve":
			if net._peer is HybridPeer:
				_max_relay_peers = maxi(_max_relay_peers, (net._peer as HybridPeer).relay_peer_count())
			if FileAccess.file_exists(DIR + "/stop") or _t > (600.0 if scenario.begins_with("lab") else 150.0):
				ok("host served a relay client", _max_relay_peers > 0, "max relay peers %d" % _max_relay_peers)
				ok("host never failed", _fail_msg == "", _fail_msg)
				finish()


# ---------------------------------------------------------------------------------------------- client

func _client() -> void:
	match _phase:
		"init":
			_code = FileAccess.get_file_as_string(DIR + "/code").strip_edges()
			var pw = "wrong" if scenario == "bad_pass" else "pw1"
			var c = "ZZZZZ" if scenario == "no_room" else _code
			ok("join_room starts", net.join_room(c, "客" + scenario.substr(0, 4), pw) == "")
			_phase = "wait"
			_t = 0.0
		"wait":
			var expect_fail = scenario in ["no_relay", "bad_pass", "no_room"]
			if scenario.begins_with("lab") and _fail_msg != "":
				finish()
				return
			if net.my_slot > 0 and net.human_count() >= 2 and _t_connected < 0.0:
				_t_connected = _t
				if expect_fail:
					ok("should have failed", false)
					finish()
					return
				_check_connected()
				_phase = "lobby"
				_t = 0.0
			elif _fail_msg != "" or _t > 25.0:
				if expect_fail:
					var want = {"no_relay": "中继", "bad_pass": "密码", "no_room": "不存在"}[scenario]
					ok("fails with clear message", _fail_msg.contains(want), _fail_msg)
					ok("failure recorded in diagnostics", str(net.diag.fact("failure")) != "", str(net.diag.fact("failure")))
					ok("failure fast (< 12 s)", _t < 12.0, "%.1f s" % _t)
				else:
					ok("connected", false, _fail_msg)
				finish()
		"lobby":
			if _t < 0.2:
				return
			if not _done_once("pick"):
				net.set_my_hero("harold")
				net.send_lobby_chat("relay-chat")
			var me = net.roster[net.my_slot] if net.my_slot >= 0 and net.my_slot < net.roster.size() else {}
			if str(me.get("hero", "")) == "harold" and _chat_got and net.ping_ms >= 0:
				ok("lobby RPCs work (hero pick, chat round trip, ping)", true, "ping %d ms" % net.ping_ms)
				if scenario == "relay_latency":
					ok("ping reflects +100 ms/way latency", net.ping_ms >= 180, "%d ms" % net.ping_ms)
				finish()
			elif _t > 10.0:
				ok("lobby RPCs work", false, "hero=%s chat=%s ping=%d" % [me.get("hero", ""), _chat_got, net.ping_ms])
				finish()


var _once := {}
func _done_once(k: String) -> bool:
	if _once.has(k):
		return true
	_once[k] = true
	return false


func _check_connected() -> void:
	var m = str(net.diag.fact("method"))
	ok("connected", true, "%.1f s, %s, transport %s" % [_t_connected, m, net.transport()])
	match scenario:
		"relay", "relay_latency":
			ok("auto-picked relay", net.transport() == "relay" and m.contains("中继"), m)
			ok("relay fallback fast (< 8 s, no waiting for the global timer)", _t_connected < 8.0, "%.1f s" % _t_connected)
			# direct is tried first (offer / answer / punch check), the relay is only the fallback
			var order = []
			for e in net.diag.entries:
				var tag = str(e["tag"])
				if tag == "relay" and str(e["msg"]).begins_with("改用中继"):
					tag = "fallback"
				if tag in ["offer", "answer", "direct", "fallback", "done"] and not order.has(tag):
					order.append(tag)
			ok("ladder order offer -> answer -> direct failed -> relay fallback -> done", order == ["offer", "answer", "direct", "fallback", "done"], str(order))
		"sig_relay":
			ok("direct connection via relay signaling", net.transport() == "direct", m)
			ok("PeerJS reported down in diagnostics", str(net.diag.fact("signal")).contains("中继 ✓"), str(net.diag.fact("signal")))
		"stun_fail":
			ok("STUN failure reported", str(net.diag.fact("nat")).contains("UDP") or str(net.diag.fact("nat")).contains("STUN"), str(net.diag.fact("nat")))


# ---------------------------------------------------------------------------------------------- orchestrator

func _orchestrate() -> void:
	match _phase:
		"init":
			DirAccess.make_dir_recursive_absolute(DIR)
			for f in DirAccess.get_files_at(DIR):
				DirAccess.remove_absolute(DIR + "/" + f)
			ws_port = 26000 + randi() % 2000
			stun_port = ws_port + 2000
			relay_port = ws_port + 4000
			proxy_port = ws_port + 6000
			srv = DevSignaling.new()
			ok("stub started", srv.start(ws_port, stun_port))
			# RELAY_PORT=<n> runs the same scenarios against a relay that is already up on 127.0.0.1:<n>, e.g. the
			# Cloudflare version under `npx wrangler dev --port <n>` in tools/relay-cf.
			if OS.get_environment("RELAY_PORT") != "":
				relay_port = OS.get_environment("RELAY_PORT").to_int()
			else:
				var relay_js = ProjectSettings.globalize_path("res://tools/relay/server.js")
				_bg_pids.append(OS.create_process("node", [relay_js, "--port=%d" % relay_port, "--host=127.0.0.1", "--quiet"]))
			_bg_pids.append(OS.create_process("node", [ProjectSettings.globalize_path("res://tools/relay/latency_proxy.js"), "--listen=%d" % proxy_port, "--target=127.0.0.1:%d" % relay_port, "--delay=100"]))
			_phase = "wait_relay"
			_t = 0.0
		"wait_relay":
			srv.poll()
			if _t > 1.0:
				_host_pid = _spawn("host", "")
				_phase = "wait_code"
				_t = 0.0
		"wait_code":
			srv.poll()
			if FileAccess.file_exists(DIR + "/code"):
				_phase = "next"
			elif _t > 20.0:
				ok("host produced a code", false)
				_phase = "stop"
		"next":
			srv.poll()
			_scen_i += 1
			if _scen_i >= SCENARIOS.size():
				FileAccess.open(DIR + "/stop", FileAccess.WRITE).close()
				_phase = "wait_host"
				_t = 0.0
			else:
				_client_pid = _spawn("client", SCENARIOS[_scen_i])
				_phase = "wait_client"
				_t = 0.0
		"wait_client":
			srv.poll()
			if not OS.is_process_running(_client_pid) or _t > 45.0:
				if OS.is_process_running(_client_pid):
					OS.kill(_client_pid)
				_collect("client", SCENARIOS[_scen_i])
				_phase = "next"
		"wait_host":
			srv.poll()
			if not OS.is_process_running(_host_pid) or _t > 15.0:
				if OS.is_process_running(_host_pid):
					OS.kill(_host_pid)
				_collect("host", "")
				_phase = "friends"
				_t = 0.0
		"friends":
			_friends_test()
		"stop":
			_evaluate()


func _spawn(r: String, scen: String) -> int:
	var log_path = DIR + "/%s_%s.log" % [r, scen if scen != "" else "x"]
	var args = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", log_path, "--script", "res://tests/integration/net_relay_test.gd", "--",
		"--role=" + r, "--scenario=" + scen, "--ws=%d" % ws_port, "--stun=%d" % stun_port, "--relay=%d" % relay_port, "--proxy=%d" % proxy_port]
	return OS.create_process(OS.get_executable_path(), args)


func _collect(r: String, scen: String) -> void:
	var key = "%s_%s" % [r, scen if scen != "" else "x"]
	var complete = false
	if FileAccess.file_exists(DIR + "/%s.txt" % key):
		for line in FileAccess.get_file_as_string(DIR + "/%s.txt" % key).split("\n"):
			if line == "END":
				complete = true
			elif line != "":
				_all_lines.append(line)
				print("[%s] %s" % [key, line])
	if not complete:
		_all_lines.append("FAIL %s: result file missing/incomplete" % key)
		print("FAIL %s: result file missing" % key)
	if FileAccess.file_exists(DIR + "/%s.log" % key):
		for line in FileAccess.get_file_as_string(DIR + "/%s.log" % key).split("\n"):
			if line.find("SCRIPT ERROR") != -1 or line.begins_with("ERROR:"):
				_all_lines.append("FAIL %s log: %s" % [key, line])
				print("[%s log] %s" % [key, line])


# ---------------------------------------------------------------------------------------------- friends (in-process)

func _friends_test() -> void:
	var f = _friends
	if f.is_empty():
		NetConfig.overrides = {"relay_url": "ws://127.0.0.1:%d/" % relay_port}
		f["a"] = _presence("Alice", "a")
		f["b"] = _presence("Bob", "b")
		f["stage"] = "hello"
		f["t"] = 0.0
		f["inv"] = {}
		f["req"] = ""
		(f["b"] as PresenceClient).request_received.connect(func(fc, _n): f["req"] = fc)
		(f["b"] as PresenceClient).invite_received.connect(func(inv): f["inv"] = inv)
	var a: PresenceClient = f["a"]
	var b: PresenceClient = f["b"]
	a.poll(get_process_delta_time_safe())
	b.poll(get_process_delta_time_safe())
	f["t"] += get_process_delta_time_safe()
	match f["stage"]:
		"hello":
			if a.online and b.online:
				_all_lines.append("PASS friends: both online with friend codes %s / %s" % [a.store.my_code, b.store.my_code])
				ok("presence online", true)
				ok("friend codes are 6 chars", a.store.my_code.length() == 6 and b.store.my_code.length() == 6)
				a.add_friend(b.store.my_code)
				f["stage"] = "req"
				f["t"] = 0.0
		"req":
			if f["req"] == a.store.my_code:
				_rec("friend request delivered in real time", true)
				ok("request shows sender name", b.store.request_name(a.store.my_code) == "Alice", b.store.request_name(a.store.my_code))
				b.accept(a.store.my_code)
				f["stage"] = "acc"
				f["t"] = 0.0
		"acc":
			if a.store.is_friend(b.store.my_code) and b.store.is_friend(a.store.my_code) and a.status_of(b.store.my_code).get("on", false) and b.status_of(a.store.my_code).get("on", false):
				_rec("accepted: both list each other and see online status", true)
				a.set_status("party", "QWERT")
				f["stage"] = "status"
				f["t"] = 0.0
		"status":
			var s = b.status_of(a.store.my_code)
			if str(s.get("st", "")) == "party":
				_rec("status 组队 pushed to friend", true, PresenceClient.status_text(s))
				a.invite(b.store.my_code, "QWERT", "pw1")
				f["stage"] = "invite"
				f["t"] = 0.0
		"invite":
			var inv: Dictionary = f["inv"]
			if not inv.is_empty():
				_rec("invite delivered with room code + password", str(inv.get("code", "")) == "QWERT" and str(inv.get("pass", "")) == "pw1" and str(inv.get("name", "")) == "Alice", str(inv))
				b.remove_friend(a.store.my_code)
				f["stage"] = "remove"
				f["t"] = 0.0
		"remove":
			if not a.store.is_friend(b.store.my_code):
				_rec("remove propagates to the other side", true)
				_phase = "stop"
	if f["t"] > 10.0 and _phase != "stop":
		_rec("friends stage " + str(f["stage"]), false, "timed out")
		_phase = "stop"


func get_process_delta_time_safe() -> float:
	return 1.0 / 60.0


func _rec(name: String, cond: bool, info := "") -> void:
	ok(name, cond, info)
	_all_lines.append("%s friends: %s %s" % ["PASS" if cond else "FAIL", name, info])


func _presence(nm: String, tag: String) -> PresenceClient:
	var st = FriendStore.new(DIR + "/friends_%s.json" % tag)
	var p = PresenceClient.new(st)
	p.display_name = nm
	p.start()
	return p


func _evaluate() -> void:
	var fails = 0
	for l in _all_lines:
		if str(l).begins_with("FAIL"):
			fails += 1
	for r in results:
		if str(r).begins_with("FAIL"):
			fails += 1
	for pid in _bg_pids:
		OS.kill(pid)
	if srv != null:
		srv.stop()
	if _friends.has("a"):
		for k in ["a", "b"]:
			(_friends[k] as PresenceClient).stop()
			(_friends[k] as PresenceClient).free()
	print("net_relay_test: %d checks, %d failures" % [_all_lines.size() + results.size(), fails])
	quit(1 if fails > 0 else 0)
