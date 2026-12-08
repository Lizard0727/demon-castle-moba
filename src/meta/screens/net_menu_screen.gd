class_name MetaNetMenuScreen
extends MetaScreen
## 联机对战: create a room (host) or join one by IP:port. Peer-to-peer, no relay: see docs/netplay.md.
## Emits host_requested(name, port, map) / join_requested(name, ip, port). The flow reports progress with set_status().

signal host_requested(player_name: String, port: int, map_id: String)
signal join_requested(player_name: String, ip: String, port: int)
signal host_room_requested(player_name: String, port: int, map_id: String)   ## room-code mode (NAT traversal)
signal join_room_requested(player_name: String, code: String)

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


func _build() -> void:
	add_background(Color(0.2, 0.1, 0.4), Color(0.06, 0.2, 0.3), 0.4)
	add_content(true, "联机对战")
	var v = MetaUI.vbox(10)
	_content.add_child(v)
	var intro = MetaUI.label("点对点联机：推荐“房间码”——房主创建房间得到房间码，朋友输入即可跨网络加入（自动打洞，无需端口转发；对称型 NAT / 运营商大内网可能失败）。也可用 IP:端口直连（局域网 / 端口转发 / Tailscale）。", 15, MetaUI.DIM)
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
	v.add_child(h)
	v.add_child(MetaUI.spacer(false))
	_create_room_btn = MetaButton.new("创建房间（房间码）", MetaButton.Kind.PRIMARY, Vector2(0, 54))
	_create_room_btn.pressed.connect(func(): host_room_requested.emit(_name_edit.text, _port_edit.text.to_int(), _map_cycler.current_id()))
	v.add_child(_create_room_btn)
	_create_btn = MetaButton.new("创建房间（IP 直连）", MetaButton.Kind.NORMAL, Vector2(0, 40))
	_create_btn.pressed.connect(_on_create)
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
	_join_room_btn = MetaButton.new("用房间码加入", MetaButton.Kind.PRIMARY, Vector2(0, 54))
	_join_room_btn.pressed.connect(func(): join_room_requested.emit(_name_edit.text, _code_edit.text))
	v.add_child(_join_room_btn)
	v.add_child(MetaUI.label("高级：IP:端口直连", 14, MetaUI.DIM))
	var ir = MetaUI.hbox(10)
	v.add_child(ir)
	ir.add_child(_lbl("房主 IP", 90))
	_ip_edit = _edit(default_ip, 220)
	_ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	ir.add_child(_ip_edit)
	var pr = MetaUI.hbox(10)
	v.add_child(pr)
	pr.add_child(_lbl("端口", 90))
	var pe = _edit(str(int(NetConfig.value("default_port", 24680))), 120)
	pe.name = "JoinPort"
	pe.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	pr.add_child(pe)
	var h = MetaUI.label("向房主询问 IP 与端口。连接超时通常意味着 IP 填错、防火墙拦截或房主没有做端口转发。", 14, MetaUI.DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.custom_minimum_size = Vector2(360, 0)
	v.add_child(h)
	v.add_child(MetaUI.spacer(false))
	_join_btn = MetaButton.new("IP 直连加入", MetaButton.Kind.NORMAL, Vector2(0, 40))
	_join_btn.pressed.connect(_on_join)
	v.add_child(_join_btn)
	return p


func _on_create() -> void:
	host_requested.emit(_name_edit.text, _port_edit.text.to_int(), _map_cycler.current_id())


func _on_join() -> void:
	var pe = find_child("JoinPort", true, false) as LineEdit
	join_requested.emit(_name_edit.text, _ip_edit.text, pe.text.to_int() if pe != null else int(NetConfig.value("default_port", 24680)))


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
