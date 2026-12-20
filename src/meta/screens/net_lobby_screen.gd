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
# 组队 hero select (NetSession.draft_state, see src/net/party_draft.gd)
var _phase_label: Label
var _timer_label: Label
var _first_label: Label
var _ban_rows: Array = []
var _spell_row: HBoxContainer
var _spell_buttons: Dictionary = {}
var _lock_btn: MetaButton
var _draft_t: float = 0.0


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
	if _party():
		session.draft_changed.connect(_on_draft_changed)
		session.draft_error.connect(func(t: String): MetaUI.toast(self, t, MetaUI.RED))
		session.notice_received.connect(
			func(t: String):
				if is_inside_tree():
					MetaUI.toast(self, t, MetaUI.RED)
		)
		_draft_t = float(session.draft_state.get("t", 0.0))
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
	if _party():
		var top = MetaUI.hbox(10)
		v.add_child(top)
		_phase_label = MetaUI.label("选择你的英雄", 20, MetaUI.GOLD_HI)
		_phase_label.name = "DraftPhase"
		top.add_child(_phase_label)
		top.add_child(MetaUI.spacer())
		_first_label = MetaUI.label("", 15, MetaUI.CREAM)
		_first_label.name = "FirstPick"
		top.add_child(_first_label)
		_timer_label = MetaUI.label("", 22, MetaUI.GOLD_HI)
		_timer_label.name = "DraftTimer"
		top.add_child(_timer_label)
		if str(session.party_info.get("mode", "")) == "ranked":
			var br = MetaUI.vbox(0)
			br.name = "BanRow"
			v.add_child(br)
			for team in [0, 1]:
				var line = MetaUI.hbox(4)
				br.add_child(line)
				line.add_child(MetaUI.label("我方禁用" if team == 0 else "对手禁用", 13, MetaUI.TEAM_COLORS[team]))
				var row = MetaUI.hbox(4)
				row.clip_contents = true
				row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.custom_minimum_size = Vector2(10, 0)
				line.add_child(row)
				_ban_rows.append(row)
	else:
		v.add_child(MetaUI.label("选择你的英雄", 20, MetaUI.GOLD_HI))
	_my_hero_label = MetaUI.label("", 15, MetaUI.CREAM)
	v.add_child(_my_hero_label)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid = GridContainer.new()
	grid.name = "HeroGrid"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for id in MetaData.hero_ids():
		var b = MetaHeroCard.new(str(id), true)     # portrait cards, like the single-player champion select
		b.pressed.connect(_on_pick)
		b.blocked.connect(func(hid: String): MetaUI.toast(self, b.tooltip_text if b.tooltip_text != "" else "现在不能选这位英雄", MetaUI.RED))
		grid.add_child(b)
		b.refresh()
		_hero_buttons[str(id)] = b
	if _party():
		v.add_child(MetaUI.label("召唤师技能（选择 2 个）", 13, MetaUI.DIM))
		_spell_row = MetaUI.hbox(3)
		_spell_row.name = "DraftSpells"
		v.add_child(_spell_row)
		for sp in MetaData.spells():
			var id = str(sp["id"])
			var b = MetaButton.new(str(sp["icon"]), MetaButton.Kind.TAB, Vector2(36, 36))
			b.add_theme_font_size_override("font_size", 18)
			var c = Color.from_string(str(sp["color"]), MetaUI.CREAM)
			for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(k, c)
			b.tooltip_text = "%s\n%s" % [sp["name"], sp["desc"]]
			b.pressed.connect(_on_spell.bind(id))
			_spell_row.add_child(b)
			_spell_buttons[id] = b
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
		_start_btn.visible = not _party()     # 组队: the match starts by itself when hero select ends
		right.add_child(_start_btn)
	else:
		_map_label = MetaUI.label("", 15, MetaUI.CREAM)
		mrow.add_child(_map_label)
		_ready_btn = MetaButton.new("准备", MetaButton.Kind.PRIMARY, Vector2(0, 54))
		_ready_btn.name = "ReadyButton"
		_ready_btn.pressed.connect(_on_ready)
		_ready_btn.visible = not _party()
		right.add_child(_ready_btn)
	if _party():
		_lock_btn = MetaButton.new("锁定英雄", MetaButton.Kind.PRIMARY, Vector2(0, 54))
		_lock_btn.name = "LockButton"
		_lock_btn.pressed.connect(func(): session.draft_action("lock"))
		right.add_child(_lock_btn)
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
		if _party() and team == 1 and _dmode() == "5v5":
			head += " · 加载时公开"
		col.add_child(MetaUI.label(head, 18, MetaUI.TEAM_COLORS[team], HORIZONTAL_ALIGNMENT_CENTER))
		for e in _seated(team):
			col.add_child(_slot_row(e))
	if _party() and not session.draft_state.is_empty():
		_refresh_draft()
		return
	var me = _me()
	if me != null:
		var hid = str(me["hero"])
		_my_hero_label.text = "已选：%s" % (MetaData.hero_name(hid) if hid != "" else "未选择（开始时随机）")
		for id in _hero_buttons.keys():
			var taken = session.hero_taken(int(me["team"]), id, int(me["slot"]))
			_set_card(id, id == hid, taken, "同队已有人选择" if taken else "")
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
	var shown = _shown_hero(e)
	var pt = MetaPortrait.new(shown, Vector2(40, 40))
	pt.name = "SlotPortrait"
	pt.custom_minimum_size = Vector2(40, 40)
	pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pt.border = MetaUI.TEAM_COLORS[team]
	r.add_child(pt)
	var nl = MetaUI.label(name_txt, 16, col)
	nl.custom_minimum_size = Vector2(124, 0)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.tooltip_text = name_txt
	nl.mouse_filter = Control.MOUSE_FILTER_PASS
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
	var note = ""
	var spells_txt = ""
	if _party() and not session.draft_state.is_empty():
		var d = _draft_info(int(e["slot"]))
		hero_txt = d["hero"]
		note = d["note"]
		spells_txt = d["spells"]
	var hl = MetaUI.label(hero_txt, 15, MetaUI.GOLD)
	hl.custom_minimum_size = Vector2(96, 0)
	hl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.add_child(hl)
	if kind == "human" and not (_party() and not session.draft_state.is_empty()):     # 组队 hero select: the lock replaces 准备
		var st = "已准备" if bool(e["ready"]) else "未准备"
		var sl = MetaUI.label(st, 14, MetaUI.GREEN if bool(e["ready"]) else MetaUI.DIM)
		sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		r.add_child(sl)
		if int(e["peer"]) > 1 and int(e["ping"]) >= 0:
			var pl = MetaUI.label("%dms" % int(e["ping"]), 13, MetaUI.DIM)
			pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			r.add_child(pl)
	if note != "":
		var nl2 = MetaUI.label(note, 13, MetaUI.GOLD_HI if note.ends_with("中…") else MetaUI.DIM)
		nl2.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		r.add_child(nl2)
	r.add_child(MetaUI.spacer())
	if spells_txt != "":
		var spl = MetaUI.label(spells_txt, 15, MetaUI.CREAM)
		spl.name = "SlotSpells"
		spl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		spl.tooltip_text = "召唤师技能"
		spl.mouse_filter = Control.MOUSE_FILTER_PASS
		r.add_child(spl)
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


