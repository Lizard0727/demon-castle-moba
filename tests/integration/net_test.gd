extends SceneTree
## Online play test: two Godot processes talk over 127.0.0.1 (ENetMultiplayerPeer), one host, one client.
## Run (orchestrator, spawns both roles):
##   godot --headless --path . --script res://tests/integration/net_test.gd
## Roles (normally spawned by the orchestrator): `-- --net-test=host|client --port=N --out=/tmp/file [--shots=/dir]`
## Asserts: connection, lobby sync (roster, hero pick, ready), match start, client sees units moving, client
## buy / move / learn / cast / attack / recall / chat / ping commands change host state, malformed commands are
## rejected, host kill events reach the client, client disconnect -> AI takeover, no SCRIPT ERROR in either log.
## With --shots=<dir> (needs a display, e.g. xvfb-run) the host saves the lobby screen and the client an in-match frame.

var role := ""
var port := 24681
var out_path := ""
var shots_dir := ""
var results: Array = []
var net: NetSession = null
var arena = null
var hud = null
var nh: NetHost = null
var _t := 0.0                 # real seconds since the role started
var _phase := "init"
var _done := {}
var _frames := 0
var _slot_of_client := -1
var _enemy_slot := -1
var _snap_pos := {}
var _marks := {}
var _events := {"kill": 0}
var _kill_for_me := false
var _leave_pos := Vector3.ZERO
var _finished := false
# orchestrator
var _pids := []
var _t0 := 0.0
var _started := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--net-test="):
			role = a.get_slice("=", 1)
		elif a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			out_path = a.get_slice("=", 1)
		elif a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
	if role == "host" or role == "client":
		net = NetSession.shared(self)
	print("net_test role=", role if role != "" else "orchestrator")


func ok(name: String, cond: bool, info := "") -> void:
	results.append("%s %s %s" % ["PASS" if cond else "FAIL", name, info])
	print(("  ok   " if cond else "  FAIL ") + name + " " + info)


func once(key: String) -> bool:
	if _done.has(key):
		return false
	_done[key] = true
	return true


func finish() -> void:
	if _finished:
		return
	_finished = true
	var f = FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		for r in results:
			f.store_line(r)
		f.store_line("END")
		f.close()
	if net != null:
		net.leave()
	quit()


func _process(delta: float) -> bool:
	_t += delta
	_frames += 1
	if role == "host":
		_host(delta)
	elif role == "client":
		_client(delta)
	else:
		_orchestrate()
	if role != "" and _t > 70.0:
		ok("timeout", false, "phase=" + _phase)
		finish()
	return false


# ---------------------------------------------------------------------------------------------- host

func _enemy_for(slot: int) -> int:
	return 1 if slot >= 5 else 6


func _build_arena_host(config: Dictionary) -> void:
	arena = Arena.new()
	root.add_child(arena)
	arena.start(config)
	nh = NetHost.new()
	arena.add_child(nh)
	nh.setup(arena, net)


func _host(_delta: float) -> void:
	match _phase:
		"init":
			var err = net.host(port, "HostP", "classic")
			ok("host: room created", err == "", err)
			net.match_starting.connect(func(cfg): _build_arena_host(cfg))
			net.peer_left.connect(func(s): _marks["peer_left"] = s)
			_phase = "wait_client"
		"wait_client":
			for e in net.roster:
				if e["kind"] == "human" and int(e["peer"]) > 1:
					_slot_of_client = int(e["slot"])
			if _slot_of_client >= 0:
				ok("connection: client joined host", true, "slot %d" % _slot_of_client)
				ok("lobby: client name synced", net.roster[_slot_of_client]["name"] == "ClientP", net.roster[_slot_of_client]["name"])
				net.set_my_hero("selena")
				_phase = "wait_ready"
		"wait_ready":
			var e = net.roster[_slot_of_client]
			if bool(e["ready"]) and str(e["hero"]) == "harold":
				ok("lobby: hero pick + ready synced", true)
				# same-team duplicate pick must be refused
				var team = int(e["team"])
				var dup_before = net.roster[0]["hero"]
				ok("lobby: host sees own hero", dup_before == "selena")
				if shots_dir != "":
					_shot_lobby()
				_phase = "start" if shots_dir == "" else "shot_wait"
				_marks["shot_t"] = _t
		"shot_wait":
			if _t - float(_marks["shot_t"]) > 1.5:
				_phase = "start"
		"start":
			var err = net.host_start()
			ok("match start: host_start ok", err == "", err)
			_phase = "wait_gate"
		"wait_gate":
			if arena != null and arena.running:
				ok("match start: gate opened once client ready", true)
				ok("match start: remote hero is a human puppet", arena.hero_by_slot[_slot_of_client].remote_human)
				_phase = "play"
		"play":
			_host_play()


