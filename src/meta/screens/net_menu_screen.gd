class_name MetaNetMenuScreen
extends MetaScreen
## 联机对战: players see only 创建房间 and 输入房间码加入 (connection ladder: LAN / IPv6 / UPnP / UDP hole punching,
## then the relay server as fallback). The advanced widgets (port, IP 直连, 中继服务器 row, 好友) are still built but
## hidden unless advanced_ui(), so the flow, tests and power users keep working. 连接诊断 appears only after a failure.
## See docs/netplay.md.
## Emits host_requested(name, port, map) / join_requested(name, ip, port). The flow reports progress with set_status().

signal host_requested(player_name: String, port: int, map_id: String)
signal join_requested(player_name: String, ip: String, port: int)
signal host_room_requested(player_name: String, port: int, map_id: String)   ## room-code mode (NAT traversal)
signal join_room_requested(player_name: String, code: String)
signal diag_requested       ## 连接诊断 button
signal friends_requested    ## 好友 button
signal relay_changed        ## the player saved a different relay URL

var _name_edit: LineEdit
var _port_edit: LineEdit
var _ip_edit: LineEdit
var _code_edit: LineEdit
var _create_room_btn: MetaButton
var _join_room_btn: MetaButton
var _map_cycler: MetaCycler
var _status: Label
var _create_btn: MetaButton
var _join_btn: MetaButton
var default_name: String = "玩家"
var default_ip: String = "127.0.0.1"
var relay_edit: LineEdit
var relay_hint: Label
var diag_btn: MetaButton

## The old advanced controls (port, IP 直连, 中继服务器, 好友) show only when net_config.json room.advanced_ui is true
## (or NetConfig.overrides["advanced_ui"] in tests). Players never need them.
static func advanced_ui() -> bool:
	return bool(NetConfig.room("advanced_ui", false))


