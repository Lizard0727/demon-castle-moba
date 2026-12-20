class_name MetaFlow
extends Node
## Out-of-match flow state machine:
## MAIN_MENU -> (PRACTICE_SETUP | QUEUE -> MATCH_FOUND) -> DRAFT -> LOADING -> IN_MATCH -> RESULT -> MAIN_MENU.
## Also hosts HEROES / HISTORY / PROFILE sub-screens and the shared SettingsPanel.
## Match nodes (Arena + Hud) are created exactly like the legacy main.gd did and parented to `host`.
## Debug launch: pass `-- --result-demo[=lose]` or `-- --meta-demo=<menu|heroes|queue|found|draft|loading|practice|history|profile|settings|mailbox|ranked_queue|ranked_draft|ranked_result|ranked_promo|ranked_lose|ranked_demote>`.

enum State { MAIN_MENU, PRACTICE_SETUP, HEROES, HISTORY, PROFILE, QUEUE, MATCH_FOUND, DRAFT, LOADING, IN_MATCH, RESULT, NET_MENU, NET_LOBBY, MAILBOX, UPDATE, EVENTS, TITLE, RUNES }

signal state_changed(state: int)

var profile: ProfileStore
var _queue_map: String = "classic"   # map chosen on the queue screen
var state: int = State.MAIN_MENU
## Node that receives the Arena and Hud (defaults to this node's parent, like the old main.gd).
var host: Node = null
## Launch with the title screen (点击开始, then loading in place) before the lobby. main.gd turns this on;
## tests and tools that create MetaFlow directly start on the lobby as before.
var show_intro: bool = false

var _layer: CanvasLayer
var _root: Control
var _screen: MetaScreen = null
var _audio: AudioFx
var _settings: SettingsPanel
var _fps_layer: CanvasLayer
var _fps_label: Label
var _mode: String = "5v5"
var _overrides: Dictionary = {}
var _config: Dictionary = {}
var _arena: Node = null
var _hud: Node = null
var _result_shown: bool = false
var _found: MetaMatchFound = null
var _net: NetSession = null           # online play (src/net/*, docs/netplay.md)
var _net_host: NetHost = null
var _online: bool = false
var _updater: Updater = null          # update check (src/core/updater.gd, docs/updates.md)
var _presence: PresenceClient = null  # friends / presence / invites over the relay (src/net/presence_client.gd)
var _party_flow: bool = false         # 组队: we created or joined a party (docs/netplay.md "Party")
var _party_joining: bool = false      # accepted an invite, waiting for the party host's welcome
var _party_invites: Array = []        # friend codes to invite once the new party's room code exists
var _party_view: bool = false         # the current screen is the party queue / hero select
var _party_inviter: String = ""       # name on the accepted invite (the roster arrives after the welcome)


func _ready() -> void:
	if host == null:
		host = get_parent() if get_parent() != null else self
	Settings.apply_all()
	if TouchMode.enabled():
		add_child(TouchHelper.new())
	profile = ProfileStore.shared()
	_audio = AudioFx.new()
	add_child(_audio)
	MetaUI.audio = _audio
	_route_audio()
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)
	_root = Control.new()
	_root.theme = MetaUI.theme()
	MetaUI.fill(_root)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)
	var base = ColorRect.new()
	base.color = MetaUI.BG
	MetaUI.fill(base)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(base)
	_settings = SettingsPanel.new()
	_root.add_child(_settings)
	_fps_layer = CanvasLayer.new()
	_fps_layer.layer = 128
	add_child(_fps_layer)
	_fps_label = MetaUI.label("", 14, Color(0.7, 1.0, 0.7), HORIZONTAL_ALIGNMENT_RIGHT)
	_fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.anchor_left = 1.0
	_fps_label.anchor_right = 1.0
	_fps_label.offset_left = -110
	_fps_label.offset_right = -8
	_fps_label.offset_top = 4
	_fps_layer.add_child(_fps_label)
	_updater = Updater.new()
	_updater.name = "Updater"
	add_child(_updater)
	_updater.update_found.connect(_on_update_found)
	_updater.mails_received.connect(_on_remote_mails)
	_updater.events_received.connect(_on_remote_events)
	_updater.check_finished.connect(func(_f): _refresh_update_dot())
	_settings.open_update.connect(func():
		_settings.close()
		if state == State.MAIN_MENU:
			open_update())
	Mailbox.on_launch(profile)   # update compensation / welcome mail (docs/mailbox.md)
	LiveEvents.on_launch(profile)   # event clock + opening mail of running events (docs/events.md)
	if not _handle_debug_args():
		if show_intro:
			open_title()
		else:
			goto_menu()


func _process(_delta: float) -> void:
	var show = bool(Settings.get_value("show_fps"))
	_fps_label.visible = show
	if show:
		_fps_label.text = "FPS %d" % int(Engine.get_frames_per_second())


func _route_audio() -> void:
	for c in _audio.get_children():
		if c is AudioStreamPlayer and AudioServer.get_bus_index("SFX") != -1:
			(c as AudioStreamPlayer).bus = "SFX"


func _start_menu_music() -> void:
	_audio.set_music_state("lobby")