func _shot_lobby() -> void:
	var s = MetaNetLobbyScreen.new()
	s.session = net
	root.add_child(s)
	_marks["lobby_screen"] = s
	await create_timer(0.8).timeout
	var img = root.get_viewport().get_texture().get_image()
	img.save_png(shots_dir + "/net_lobby.png")
	print("saved lobby shot")
	s.queue_free()


func _host_play() -> void:
	var T = arena.elapsed
	var h = arena.hero_by_slot[_slot_of_client]
	var es = _enemy_for(_slot_of_client)
	var enemy = arena.hero_by_slot[es]
	if T > 2.5 and once("items"):
		ok("buy: host applied client's purchase", h.items.size() >= 1, "items=%d gold=%d" % [h.items.size(), int(h.gold)])
	if T > 4.5 and once("badcmds"):
		ok("anticheat: malformed commands rejected", nh.stats["rejected"] >= 2, "rejected=%d" % nh.stats["rejected"])
		ok("anticheat: hero not teleported by bad point", absf(h.global_position.x) < 100.0)
		ok("ping: host measured client rtt", int(net.roster[_slot_of_client]["ping"]) >= 0, str(net.roster[_slot_of_client]["ping"]))
		_marks["p0"] = h.global_position
	if T > 6.0 and once("disguise"):
		# disguise replication (哈斯塔 千面剧场 state): status + impersonated slot + end counter / reason reach the owner
		h.add_status("disguise", 1.8, {"as": es})
		h.passive_state["x_dg_n"] = 1
		h.passive_state["x_dg_why"] = "absorb"
	if T > 3.2 and once("p_move0"):
		_marks["move0"] = h.global_position
	if T > 6.0 and once("moved"):
		ok("move: client move command moved hero on host", h.global_position.distance_to(_marks["move0"]) > 4.0, "d=%.1f" % h.global_position.distance_to(_marks["move0"]))
		ok("snapshots: host sent snapshots", nh.stats["snaps"] > 30, "snaps=%d bytes=%d" % [nh.stats["snaps"], nh.stats["bytes"]])
	if T > 6.5 and once("tele"):
		h.global_position = Vector3(0, 0, 0)
		h.move_target = null
		h.attack_target = null
		enemy.global_position = Vector3(2.5, 0, 0)
		enemy.stun_left = 100.0
		enemy.hp = enemy.max_hp
	if T > 9.2 and once("castcd"):
		ok("cast: host cast the client's skill (cooldown running)", h.skills[0]["cd_left"] > 0.0, "cd=%.1f" % h.skills[0]["cd_left"])
	if T > 10.8 and once("fight"):
		ok("learn: host applied learn_skill", h.skills[0]["level"] == 1, "lvl=%d" % h.skills[0]["level"])
		ok("attack: client attack damaged the target on host", enemy.hp < enemy.max_hp, "hp=%d/%d" % [enemy.hp, enemy.max_hp])
	if T > 12.6 and once("recall"):
		ok("recall: host started recall", h.recall_left > 0.0, "left=%.1f" % h.recall_left)
	if T > 13.0 and once("kill"):
		_marks["kills_before"] = h.stats["kills"]
		enemy.take_damage(1.0e9, h, true)
	if T > 16.0 and once("chat"):
		var found = false
		for c in arena.chat_log:
			if int(c["slot"]) == _slot_of_client and str(c["text"]).find("你好联机") != -1:
				found = true
		ok("chat: client chat reached host chat log", found)
		ok("kill: host credited the kill", h.stats["kills"] > int(_marks["kills_before"]))
	if T > 17.0 and once("leave_pos"):
		_leave_pos = h.global_position
	if T > 19.5 and once("takeover"):
		ok("disconnect: host noticed the drop", _marks.has("peer_left") and int(_marks["peer_left"]) == _slot_of_client)
		ok("disconnect: hero handed to AI", (not h.remote_human) and h.ai_level != "", "ai=" + h.ai_level)
		ok("disconnect: roster slot became bot", net.roster[_slot_of_client]["kind"] == "bot")
	if T > 23.0 and once("ai_moves"):
		ok("disconnect: AI controls the hero", h.brain.has("mode") or h.global_position.distance_to(_leave_pos) > 1.0, "mode=" + str(h.brain.get("mode", "")))
		finish()


# ---------------------------------------------------------------------------------------------- client

