extends SceneTree
## 组队 (party) test against the REAL relay (node tools/relay/server.js) on 127.0.0.1 with the PeerJS/STUN stub.
## Needs `node` (>= 18) on PATH.
##   godot --headless --path . --script res://tests/integration/party_test.gd
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##       --script res://tests/integration/party_test.gd -- --shots=<dir>
## "Bob" is the game (a real MetaFlow with /root/Presence + /root/NetSession). "Alice" runs in a child process
## (this script, --role=alice) with her own PresenceClient + NetSession and no UI.
## Part 1, Bob joins Alice's party: Bob adds Alice by friend code in the 好友 panel (Alice accepts), Alice creates a
## party and invites -> Bob's popup "Alice 邀请你组队" -> 接受 keeps Bob in the lobby with the party box, Alice queues
## 排位 -> Bob sees the party queue, hero select (party on team 0, player-like AI names), Bob readies, Alice starts:
## Bob's MatchConfig is ranked, party, both humans on team 0, Bob's own rank snapshot; Alice leaves -> party disbanded.
## Part 2, Bob leads: one click 邀请 on Bob's lobby friend row creates the party and invites Alice (child accepts),
## 组队匹配 -> queue (Bob's queue finds the match) -> hero select -> 开始游戏 -> 5v5 config with both on team 0; after
## the result the party stays together (AI seats open, phase idle on both sides).

const DIR := "/tmp/party_test"

var role := ""
var act := ""
var ws_port := 0
var stun_port := 0
var relay_port := 0
var fails := 0
var checks := 0
var shots := ""
var _started := false
var _pids: Array = []
var srv: DevSignaling = null
var bob: PresenceClient = null
var flow: MetaFlow = null


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + ("[%s] " % role if role != "" else "") + name + " " + str(info))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var k = a.get_slice("=", 0)
		var v = a.get_slice("=", 1)
		match k:
			"--shots": shots = v
			"--role": role = v
			"--act": act = v
			"--ws": ws_port = int(v)
			"--stun": stun_port = int(v)
			"--relay": relay_port = int(v)


func _overrides() -> Dictionary:
	return {"relay_url": "ws://127.0.0.1:%d/" % relay_port, "signaling_url": "ws://127.0.0.1:%d/peerjs" % ws_port,
		"stun_servers": ["127.0.0.1:%d" % stun_port], "upnp": false, "natpmp": false, "prefer_public": true}


func _process(_d: float) -> bool:
	if srv != null:
		srv.poll()
	if not _started:
		_started = true
		if role == "alice":
			_alice()
		else:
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
	await _frames(14)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	root.get_viewport().get_texture().get_image().save_png(shots.path_join("%s.png" % name))


func _button(under: Node, text: String) -> MetaButton:
	for b in under.find_children("*", "MetaButton", true, false):
		if (b as MetaButton).text == text and b.is_visible_in_tree():
			return b
	return null


func _flag(name: String) -> bool:
	return FileAccess.file_exists(DIR + "/" + name)