# ----------------------------------------------------------------------------- 组队 hero select (draft)

## Hero card state (selected / unavailable + why).
func _set_card(id: String, sel: bool, off: bool, tip: String) -> void:
	var c: MetaHeroCard = _hero_buttons[id]
	if c.selected == sel and c.disabled == off and c.tooltip_text == tip:
		return
	c.selected = sel
	c.disabled = off
	c.tooltip_text = tip
	c.refresh()


## The hero this player may see on a seat ("" = none / hidden: the portrait shows "?").
func _shown_hero(e: Dictionary) -> String:
	var hid = str(e.get("hero", ""))
	if _party() and not session.draft_state.is_empty():
		hid = str(_dget("heroes", int(e["slot"]), ""))
	elif session.my_slot >= 0 and session.my_slot < session.roster.size() and int(e["team"]) != int(session.roster[session.my_slot]["team"]):
		hid = ""
	return "" if hid == "?" or MetaData.hero(hid).is_empty() else hid


func _dmode() -> String:
	return str(session.draft_state.get("mode", session.party_info.get("mode", "5v5")))


## Roster entries of a team in seat order (组队 draft: the draft's seats, ranked = pick order), else by slot.
func _seated(team: int) -> Array:
	var out = []
	for e in session.roster:
		if int(e["team"]) == team:
			out.append(e)
	var seats = session.draft_state.get("seats", [])
	if _party() and seats is Array and seats.size() == 2:
		var order: Array = seats[team]
		out.sort_custom(func(a, b): return order.find(int(a["slot"])) < order.find(int(b["slot"])))
	return out