## Music follows the flow: menus = lobby, queue/draft/loading = prep, match = (arena plays its own), result = result.
func _music_for_state(s: int) -> String:
	match s:
		State.QUEUE, State.MATCH_FOUND, State.DRAFT, State.LOADING:
			return "prep"
		State.IN_MATCH:
			return "off"
		State.RESULT:
			return "result"
	return "lobby"


func _set_state(s: int) -> void:
	state = s
	_audio.set_music_state(_music_for_state(s))
	state_changed.emit(s)


## Swaps the active screen (the old one is freed; the new one fades in).
func _show(screen: MetaScreen) -> void:
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
	_screen = screen
	screen.profile = profile
	_root.add_child(screen)
	_root.move_child(screen, 1)   # keep SettingsPanel and overlays on top of screens
	MetaUI.fade_in(screen, 0.22)


# ----------------------------------------------------------------------------- menu

## Returns to the main menu.
func goto_menu() -> void:
	_layer.visible = true
	_start_menu_music()
	_party_view = false
	var m = MetaMainMenu.new()
	m.presence = presence_client()
	m.party = _net_session()
	m.invite_friend.connect(party_invite)
	m.leave_party.connect(leave_party)
	m.create_room.connect(net_create_room)
	m.join_room.connect(net_join_room)
	m.play_5v5.connect(func(): start_queue("5v5"))
	m.play_practice.connect(open_practice)
	m.play_online.connect(open_net_menu)
	m.open_friends.connect(func(): open_friends())
	m.play_ranked.connect(start_ranked)
	m.open_heroes.connect(open_heroes)
	m.open_history.connect(open_history)
	m.open_profile.connect(open_profile)
	m.open_runes.connect(func(): open_runes())
	m.open_mailbox.connect(open_mailbox)
	m.open_events.connect(func(): open_events())
	m.open_update.connect(func(): open_update())
	m.open_settings.connect(func(): _settings.open())
	m.quit_game.connect(func(): get_tree().quit())
	_show(m)
	_set_state(State.MAIN_MENU)
	if in_party():
		presence_client().set_status("party", _net.room_code)
	else:
		presence_client().set_status("menu")
	if _updater != null and _updater.auto_enabled():
		_updater.check()   # at start and on returning to the menu, at most every update_config.check_interval_sec


## Title screen at launch: 点击开始 loads the game data and menu art in place, then opens the lobby.
func open_title() -> void:
	_layer.visible = true
	var s = MetaTitleScreen.new()
	s.enter_game.connect(goto_menu)
	_show(s)
	_set_state(State.TITLE)


## Lobby mode picker -> 联机对战 -> 创建房间: opens the 联机 screen and creates a room there with its defaults, so
## status, errors and the room lobby hand-off stay in one place.
func net_create_room() -> void:
	open_net_menu()
	if _screen is MetaNetMenuScreen:
		(_screen as MetaNetMenuScreen).create_room_now()


## Lobby mode picker -> 联机对战 -> 输入房间码加入: same as typing the code on the 联机 screen.
func net_join_room(code: String) -> void:
	open_net_menu()
	if _screen is MetaNetMenuScreen:
		(_screen as MetaNetMenuScreen).join_room_now(code)


## The launch check found a newer build: open the 更新 screen on it (same screen as the menu button).
func _on_update_found(info: Dictionary) -> void:
	if state != State.MAIN_MENU:
		return
	open_update(info)


## 更新 screen (src/meta/screens/update_screen.gd, docs/updates.md); `info` = a fetched manifest (default: the last one).
func open_update(info: Dictionary = {}) -> void:
	var s = MetaUpdateScreen.new()
	s.updater = _updater
	s.info = info
	s.back_requested.connect(goto_menu)
	_show(s)
	_set_state(State.UPDATE)


func _refresh_update_dot() -> void:
	if _screen is MetaMainMenu:
		(_screen as MetaMainMenu).refresh_update_dot()


func open_heroes(select_id: String = "") -> void:
	var s = MetaHeroScreen.new()
	s.initial_hero = select_id
	s.back_requested.connect(goto_menu)
	_show(s)
	_set_state(State.HEROES)


func open_history() -> void:
	var s = MetaHistoryScreen.new()
	s.back_requested.connect(goto_menu)
	s.open_match.connect(func(entry: Dictionary):
		var res: Dictionary = entry.get("result", {})
		var r = MetaResultScreen.new()
		r.result = MatchBuilder.normalize_result(res, {"players": res.get("players", []), "player_slot": res.get("player_slot", 0), "mode": entry.get("mode", "5v5")})
		r.review = true
		r.rank_change = entry.get("rank", {})
		r.to_lobby.connect(open_history)
		_show(r)
		_set_state(State.RESULT))
	_show(s)
	_set_state(State.HISTORY)


## 信箱: mail list / detail / claim (src/meta/screens/mailbox_screen.gd, docs/mailbox.md).
func open_mailbox() -> void:
	var s = MetaMailboxScreen.new()
	s.back_requested.connect(goto_menu)
	_show(s)
	_set_state(State.MAILBOX)


## 活动 hub (src/meta/screens/event_screen.gd, docs/events.md).
func open_events(event_id: String = "") -> void:
	var s = MetaEventScreen.new()
	s.event_id = event_id
	s.back_requested.connect(goto_menu)
	s.open_hero.connect(func(id): open_heroes(id))
	_show(s)
	_set_state(State.EVENTS)