func _set_flag(name: String, text: String = "") -> void:
	var f = FileAccess.open(DIR + "/" + name, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read(name: String) -> String:
	return FileAccess.get_file_as_string(DIR + "/" + name).strip_edges() if _flag(name) else ""


func _bot_names_ok(players: Array) -> String:
	var seen = {}
	for p in players:
		var nm = str(p["name"])
		if seen.has(nm):
			return "duplicate " + nm
		seen[nm] = true
		if not bool(p.get("is_player", false)) and str(p.get("ai_level", "")) != "" and (not BotNames.fits(nm) or BotNames.is_blocked(nm) or nm == "机器人"):
			return "bad bot name " + nm
	return ""


# ================================================================================================ Alice (child)

func _alice() -> void:
	NetConfig.overrides = _overrides()
	var alice = PresenceClient.new(FriendStore.new(DIR + "/alice.json"))
	alice.display_name = "Alice"
	root.add_child(alice)
	var net = NetSession.shared(self)
	await _frames(2)
	alice.start()
	alice.request_received.connect(func(fc: String, _nm: String): alice.accept(fc))   # Alice accepts Bob's request
	if not await _wait(func(): return alice.online, 10.0):
		_set_flag("alice_%s_fail" % act, "presence offline")
		quit(1)
		return
	_set_flag("alice_%s_online" % act)
	var bob_fc = _read("bob_fc")
	var hero = "harold"
	if act == "lead":
		await _wait(func(): return alice.store.is_friend(bob_fc) and bool(alice.status_of(bob_fc).get("on", false)), 30.0)
		var code = [""]
		net.room_ready.connect(func(c): code[0] = c)
		net.host_party("Alice", "classic")
		await _wait(func(): return code[0] != "", 20.0)
		alice.set_status("party", code[0])
		net.set_my_party_info({"ok": true, "tier": 2, "text": "test"})
		alice.invite(bob_fc, code[0], "")
		_set_flag("alice_invited", code[0])
		await _wait(func(): return net.human_count() == 2 and not (net.roster[1].get("rank", {}) as Dictionary).is_empty(), 30.0)
		_set_flag("alice_has_bob", JSON.stringify(net.roster[1].get("rank", {})))
		await _wait(func(): return _flag("go_queue"), 30.0)
		net.party_queue("ranked", "classic")
		await _wait(func(): return _flag("go_pick"), 30.0)
		net.draft_time_scale = 30.0      # hero select timers run fast in the test
		net.party_pick({}, 777)
		net.set_my_hero(hero)            # pre-selection; the ranked draft locks it on Alice's turn (or picks for her)
		await _wait(func(): return net.state == "match", 60.0)
		_set_flag("alice_start", "" if net.state == "match" else "draft did not finish")
		await _wait(func(): return _flag("stop_lead"), 60.0)
		net.leave()
		await _frames(30)
	else:
		var inv = [{}]
		alice.invite_received.connect(func(i): inv[0] = i)
		await _wait(func(): return not (inv[0] as Dictionary).is_empty(), 40.0)
		_set_flag("alice_got_invite", str(inv[0].get("code", "")))
		alice.reply_invite(str(inv[0]["from"]), true)
		net.join_room(str(inv[0]["code"]), "Alice", str(inv[0].get("pass", "")))
		await _wait(func(): return net.my_slot > 0, 25.0)
		_set_flag("alice_joined", "%d|%s" % [net.my_slot, str(net.party).to_lower()])
		alice.set_status("party", net.room_code)      # what MetaFlow does after joining
		net.set_my_party_info({"ok": true, "tier": 3, "text": "test"})
		await _wait(func(): return str(net.party_info.get("phase", "")) == "pick", 60.0)
		net.set_my_hero(hero)
		await _frames(10)
		net.set_my_ready(true)           # 组队 hero select: 准备 = lock the selected hero
		var cfg = [{}]
		net.match_starting.connect(func(c): cfg[0] = c)
		await _wait(func(): return not (cfg[0] as Dictionary).is_empty(), 60.0)
		_set_flag("alice_cfg", JSON.stringify(cfg[0]))
		await _wait(func(): return str(net.party_info.get("phase", "")) == "idle" and net.state == "lobby", 60.0)
		_set_flag("alice_idle", "%s|%d" % [str(net.party_info.get("phase", "")), net.human_count()])
		await _wait(func(): return _flag("stop_member"), 60.0)
		net.leave()
		await _frames(30)
	alice.stop()
	quit(0)


func _spawn_alice(p_act: String) -> void:
	_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--quiet", "--path", ProjectSettings.globalize_path("res://"),
		"--log-file", DIR + "/alice_%s.log" % p_act, "--script", "res://tests/integration/party_test.gd", "--",
		"--role=alice", "--act=" + p_act, "--ws=%d" % ws_port, "--stun=%d" % stun_port, "--relay=%d" % relay_port]))


# ================================================================================================ Bob (the game)