func _dget(key: String, slot: int, default = null):
	var d: Dictionary = session.draft_state.get(key, {})
	return d.get(slot, d.get(str(slot), default))


## Hero text, turn note and spell icons of one seat as this player may see them.
func _draft_info(slot: int) -> Dictionary:
	var hid = str(_dget("heroes", slot, ""))
	var is_locked = bool(_dget("locked", slot, false))
	var hero = "选择中…"
	if hid == "?":
		hero = "已锁定" if is_locked else "选择中…"
	elif hid != "":
		hero = MetaData.hero_short_name(hid) if is_locked else "%s…" % MetaData.hero_short_name(hid)
	var note = ""
	var tn: Dictionary = session.draft_state.get("turn", {})
	if _dmode() == "ranked":
		var no = int(_dget("pick_no", slot, 0))
		if not tn.is_empty() and int(tn.get("slot", -2)) == slot:
			note = "禁用中…" if str(tn.get("kind", "")) == "ban" else "选择中…"
		elif not is_locked and no > 0:
			note = "第%d手" % no
		if hid == "" and not is_locked:
			hero = "等待"
	elif is_locked and hid != "?":
		note = "已锁定"
	var sp = _dget("spells", slot, [])
	var st = ""
	for x in (sp if sp is Array else []):
		st += str(MetaData.spell(str(x)).get("icon", "?"))
	return {"hero": hero, "note": note, "spells": st}


func _on_draft_changed() -> void:
	_draft_t = float(session.draft_state.get("t", 0.0))
	_refresh()


func _on_spell(id: String) -> void:
	var cur: Array = (_dget("spells", session.my_slot, []) as Array).duplicate() if _dget("spells", session.my_slot, []) is Array else []
	if cur.has(id):
		_refresh_draft()
		return
	if not cur.is_empty():
		cur.pop_front()
	cur.append(id)
	session.draft_set_spells(cur)