## Events from the update manifest (Updater.events_received): validated + stored in the profile, then the menu dot refreshes.
func _on_remote_events(raw: Array) -> void:
	var r = LiveEvents.merge_remote(profile, raw)
	if not (r["added"] as Array).is_empty() and _screen is MetaMainMenu:
		(_screen as MetaMainMenu).refresh()


## Mails from the update manifest (Updater.mails_received): merged through the whitelist, then the badge / list refresh.
func _on_remote_mails(raw: Array) -> void:
	var r = Mailbox.merge_remote(profile, raw)
	if (r["added"] as Array).is_empty():
		return
	if _screen is MetaMainMenu:
		MetaUI.toast(_root, "收到 %d 封新邮件（信箱）" % (r["added"] as Array).size(), MetaUI.GOLD_HI)


## 铭文徽记 (src/meta/screens/rune_screen.gd, src/meta/runes.gd).
func open_runes(lane: String = "") -> void:
	var s = MetaRuneScreen.new()
	if lane != "":
		s.lane = lane
	s.back_requested.connect(goto_menu)
	_show(s)
	_set_state(State.RUNES)


func open_profile() -> void:
	var s = MetaProfileScreen.new()
	s.back_requested.connect(goto_menu)
	_show(s)
	_set_state(State.PROFILE)


func open_practice() -> void:
	if in_party():
		if _party_others() > 0 or not _net.is_host():
			MetaUI.toast(_root, "组队中不能练习，先离开队伍", MetaUI.CREAM)
			return
		_net.leave()
		_party_flow = false
	var s = MetaPracticeScreen.new()
	s.back_requested.connect(goto_menu)
	s.start_requested.connect(func(ov: Dictionary): start_draft("practice", ov))
	_show(s)
	_set_state(State.PRACTICE_SETUP)


# ----------------------------------------------------------------------------- online (peer-to-peer)

func _net_session() -> NetSession:
	if _net == null:
		_net = NetSession.shared(get_tree())
		_net.auto_learn = bool(Settings.get_value("auto_learn"))
		_net.connected_ok.connect(_on_net_connected)
		_net.connect_failed.connect(_on_net_connect_failed)
		_net.party_changed.connect(_on_party_changed)
		_net.room_phase.connect(func(t: String):
			if _screen is MetaNetMenuScreen:
				(_screen as MetaNetMenuScreen).set_status(t, MetaUI.GOLD_HI))
		_net.room_ready.connect(func(_c: String):
			if _net.party:
				_on_party_room_ready()
			elif state == State.NET_MENU:
				open_net_lobby())
		_net.room_failed.connect(func(m: String):
			if _party_flow and not _net.is_active():
				_party_flow = false
				_party_invites.clear()
				MetaUI.toast(_root, "无法创建队伍：" + m, MetaUI.RED)
				if state == State.MAIN_MENU:
					goto_menu()
			if _screen is MetaNetMenuScreen:
				(_screen as MetaNetMenuScreen).set_busy(false)
				(_screen as MetaNetMenuScreen).set_status(m, MetaUI.RED))
		_net.session_closed.connect(_on_net_closed)
		_net.match_starting.connect(_on_net_match_starting)
	return _net


## 联机对战: create / join form.
func open_net_menu() -> void:
	_online = false
	var net = _net_session()
	net.leave()
	_party_flow = false
	_party_joining = false
	_party_view = false
	var s = MetaNetMenuScreen.new()
	s.default_name = profile.account_name() if profile != null else "玩家"
	s.back_requested.connect(goto_menu)
	s.host_requested.connect(func(nm: String, port: int, mp: String):
		var err = net.host(port, nm, mp)
		if err != "":
			s.set_status(err, MetaUI.RED)
		else:
			if profile != null:
				profile.set_last_map(mp)
			open_net_lobby())
	s.join_requested.connect(func(nm: String, ip: String, port: int):
		var err = net.join(ip, port, nm)
		if err != "":
			s.set_status(err, MetaUI.RED)
		else:
			s.set_busy(true)
			s.set_status("正在连接 %s:%d …" % [ip.strip_edges(), port], MetaUI.GOLD_HI))
	s.host_room_requested.connect(func(nm: String, port: int, mp: String):
		var err = net.host_room(port, nm, mp)
		if err != "":
			s.set_status(err, MetaUI.RED)
			return
		s.set_busy(true)
		s.set_status("正在创建房间 …", MetaUI.GOLD_HI)
		if profile != null:
			profile.set_last_map(mp))
	s.diag_requested.connect(func(): NetDiagPanel.open(_root, net.diag))
	s.friends_requested.connect(func(): open_friends())
	s.relay_changed.connect(func():
		var p = presence_client()
		p.stop()
		p.start())
	s.join_room_requested.connect(func(nm: String, code: String):
		var err = net.join_room(code, nm)
		if err != "":
			s.set_status(err, MetaUI.RED)
		else:
			s.set_busy(true)
			s.set_status("连接信令服务器 …", MetaUI.GOLD_HI))
	_show(s)
	_set_state(State.NET_MENU)
	if _presence != null:
		_presence.set_status("menu")


func open_net_lobby() -> void:
	var net = _net_session()
	var s = MetaNetLobbyScreen.new()
	s.session = net
	s.leave_requested.connect(func():
		net.leave()
		open_net_menu())
	s.back_requested.connect(func(): s.leave_requested.emit())
	s.invite_requested.connect(func(): open_friends(net.room_code, net.room_password))
	s.diag_requested.connect(func(): NetDiagPanel.open(_root, net.diag))
	_show(s)
	_set_state(State.NET_LOBBY)
	presence_client().set_status("party", net.room_code)


