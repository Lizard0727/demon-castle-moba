extends SceneTree
## Friends / presence / real-time invite UI test against the REAL relay (node tools/relay/server.js) on 127.0.0.1,
## plus the 连接诊断 panel. Needs `node` (>= 18) on PATH.
##   godot --headless --path . --script res://tests/integration/friends_test.gd
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/friends_test.gd -- --shots=production/qa/evidence/net
## The game side ("Bob") is a real MetaFlow using /root/Presence; "Alice" is a second PresenceClient in-process and also
## hosts a real room-code room in a child process (net_relay_test.gd --role=host, password pw1).
## Covers: 好友 button on the main menu, own friend code, add -> request row -> 同意 (UI button) -> mutual friends,
## live status 组队 + 加入 button, Esc closes the panel, invite popup ("Alice 邀请你加入房间") -> 加入 joins Alice's room
## (lobby reached, Bob's status becomes 组队), decline -> Alice is told, lobby 邀请好友 view (邀请 enabled, 复制邀请),
## 连接诊断 panel (phase log, method, copy to clipboard), failed join diagnostics, no-relay explanation, remove friend.

const DIR := "/tmp/friends_test"
const HOST_DIR := "/tmp/net_relay_test"

var fails := 0
var checks := 0
var shots := ""
var _started := false
var relay_port := 0
var ws_port := 0
var stun_port := 0
var _pids: Array = []
var srv: DevSignaling = null
var alice: PresenceClient = null
var bob: PresenceClient = null
var flow: MetaFlow = null
var _alice_notices: Array = []


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + name + " " + str(info))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.get_slice("=", 1)


func _process(_d: float) -> bool:
	if srv != null:
		srv.poll()
	if not _started:
		_started = true
		_run()
	return false


func _wait(cond: Callable, secs: float) -> bool:
	var t0 = Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > int(secs * 1000.0):
			return false
		await process_frame
	return true


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	await _frames(12)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	root.get_viewport().get_texture().get_image().save_png(shots.path_join("%s.png" % name))


func _esc() -> void:
	var e = InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	await _frames(3)


func saved_relay() -> String:
	return str(NetConfig.overrides.get("relay_url", ""))


func _button(under: Node, text: String) -> MetaButton:
	for b in under.find_children("*", "MetaButton", true, false):
		if (b as MetaButton).text == text and b.is_visible_in_tree():
			return b
	return null