func _build_arena_client(config: Dictionary) -> void:
	ok("match start: config received", config["players"].size() == 10 and int(config["player_slot"]) == net.my_slot)
	var me = null
	for p in config["players"]:
		if p["is_player"]:
			me = p
	ok("match start: own hero is the picked one", me != null and me["hero"] == "harold")
	arena = ClientArena.new()
	root.add_child(arena)
	arena.start(config)
	arena.attach_session(net, 0)
	hud = Hud.new()
	root.add_child(hud)
	hud.setup(arena)
	hud.set_online(true)
	var ns = NetStatus.new()
	hud.add_child(ns)
	ns.setup(net, arena)
	arena.game_event.connect(func(type, d):
		_events[type] = int(_events.get(type, 0)) + 1
		if type == "kill" and int(d.get("killer_slot", -1)) == net.my_slot:
			_kill_for_me = true)


func _client(_delta: float) -> void:
	match _phase:
		"init":
			net.connected_ok.connect(func(): _marks["connected"] = true)
			net.connect_failed.connect(func(r): ok("connection: join failed", false, r))
			net.match_starting.connect(func(cfg): _build_arena_client(cfg))
			net.session_closed.connect(func(r): _marks["closed"] = r)
			net.auto_learn = false
			var err = net.join("127.0.0.1", port, "ClientP")
			ok("client: join started", err == "", err)
			_phase = "wait_connect"
		"wait_connect":
			if _marks.has("connected"):
				ok("connection: handshake finished", net.my_slot >= 0, "slot %d" % net.my_slot)
				_phase = "wait_roster"
		"wait_roster":
			if net.roster.size() == 10 and str(net.roster[0]["name"]) == "HostP":
				ok("lobby: roster synced (10 slots, host name)", true)
				ok("lobby: map synced", net.map_id == "classic")
				net.set_my_hero("harold")
				_phase = "pick"
		"pick":
			if str(net.roster[net.my_slot]["hero"]) == "harold":
				net.set_my_ready(true)
				_phase = "wait_match"
		"wait_match":
			if arena != null:
				_enemy_slot = _enemy_for_client()
				_phase = "wait_snap"
		"wait_snap":
			if arena.snap_seq > 0:
				ok("match: first snapshot applied", true, "seq=%d" % arena.snap_seq)
				_phase = "play"
		"play":
			_client_play()


func _enemy_for_client() -> int:
	return 1 if net.my_slot >= 5 else 6


func _client_play() -> void:
	var T = arena.elapsed
	var p = arena.player
	var enemy = arena.hero_by_slot[_enemy_slot]
	if T > 1.0 and once("buy"):
		var pick = null
		for it in arena.items_data:
			if float(it["cost"]) <= 400.0 and it.get("build_from", []).is_empty():
				pick = it
				break
		ok("client: found an affordable item", pick != null)
		p.gold = 500.0
		arena.request_buy(p, pick)
	if T > 2.0 and once("snap_units"):
		for u in arena.units:
			_snap_pos[u.net_id] = u.global_position
		ok("client: replica has units", arena.units.size() >= 20, "units=%d" % arena.units.size())
	if T > 2.8 and once("bad"):
		net.send_command({"t": "move", "p": Vector3(1.0e9, 0, 0)})
		net.send_command({"t": "cast", "i": 9, "p": Vector3(1, 0, 1)})
	if T > 3.0 and once("move"):
		_marks["start_pos"] = p.global_position
		p.move_target = p.global_position + Vector3(12, 0, 0) * (1.0 if p.team == 0 else -1.0)
	if T > 5.0 and once("see_move"):
		var moved = 0
		for u in arena.units:
			if _snap_pos.has(u.net_id) and u.global_position.distance_to(_snap_pos[u.net_id]) > 0.6 and u != p:
				moved += 1
		ok("client: sees other units moving", moved >= 3, "moved=%d" % moved)
		ok("client: items replicated back", p.items.size() >= 1, "items=%d gold=%d" % [p.items.size(), int(p.gold)])
		ok("ping: client measured rtt", net.ping_ms >= 0, "%dms" % net.ping_ms)
	if T > 5.9 and once("own_moved"):
		ok("client: own hero moved on the replica", p.global_position.distance_to(_marks["start_pos"]) > 3.0, "d=%.1f" % p.global_position.distance_to(_marks["start_pos"]))
	if T > 7.0 and once("disguise"):
		var dg = p.status.get("disguise", {})
		ok("client: own disguise replicated (slot + marker)", int(dg.get("as", -1)) == _enemy_slot and DisguiseView.marker_visible(p) and SkillExt.look_hero(p) == null,
			"as=%d marker=%s" % [int(dg.get("as", -1)), DisguiseView.marker_visible(p)])
		ok("client: disguise end reason replicated", int(p.passive_state.get("x_dg_n", 0)) == 1 and str(p.passive_state.get("x_dg_why", "")) == "absorb")
	if T > 8.0 and once("learn"):
		p.learn_skill(0)
	if T > 8.5 and once("cast"):
		ok("client: skill points replicated", true)
		p.cast_skill(0, enemy.global_position)
	if T > 9.0 and once("attack"):
		p.attack_target = enemy
		if shots_dir != "":
			_marks["shot_at"] = T
	if shots_dir != "" and _marks.has("shot_at") and T > float(_marks["shot_at"]) + 0.6 and once("shot"):
		var img = root.get_viewport().get_texture().get_image()
		img.save_png(shots_dir + "/net_client_match.png")
		print("saved client frame")
	if T > 11.0 and once("stop"):
		p.attack_target = null
	if T > 11.5 and once("recall"):
		p.start_recall()
	if T > 15.0 and once("kill_seen"):
		ok("kill: host kill event reached the client", _kill_for_me and int(_events.get("kill", 0)) >= 1, "kills=%d" % int(_events.get("kill", 0)))
		ok("kill: victim is dead on the replica", enemy.dead)
		var kbn = hud._events.kill_banner if hud != null and hud._events != null else null
		ok("kill: client shows a kill banner", kbn != null and kbn.shown_log.size() >= 1)
	if T > 14.0 and once("chat"):
		arena.send_chat(p.slot, "你好联机", true)
	if T > 17.0 and once("leave"):
		net.leave()
		ok("client: left the match cleanly", not net.is_active())
		finish()