# ----------------------------------------------------------------------------- friends / invites

## The shared PresenceClient, started on first use (no-op without a relay: the friend list is then local only).
func presence_client() -> PresenceClient:
	if _presence == null:
		_presence = PresenceClient.shared(get_tree())
		_presence.display_name = profile.account_name() if profile != null else "玩家"
		_presence.invite_received.connect(_on_invite)
		_presence.request_received.connect(func(_fc: String, nm: String):
			MetaUI.toast(_root, "%s 请求加你为好友（好友 → 同意）" % (nm if nm != "" else "玩家"), MetaUI.GOLD_HI))
		_presence.notice.connect(func(t: String):
			if _root.get_node_or_null("FriendsPanel") == null:
				MetaUI.toast(_root, t, MetaUI.CREAM))
	if not _presence.started():
		_presence.start()
	return _presence


## 好友 panel; with a room code it is the 邀请好友 view (邀请 buttons, 复制邀请).
func open_friends(p_room: String = "", p_pass: String = "") -> FriendsPanel:
	var old = _root.get_node_or_null("FriendsPanel")
	if old != null:
		old.queue_free()
		old.name = "FriendsPanelOld"
	var fp = FriendsPanel.new()
	fp.presence = presence_client()
	fp.room_code = p_room
	fp.room_pass = p_pass
	fp.party_room = _net.room_code if in_party() else ""
	_root.add_child(fp)
	fp.build()
	fp.join_requested.connect(func(code: String, pw: String): join_invited_room(code, pw))
	fp.party_invite_requested.connect(party_invite)
	return fp


func _on_invite(inv: Dictionary) -> void:
	if state in [State.IN_MATCH, State.LOADING, State.DRAFT, State.MATCH_FOUND, State.QUEUE] or _party_view:
		presence_client().reply_invite(str(inv.get("from", "")), false)
		MetaUI.toast(_root, "%s 邀请你加入房间（对局中，已自动拒绝）" % str(inv.get("name", "好友")), MetaUI.DIM)
		return
	var old = _root.get_node_or_null("InvitePopup")
	if old != null:
		(old as InvitePopup).answer(false)
		old.name = "InvitePopupOld"
	var pop = InvitePopup.show_for(_root, inv)
	pop.answered.connect(func(ok: bool):
		presence_client().reply_invite(str(inv.get("from", "")), ok)
		if ok:
			join_invited_room(str(inv.get("code", "")), str(inv.get("pass", "")))
			_party_inviter = str(inv.get("name", "")))


## Leaves whatever online session is open and joins `code` by room code (invite / friend's 加入). A 组队 party keeps
## us on the lobby (party box); a custom 联机房间 opens the room screen as before.
func join_invited_room(code: String, p_pass: String = "") -> void:
	var fp = _root.get_node_or_null("FriendsPanel")
	if fp != null:
		fp.queue_free()
	var net = _net_session()
	net.leave()
	_party_flow = false
	_party_view = false
	if state != State.MAIN_MENU:
		goto_menu()
	var nm = profile.account_name() if profile != null else "玩家"
	var err = net.join_room(code, nm, p_pass)
	if err != "":
		MetaUI.toast(_root, err, MetaUI.RED)
		return
	_party_joining = true
	MetaUI.toast(_root, "正在加入好友的队伍 …", MetaUI.GOLD_HI)
	if _screen is MetaMainMenu:
		(_screen as MetaMainMenu)._refresh_party()


func _on_net_connected() -> void:
	if _party_joining:
		_party_joining = false
		if _net.party:
			_party_flow = true
			_net.set_my_party_info(_party_rank_info())
			presence_client().set_status("party", _net.room_code)
			MetaUI.toast(_root, "已加入 %s 的队伍" % _party_inviter if _party_inviter != "" else "已加入队伍", MetaUI.GREEN)
			_party_inviter = ""
			if state == State.MAIN_MENU:
				goto_menu()
			_on_party_changed()       # the party may already be past "idle"
		else:
			open_net_lobby()          # an invite into a custom 联机房间
		return
	if state == State.NET_MENU:
		open_net_lobby()


# ----------------------------------------------------------------------------- 组队 (party)
# One-click party like big 5v5 clients: 邀请 on a lobby friend row creates a party (a room-code room, NetSession.party)
# and invites; the friend's popup -> 接受 joins it and stays in the lobby. The leader's 5v5 匹配 / 排位赛 then queues
# the whole party: everyone sees the queue, then hero select (MetaNetLobbyScreen in party mode) with the party on team
# 0 and player-like AI names elsewhere; after the result screen the party stays together.

func in_party() -> bool:
	return _net != null and _net.in_party()


func _party_others() -> int:
	return _net.human_count() - 1 if in_party() else 0


## Ranked info sent to the party host: may I play 排位, and my tier (opponents scale with the best tier).
func _party_rank_info() -> Dictionary:
	if profile == null:
		return {"ok": true, "tier": 0, "text": ""}
	var st = profile.ranked_state()
	return {"ok": bool(profile.ranked_gate()["ok"]), "tier": int(st["tier"]), "text": Ranked.rank_title(st)}


