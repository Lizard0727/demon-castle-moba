class_name MetaNetLobbyScreen
extends MetaScreen
## 联机房间: two team columns with the 10 slots (human / bot / open), per-slot controls, hero picker, ready / start.
## Host: toggles slots between 空位 and 机器人, kicks, picks the map, starts. Client: picks a hero, readies up,
## may move to an open slot. Everything goes through NetSession (host-authoritative roster).
## 组队 hero select (session.party, phase "pick"): same screen without room code / slot controls / map; our team is the
## party plus AI players, the right column is the opponents; the leader starts once every member is ready.

signal leave_requested
signal invite_requested   ## 邀请好友 (FriendsPanel with this room's code)
signal diag_requested     ## 连接诊断 (NetDiagPanel)

var session: NetSession = null
var _slot_boxes: Array = []
var _team_cols: Array = []
var _hero_buttons: Dictionary = {}
var _info: Label
var _start_btn: MetaButton
var _ready_btn: MetaButton
var _map_cycler: MetaCycler
var _map_label: Label
var _chat_log: VBoxContainer
var _chat_edit: LineEdit
var _hint: Label
var _my_hero_label: Label
var _rebuilding: bool = false


func _party() -> bool:
	return session != null and session.party


func _build() -> void:
	add_background(Color(0.22, 0.1, 0.38), Color(0.06, 0.2, 0.28), 0.4)
	var ranked = str(session.party_info.get("mode", "")) == "ranked"
	add_content(true, ("组队 · %s · 选择英雄" % ("排位赛" if ranked else "5v5 匹配")) if _party() else "联机房间")
	var back = _header.get_child(0) as Button
	for c in back.pressed.get_connections():
		back.pressed.disconnect(c["callable"])
	back.text = "◀  离开" if not _party() else ("◀  返回组队" if session.is_host() else "◀  离开队伍")
	back.pressed.connect(func(): leave_requested.emit())
	_info = MetaUI.label("", 15, MetaUI.GOLD)
	_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_header.add_child(_info)
	var v = MetaUI.vbox(8)
	_content.add_child(v)
	var body = MetaUI.hbox(12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	for team in [0, 1]:
		var col = MetaUI.vbox(5)
		col.custom_minimum_size = Vector2(400, 0)
		_team_cols.append(col)
		if team == 0:
			body.add_child(col)
	body.add_child(_build_center())
	body.add_child(_team_cols[1])
	v.add_child(_build_bottom())
	session.roster_changed.connect(_refresh)
	session.lobby_chat.connect(_on_chat)
	_refresh()


func _build_center() -> Control:
	var v = MetaUI.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.room_code != "" and not _party():
		var cr = MetaUI.hbox(10)
		v.add_child(cr)
		cr.add_child(MetaUI.label("房间码", 16, MetaUI.DIM))
		var big = MetaUI.label(session.room_code, 44, MetaUI.GOLD_HI)
		big.name = "RoomCode"
		cr.add_child(big)
		var cp = MetaButton.new("复制", MetaButton.Kind.NORMAL, Vector2(80, 40))
		cp.pressed.connect(func():
			DisplayServer.clipboard_set(session.room_code)
			cp.text = "已复制")
		cr.add_child(cp)
		var rh = MetaUI.label("把房间码发给朋友，朋友在“加入房间”里输入就能进来。", 13, MetaUI.DIM)
		rh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(rh)
	v.add_child(MetaUI.label("选择你的英雄", 20, MetaUI.GOLD_HI))
	_my_hero_label = MetaUI.label("", 15, MetaUI.CREAM)
	v.add_child(_my_hero_label)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for id in MetaData.hero_ids():
		var b = MetaButton.new(MetaData.hero_short_name(str(id)), MetaButton.Kind.TAB, Vector2(0, 38))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_on_pick.bind(str(id)))
		grid.add_child(b)
		_hero_buttons[str(id)] = b
	_hint = MetaUI.label("", 14, MetaUI.DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_hint)
	return v