func _run() -> void:
	OS.execute("rm", ["-rf", DIR, HOST_DIR])
	DirAccess.make_dir_recursive_absolute(DIR)
	DirAccess.make_dir_recursive_absolute(HOST_DIR)
	ws_port = 31000 + randi() % 1500
	stun_port = ws_port + 1500
	relay_port = ws_port + 3000
	srv = DevSignaling.new()
	ok("signaling stub started", srv.start(ws_port, stun_port))
	_pids.append(OS.create_process("node", [ProjectSettings.globalize_path("res://tools/relay/server.js"), "--port=%d" % relay_port, "--host=127.0.0.1", "--quiet"]))
	NetConfig.overrides = {"relay_url": "ws://127.0.0.1:%d/" % relay_port, "signaling_url": "ws://127.0.0.1:%d/peerjs" % ws_port,
		"stun_servers": ["127.0.0.1:%d" % stun_port], "upnp": false, "natpmp": false,
		"advanced_ui": true}   # the 好友 / 邀请好友 / 中继服务器 controls are hidden for players; this test drives them
	await _frames(60)
	# Alice hosts a real room in a child process (same harness as net_relay_test)
	_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--quiet", "--path", ProjectSettings.globalize_path("res://"), "--log-file", DIR + "/host.log",
		"--script", "res://tests/integration/net_relay_test.gd", "--", "--role=host", "--scenario=", "--ws=%d" % ws_port, "--stun=%d" % stun_port, "--relay=%d" % relay_port]))
	# Bob = the game (MetaFlow with /root/Presence on a test store); Alice = a second client
	bob = PresenceClient.new(FriendStore.new(DIR + "/bob.json"))
	bob.name = PresenceClient.NODE_NAME
	root.add_child(bob)
	alice = PresenceClient.new(FriendStore.new(DIR + "/alice.json"))
	alice.display_name = "Alice"
	alice.notice.connect(func(t): _alice_notices.append(t))
	root.add_child(alice)
	alice.start()
	flow = MetaFlow.new()
	root.add_child(flow)
	await _frames(4)
	ok("flow uses the shared presence", flow.presence_client() == bob)
	bob.set_display_name("Bob")
	ok("main menu has 好友 button", _button(flow._screen, "好友与邀请") != null)
	_button(flow._screen, "好友与邀请").pressed.emit()
	await _frames(2)
	var panel = flow._root.get_node_or_null("FriendsPanel") as FriendsPanel
	ok("好友 opens the friends panel", panel != null)
	ok("own 6-char friend code shown", panel != null and (panel.find_child("MyCode", true, false) as Label).text == bob.store.my_code and FriendStore.valid_code(bob.store.my_code), bob.store.my_code)
	ok("both online on the relay", await _wait(func(): return alice.online and bob.online, 8.0))
	# add -> request -> accept through the UI
	ok("bad code rejected", alice.add_friend("12") != "")
	ok("own code rejected", alice.add_friend(alice.store.my_code) != "")
	ok("request sent", alice.add_friend(bob.store.my_code.to_lower()) == "")
	ok("request arrives in real time", await _wait(func(): return bob.store.has_request_in(alice.store.my_code), 5.0))
	await _frames(2)
	ok("request row with 同意 shown", _button(panel, "同意") != null)
	await _shot("friends_request")
	_button(panel, "同意").pressed.emit()
	ok("mutual friends after 同意", await _wait(func(): return alice.store.is_friend(bob.store.my_code) and bob.store.is_friend(alice.store.my_code), 5.0))
	ok("friend shows online", await _wait(func(): return bool(bob.status_of(alice.store.my_code).get("on", false)), 5.0))
	ok("friend name learned", bob.store.friend_name(alice.store.my_code) == "Alice", bob.store.friend_name(alice.store.my_code))
	alice.set_status("party", "K7P2M")
	ok("status 组队 pushed", await _wait(func(): return str(bob.status_of(alice.store.my_code).get("st", "")) == "party", 5.0))
	await _frames(3)
	ok("friend row shows 组队 + 加入", panel.find_child("Friend_" + alice.store.my_code, true, false) != null and _button(panel, "加入") != null)
	ok("Alice sees Bob in 大厅", await _wait(func(): return PresenceClient.status_text(alice.status_of(bob.store.my_code)) == "大厅", 5.0))
	await _shot("friends_list")
	await _esc()
	ok("Esc closes the friends panel", flow._root.get_node_or_null("FriendsPanel") == null)
	ok("still on main menu after Esc", flow.state == MetaFlow.State.MAIN_MENU)
	# invite -> popup -> 加入 joins Alice's real room
	ok("Alice's host room ready", await _wait(func(): return FileAccess.file_exists(HOST_DIR + "/code"), 20.0))
	var code = FileAccess.get_file_as_string(HOST_DIR + "/code").strip_edges()
	alice.set_status("party", code)
	ok("invite sent", alice.invite(bob.store.my_code, code, "pw1"))
	ok("invite popup appears", await _wait(func(): return flow._root.get_node_or_null("InvitePopup") != null, 5.0))
	var pop = flow._root.get_node_or_null("InvitePopup") as InvitePopup
	ok("popup text names the inviter", pop != null and pop.find_children("*", "Label", true, false).any(func(l): return (l as Label).text == "Alice 邀请你组队"))
	await _shot("invite_popup")
	pop.join_btn.pressed.emit()
	ok("接受 joins the inviter's room (custom room -> lobby)", await _wait(func(): return flow.state == MetaFlow.State.NET_LOBBY, 20.0), str(flow.state))
	var net = NetSession.shared(self)
	ok("joined the invited room code", net.room_code == code or net.diag.fact("code") == code, str(net.diag.fact("code")))
	ok("Bob's status becomes 组队", await _wait(func(): return str(alice.status_of(bob.store.my_code).get("st", "")) == "party", 5.0))
	# lobby: 连接诊断 + 邀请好友
	await _frames(10)
	var dg = _button(flow._screen, "连接诊断")
	ok("lobby has 连接诊断", dg != null)
	dg.pressed.emit()
	await _frames(2)
	var dp = flow._root.get_node_or_null("NetDiagPanel") as NetDiagPanel
	ok("diagnostics panel opens", dp != null)
	ok("diagnostics list the chosen method", dp != null and dp.text_view.get_parsed_text().contains("最终连接方式") and str(net.diag.fact("method")) != "", str(net.diag.fact("method")))
	ok("diagnostics have a timestamped phase log", dp != null and dp.text_view.get_parsed_text().contains("+0.") and net.diag.entries.size() >= 4)
	await _shot("lobby_diagnostics")
	dp.copy_report()
	ok("copy puts the report on the clipboard", DisplayServer.get_name() == "headless" or DisplayServer.clipboard_get().begins_with("魔王城 连接诊断"))
	ok("copy button confirms", dp.copy_btn.text == "已复制到剪贴板")
	await _esc()
	ok("Esc closes diagnostics", flow._root.get_node_or_null("NetDiagPanel") == null and flow.state == MetaFlow.State.NET_LOBBY)
	var ib = _button(flow._screen, "邀请好友")
	ok("lobby has 邀请好友", ib != null)
	ib.pressed.emit()
	await _frames(3)
	panel = flow._root.get_node_or_null("FriendsPanel") as FriendsPanel
	print("    panels: ", flow._root.get_children().map(func(c): return c.name))
	ok("邀请好友 opens the invite view with the room code", panel != null and panel.room_code == code)
	var inv_btn = panel.find_child("Invite", true, false) as MetaButton if panel != null else null
	ok("邀请 enabled for an online friend", inv_btn != null and not inv_btn.disabled)
	ok("复制邀请 available (fallback)", panel != null and panel.find_child("CopyInvite", true, false) != null)
	ok("invite text carries the room code", FriendsPanel.invite_text(code, bob.store.my_code).contains(code))
	await _shot("lobby_invite_friends")
	await _esc()
	# decline path: Bob invites Alice? (Alice is a bare client) -> Alice invites Bob again, Bob declines
	alice.invite(bob.store.my_code, code, "pw1")
	ok("second invite popup", await _wait(func(): return flow._root.get_node_or_null("InvitePopup") != null, 5.0))
	(flow._root.get_node("InvitePopup") as InvitePopup).decline_btn.pressed.emit()
	ok("inviter told about the decline", await _wait(func(): return _alice_notices.any(func(t): return str(t).contains("拒绝了邀请")), 5.0), str(_alice_notices))
	# failed join -> diagnostics on the join screen
	net.leave()
	flow.open_net_menu()
	await _frames(2)
	var nm = flow._screen as MetaNetMenuScreen
	ok("net menu has 连接诊断 + 中继服务器 row", nm != null and nm.diag_btn != null and nm.relay_edit != null and nm.relay_edit.text == saved_relay())
	await _shot("net_menu")
	NetConfig.overrides["sim_fail"] = ["direct", "relay"]
	nm.join_room_requested.emit("Bob", "ZZZZZ")
	ok("join of an unknown room fails clearly", await _wait(func(): return str(net.diag.fact("failure")) != "", 15.0), str(net.diag.fact("failure")))
	NetConfig.overrides.erase("sim_fail")
	_button(nm, "连接诊断").pressed.emit()
	await _frames(3)
	dp = flow._root.get_node_or_null("NetDiagPanel") as NetDiagPanel
	ok("join-screen diagnostics show the failure", dp != null and dp.text_view.get_parsed_text().contains("失败原因"))
	await _shot("join_diagnostics_failed")
	await _esc()
	# no relay configured: explanation + local-only list
	var saved = NetConfig.overrides["relay_url"]
	NetConfig.overrides["relay_url"] = ""
	var p2 = flow.open_friends()
	await _frames(3)
	ok("no-relay status explains deployment", p2.status_label.text.contains("tools/relay"), p2.status_label.text)
	nm._update_relay_hint()
	ok("net menu explains the missing relay", nm.relay_hint.text.contains("tools/relay"))
	await _shot("friends_no_relay")
	p2.close_panel()
	NetConfig.overrides["relay_url"] = saved
	# remove
	bob.remove_friend(alice.store.my_code)
	ok("remove propagates to the friend", await _wait(func(): return not alice.store.is_friend(bob.store.my_code), 5.0))
	# cleanup
	FileAccess.open(HOST_DIR + "/stop", FileAccess.WRITE).close()
	await _frames(30)
	alice.stop()
	bob.stop()
	for pid in _pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	srv.stop()
	if FileAccess.file_exists(DIR + "/host.log"):
		for line in FileAccess.get_file_as_string(DIR + "/host.log").split("\n"):
			if line.contains("SCRIPT ERROR"):
				ok("host log clean", false, line)
	print("friends_test: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(0 if fails == 0 else 1)