func _build() -> void:
	add_background(Color(0.2, 0.1, 0.4), Color(0.06, 0.2, 0.3), 0.4)
	add_content(true, "联机对战")
	var v = MetaUI.vbox(10)
	_content.add_child(v)
	var intro = MetaUI.label("创建房间后，把房间码发给朋友。朋友输入房间码就能加入。", 16, MetaUI.DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(intro)
	var name_row = MetaUI.hbox(10)
	v.add_child(name_row)
	name_row.add_child(_lbl("你的名字", 90))
	_name_edit = _edit(default_name, 220)
	name_row.add_child(_name_edit)
	var cols = MetaUI.hbox(18)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	cols.add_child(_build_create())
	cols.add_child(_build_join())
	_status = MetaUI.label("", 17, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)
	diag_btn = MetaButton.new("连接诊断", MetaButton.Kind.NORMAL, Vector2(160, 44))
	diag_btn.name = "DiagButton"
	diag_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	diag_btn.visible = false   # shown by set_status() after a failure
	diag_btn.pressed.connect(func(): diag_requested.emit())
	v.add_child(diag_btn)
	var adv = _build_relay_row()
	adv.visible = advanced_ui()
	v.add_child(adv)


## 中继服务器 row + 好友 button (hidden unless advanced_ui()).
func _build_relay_row() -> Control:
	var col = MetaUI.vbox(4)
	var row = MetaUI.hbox(10)
	col.add_child(row)
	row.add_child(_lbl("中继服务器", 90))
	relay_edit = _edit(PresenceClient.relay_url(), 300)
	relay_edit.placeholder_text = "wss://你的中继服务器/（留空 = 不使用）"
	relay_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	relay_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(relay_edit)
	var save = MetaButton.new("保存", MetaButton.Kind.NORMAL, Vector2(80, 44))
	save.pressed.connect(_on_save_relay)
	row.add_child(save)
	var fb = MetaButton.new("好友", MetaButton.Kind.NORMAL, Vector2(90, 44))
	fb.pressed.connect(func(): friends_requested.emit())
	row.add_child(fb)
	relay_hint = MetaUI.label("", 13, MetaUI.DIM)
	relay_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(relay_hint)
	_update_relay_hint()
	return col


func _update_relay_hint() -> void:
	if relay_hint == null:
		return
	if PresenceClient.relay_url() == "":
		relay_hint.text = "未配置中继：双方都在对称型 NAT / 运营商大内网 / UDP 被屏蔽的网络时无法连接，也没有实时好友邀请。中继是一个很小的 Node.js 程序（tools/relay），可免费部署到 Fly.io / Render 或任意 VPS，步骤见 tools/relay/README.md，部署后把 wss:// 地址填到这里。"
	else:
		relay_hint.text = "已配置中继：直连失败时自动改走中继（延迟取决于中继服务器位置），并支持好友在线状态与实时邀请。"


func _on_save_relay() -> void:
	var err = NetConfig.set_user_relay_url(relay_edit.text)
	if err != "":
		set_status(err, MetaUI.RED)
		return
	relay_edit.text = PresenceClient.relay_url()
	_update_relay_hint()
	relay_changed.emit()
	set_status("中继服务器已保存" if relay_edit.text != "" else "已清除自定义中继（使用 net_config.json 中的设置）", MetaUI.GREEN)


func _lbl(t: String, w: float) -> Label:
	var l = MetaUI.label(t, 16, MetaUI.CREAM)
	l.custom_minimum_size = Vector2(w, 34)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _edit(text: String, w: float) -> LineEdit:
	var e = LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(w, 34)
	TouchMode.ensure_target(e)   # touch: >= 48 tall; the OS keyboard opens when the field gets focus
	return e


func _build_create() -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.GOLD_DIM, 2, 6, 16)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v = MetaUI.vbox(10)
	p.add_child(v)
	v.add_child(MetaUI.label("创建房间", 26, MetaUI.GOLD_HI))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var pr = MetaUI.hbox(10)
	pr.visible = advanced_ui()
	v.add_child(pr)
	pr.add_child(_lbl("端口", 90))
	_port_edit = _edit(str(int(NetConfig.value("default_port", 24680))), 120)
	_port_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	pr.add_child(_port_edit)
	var mr = MetaUI.hbox(10)
	v.add_child(mr)
	mr.add_child(_lbl("地图", 90))
	_map_cycler = MetaCycler.new(130)
	mr.add_child(_map_cycler)
	var opts = []
	for m in MapData.list_maps():
		opts.append({"id": str(m["id"]), "text": str(m["name"])})
	_map_cycler.set_options(opts, profile.last_map() if profile != null else "classic")
	var ips = NetSession.local_ips()
	var hint = "本机 IP（局域网）：" + ("、".join(ips) if not ips.is_empty() else "未检测到网卡")
	var h = MetaUI.label(hint + "\n外网联机需要在路由器做端口转发（UDP %s），或使用 Tailscale / ZeroTier 等虚拟局域网，把虚拟 IP 发给朋友。" % _port_edit.text, 14, MetaUI.DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.custom_minimum_size = Vector2(360, 0)
	h.visible = advanced_ui()
	v.add_child(h)
	v.add_child(MetaUI.spacer(false))
	_create_room_btn = MetaButton.new("创建房间", MetaButton.Kind.PRIMARY, Vector2(0, 54))
	_create_room_btn.pressed.connect(func(): host_room_requested.emit(_name_edit.text, _port_edit.text.to_int(), _map_cycler.current_id()))
	v.add_child(_create_room_btn)
	_create_btn = MetaButton.new("创建房间（IP 直连）", MetaButton.Kind.NORMAL, Vector2(0, 40))
	_create_btn.pressed.connect(_on_create)
	_create_btn.visible = advanced_ui()
	v.add_child(_create_btn)
	return p


func _build_join() -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.GOLD_DIM, 2, 6, 16)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v = MetaUI.vbox(10)
	p.add_child(v)
	v.add_child(MetaUI.label("加入房间", 26, MetaUI.GOLD_HI))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var cr = MetaUI.hbox(10)
	v.add_child(cr)
	cr.add_child(_lbl("房间码", 90))
	_code_edit = _edit("", 160)
	_code_edit.placeholder_text = "如 K7P2M"
	_code_edit.max_length = 8
	_code_edit.add_theme_font_size_override("font_size", 24)
	cr.add_child(_code_edit)
	_join_room_btn = MetaButton.new("加入", MetaButton.Kind.PRIMARY, Vector2(0, 54))
	_join_room_btn.pressed.connect(func(): join_room_requested.emit(_name_edit.text, _code_edit.text))
	_code_edit.text_submitted.connect(func(_t): join_room_requested.emit(_name_edit.text, _code_edit.text))
	v.add_child(MetaUI.spacer(false))
	v.add_child(_join_room_btn)
	var adv = MetaUI.vbox(10)
	adv.visible = advanced_ui()
	v.add_child(adv)
	adv.add_child(MetaUI.label("高级：IP:端口直连", 14, MetaUI.DIM))
	var ir = MetaUI.hbox(10)
	adv.add_child(ir)
	ir.add_child(_lbl("房主 IP", 90))
	_ip_edit = _edit(default_ip, 220)
	_ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	ir.add_child(_ip_edit)
	var pr = MetaUI.hbox(10)
	adv.add_child(pr)
	pr.add_child(_lbl("端口", 90))
	var pe = _edit(str(int(NetConfig.value("default_port", 24680))), 120)
	pe.name = "JoinPort"
	pe.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	pr.add_child(pe)
	var h = MetaUI.label("向房主询问 IP 与端口。连接超时通常意味着 IP 填错、防火墙拦截或房主没有做端口转发。", 14, MetaUI.DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.custom_minimum_size = Vector2(360, 0)
	adv.add_child(h)
	_join_btn = MetaButton.new("IP 直连加入", MetaButton.Kind.NORMAL, Vector2(0, 40))
	_join_btn.pressed.connect(_on_join)
	adv.add_child(_join_btn)
	return p


func _on_create() -> void:
	host_requested.emit(_name_edit.text, _port_edit.text.to_int(), _map_cycler.current_id())


func _on_join() -> void:
	var pe = find_child("JoinPort", true, false) as LineEdit
	join_requested.emit(_name_edit.text, _ip_edit.text, pe.text.to_int() if pe != null else int(NetConfig.value("default_port", 24680)))


## Same as pressing 创建房间 (used by the lobby's mode picker).
func create_room_now() -> void:
	host_room_requested.emit(_name_edit.text, _port_edit.text.to_int(), _map_cycler.current_id())


## Same as typing `code` and pressing 加入 (used by the lobby's mode picker).
func join_room_now(code: String) -> void:
	_code_edit.text = code
	join_room_requested.emit(_name_edit.text, code)


func set_busy(on: bool) -> void:
	if _create_btn != null:
		_create_btn.disabled = on
		_join_btn.disabled = on
		_create_room_btn.disabled = on
		_join_room_btn.disabled = on


func set_status(text: String, color: Color = MetaUI.GOLD_HI) -> void:
	if _status != null:
		_status.text = text
		_status.add_theme_color_override("font_color", color)
	if diag_btn != null:
		diag_btn.visible = color == MetaUI.RED   # diagnostics only matter once something failed