func _run() -> void:
	OS.execute("rm", ["-rf", DIR])
	DirAccess.make_dir_recursive_absolute(DIR)
	ws_port = 33000 + randi() % 1500
	stun_port = ws_port + 1500
	relay_port = ws_port + 3000
	srv = DevSignaling.new()
	ok("signaling stub started", srv.start(ws_port, stun_port))
	_pids.append(OS.create_process("node", [ProjectSettings.globalize_path("res://tools/relay/server.js"), "--port=%d" % relay_port, "--host=127.0.0.1", "--quiet"]))
	NetConfig.overrides = _overrides()
	await _frames(60)
	var alice_store = FriendStore.new(DIR + "/alice.json")    # Alice's code is known; the child uses the same file
	bob = PresenceClient.new(FriendStore.new(DIR + "/bob.json"))
	bob.name = PresenceClient.NODE_NAME
	root.add_child(bob)
	_set_flag("bob_fc", bob.store.my_code)
	_spawn_alice("lead")
	flow = MetaFlow.new()
	root.add_child(flow)
	await _frames(4)
	bob.set_display_name("Bob")
	ok("bob online", await _wait(func(): return bob.online, 10.0))
	ok("alice online", await _wait(func(): return _flag("alice_lead_online"), 20.0))
	var menu = flow._screen as MetaMainMenu
	ok("lobby shows my friend code", menu != null and (menu.find_child("LobbyMyCode", true, false) as Label).text.contains(bob.store.my_code))
	# ---- add a friend by code (好友 panel)
	_button(flow._screen, "好友与邀请").pressed.emit()
	await _frames(3)
	var panel = flow._root.get_node_or_null("FriendsPanel") as FriendsPanel
	ok("friends panel opens", panel != null)
	panel.code_edit.text = alice_store.my_code.to_lower()
	await _shot("好友_输入好友码")
	_button(panel, "添加好友").pressed.emit()
	ok("request sent (waiting list)", bob.store.has_request_out(alice_store.my_code) or bob.store.is_friend(alice_store.my_code))
	ok("Alice accepts -> mutual friends", await _wait(func(): return bob.store.is_friend(alice_store.my_code), 10.0))
	ok("Alice shows online", await _wait(func(): return bool(bob.status_of(alice_store.my_code).get("on", false)), 10.0))
	await _frames(4)
	await _shot("好友_已添加")
	panel.close_panel()
	await _frames(3)
	# ---- part 1: Alice invites Bob into her party
	ok("Alice's party invite sent", await _wait(func(): return _flag("alice_invited"), 30.0), _read("alice_invited"))
	ok("invite popup appears", await _wait(func(): return flow._root.get_node_or_null("InvitePopup") != null, 10.0))
	var pop = flow._root.get_node_or_null("InvitePopup") as InvitePopup
	ok("popup says 邀请你组队", pop != null and (pop.find_child("InviteTitle", true, false) as Label).text == "Alice 邀请你组队")
	ok("popup has 接受 / 拒绝", pop != null and pop.join_btn.text == "接受" and pop.decline_btn.text == "拒绝")
	await _shot("组队邀请弹窗")
	pop.join_btn.pressed.emit()
	var net = NetSession.shared(self)
	ok("接受 joins the party", await _wait(func(): return net.in_party() and net.my_slot > 0, 25.0), "slot %d party %s" % [net.my_slot, net.party])
	await _frames(10)
	ok("stays in the lobby (no room screen)", flow.state == MetaFlow.State.MAIN_MENU, str(flow.state))
	ok("party member on team 0", net.my_slot > 0 and net.my_slot < 5, str(net.my_slot))
	ok("host got Bob's rank info", await _wait(func(): return _flag("alice_has_bob"), 10.0), _read("alice_has_bob"))
	menu = flow._screen as MetaMainMenu
	var pbox = menu.find_child("PartyBox", true, false) if menu != null else null
	ok("lobby party box lists 2 members", pbox != null and pbox.find_children("PartyMember_*", "", true, false).size() == 2)
	ok("member's 5v5 button waits for the leader", menu != null and menu._play5_btn.disabled and menu._play5_btn.text == "等待队长")
	ok("status 组队 pushed to Alice's room", bob.status == "party" and bob.room_code == net.room_code)
	await _shot("组队大厅_队员")
	_set_flag("go_queue")
	ok("member follows the leader into the queue", await _wait(func(): return flow.state == MetaFlow.State.QUEUE, 15.0), str(flow.state))
	var q = flow._screen as MetaQueueScreen
	ok("member queue: watch only, 离开队伍", q != null and not q.auto_find and _button(q, "离开队伍") != null)
	ok("queue shows the party", q != null and (q.find_child("PartyLine", true, false) as Label).text.contains("Alice") and q.mode_text.contains("排位"))
	await _shot("组队排队中")
	_set_flag("go_pick")
	ok("hero select opens for the party", await _wait(func(): return flow.state == MetaFlow.State.NET_LOBBY, 15.0), str(flow.state))
	await _frames(8)
	var humans_t0 = net.roster.filter(func(e): return e["kind"] == "human" and int(e["team"]) == 0).size()
	ok("both humans on team 0", humans_t0 == 2, str(humans_t0))
	var bots = net.roster.filter(func(e): return e["kind"] == "bot")
	ok("8 AI seats with player-like names", bots.size() == 8 and bots.all(func(e): return str(e["name"]) != "" and BotNames.fits(str(e["name"]))), str(bots.map(func(e): return e["name"])))
	var lobby = flow._screen as MetaNetLobbyScreen
	ok("hero select lists the AI names (no 机器人)", lobby != null and lobby.find_children("*", "Label", true, false).all(func(l): return (l as Label).text != "机器人"))
	ok("ranked party hero select is a ban/pick draft", str(net.draft_state.get("mode", "")) == "ranked" and str(net.draft_state.get("phase", "")) in ["ban", "pick", "final"], str(net.draft_state.get("phase", "")))
	ok("party screen shows the first-pick side and timer", lobby != null and (lobby.find_child("FirstPick", true, false) as Label).text.ends_with("先选") and lobby.find_child("DraftTimer", true, false) != null)
	var my_hero = ""
	var shot_done = [false]
	var t0 = Time.get_ticks_msec()
	while flow.state == MetaFlow.State.NET_LOBBY and Time.get_ticks_msec() - t0 < 60000:
		var tn: Dictionary = net.draft_state.get("turn", {})
		if not tn.is_empty() and int(tn.get("slot", -1)) == net.my_slot and str(net.draft_state.get("phase", "")) == "pick" and my_hero == "":
			for id in MetaData.hero_ids():
				var b = (flow._screen as MetaNetLobbyScreen)._hero_buttons.get(str(id)) as MetaHeroCard
				if b != null and not b.disabled:
					net.set_my_hero(str(id))
					my_hero = str(id)
					break
			await _frames(6)
			if not shot_done[0]:
				shot_done[0] = true
				await _shot("组队排位_轮到你选")
			var lb = flow._screen.find_child("LockButton", true, false) as MetaButton
			if lb != null:
				lb.pressed.emit()
		await process_frame
	ok("match starts for the member", flow.state in [MetaFlow.State.LOADING, MetaFlow.State.IN_MATCH], _read("alice_start"))
	await _shot("组队载入")
	var cfg: Dictionary = flow._config
	ok("ranked party config", str(cfg.get("mode", "")) == "ranked" and bool(cfg.get("party", false)), str(cfg.get("mode", "")))
	var mine = (cfg.get("players", []) as Array).filter(func(p): return bool(p["is_player"]))
	ok("I am the player, on team 0", mine.size() == 1 and int(mine[0]["team"]) == 0 and int(mine[0]["slot"]) == net.my_slot)
	var alice_p = (cfg.get("players", []) as Array).filter(func(p): return str(p["name"]) == "Alice")
	ok("Alice on my team", alice_p.size() == 1 and int(alice_p[0]["team"]) == 0)
	ok("config keeps my hero", mine.size() == 1 and (my_hero == "" or str(mine[0]["hero"]) == my_hero), "%s vs %s" % [str(mine[0]["hero"]) if mine.size() == 1 else "?", my_hero])
	var bans_cfg: Array = cfg.get("bans", [[], []])
	# the bot team makes all its bans; a human whose ban timer runs out bans nothing (that turn is "no ban")
	var nb = Ranked.ban_count(int((cfg.get("ranked", {}) as Dictionary).get("tier", 0)))
	if nb == 0:
		ok("ranked party config: no bans in a low or mid tier", bans_cfg.size() == 2 and (bans_cfg[0] as Array).is_empty() and (bans_cfg[1] as Array).is_empty(), str(bans_cfg))
	else:
		ok("ranked party config carries the bans", bans_cfg.size() == 2 and (bans_cfg[1] as Array).size() >= 3 and (bans_cfg[0] as Array).size() >= 1 and (bans_cfg[0] as Array).size() <= (bans_cfg[1] as Array).size(), str(bans_cfg))
	var spells_ok = true
	for pl in cfg.get("players", []):
		if (pl["spells"] as Array).size() != 2 or (pl["spells"] as Array).any(func(x): return MetaData.spell(str(x)).is_empty()):
			spells_ok = false
	ok("every player has two real summoner spells", spells_ok)
	ok("my own rank snapshot", int((cfg.get("ranked", {}) as Dictionary).get("tier", -1)) == int(flow.profile.ranked_state()["tier"]))
	ok("bot names unique / fit / clean", _bot_names_ok(cfg.get("players", [])) == "", _bot_names_ok(cfg.get("players", [])))
	_set_flag("stop_lead")
	ok("leader leaves -> party disbanded, back in the lobby", await _wait(func(): return not net.is_active() and flow.state == MetaFlow.State.MAIN_MENU, 25.0), str(flow.state))
	await _frames(20)
	# ---- part 2: Bob leads (one-click 邀请 in the lobby friend list)
	await _wait(func(): return not OS.is_process_running(_pids[_pids.size() - 1]), 15.0)
	_spawn_alice("member")
	ok("alice (member) online", await _wait(func(): return _flag("alice_member_online"), 20.0))
	ok("Alice online again", await _wait(func(): return bool(bob.status_of(alice_store.my_code).get("on", false)), 10.0))
	await _frames(6)
	menu = flow._screen as MetaMainMenu
	var ib = menu.find_child("InviteFriend_" + alice_store.my_code, true, false) as Button if menu != null else null
	ok("lobby friend row has 邀请", ib != null and not ib.disabled)
	await _shot("大厅好友列表_邀请")
	ib.pressed.emit()
	ok("one click creates the party and invites", await _wait(func(): return _flag("alice_got_invite"), 25.0), _read("alice_got_invite"))
	ok("Alice joins my party", await _wait(func(): return net.is_host() and net.party and net.human_count() == 2, 25.0), _read("alice_joined"))
	ok("Alice joined as a party member", await _wait(func(): return _read("alice_joined").ends_with("|true"), 10.0), _read("alice_joined"))
	await _frames(10)
	menu = flow._screen as MetaMainMenu
	ok("leader's 5v5 button says 组队匹配", menu != null and menu._play5_btn.text == "组队匹配" and not menu._play5_btn.disabled)
	ok("practice disabled while grouped", menu != null and menu._practice_btn.disabled)
	ok("friend row shows 队友 (no 邀请)", await _wait(func(): return flow._screen is MetaMainMenu and flow._screen.find_child("InviteFriend_" + alice_store.my_code, true, false) == null, 10.0))
	await _shot("组队大厅_队长")
	menu.open_modes()
	await _frames(4)
	await _shot("组队模式选择")
	menu._play5_btn.pressed.emit()
	ok("leader's queue (finds the match itself)", await _wait(func(): return flow.state == MetaFlow.State.QUEUE and (flow._screen as MetaQueueScreen).auto_find, 5.0), str(flow.state))
	ok("queue -> hero select for everyone", await _wait(func(): return flow.state == MetaFlow.State.NET_LOBBY, 20.0), str(flow.state))
	net.draft_time_scale = 30.0
	if my_hero == "" or my_hero == "harold":
		my_hero = "bram"
	net.set_my_hero(my_hero)
	await _frames(4)
	(flow._screen.find_child("LockButton", true, false) as MetaButton).pressed.emit()
	ok("5v5 party: spell phase after everyone locked", await _wait(func(): return str(net.draft_state.get("phase", "")) == "spells", 20.0), str(net.draft_state.get("phase", "")))
	await _shot("组队匹配_换召唤师技能")
	ok("leader's match starts", await _wait(func(): return flow.state in [MetaFlow.State.LOADING, MetaFlow.State.IN_MATCH], 20.0))
	cfg = flow._config
	ok("5v5 party config", str(cfg.get("mode", "")) == "5v5" and bool(cfg.get("party", false)))
	ok("Alice got the config on team 0", await _wait(func(): return _flag("alice_cfg"), 15.0))
	var acfg = JSON.parse_string(_read("alice_cfg"))
	var a_me = (acfg.get("players", []) as Array).filter(func(p): return bool(p["is_player"])) if acfg is Dictionary else []
	ok("Alice is her own player on team 0", a_me.size() == 1 and int(a_me[0]["team"]) == 0 and str(a_me[0]["name"]) == "Alice")
	ok("bot names unique / fit / clean (5v5)", _bot_names_ok(cfg.get("players", [])) == "", _bot_names_ok(cfg.get("players", [])))
	# after the result screen the party stays together
	await _frames(30)
	flow._result_shown = true
	flow.cleanup_match()
	flow.goto_menu()
	await _frames(10)
	ok("party survives the match (leader)", net.in_party() and net.human_count() == 2 and str(net.party_info.get("phase", "")) == "idle" and net.state == "lobby")
	ok("AI seats open again", net.roster.filter(func(e): return e["kind"] == "bot").is_empty())
	ok("member back to 组队 too", await _wait(func(): return _flag("alice_idle"), 15.0), _read("alice_idle"))
	_set_flag("stop_member")
	ok("member leaving updates the party", await _wait(func(): return net.human_count() == 1, 20.0), str(net.human_count()))
	flow.leave_party()
	await _frames(10)
	ok("leader can disband", not net.is_active() and flow.state == MetaFlow.State.MAIN_MENU)
	# cleanup
	bob.stop()
	await _frames(20)
	for pid in _pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	srv.stop()
	for a in ["lead", "member"]:
		if FileAccess.file_exists(DIR + "/alice_%s.log" % a):
			for line in FileAccess.get_file_as_string(DIR + "/alice_%s.log" % a).split("\n"):
				if line.contains("SCRIPT ERROR"):
					ok("alice %s log clean" % a, false, line)
	print("party_test: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(0 if fails == 0 else 1)
