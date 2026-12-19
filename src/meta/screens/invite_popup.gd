class_name InvitePopup
extends Control
## Real-time party invite card ("XX 邀请你组队", 接受 / 拒绝), slid in at the top of the screen when a friend invites
## us over the relay (PresenceClient.invite_received). The rest of the screen stays usable. Esc / back = 拒绝; it declines
## itself after `timeout` seconds. Usage: InvitePopup.show_for(host, inv).answered.connect(func(accepted): ...)

signal answered(accepted: bool)

var invite: Dictionary = {}      ## {"from", "name", "code", "pass"}
var timeout: float = 30.0
var join_btn: MetaButton
var decline_btn: MetaButton
var _card: PanelContainer
var _left: float = 0.0
var _count: Label
var _done: bool = false


static func show_for(host: Node, inv: Dictionary, p_timeout: float = 30.0) -> InvitePopup:
	var p = InvitePopup.new()
	p.invite = inv
	p.timeout = p_timeout
	host.add_child(p)
	p.build()
	return p


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 120
	name = "InvitePopup"


func build() -> void:
	_left = timeout
	_card = MetaUI.panel(Color(0.1, 0.06, 0.15, 0.98), MetaUI.GOLD_HI, 2, 8, 16)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.anchor_left = 0.5
	_card.anchor_right = 0.5
	_card.offset_left = -260
	_card.offset_right = 260
	_card.offset_top = 18
	add_child(_card)
	var v = MetaUI.vbox(8)
	_card.add_child(v)
	var nm = str(invite.get("name", ""))
	var t = MetaUI.label("%s 邀请你组队" % (nm if nm != "" else "好友"), 22, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	t.name = "InviteTitle"
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	var sub = MetaUI.label("接受后进入对方的队伍，一起打匹配或排位（同一边）", 15, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	join_btn = MetaButton.new("接受", MetaButton.Kind.PRIMARY, Vector2(150, 50))
	join_btn.pressed.connect(answer.bind(true))
	row.add_child(join_btn)
	decline_btn = MetaButton.new("拒绝", MetaButton.Kind.NORMAL, Vector2(130, 50))
	decline_btn.pressed.connect(answer.bind(false))
	row.add_child(decline_btn)
	_count = MetaUI.label("", 12, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_count)
	MetaUI.sfx("notify")
	_card.modulate.a = 0.0
	_card.position.y -= 30.0
	var tw = create_tween()
	tw.tween_property(_card, "modulate:a", 1.0, 0.18)
	tw.parallel().tween_property(_card, "position:y", _card.position.y + 30.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if _done:
		return
	_left -= delta
	if _count != null:
		_count.text = "%d 秒后自动拒绝" % ceili(maxf(_left, 0.0))
	if _left <= 0.0:
		answer(false)


func answer(accepted: bool) -> void:
	if _done:
		return
	_done = true
	answered.emit(accepted)
	queue_free()


func _input(event: InputEvent) -> void:
	if not _done and TouchMode.is_cancel_key(event):
		get_viewport().set_input_as_handled()
		answer(false)
