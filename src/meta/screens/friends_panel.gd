class_name FriendsPanel
extends Control
## 好友 overlay (main menu / 联机对战 / 联机房间 "邀请好友"): my 6-char friend code, add by code, incoming requests
## (同意 / 拒绝), friend list with live status (大厅 / 组队 / 对战 / 离线) and 邀请 / 加入 / 删除.
## Presence and invites go over the relay (PresenceClient); without one the list is local only and the panel offers
## "复制邀请" (room code text for any chat app) instead. Esc / back / 关闭 closes it.
## Usage: FriendsPanel.open(host, presence, room_code, room_pass).

signal closed
signal join_requested(code: String, password: String)   ## 加入 on a friend who is in a room
signal party_invite_requested(fc: String)   ## 邀请组队 on an online friend (no room view): MetaFlow.party_invite

var presence: PresenceClient = null
var room_code: String = ""        ## non-empty: we are in a room -> 邀请 buttons
var room_pass: String = ""
var party_room: String = ""       ## my 组队 party's room code (friends already in it show 队友)
var code_edit: LineEdit
var list_box: VBoxContainer
var status_label: Label
var msg_label: Label
var _my_code_label: Label


static func open(host: Node, p: PresenceClient, p_room: String = "", p_pass: String = "") -> FriendsPanel:
	var d = FriendsPanel.new()
	d.presence = p
	d.room_code = p_room
	d.room_pass = p_pass
	host.add_child(d)
	d.build()
	return d


## Text players paste into any chat app when real-time invites are not available.
static func invite_text(code: String, my_fc: String) -> String:
	var s = "来《魔王城》一起玩！联机对战 → 加入房间，房间码：%s" % code if code != "" else "来《魔王城》加我好友！"
	return s + "（我的好友码 %s）" % my_fc


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 104
	name = "FriendsPanel"


