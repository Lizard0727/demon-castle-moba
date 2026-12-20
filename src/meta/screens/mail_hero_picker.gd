class_name MailHeroPicker
extends Control
## 英雄任选箱 picker (docs/mailbox.md): modal overlay listing the heroes the player does not own yet. Choose exactly
## `need` of them, 确认选择 -> a confirm dialog -> `confirmed(picks)`. 关闭 / Esc / back cancels (the box stays unclaimed).
## Usage: MailHeroPicker.open(host, candidates, need, note).confirmed.connect(...)

signal confirmed(picks: Array)
signal closed

var candidates: Array = []
var need: int = 3
var note: String = ""          ## extra line, e.g. the fallback currency for boxes bigger than the missing heroes
var title: String = "英雄任选箱"  ## header (the 活动 hub uses it for 联动英雄三选一)
var picks: Array = []
var _cards: Dictionary = {}
var _count_label: Label
var _info_label: Label
var _confirm: MetaButton


static func open(host: Node, p_candidates: Array, p_need: int, p_note: String = "", p_title: String = "") -> MailHeroPicker:
	var d = MailHeroPicker.new()
	if p_title != "":
		d.title = p_title
	d.candidates = p_candidates
	d.need = p_need
	d.note = p_note
	host.add_child(d)
	d.build()
	return d


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 103
	name = "MailHeroPicker"


func build() -> void:
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel = MetaUI.panel(Color(0.06, 0.045, 0.09, 0.99), MetaUI.GOLD, 2, 6, 16)
	var vp = get_viewport_rect().size if is_inside_tree() else Vector2(1280, 720)
	var pw = minf(1120.0, vp.x - 32.0)
	if candidates.size() <= 6:   # a short list (活动 三选一) gets a compact box instead of an empty full-screen one
		pw = minf(640.0, vp.x - 32.0)
	panel.custom_minimum_size = Vector2(pw, minf(640.0 if candidates.size() > 6 else 340.0, vp.y - 32.0))
	center.add_child(panel)
	var v = MetaUI.vbox(8)
	panel.add_child(v)
	var head = MetaUI.hbox(12)
	v.add_child(head)
	head.add_child(MetaUI.label(title, 26, MetaUI.GOLD_HI))
	_count_label = MetaUI.label("", 22, MetaUI.CREAM)
	_count_label.name = "PickCount"
	head.add_child(_count_label)
	head.add_child(MetaUI.spacer())
	var close = MetaButton.new("关闭", MetaButton.Kind.NORMAL, Vector2(100, 44))
	close.name = "PickClose"
	close.pressed.connect(close_picker)
	head.add_child(close)
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var hint = "从下面还没有的英雄里选出 %d 位，永久加入英雄库。点英雄选中，再点一次取消。" % need
	if title != "英雄任选箱" and note != "":
		hint = note   # a caller with its own title (活动 三选一) writes the whole hint
	elif note != "":
		hint += "\n" + note
	var hl = MetaUI.label(hint, 15, MetaUI.DIM)
	hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hl)
	var sc = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var grid = GridContainer.new()
	grid.name = "PickGrid"
	grid.columns = maxi(int((pw - 60.0) / 96.0), 3)
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	sc.add_child(grid)
	for id in candidates:
		var card = MetaHeroCard.new(str(id), true)
		card.name = "Pick_" + str(id)
		card.pressed.connect(_toggle)
		grid.add_child(card)
		card.refresh()
		_cards[str(id)] = card
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var foot = MetaUI.hbox(12)
	v.add_child(foot)
	_info_label = MetaUI.label("", 16, MetaUI.CREAM)
	_info_label.name = "PickInfo"
	_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_label.clip_text = true
	foot.add_child(_info_label)
	_confirm = MetaButton.new("确认选择", MetaButton.Kind.PRIMARY, Vector2(160, 48))
	_confirm.name = "PickConfirm"
	_confirm.pressed.connect(_on_confirm)
	foot.add_child(_confirm)
	var cancel = MetaButton.new("取消", MetaButton.Kind.NORMAL, Vector2(110, 48))
	cancel.name = "PickCancel"
	cancel.pressed.connect(close_picker)
	foot.add_child(cancel)
	_refresh()


func _toggle(id: String) -> void:
	if picks.has(id):
		picks.erase(id)
	elif picks.size() < need:
		picks.append(id)
	else:
		MetaUI.toast(self, "最多选 %d 位，先取消一位再换" % need, MetaUI.GOLD_HI)
		return
	_refresh()


func _refresh() -> void:
	_count_label.text = "已选 %d / %d" % [picks.size(), need]
	_count_label.add_theme_color_override("font_color", MetaUI.GREEN if picks.size() == need else MetaUI.CREAM)
	for id in _cards.keys():
		var c: MetaHeroCard = _cards[id]
		c.selected = picks.has(id)
		c.refresh()
	if picks.is_empty():
		_info_label.text = "还没有选择英雄"
	else:
		var names = []
		for id in picks:
			names.append(MetaData.hero_name(str(id)))
		_info_label.text = "已选：" + "、".join(names)
	_confirm.disabled = picks.size() != need


func _on_confirm() -> void:
	if picks.size() != need:
		return
	var names = []
	for id in picks:
		names.append(MetaData.hero_name(str(id)))
	var d = MetaDialog.ask(self, "确认选择", "将永久获得：\n%s\n\n领取后不能更改。" % "\n".join(names), "确认领取", "返回")
	d.confirmed.connect(func():
		confirmed.emit(picks.duplicate())
		queue_free())


func close_picker() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		for c in get_children():
			if c is MetaDialog:
				return   # the confirm dialog handles its own Esc
		get_viewport().set_input_as_handled()
		close_picker()
