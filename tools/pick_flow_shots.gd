extends SceneTree
## Champion select evidence shots (匹配 hidden enemy picks, 排位 ban phase / first-pick side, loading screen spells, scoreboard):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 --script res://tools/pick_flow_shots.gd -- --out=DIR [--tag=1280x720]
var out := "build/shots/pick_flow"
var tag := ""
const PROF := "user://pick_flow_shots_profile.json"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			tag = "_" + a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _snap(name: String) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg("%s/%s%s.jpg" % [out, name, tag], 0.9)
	print("shot ", name)


func _host() -> Control:
	var host = Control.new()
	host.theme = MetaUI.theme()
	MetaUI.fill(host)
	root.add_child(host)
	return host


func _profile() -> ProfileStore:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	var p = ProfileStore.new(PROF, false)
	p.data["gold"] = 60000
	for id in MetaData.hero_ids().slice(0, 12):
		p.buy_hero(id)
	return p


func _run() -> void:
	# 1. 匹配: midway, teammates visible, enemies hidden
	var host = _host()
	var s = MetaDraftScreen.new()
	s.profile = _profile()
	s.lobby = MatchBuilder.make_lobby("5v5", 2468, "无名旅人")
	host.add_child(s)
	await _frames(3)
	for _i in range(40):
		s._process(0.25)
	s._on_pick_hero(s.profile.owned_ids()[0])
	await _snap("01_匹配_只看得到队友")
	for _i in range(200):
		if s._spell_phase:
			break
		s._process(0.25)
	for _i in range(12):
		s._process(0.25)
	await _snap("01b_匹配_全员锁定后15秒换召唤师技能")
	for _i in range(200):
		if s._finished:
			break
		s._process(0.25)
	var cfg: Dictionary = MatchBuilder.finalize(s.lobby)
	host.queue_free()
	await _frames(2)
	# 2. loading screen of that match: both teams + spells
	host = _host()
	var l = MetaLoadingScreen.new()
	l.profile = _profile()
	l.config = cfg
	host.add_child(l)
	await _frames(30)
	await _snap("02_加载界面_双方英雄和召唤师技能")
	host.queue_free()
	await _frames(2)
	# 3./4. ranked: tier 4 (3 bans) ban phase on the player's turn, then pick phase; tier 8 (5 bans)
	for tier in [4, 8]:
		host = _host()
		var r = MetaRankedDraftScreen.new()
		r.profile = _profile()
		var lobby = MatchBuilder.make_lobby("ranked", 1357 + tier, "无名旅人")
		lobby["ranked"] = {"tier": tier, "div": 1, "stars": 2, "points": 0}
		r.lobby = lobby
		host.add_child(r)
		await _frames(3)
		r.time_scale = 8.0
		var n = 0
		while not (r._is_my_turn() and r._current_kind() == "ban") and n < 3000:
			await process_frame
			n += 1
		r.time_scale = 0.0
		await _snap("03_排位_禁用阶段_段位%d" % tier)
		r.time_scale = 8.0
		n = 0
		while not (r._current_kind() == "pick" and r._cur >= r._turns.size() - 5) and n < 6000:
			if r._is_my_turn() and not r._player_locked:
				if r._current_kind() == "ban":
					for id in MetaData.hero_ids():
						if not r._is_banned(id) and not r._owned.has(id):
							r._on_pick_hero(id)
							break
				else:
					for id in r._owned:
						if r._pick_err(id) == "":
							r._on_pick_hero(id)
							break
				r._on_lock()
			await process_frame
			n += 1
		r.time_scale = 0.0
		await _snap("04_排位_选人阶段_段位%d" % tier)
		host.queue_free()
		await _frames(2)
	# 6. 联机房间 / 组队选人: portrait cards and seat portraits
	for kind in ["room", "party_5v5", "party_ranked"]:
		host = _host()
		var ns = NetSession.new()
		root.add_child(ns)
		ns.roster = []
		var ids = MetaData.hero_ids()
		for slot in range(10):
			var human = slot in [0, 1, 6] if kind == "room" else slot in [0, 1]
			ns.roster.append({"slot": slot, "team": slot / 5, "kind": "human" if human else "bot", "peer": slot + 1 if human else 0,
				"name": ["无名旅人", "Alice", "月下独酌", "凉风君", "YY666", "小馄饨", "Kiko", "可乐加冰", "小土豆", "ahua233"][slot],
				"hero": (str(ids[slot * 2]) if human else "") if kind == "room" else "", "ready": slot == 1, "ping": 40, "ai_level": "normal"})
		ns.my_slot = 0
		if kind != "room":
			ns.party = true
			ns.party_info = {"phase": "pick", "mode": "ranked" if kind == "party_ranked" else "5v5", "map": "classic"}
			var d = PartyDraft.new()
			d.setup(str(ns.party_info["mode"]), 3, 4242, ns.roster)
			for _i in range(60 if kind == "party_ranked" else 30):
				d.tick(0.5)
				if kind == "party_5v5" and d.phase == "pick":
					d.act(1, "select", str(ids[3]))
			d.act(0, "select", str(ids[5]))
			ns.draft_state = d.state_for(0)
		var scr = MetaNetLobbyScreen.new()
		scr.profile = _profile()
		scr.session = ns
		host.add_child(scr)
		await _frames(6)
		await _snap("06_%s_英雄头像" % {"room": "联机房间", "party_5v5": "组队匹配", "party_ranked": "组队排位"}[kind])
		host.queue_free()
		ns.queue_free()
		await _frames(2)
	# 5. scoreboard with spells
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var acfg: Dictionary = arena._default_config("harold")
	acfg["seed"] = 7
	arena.start(acfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(30)
	hud._events.force_scoreboard = true
	await _frames(10)
	await _snap("05_战绩面板_召唤师技能")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	quit(0)