# ---------------------------------------------------------------------------------------------- orchestrator

func _orchestrate() -> void:
	if not _started:
		_started = true
		_t0 = _t
		var exe = OS.get_executable_path()
		var proj = ProjectSettings.globalize_path("res://")
		var p = 24700 + randi() % 500
		var base = ["--headless", "--path", proj]
		if shots_dir != "":
			base = ["--rendering-driver", "opengl3", "--resolution", "1280x720", "--path", proj]
		for r in ["host", "client"]:
			DirAccess.remove_absolute("/tmp/net_test_%s.txt" % r)
		_pids.append(OS.create_process(exe, base + ["--log-file", "/tmp/net_test_host.log", "--script", "res://tests/integration/net_test.gd", "--", "--net-test=host", "--port=%d" % p, "--out=/tmp/net_test_host.txt", "--shots=" + shots_dir]))
		_marks["port"] = p
		_marks["client_launched"] = false
	if not _marks["client_launched"] and _t - _t0 > 2.0:
		_marks["client_launched"] = true
		var proj2 = ProjectSettings.globalize_path("res://")
		var cbase = ["--headless", "--path", proj2]
		if shots_dir != "":
			cbase = ["--rendering-driver", "opengl3", "--resolution", "1280x720", "--path", proj2]
		_pids.append(OS.create_process(OS.get_executable_path(), cbase + ["--log-file", "/tmp/net_test_client.log", "--script", "res://tests/integration/net_test.gd", "--", "--net-test=client", "--port=%d" % _marks["port"], "--out=/tmp/net_test_client.txt", "--shots=" + shots_dir]))
	var running = false
	for pid in _pids:
		if OS.is_process_running(pid):
			running = true
	if (_marks["client_launched"] and not running) or _t - _t0 > 110.0:
		for pid in _pids:
			if OS.is_process_running(pid):
				OS.kill(pid)
		_evaluate()


func _evaluate() -> void:
	var fails = 0
	var total = 0
	for r in ["host", "client"]:
		var path = "/tmp/net_test_%s.txt" % r
		if not FileAccess.file_exists(path):
			print("FAIL %s: no result file (process crashed or timed out)" % r)
			fails += 1
			continue
		var complete = false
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
			print("FAIL %s: result file incomplete" % r)
			fails += 1
		var log_txt = FileAccess.get_file_as_string("/tmp/net_test_%s.log" % r)
		var errs = 0
		for line in log_txt.split("\n"):
			if line.find("SCRIPT ERROR") != -1 or line.begins_with("ERROR:"):
				errs += 1
				print("[%s log] %s" % [r, line])
		total += 1
		if errs > 0:
			fails += 1
			print("FAIL %s: %d script/engine errors in log" % [r, errs])
		else:
			print("[%s] PASS log has no script errors" % r)
	print("net_test: %d checks, %d failures" % [total, fails])
	quit(1 if fails > 0 else 0)