func _build_bottom() -> Control:
	var row = MetaUI.hbox(10)
	row.custom_minimum_size = Vector2(0, 120)
	var chat = MetaUI.vbox(4)
	chat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(chat)
	var sc = ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 72)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chat.add_child(sc)
	_chat_log = MetaUI.vbox(1)
	_chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_chat_log)
	_chat_edit = LineEdit.new()
	_chat_edit.placeholder_text = "房间聊天，回车发送"
	_chat_edit.custom_minimum_size = Vector2(0, 32)
	_chat_edit.text_submitted.connect(func(t: String):
		session.send_lobby_chat(t)
		_chat_edit.text = "")
	chat.add_child(_chat_edit)
	var right = MetaUI.vbox(6)
	right.custom_minimum_size = Vector2(300, 0)
	row.add_child(right)
	var frow = MetaUI.hbox(6)
	frow.visible = MetaNetMenuScreen.advanced_ui() and not _party()   # 邀请好友 / 连接诊断: hidden for players
	right.add_child(frow)
	var inv = MetaButton.new("邀请好友", MetaButton.Kind.NORMAL, Vector2(0, 44))
	inv.name = "InviteFriends"
	inv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inv.pressed.connect(func(): invite_requested.emit())
	frow.add_child(inv)
	var dg = MetaButton.new("连接诊断", MetaButton.Kind.NORMAL, Vector2(0, 44))
	dg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dg.pressed.connect(func(): diag_requested.emit())
	frow.add_child(dg)
	var mrow = MetaUI.hbox(8)
	mrow.visible = not _party()      # 组队: the map was chosen on the queue screen
	right.add_child(mrow)
	mrow.add_child(MetaUI.label("地图：", 15, MetaUI.DIM))
	if session.is_host():
		_map_cycler = MetaCycler.new(110)
		mrow.add_child(_map_cycler)
		var opts = []
		for m in MapData.list_maps():
			opts.append({"id": str(m["id"]), "text": str(m["name"])})
		_map_cycler.set_options(opts, session.map_id)
		_map_cycler.changed.connect(func(id: String): session.host_set_map(id))
		var fill = MetaButton.new("空位补机器人", MetaButton.Kind.NORMAL, Vector2(0, 34))
		fill.pressed.connect(func(): session.host_fill_bots())
		fill.visible = not _party()
		right.add_child(fill)
		_start_btn = MetaButton.new("开始游戏", MetaButton.Kind.PRIMARY, Vector2(0, 50))
		_start_btn.name = "StartButton"
		_start_btn.pressed.connect(_on_start)
		right.add_child(_start_btn)
	else:
		_map_label = MetaUI.label("", 15, MetaUI.CREAM)
		mrow.add_child(_map_label)
		_ready_btn = MetaButton.new("准备", MetaButton.Kind.PRIMARY, Vector2(0, 54))
		_ready_btn.name = "ReadyButton"
		_ready_btn.pressed.connect(_on_ready)
		right.add_child(_ready_btn)
	return row


func _on_pick(id: String) -> void:
	session.set_my_hero(id)


func _on_ready() -> void:
	var me = _me()
	session.set_my_ready(not (me != null and bool(me["ready"])))


func _on_start() -> void:
	var err = session.host_start()
	if err != "":
		_hint.text = err
		_hint.add_theme_color_override("font_color", MetaUI.RED)


func _me() -> Variant:
	if session.my_slot >= 0 and session.my_slot < session.roster.size():
		return session.roster[session.my_slot]
	return null