func build() -> void:
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.66)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel = MetaUI.panel(Color(0.06, 0.045, 0.09, 0.99), MetaUI.GOLD, 2, 6, 18)
	var vp = get_viewport_rect().size if is_inside_tree() else Vector2(1280, 720)
	panel.custom_minimum_size = Vector2(minf(720.0, vp.x - 40.0), minf(620.0, vp.y - 40.0))
	center.add_child(panel)
	var v = MetaUI.vbox(10)
	panel.add_child(v)
	var head = MetaUI.hbox(10)
	v.add_child(head)
	head.add_child(MetaUI.label("邀请好友" if room_code != "" else "好友", 26, MetaUI.GOLD_HI))
	head.add_child(MetaUI.spacer())
	var close = MetaButton.new("关闭", MetaButton.Kind.NORMAL, Vector2(100, 44))
	close.pressed.connect(close_panel)
	head.add_child(close)
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var me = MetaUI.hbox(10)
	v.add_child(me)
	me.add_child(MetaUI.label("我的好友码", 16, MetaUI.DIM))
	_my_code_label = MetaUI.label(presence.store.my_code, 34, MetaUI.GOLD_HI)
	_my_code_label.name = "MyCode"
	me.add_child(_my_code_label)
	var cp = MetaButton.new("复制", MetaButton.Kind.NORMAL, Vector2(86, 44))
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(presence.store.my_code)
		_msg("好友码已复制", MetaUI.GREEN))
	me.add_child(cp)
	me.add_child(MetaUI.spacer())
	if room_code != "":
		var ci = MetaButton.new("复制邀请", MetaButton.Kind.NORMAL, Vector2(120, 44))
		ci.name = "CopyInvite"
		ci.pressed.connect(func():
			DisplayServer.clipboard_set(invite_text(room_code, presence.store.my_code))
			_msg("邀请文字已复制，可以发到任何聊天软件", MetaUI.GREEN))
		me.add_child(ci)
	var add = MetaUI.hbox(10)
	v.add_child(add)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "输入朋友的 6 位好友码"
	code_edit.max_length = 8
	code_edit.custom_minimum_size = Vector2(260, 44)
	code_edit.add_theme_font_size_override("font_size", 20)
	TouchMode.ensure_target(code_edit)
	code_edit.text_submitted.connect(func(_t): _on_add())
	add.add_child(code_edit)
	var ab = MetaButton.new("添加好友", MetaButton.Kind.PRIMARY, Vector2(130, 44))
	ab.pressed.connect(_on_add)
	add.add_child(ab)
	status_label = MetaUI.label("", 14, MetaUI.DIM)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status_label)
	var sc = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	list_box = MetaUI.vbox(6)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list_box)
	msg_label = MetaUI.label("", 15, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(msg_label)
	presence.changed.connect(_refresh)
	presence.notice.connect(_on_notice)
	_refresh()


func _msg(t: String, c: Color = MetaUI.GOLD_HI) -> void:
	if msg_label != null:
		msg_label.text = t
		msg_label.add_theme_color_override("font_color", c)


func _on_notice(t: String) -> void:
	_msg(t)


func _on_add() -> void:
	var err = presence.add_friend(code_edit.text)
	if err != "":
		_msg(err, MetaUI.RED)
		return
	code_edit.text = ""
	_msg("好友申请已发送，对方同意后即成为好友" if presence.online else "已添加到本地列表（未连接中继：对方需要也添加你，且无法显示在线状态）", MetaUI.GREEN)
	_refresh()


func _status_line() -> String:
	if not presence.available():
		return "未配置中继服务器：好友列表只保存在本机，看不到在线状态，也收不到实时邀请。可以用“复制邀请”把房间码发给朋友。（部署方法：tools/relay/README.md，然后在 联机对战 → 中继服务器 填入地址）"
	if presence.online:
		return "已连接好友服务（中继）。双方互相添加后可看到在线状态并实时邀请。"
	return "正在连接好友服务 …" + ("（%s）" % presence.last_error if presence.last_error != "" else "")


func _refresh() -> void:
	if list_box == null:
		return
	status_label.text = _status_line()
	status_label.add_theme_color_override("font_color", MetaUI.GREEN if presence.online else MetaUI.DIM)
	for c in list_box.get_children():
		list_box.remove_child(c)     # detach first so the rebuilt rows keep their names (Friend_<code>)
		c.queue_free()
	var st = presence.store
	if not st.req_in.is_empty():
		list_box.add_child(MetaUI.label("好友申请", 17, MetaUI.GOLD))
		for r in st.req_in:
			list_box.add_child(_request_row(str(r["fc"]), str(r.get("name", ""))))
	list_box.add_child(MetaUI.label("好友（%d）" % st.friends.size(), 17, MetaUI.GOLD))
	if st.friends.is_empty():
		var e = MetaUI.label("还没有好友。把你的好友码发给朋友，或输入朋友的好友码。", 15, MetaUI.DIM)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list_box.add_child(e)
	var sorted = st.friends.duplicate()
	sorted.sort_custom(func(a, b): return int(bool(presence.status_of(str(a["fc"])).get("on", false))) > int(bool(presence.status_of(str(b["fc"])).get("on", false))))
	for f in sorted:
		list_box.add_child(_friend_row(str(f["fc"]), str(f.get("name", ""))))
	if not st.req_out.is_empty():
		list_box.add_child(MetaUI.label("等待对方同意", 15, MetaUI.DIM))
		for r in st.req_out:
			var row = MetaUI.hbox(8)
			row.add_child(MetaUI.label(str(r["fc"]), 16, MetaUI.CREAM))
			row.add_child(MetaUI.spacer())
			var x = MetaButton.new("撤回", MetaButton.Kind.NORMAL, Vector2(80, 44))
			var fc = str(r["fc"])
			x.pressed.connect(func(): presence.remove_friend(fc))
			row.add_child(x)
			list_box.add_child(row)


func _request_row(fc: String, nm: String) -> Control:
	var p = MetaUI.panel(Color(0.14, 0.1, 0.05, 0.95), MetaUI.GOLD, 1, 4, 6)
	var row = MetaUI.hbox(8)
	p.add_child(row)
	row.add_child(MetaUI.label("%s（%s）想加你为好友" % [nm if nm != "" else "玩家", fc], 16, MetaUI.CREAM))
	row.add_child(MetaUI.spacer())
	var a = MetaButton.new("同意", MetaButton.Kind.PRIMARY, Vector2(80, 44))
	a.pressed.connect(func(): presence.accept(fc))
	row.add_child(a)
	var d = MetaButton.new("拒绝", MetaButton.Kind.NORMAL, Vector2(80, 44))
	d.pressed.connect(func(): presence.decline(fc))
	row.add_child(d)
	return p


func _friend_row(fc: String, nm: String) -> Control:
	var s = presence.status_of(fc)
	var on = bool(s.get("on", false))
	var p = MetaUI.panel(Color(0.08, 0.06, 0.12, 0.95), MetaUI.GOLD_DIM, 1, 4, 6)
	p.name = "Friend_" + fc
	var row = MetaUI.hbox(8)
	p.add_child(row)
	var dot = MetaUI.label("●", 18, MetaUI.GREEN if on else MetaUI.DIM)
	row.add_child(dot)
	var col = MetaUI.vbox(0)
	row.add_child(col)
	col.add_child(MetaUI.label(nm if nm != "" else "（未知名字）", 17, MetaUI.CREAM))
	var st_text = PresenceClient.status_text(s) if presence.online else "未知"
	col.add_child(MetaUI.label("%s  ·  %s" % [fc, st_text], 13, MetaUI.GREEN if on else MetaUI.DIM))
	row.add_child(MetaUI.spacer())
	if room_code != "":
		var inv = MetaButton.new("邀请", MetaButton.Kind.PRIMARY, Vector2(84, 44))
		inv.name = "Invite"
		inv.disabled = not (presence.online and on)
		inv.pressed.connect(func():
			if presence.invite(fc, room_code, room_pass):
				_msg("已邀请 %s" % (nm if nm != "" else fc), MetaUI.GREEN)
				inv.text = "已邀请"
			else:
				_msg("邀请失败：未连接好友服务", MetaUI.RED))
		row.add_child(inv)
	elif on and party_room != "" and str(s.get("room", "")) == party_room:
		row.add_child(MetaUI.label("队友", 15, MetaUI.GREEN))
	else:
		if on and str(s.get("st", "")) == "party" and str(s.get("room", "")) != "":
			var jn = MetaButton.new("加入", MetaButton.Kind.NORMAL, Vector2(84, 44))
			var rc = str(s["room"])
			jn.pressed.connect(func():
				join_requested.emit(rc, "")
				close_panel())
			row.add_child(jn)
		if on and presence.online and str(s.get("st", "")) != "game":
			var pi = MetaButton.new("邀请组队", MetaButton.Kind.PRIMARY, Vector2(110, 44))
			pi.name = "PartyInvite"
			pi.pressed.connect(func():
				party_invite_requested.emit(fc)
				pi.text = "已邀请"
				pi.disabled = true
				_msg("已邀请 %s 组队" % (nm if nm != "" else fc), MetaUI.GREEN))
			row.add_child(pi)
	var rm = MetaButton.new("删除", MetaButton.Kind.DANGER, Vector2(76, 44))
	rm.pressed.connect(func():
		MetaDialog.ask(self, "删除好友", "确定删除 %s？" % (nm if nm != "" else fc), "删除", "取消", true).confirmed.connect(func(): presence.remove_friend(fc)))
	row.add_child(rm)
	return p


func close_panel() -> void:
	if presence != null:
		if presence.changed.is_connected(_refresh):
			presence.changed.disconnect(_refresh)
		if presence.notice.is_connected(_on_notice):
			presence.notice.disconnect(_on_notice)
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		for c in get_children():
			if c is MetaDialog:
				return      # the confirm dialog handles its own Esc
		get_viewport().set_input_as_handled()
		close_panel()