## 邀请 (lobby friend row / friends panel): invites `fc` into my party, creating it first when needed.
func party_invite(fc: String) -> void:
	var p = presence_client()
	if not p.online:
		MetaUI.toast(_root, "没有连接好友服务，无法邀请", MetaUI.RED)
		return
	var net = _net_session()
	if net.is_active() and net.room_code != "":
		if p.invite(fc, net.room_code, net.room_password):
			MetaUI.toast(_root, "已邀请 %s" % _friend_label(fc), MetaUI.GREEN)
		return
	if _party_flow and net.party:
		if not _party_invites.has(fc):
			_party_invites.append(fc)    # party room still being created
		return
	var err = net.host_party(profile.account_name() if profile != null else "玩家", profile.last_map() if profile != null else "classic")
	if err != "":
		MetaUI.toast(_root, "无法创建队伍：" + err, MetaUI.RED)
		return
	_party_flow = true
	_party_invites = [fc]       # sent once the room code exists (_on_party_room_ready); the party box says 正在创建队伍
	if _screen is MetaMainMenu:
		(_screen as MetaMainMenu)._refresh_party()


func _friend_label(fc: String) -> String:
	var nm = presence_client().store.friend_name(fc)
	return nm if nm != "" else fc


func _on_party_room_ready() -> void:
	_net.set_my_party_info(_party_rank_info())
	presence_client().set_status("party", _net.room_code)
	var sent = []
	for fc in _party_invites:
		if presence_client().invite(str(fc), _net.room_code, _net.room_password):
			sent.append(_friend_label(str(fc)))
	_party_invites.clear()
	if not sent.is_empty():
		MetaUI.toast(_root, "已邀请 %s" % "、".join(sent), MetaUI.GREEN)
	if _screen is MetaMainMenu:
		(_screen as MetaMainMenu)._refresh_party()


## 离开 (party box): members leave, the leader disbands (members are told and stay in their lobby).
func leave_party() -> void:
	if _net != null:
		_net.leave()
	_party_flow = false
	_party_joining = false
	_party_invites.clear()
	goto_menu()


## Host broadcast of the party phase: queue / pick screens follow it on every member.
func _on_party_changed() -> void:
	if not in_party():
		return
	var ph = str(_net.party_info.get("phase", "idle"))
	match ph:
		"queue":
			if not (_party_view and state == State.QUEUE):
				_open_party_queue()
		"pick":
			if not (_party_view and state == State.NET_LOBBY):
				_open_party_pick()
		"idle":
			if _party_view:
				goto_menu()
				if not _net.is_host():
					MetaUI.toast(_root, "队长取消了匹配", MetaUI.CREAM)


func _party_names() -> String:
	var out = []
	for e in _net.humans():
		out.append(str(e["name"]))
	return "队伍：" + "、".join(out)


func _open_party_queue() -> void:
	_mode = str(_net.party_info.get("mode", "5v5"))
	var q = MetaQueueScreen.new()
	q.mode_text = "组队 · " + ("排位赛 · 5v5" if _mode == "ranked" else "5v5 匹配对战")
	q.map_id = _net.map_id
	q.party_line = _party_names()
	q.party_size = _net.human_count()
	q.auto_find = _net.is_host()
	q.show_map = _net.is_host()
	q.cancel_text = "取消排队" if _net.is_host() else "离开队伍"
	q.map_changed.connect(func(id: String):
		_net.host_set_map(id)
		if profile != null:
			profile.set_last_map(id))
	var cancel = func():
		if _net.is_host():
			_net.party_reset()
			goto_menu()
		else:
			leave_party()
	q.cancelled.connect(cancel)
	q.back_requested.connect(cancel)
	q.match_found.connect(_on_party_found)
	_show(q)
	_party_view = true
	_set_state(State.QUEUE)


## Leader's queue found the match: AI fill the other slots (排位: scaled to the party's best tier), hero select.
func _on_party_found() -> void:
	if not in_party() or not _net.is_host():
		return
	var seed_value = randi()
	var levels = {}
	if str(_net.party_info.get("mode", "")) == "ranked":
		var rng = RandomNumberGenerator.new()
		rng.seed = seed_value
		levels = Ranked.ai_levels_for(_net.party_top_tier(), rng, 0, MatchBuilder.TEAM_SIZE, 0)
	_net.party_pick(levels, seed_value)


func _open_party_pick() -> void:
	var s = MetaNetLobbyScreen.new()
	s.session = _net
	var back = func():
		if _net.is_host():
			_net.party_reset()
			goto_menu()
		else:
			leave_party()
	s.leave_requested.connect(back)
	s.back_requested.connect(back)
	_show(s)
	_party_view = true
	_set_state(State.NET_LOBBY)
	presence_client().set_status("party", _net.room_code)


## The rank snapshot a ranked match carries (reward multiplier, history), from MY profile.
func _ranked_snapshot() -> Dictionary:
	var st = profile.ranked_state()
	return {"tier": int(st["tier"]), "div": int(st["div"]), "stars": int(st["stars"]), "points": int(st["points"]),
		"season": int(st["season"]), "shield": bool(st["shield_armed"]), "bans_per_team": 0}