func _on_chat(who: String, text: String) -> void:
	if _chat_log == null:
		return
	var l = MetaUI.label("%s：%s" % [who, text], 14, MetaUI.CREAM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	_chat_log.add_child(l)
	while _chat_log.get_child_count() > 40:
		_chat_log.get_child(0).queue_free()
		_chat_log.remove_child(_chat_log.get_child(0))


func _refresh() -> void:
	if not is_inside_tree() or session == null or _team_cols.is_empty():
		return
	for team in [0, 1]:
		var col: VBoxContainer = _team_cols[team]
		for c in col.get_children():
			col.remove_child(c)
			c.queue_free()
		var head = ("守军（左）" if team == 0 else "入侵者（右）") if not _party() else ("我方 · 队伍" if team == 0 else "对手")
		col.add_child(MetaUI.label(head, 18, MetaUI.TEAM_COLORS[team], HORIZONTAL_ALIGNMENT_CENTER))
		for e in session.roster:
			if int(e["team"]) == team:
				col.add_child(_slot_row(e))
	var me = _me()
	if me != null:
		var hid = str(me["hero"])
		_my_hero_label.text = "已选：%s" % (MetaData.hero_name(hid) if hid != "" else "未选择（开始时随机）")
		for id in _hero_buttons.keys():
			var b: MetaButton = _hero_buttons[id]
			var taken = session.hero_taken(int(me["team"]), id, int(me["slot"]))
			b.set_pressed_no_signal(id == hid)
			b.disabled = taken
			b.tooltip_text = "同队已有人选择" if taken else ""
	_info.text = "房间 · %s · %d 名玩家" % [MapData.display_name(session.map_id), session.human_count()]
	if _party():
		_info.text = "%s · 队伍 %d 人" % [MapData.display_name(session.map_id), session.human_count()]
	if session.is_host():
		if MetaNetMenuScreen.advanced_ui():
			var ips = NetSession.local_ips()
			_info.text += "   你的 IP：%s" % (ips[0] if not ips.is_empty() else "127.0.0.1")
		var why = session.can_start()
		_start_btn.disabled = why != ""
		_hint.text = why if why != "" else ("队友都已准备，可以开始。" if _party() else "所有玩家已准备，可以开始。未选英雄的玩家会被随机分配。")
		_hint.add_theme_color_override("font_color", MetaUI.GOLD if why != "" else MetaUI.GREEN)
	else:
		_map_label.text = MapData.display_name(session.map_id)
		var ready_now = me != null and bool(me["ready"])
		_ready_btn.text = "取消准备" if ready_now else "准备"
		_hint.text = "选好英雄后点击准备，等待队长开始。" if _party() else "选好英雄后点击准备，等待房主开始。"


func _slot_row(e: Dictionary) -> Control:
	var team = int(e["team"])
	var is_me = int(e["slot"]) == session.my_slot
	var p = MetaUI.panel(Color(0.08, 0.06, 0.12, 0.95) if not is_me else Color(0.14, 0.1, 0.06, 0.95), MetaUI.TEAM_COLORS[team] if is_me else MetaUI.GOLD_DIM, 2 if is_me else 1, 4, 6)
	p.custom_minimum_size = Vector2(0, 52)
	var r = MetaUI.hbox(8)
	p.add_child(r)
	var kind = str(e["kind"])
	var name_txt = ""
	var col = MetaUI.CREAM
	match kind:
		"human":
			name_txt = str(e["name"]) + (("（队长）" if _party() else "（房主）") if int(e["peer"]) == 1 else "")
		"bot":
			name_txt = str(e["name"]) if _party() and str(e["name"]) != "" else "机器人"   # 组队: player-like AI names
			col = MetaUI.DIM if not _party() else Color(0.82, 0.76, 0.68)
		_:
			name_txt = "空位"
			col = MetaUI.DIM
	var nl = MetaUI.label(name_txt, 17, col)
	nl.custom_minimum_size = Vector2(150, 0)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nl.clip_text = true
	r.add_child(nl)
	var hero_txt = ""
	if kind == "human":
		var enemy = session.my_slot >= 0 and session.my_slot < session.roster.size() and team != int(session.roster[session.my_slot]["team"])
		if str(e["hero"]) == "":
			hero_txt = "未选英雄"
		elif enemy or str(e["hero"]) == "?":
			hero_txt = "已选英雄"     # enemy picks stay hidden until the loading screen
		else:
			hero_txt = MetaData.hero_name(str(e["hero"]))
	elif kind == "bot" and _party():
		hero_txt = "选择中…"
	var hl = MetaUI.label(hero_txt, 15, MetaUI.GOLD)
	hl.custom_minimum_size = Vector2(96, 0)
	hl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.add_child(hl)
	if kind == "human":
		var st = "已准备" if bool(e["ready"]) else "未准备"
		var sl = MetaUI.label(st, 14, MetaUI.GREEN if bool(e["ready"]) else MetaUI.DIM)
		sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		r.add_child(sl)
		if int(e["peer"]) > 1 and int(e["ping"]) >= 0:
			var pl = MetaUI.label("%dms" % int(e["ping"]), 13, MetaUI.DIM)
			pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			r.add_child(pl)
	r.add_child(MetaUI.spacer())
	if _party():
		return p
	if session.is_host():
		if kind == "open" or kind == "bot":
			var b = MetaButton.new("设为机器人" if kind == "open" else "设为空位", MetaButton.Kind.NORMAL, Vector2(96, 32))
			b.add_theme_font_size_override("font_size", 13)
			b.pressed.connect(func(): session.host_toggle_slot(int(e["slot"])))
			r.add_child(b)
		elif int(e["peer"]) > 1:
			var kb = MetaButton.new("踢出", MetaButton.Kind.DANGER, Vector2(64, 32))
			kb.add_theme_font_size_override("font_size", 13)
			kb.pressed.connect(func(): session.host_kick(int(e["slot"])))
			r.add_child(kb)
	if kind == "open" and session.my_slot >= 0 and int(e["slot"]) != session.my_slot:
		var mv = MetaButton.new("换到这里", MetaButton.Kind.NORMAL, Vector2(84, 32))
		mv.add_theme_font_size_override("font_size", 13)
		mv.pressed.connect(func(): session.request_slot(int(e["slot"])))
		r.add_child(mv)
	return p