func _refresh_draft() -> void:
	var st = session.draft_state
	var ph = str(st.get("phase", ""))
	var my = session.my_slot
	var my_team = int(session.roster[my]["team"]) if my >= 0 and my < session.roster.size() else 0
	var tn: Dictionary = st.get("turn", {})
	var my_turn = not tn.is_empty() and int(tn.get("slot", -2)) == my
	var mine_locked = bool(_dget("locked", my, false))
	var my_hero = str(_dget("heroes", my, ""))
	var ranked = _dmode() == "ranked"
	# top line
	match ph:
		"ban":
			_phase_label.text = "轮到你禁用英雄" if my_turn else "禁用阶段"
		"pick":
			if ranked:
				_phase_label.text = "轮到你选择英雄" if my_turn else ("已锁定" if mine_locked else "等待轮到你选择")
			else:
				_phase_label.text = "已锁定，等待其他玩家" if mine_locked else "选择你的英雄（先锁定先得）"
		"spells":
			_phase_label.text = "全员已锁定 · 调整召唤师技能"
		_:
			_phase_label.text = "对局即将开始"
	if ranked and int(st.get("first_team", -1)) >= 0:
		_first_label.text = "我方先选" if int(st.get("first_team", 0)) == my_team else "敌方先选"
		_first_label.add_theme_color_override("font_color", MetaUI.TEAM_COLORS[0 if int(st.get("first_team", 0)) == my_team else 1].lerp(Color.WHITE, 0.3))
	_timer_label.text = str(int(ceil(maxf(_draft_t, 0.0))))
	# bans
	var bans = st.get("bans", [[], []])
	for team in range(_ban_rows.size()):
		var row: HBoxContainer = _ban_rows[team]
		for c in row.get_children():
			c.queue_free()
		var ids: Array = bans[team] if bans is Array and bans.size() == 2 else []
		var side = team if my_team == 0 else 1 - team
		ids = bans[side] if bans is Array and bans.size() == 2 else []
		for id in ids:
			var l = MetaUI.label(MetaData.hero_short_name(str(id)), 13, MetaUI.RED)
			l.tooltip_text = "已禁用：" + MetaData.hero_name(str(id))
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			row.add_child(l)
	# hero grid
	var banned = []
	if bans is Array:
		for b in bans:
			banned.append_array(b)
	var mates = []
	var foes = []
	for e in session.roster:
		var hid = str(_dget("heroes", int(e["slot"]), ""))
		if hid == "" or hid == "?" or not bool(_dget("locked", int(e["slot"]), false)):
			continue
		(mates if int(e["team"]) == my_team else foes).append(hid)
	var sel = str(_dget("ban_sel", my, "")) if ph == "ban" else my_hero
	for id in _hero_buttons.keys():
		var why = ""
		if banned.has(id):
			why = "已被禁用"
		elif mates.has(id) and ph != "ban":
			why = "已被队友选择"
		elif ranked and foes.has(id):
			why = "已被敌方选择"
		var off = why != "" or ph in ["spells", "final", "done"] or (mine_locked and ph != "ban")
		_set_card(id, id == sel, off, why if why != "" else ("已锁定" if off else ""))
	_my_hero_label.text = ("要禁用：%s" % MetaData.hero_name(sel)) if ph == "ban" and sel != "" else ("已选：%s" % (MetaData.hero_name(my_hero) if my_hero != "" and my_hero != "?" else "还没有选英雄"))
	# spells
	var sp = _dget("spells", my, [])
	var can_spell = ph in ["pick", "ban"] if ranked else ph in ["pick", "spells"]
	if ranked and mine_locked:
		can_spell = false
	var h = MetaData.hero(my_hero)
	for id in _spell_buttons.keys():
		var b2: MetaButton = _spell_buttons[id]
		b2.set_pressed_no_signal(sp is Array and (sp as Array).has(id))
		var sdef = SummonerSpells.get_spell(id)
		b2.disabled = not can_spell or (SummonerSpells.restricted(sdef) and (h.is_empty() or not SummonerSpells.allowed(sdef, h)))
	# lock button
	if ph == "ban":
		_lock_btn.text = ("禁用 %s" % MetaData.hero_short_name(sel)) if my_turn and sel != "" else ("禁用英雄" if my_turn else "等待禁用阶段…")
		_lock_btn.disabled = not (my_turn and sel != "")
	elif ph == "pick":
		_lock_btn.text = "已锁定" if mine_locked else ("锁定英雄" if (my_turn or not ranked) else "等待轮到你…")
		_lock_btn.disabled = mine_locked or my_hero == "" or (ranked and not my_turn)
	else:
		_lock_btn.text = "已锁定"
		_lock_btn.disabled = true
	if ph == "spells":
		_hint.text = "锁定英雄后仍可更换召唤师技能，倒计时结束进入加载界面。"
	elif ranked:
		_hint.text = "先禁后选，顺序 1-2-2-2-2-1；轮到你时点选英雄再锁定。召唤师技能在锁定前可以更换。"
	else:
		_hint.text = "大家同时选，同队先锁定先得；只看得到队友的选择，对手英雄在加载界面公开。"
	_hint.add_theme_color_override("font_color", MetaUI.DIM)
	_info.text = "%s · 队伍 %d 人" % [MapData.display_name(session.map_id), session.human_count()]


func _process(delta: float) -> void:
	if _party() and _timer_label != null and not session.draft_state.is_empty():
		_draft_t = maxf(_draft_t - delta * session.draft_time_scale, 0.0)
		_timer_label.text = str(int(ceil(_draft_t)))
		# last seconds of my own ban turn: only a pressed 「禁用」 counts (the timer running out bans nothing)
		var st = session.draft_state
		var tn = st.get("turn", {})
		if _hint != null and str(st.get("phase", "")) == "ban" and tn is Dictionary and int(tn.get("slot", -2)) == session.my_slot \
				and _draft_t <= MetaRankedDraftScreen.BAN_WARN_SECS and _hint.text != MetaRankedDraftScreen.BAN_WARN_TEXT:
			_hint.text = MetaRankedDraftScreen.BAN_WARN_TEXT
			_hint.add_theme_color_override("font_color", MetaUI.RED.lightened(0.2))