func _on_net_connect_failed(reason: String) -> void:
	if _screen is MetaNetMenuScreen:
		(_screen as MetaNetMenuScreen).set_busy(false)
		(_screen as MetaNetMenuScreen).set_status(reason, MetaUI.RED)
	else:
		MetaUI.toast(_root, reason, MetaUI.RED)


func _on_net_closed(reason: String) -> void:
	if _party_flow or _party_joining:
		_party_flow = false
		_party_joining = false
		_party_view = false
		if state in [State.IN_MATCH, State.LOADING]:
			cleanup_match()
		if state != State.RESULT:
			goto_menu()
		MetaUI.toast(_root, "队伍已解散（%s）" % reason, MetaUI.RED)
		return
	if state in [State.IN_MATCH, State.LOADING, State.NET_LOBBY]:
		cleanup_match()
		open_net_menu()
		if _screen is MetaNetMenuScreen:
			(_screen as MetaNetMenuScreen).set_status(reason, MetaUI.RED)
		MetaUI.toast(_root, reason, MetaUI.RED)


func _on_net_match_starting(config: Dictionary) -> void:
	_online = true
	_party_view = false
	if bool(config.get("party", false)):
		_mode = str(config.get("mode", "5v5"))
		if _mode == "ranked" and profile != null:
			profile.ranked_sync_season()
			config["ranked"] = _ranked_snapshot()   # each member's own rank (their own stars move)
	start_loading(config)


# ----------------------------------------------------------------------------- queue -> draft -> loading

## Enters the matchmaking queue for a mode ("5v5").
func start_queue(mode: String) -> void:
	if _party_gate(mode):
		return
	_mode = mode
	_overrides = {}
	_queue_map = profile.last_map() if profile != null else "classic"
	var q = MetaQueueScreen.new()
	q.mode_text = "5v5 匹配对战"
	q.map_id = _queue_map
	q.map_changed.connect(func(id: String):
		_queue_map = id
		if profile != null:
			profile.set_last_map(id))
	q.cancelled.connect(goto_menu)
	q.back_requested.connect(goto_menu)
	q.match_found.connect(_on_match_found)
	_show(q)
	_set_state(State.QUEUE)


## 排位赛 (local, vs bots): the ranked queue; it shows the hero-ownership requirement instead when the gate fails (docs/ranked.md).
func start_ranked() -> void:
	if _party_gate("ranked"):
		return
	_mode = "ranked"
	_overrides = {}
	_queue_map = profile.last_map() if profile != null else "classic"
	profile.ranked_sync_season()
	var q = MetaRankedQueueScreen.new()
	q.mode_text = "排位赛 · 5v5"
	q.map_id = _queue_map
	q.map_changed.connect(func(id: String):
		_queue_map = id
		if profile != null:
			profile.set_last_map(id))
	q.cancelled.connect(goto_menu)
	q.back_requested.connect(goto_menu)
	q.open_heroes.connect(open_heroes)
	q.match_found.connect(_on_match_found)
	_show(q)
	_set_state(State.QUEUE)


## True when the party handled the request (leader with members -> party queue; member -> wait). A leader alone in
## an empty party just plays solo (the party is closed first).
func _party_gate(mode: String) -> bool:
	if _net != null and _net.party_creating():
		MetaUI.toast(_root, "队伍正在创建，请稍候", MetaUI.CREAM)
		return true
	if not in_party():
		return false
	if not _net.is_host():
		MetaUI.toast(_root, "等待队长 %s 开始" % _net.party_leader_name(), MetaUI.CREAM)
		return true
	if _party_others() == 0:
		_net.leave()          # nobody accepted yet: close the empty party and play solo
		_party_flow = false
		return false
	if mode == "ranked":
		var gate = profile.ranked_gate() if profile != null else {"ok": true}
		if not bool(gate["ok"]):
			MetaUI.toast(_root, str(gate["message"]), MetaUI.RED)
			return true
		var who = _net.party_rank_blocker()
		if who != "":
			MetaUI.toast(_root, "队友 %s 还不能参加排位赛（需要 Lv.%d、拥有 %d 位英雄）" % [who, int(Ranked.cfg().get("entry", {}).get("min_level", 1)), int(Ranked.cfg().get("entry", {}).get("min_owned", 4))], MetaUI.RED)
			return true
	var err = _net.party_queue(mode, profile.last_map() if profile != null else "")
	if err != "":
		MetaUI.toast(_root, err, MetaUI.RED)
	return true


## Ranked champion select: tier-scaled AI opponents, ban phase (tier dependent) and snake pick.
func start_ranked_draft() -> void:
	_mode = "ranked"
	var st = profile.ranked_state()
	var seed_value = randi()
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var levels = Ranked.ai_levels_for(int(st["tier"]), rng, int(st["loss_streak"]))
	var lobby = MatchBuilder.make_lobby("ranked", seed_value, profile.account_name(), {"map": _queue_map, "levels": levels})
	lobby["ranked"] = {"tier": int(st["tier"]), "div": int(st["div"]), "stars": int(st["stars"]), "points": int(st["points"]),
		"season": int(st["season"]), "shield": bool(st["shield_armed"]), "bans_per_team": Ranked.ban_count(int(st["tier"]))}
	var d = MetaRankedDraftScreen.new()
	d.lobby = lobby
	d.finished.connect(start_loading)
	d.back_requested.connect(goto_menu)
	_show(d)
	_set_state(State.DRAFT)


