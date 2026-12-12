class_name NetDiagPanel
extends Control
## 连接诊断 overlay: live view of a NetDiag (key facts + timestamped phase log), 复制诊断信息 puts the plain-text report
## on the clipboard so a player can paste it to the developer. Opened from the 联机对战 and 联机房间 screens.
## Esc / Android back / 关闭 closes it. Usage: NetDiagPanel.open(host, net.diag).

signal closed

var diag: NetDiag = null
var text_view: RichTextLabel
var copy_btn: MetaButton
var _hint: Label


static func open(host: Node, p_diag: NetDiag) -> NetDiagPanel:
	var d = NetDiagPanel.new()
	d.diag = p_diag
	host.add_child(d)
	d.build()
	return d


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 105
	name = "NetDiagPanel"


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
	panel.custom_minimum_size = Vector2(minf(900.0, vp.x - 40.0), minf(600.0, vp.y - 40.0))
	center.add_child(panel)
	var v = MetaUI.vbox(10)
	panel.add_child(v)
	var head = MetaUI.hbox(10)
	v.add_child(head)
	head.add_child(MetaUI.label("连接诊断", 26, MetaUI.GOLD_HI))
	head.add_child(MetaUI.spacer())
	var close = MetaButton.new("关闭", MetaButton.Kind.NORMAL, Vector2(100, 44))
	close.pressed.connect(close_panel)
	head.add_child(close)
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	text_view = RichTextLabel.new()
	text_view.bbcode_enabled = true
	text_view.scroll_following = true
	text_view.selection_enabled = true
	text_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_view.add_theme_font_size_override("normal_font_size", 15)
	v.add_child(text_view)
	_hint = MetaUI.label("", 13, MetaUI.DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_hint)
	var row = MetaUI.hbox(10)
	v.add_child(row)
	copy_btn = MetaButton.new("复制诊断信息", MetaButton.Kind.PRIMARY, Vector2(200, 48))
	copy_btn.pressed.connect(copy_report)
	row.add_child(copy_btn)
	row.add_child(MetaUI.spacer())
	if diag != null:
		diag.changed.connect(_refresh)
	_refresh()


## Text for players: what to do next, derived from the facts (relay missing, symmetric NAT, ...).
static func advice(d: NetDiag) -> String:
	if d == null or d.kind == "":
		return "还没有进行过联机。创建或加入房间后，这里会显示每一步的结果。"
	var tips = []
	var nat = str(d.fact("nat"))
	if str(d.fact("failure")) != "":
		if PresenceClient.relay_url() == "":
			tips.append("未配置中继服务器：直连失败时无法保底。部署 tools/relay（见 tools/relay/README.md）并把地址填到 assets/data/net_config.json 的 room.relay_url，即可接近 100% 连通。")
		if nat.contains("对称") or nat.contains("运营商") or nat.contains("UDP"):
			tips.append("你的网络不适合 UDP 打洞（对称型 NAT / 运营商大内网 / UDP 被屏蔽）：请用中继、换一个网络（如手机热点），或用 IP 直连 + Tailscale。")
	if tips.is_empty():
		tips.append("遇到问题时点“复制诊断信息”，把内容发给开发者。内容包含你的公网 / 本机 IP 地址，不含其他个人信息。")
	return "\n".join(tips)


func _refresh() -> void:
	if text_view == null:
		return
	if diag == null or diag.kind == "":
		text_view.text = "[color=#a09880]（尚未连接）[/color]"
	else:
		var mode = "[color=#f0d890]模式：%s    已用时 %.1f 秒[/color]\n" % [NetDiag._KIND_NAMES.get(diag.kind, diag.kind), diag.elapsed()]
		text_view.text = mode + diag.to_bbcode()
	_hint.text = advice(diag)


func copy_report() -> void:
	DisplayServer.clipboard_set(diag.to_text() if diag != null else "")
	copy_btn.text = "已复制到剪贴板"


func close_panel() -> void:
	if diag != null and diag.changed.is_connected(_refresh):
		diag.changed.disconnect(_refresh)
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		get_viewport().set_input_as_handled()
		close_panel()