func _on_match_found() -> void:
	if not bool(MetaData.config().get("queue", {}).get("solo_accept", true)):
		# 单人排队不再弹「接受」：「已找到对局！」停留片刻后直接进入选人（组队排队本来就没有这一步）
		_set_state(State.MATCH_FOUND)
		await get_tree().create_timer(0.8).timeout
		if state != State.MATCH_FOUND:
			return
		if _mode == "ranked":
			start_ranked_draft()
		else:
			start_draft(_mode, {"map": _queue_map})
		return
	_set_state(State.MATCH_FOUND)
	_found = MetaMatchFound.new()
	_root.add_child(_found)
	_found.accepted.connect(func():
		_found.queue_free()
		_found = null
		if _mode == "ranked":
			start_ranked_draft()
		else:
			start_draft(_mode, {"map": _queue_map}))
	_found.declined.connect(func(reason: String):
		_found.queue_free()
		_found = null
		goto_menu()
		MetaUI.toast(_root, reason, MetaUI.RED))


## Opens champion select for `mode` with optional practice overrides.
func start_draft(mode: String, overrides: Dictionary = {}) -> void:
	_mode = mode
	_overrides = overrides
	var seed_value = randi()
	if profile != null:
		overrides = NewPlayer.protect_overrides(overrides, mode, int(profile.stats().get("matches", 0)), seed_value)
	var lobby = MatchBuilder.make_lobby(mode, seed_value, profile.account_name(), overrides)
	var d = MetaDraftScreen.new()
	d.lobby = lobby
	d.finished.connect(start_loading)
	d.back_requested.connect(goto_menu)
	_show(d)
	_set_state(State.DRAFT)


## Shows the loading screen for a finished MatchConfig, then starts the match.
## 铭文徽记: the local human brings the profile's runes (src/meta/runes.gd). Online clients get everyone's from the host.
func _add_player_runes(config: Dictionary) -> void:
	if profile == null or (_online and _net != null and _net.is_client()):
		return
	for p in config.get("players", []):
		if bool(p.get("is_player", false)) and not (p.get("runes", null) is Dictionary):
			p["runes"] = profile.rune_loadout()
	MatchBuilder.cap_bot_runes(config)   # bots: at most the player's lane rune level + 5 (all modes)


func start_loading(config: Dictionary) -> void:
	_config = config
	_add_player_runes(config)
	if _presence != null:
		_presence.set_status("game")
	var l = MetaLoadingScreen.new()
	l.config = config
	l.finished.connect(func(): start_match(config))
	_show(l)
	_set_state(State.LOADING)


# ----------------------------------------------------------------------------- match

## Creates Arena + Hud for a MatchConfig (same wiring as the legacy main.gd) and hides the menu UI.
func start_match(config: Dictionary) -> void:
	_config = config
	_result_shown = false
	_audio.set_music_state("off")
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
		_screen = null
	_layer.visible = false
	var as_client = _online and _net != null and _net.is_client()
	if not as_client:
		_add_player_runes(config)
	_arena = ClientArena.new() if as_client else load("res://src/gameplay/arena.gd").new()
	host.add_child(_arena)
	_arena.start(config)
	if _online and _net != null:
		if as_client:
			(_arena as ClientArena).attach_session(_net, 0)
		else:
			_net_host = NetHost.new()
			_arena.add_child(_net_host)
			_net_host.setup(_arena, _net)
	_hud = load("res://src/ui/hud.gd").new()
	host.add_child(_hud)
	_hud.setup(_arena)
	if _online:
		_hud.set_online(true)
		var ns = NetStatus.new()
		_hud.add_child(ns)
		ns.setup(_net, _arena)
	_hud.quit_requested.connect(func():
		cleanup_match()
		goto_menu())
	_arena.match_ended.connect(_on_match_ended)
	_set_state(State.IN_MATCH)


## Legacy entry (smoke test / old callers): starts a practice match with `hero_id` and random bots, skipping all menus.
func quick_start(hero_id: String) -> void:
	var lobby = MatchBuilder.make_lobby("practice", randi(), profile.account_name() if profile != null else "你")
	var taken = [[], []]
	lobby["players"][0]["hero"] = hero_id
	taken[0].append(hero_id)
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	for p in lobby["players"]:
		if bool(p["is_player"]):
			continue
		var h = MatchBuilder.pick_bot_hero(rng, taken[int(p["team"])])
		p["hero"] = h
		taken[int(p["team"])].append(h)
	start_match(MatchBuilder.finalize(lobby))


func _on_match_ended(raw) -> void:
	if _result_shown:
		return
	_result_shown = true
	var delay = float(MetaData.config().get("result", {}).get("delay_after_match", 2.5))
	await get_tree().create_timer(delay).timeout
	var result = MatchBuilder.normalize_result(raw, _config)
	if str(result.get("mode", "")) == "ranked":
		result["ranked"] = _config.get("ranked", {})   # rank snapshot at queue time (reward multiplier, history)
		result["bans"] = _config.get("bans", [[], []])
	var rewards = profile.add_rewards(result)
	_show_result(result, rewards)


func _show_result(result: Dictionary, rewards: Dictionary) -> void:
	_layer.visible = true
	var r = MetaResultScreen.new()
	r.result = result
	r.rewards = rewards
	r.again.connect(_on_again)
	r.to_lobby.connect(func():
		cleanup_match()
		goto_menu())
	_show(r)
	_set_state(State.RESULT)


func _on_again() -> void:
	var was_online = _online
	cleanup_match()
	if was_online:
		goto_menu()        # 组队: the party is still together in the lobby (leader queues again)
	elif _mode == "practice":
		open_practice()
	elif _mode == "ranked":
		start_ranked()
	else:
		start_queue(_mode)


## Frees the arena and HUD (safe to call when no match is running).
func cleanup_match() -> void:
	get_tree().paused = false
	if _online:
		_online = false
		if _net != null:
			if _net.in_party() and _result_shown and bool(_config.get("party", false)):
				if _net.is_host():
					_net.party_reset()    # keep the party: AI seats open again, everyone back to 组队
			else:
				_net.leave()
				_party_flow = false
	_net_host = null
	if _arena != null and is_instance_valid(_arena):
		_arena.queue_free()
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
	_arena = null
	_hud = null


# ----------------------------------------------------------------------------- debug

func _handle_debug_args() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--result-demo"):
			show_result_demo(not (a.find("lose") != -1 or a.find("defeat") != -1))
			return true
		if a.begins_with("--meta-demo="):
			return debug_open(a.get_slice("=", 1))
	return false


## Opens a screen directly for demos / screenshots.
func debug_open(screen_name: String) -> bool:
	match screen_name:
		"menu": goto_menu()
		"title": open_title()
		"heroes": open_heroes()
		"history": open_history()
		"profile": open_profile()
		"runes": open_runes()
		"mailbox": open_mailbox()
		"events": open_events()
		"practice": open_practice()
		"netmenu": open_net_menu()
		"queue": start_queue("5v5")
		"ranked_queue": start_ranked()
		"ranked_draft":
			start_ranked()
			_queue_map = profile.last_map()
			start_ranked_draft()
		"ranked_result": show_ranked_result_demo("win")
		"ranked_promo": show_ranked_result_demo("promo")
		"ranked_lose": show_ranked_result_demo("lose")
		"ranked_demote": show_ranked_result_demo("demote")
		"found":
			start_queue("5v5")
			_on_match_found()
		"draft": start_draft("5v5", {})
		"loading":
			var lobby = MatchBuilder.make_lobby("5v5", randi(), profile.account_name())
			_fill_heroes(lobby)
			start_loading(MatchBuilder.finalize(lobby))
		"settings":
			goto_menu()
			_settings.open()
		_:
			return false
	return true


func _fill_heroes(lobby: Dictionary) -> void:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	var taken = [[], []]
	for p in lobby["players"]:
		var h = MatchBuilder.pick_bot_hero(rng, taken[int(p["team"])])
		p["hero"] = h
		taken[int(p["team"])].append(h)


## Shows the result screen with fake data (debug: `--result-demo`). Uses a throwaway profile file.
func show_result_demo(win: bool = true) -> void:
	var lobby = MatchBuilder.make_lobby("5v5", 4242, profile.account_name())
	_fill_heroes(lobby)
	var config = MatchBuilder.finalize(lobby)
	_config = config
	var result = MatchBuilder.normalize_result(MatchBuilder.fake_result(config, 0 if win else 1, 11), config)
	var demo = ProfileStore.new("user://result_demo_profile.json", false)
	demo.data["xp"] = demo.xp_to_next(1) - 25
	var rewards = demo.add_rewards(result)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://result_demo_profile.json"))
	_show_result(result, rewards)


## Result screen with a fake ranked match (debug: `--meta-demo=ranked_result|ranked_promo|ranked_lose|ranked_demote`).
func show_ranked_result_demo(kind: String) -> void:
	var lobby = MatchBuilder.make_lobby("ranked", 4243, profile.account_name())
	_fill_heroes(lobby)
	var config = MatchBuilder.finalize(lobby)
	_config = config
	var win = kind in ["win", "promo"]
	var result = MatchBuilder.normalize_result(MatchBuilder.fake_result(config, 0 if win else 1, 13), config)
	result["mode"] = "ranked"
	var demo = ProfileStore.new("user://result_demo_profile.json", false)
	var st = Ranked.default_state(int(Ranked.season_at()["id"]))
	st["tier"] = 3
	st["div"] = 1
	st["stars"] = 2
	st["best_tier"] = 3
	st["win_streak"] = 2 if win else 0
	st["reached"] = ["mist", "apprentice", "lamplighter", "sealbearer"]
	match kind:
		"promo":
			st["stars"] = Ranked.stars_cap(3)
		"demote":
			st["div"] = 0
			st["stars"] = 0
			st["shields"] = 0
	demo.data["ranked"] = st
	result["ranked"] = {"tier": 3, "div": int(st["div"]), "stars": int(st["stars"])}
	var rewards = demo.add_rewards(result)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://result_demo_profile.json"))
	_show_result(result, rewards)


func _unhandled_input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		if _settings.visible or _screen == null or not _layer.visible:
			return
		if state in [State.HEROES, State.HISTORY, State.PROFILE, State.PRACTICE_SETUP, State.QUEUE, State.DRAFT, State.NET_MENU, State.NET_LOBBY, State.MAILBOX, State.UPDATE, State.EVENTS, State.TITLE, State.RUNES]:
			get_viewport().set_input_as_handled()
			_screen.on_escape()
