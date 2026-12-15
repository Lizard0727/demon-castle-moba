class_name MetaBuildEditor
extends Control
## 出装顺序 editor (docs/hero-screen.md, docs/items.md): modal overlay to order a hero's item purchases before a match.
## Left: the ordered list (drag a row, or use the arrows) + 3 presets + 恢复推荐 + totals / warnings. Right: item picker with
## category tabs and search. Saved per hero in ProfileStore (set_build / presets); the in-match strip (HudRecommend) and the
## shop's 我的出装 follow it. Works for any hero, no ids hardcoded.

signal closed

const ROW_H := 48.0
const MAX_SLOTS := 6        ## inventory size (balance hero.max_items); more entries only warn

var hero_id: String = ""
var profile: ProfileStore = null
var _ids: Array = []            ## working list (saved on every edit)
var _custom: bool = false       ## false while showing the untouched system recommendation
var _filter: String = "all"
var _search: String = ""
var _list_box: VBoxContainer
var _pick_box: VBoxContainer
var _foot: Label
var _warn: Label
var _title_sub: Label
var _preset_btns: Array = []
var _cat_btns: Dictionary = {}
var _by_id: Dictionary = {}


static func open(host: Node, p_hero: String, p_profile: ProfileStore) -> MetaBuildEditor:
	var e = MetaBuildEditor.new()
	e.hero_id = p_hero
	e.profile = p_profile if p_profile != null else ProfileStore.shared()
	host.add_child(e)
	e.build()
	return e


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 104
	name = "BuildEditor"


# ----------------------------------------------------------------------------- model

func hero() -> Dictionary:
	return MetaData.hero(hero_id)


static func recommended(h: Dictionary) -> Array:
	return ShopPanel.recommended_build(h, MetaData.items())


## Loads the selected preset (or the recommendation when it is empty).
func reload() -> void:
	var saved = profile.get_build(hero_id)
	_custom = not saved.is_empty()
	_ids = saved if _custom else recommended(hero())


func current_ids() -> Array:
	return _ids.duplicate()


func is_custom() -> bool:
	return _custom


func _commit(new_ids: Array) -> void:
	_ids = ProfileStore.clean_build(new_ids)
	_custom = true
	profile.set_build(hero_id, _ids)
	refresh()


## Appends an item (ignored for unknown / duplicate ids and beyond ProfileStore.BUILD_MAX). Returns true when added.
func add_item(id: String) -> bool:
	if _ids.has(id) or MetaData.item(id).is_empty() or _ids.size() >= ProfileStore.BUILD_MAX:
		return false
	var l = _ids.duplicate()
	l.append(id)
	_commit(l)
	return true


func remove_at(i: int) -> void:
	if i < 0 or i >= _ids.size():
		return
	var l = _ids.duplicate()
	l.remove_at(i)
	if l.is_empty():
		reset_recommended()
		return
	_commit(l)


## Moves entry `i` by `d` places (negative = earlier).
func move(i: int, d: int) -> void:
	move_to(i, i + d)


func move_to(i: int, j: int) -> void:
	if i < 0 or i >= _ids.size() or j < 0 or j >= _ids.size() or i == j:
		return
	var l = _ids.duplicate()
	var v = l[i]
	l.remove_at(i)
	l.insert(j, v)
	_commit(l)


## 恢复推荐: clears the selected preset so the system recommendation applies again.
func reset_recommended() -> void:
	profile.set_build(hero_id, [])
	reload()
	refresh()


func select_preset(n: int) -> void:
	profile.select_build_preset(hero_id, n)
	reload()
	refresh()


func total_cost() -> int:
	var t = 0
	for id in _ids:
		t += int(MetaData.item(str(id)).get("cost", 0))
	return t


func has_boots() -> bool:
	for id in _ids:
		if str(MetaData.item(str(id)).get("cat", "")) == "move":
			return true
	return false


## Warning lines for the current list.
func warnings() -> Array:
	var w: Array = []
	if _ids.size() > MAX_SLOTS:
		w.append("出装 %d 件，超过 %d 个物品栏：最后 %d 件无法同时持有，请先卖出旧装备或精简。" % [_ids.size(), MAX_SLOTS, _ids.size() - MAX_SLOTS])
	if not has_boots():
		w.append("没有鞋子（移动类装备），机动性会偏低。")
	if not _custom:
		w.append("当前为系统推荐，任意修改后将保存为你的方案。")
	return w


## Stat value / price for an item (>=100% = efficient, see docs/items.md).
static func efficiency(item: Dictionary) -> float:
	var cost = float(item.get("cost", 0))
	if cost <= 0.0:
		return 0.0
	var v = 0.0
	for k in ShopPanel.REC_WEIGHT.keys():
		if item.has(k):
			v += float(ShopPanel.REC_WEIGHT[k]) * float(item[k])
	if item.has("passive") and item["passive"] is Dictionary:
		v += float((item["passive"] as Dictionary).get("value", 0.0))
	return v / cost


# ----------------------------------------------------------------------------- UI

func build() -> void:
	for it in MetaData.items():
		_by_id[str(it["id"])] = it
	reload()
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.74)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel = MetaUI.panel(Color(0.06, 0.045, 0.09, 0.99), MetaUI.GOLD, 2, 6, 12)
	var vp = get_viewport_rect().size if is_inside_tree() else Vector2(1280, 720)
	panel.custom_minimum_size = Vector2(minf(1200.0, vp.x - 24.0), minf(680.0, vp.y - 24.0))
	center.add_child(panel)
	var v = MetaUI.vbox(6)
	panel.add_child(v)
	var head = MetaUI.hbox(12)
	v.add_child(head)
	head.add_child(MetaUI.label("出装顺序", 26, MetaUI.GOLD_HI))
	_title_sub = MetaUI.label("", 16, MetaUI.DIM)
	_title_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_title_sub)
	head.add_child(MetaUI.spacer())
	var done = MetaButton.new("完成", MetaButton.Kind.PRIMARY, Vector2(120, 44))
	done.name = "BuildDone"
	done.pressed.connect(close_editor)
	head.add_child(done)
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var split = MetaUI.hbox(14)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	split.add_child(_build_left())
	split.add_child(_build_right())
	refresh()


func _build_left() -> Control:
	var col = MetaUI.vbox(6)
	col.custom_minimum_size = Vector2(500, 0)
	var pr = MetaUI.hbox(6)
	col.add_child(pr)
	pr.add_child(MetaUI.label("出装方案", 14, MetaUI.DIM))
	for i in range(ProfileStore.BUILD_PRESETS):
		var b = MetaButton.new("方案 %d" % (i + 1), MetaButton.Kind.TAB, Vector2(78, 44))
		b.name = "Preset%d" % (i + 1)
		b.pressed.connect(select_preset.bind(i + 1))
		pr.add_child(b)
		_preset_btns.append(b)
	pr.add_child(MetaUI.spacer())
	var rb = MetaButton.new("恢复推荐", MetaButton.Kind.NORMAL, Vector2(112, 44))
	rb.name = "BuildReset"
	rb.pressed.connect(reset_recommended)
	pr.add_child(rb)
	var sc = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 10
	col.add_child(sc)
	_list_box = MetaUI.vbox(3)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list_box)
	_foot = MetaUI.label("", 15, MetaUI.GOLD_HI)
	col.add_child(_foot)
	_warn = MetaUI.label("", 13, Color(0.95, 0.62, 0.35))
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn.custom_minimum_size = Vector2(480, 0)
	col.add_child(_warn)
	return col


func _build_right() -> Control:
	var col = MetaUI.vbox(6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sr = MetaUI.hbox(6)
	col.add_child(sr)
	var search = LineEdit.new()
	search.name = "BuildSearch"
	search.placeholder_text = "搜索装备 / 属性 / 配方…"
	search.custom_minimum_size = Vector2(240, 40)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.clear_button_enabled = true
	TouchMode.ensure_target(search)
	search.text_changed.connect(func(t: String):
		_search = t.strip_edges().to_lower()
		_fill_picker())
	sr.add_child(search)
	var cr = HFlowContainer.new()
	cr.add_theme_constant_override("h_separation", 5)
	cr.add_theme_constant_override("v_separation", 4)
	col.add_child(cr)
	var cats = ["all"]
	var used = {}
	for it in MetaData.items():
		used[str(it.get("cat", ""))] = true
	for c in ShopPanel.category_order():
		if used.has(str(c)):
			cats.append(str(c))
	for c in used.keys():
		if not cats.has(c):
			cats.append(c)
	for c in cats:
		var b = MetaButton.new("全部" if c == "all" else ShopPanel.category_name(c), MetaButton.Kind.TAB, Vector2(70, 40))
		b.button_pressed = c == _filter
		b.pressed.connect(set_category.bind(c))
		cr.add_child(b)
		_cat_btns[c] = b
	var sc = ScrollContainer.new()
	sc.name = "BuildPickScroll"
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 10
	col.add_child(sc)
	_pick_box = MetaUI.vbox(3)
	_pick_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_pick_box)
	return col


func set_category(c: String) -> void:
	_filter = c
	for k in _cat_btns.keys():
		(_cat_btns[k] as Button).button_pressed = k == c
	_fill_picker()


func set_search(t: String) -> void:
	_search = t.strip_edges().to_lower()
	_fill_picker()


func refresh() -> void:
	if _list_box == null:
		return
	_title_sub.text = "· %s%s" % [MetaData.hero_name(hero_id), "" if _custom else "（系统推荐）"]
	var sel = profile.build_preset(hero_id)
	for i in range(_preset_btns.size()):
		(_preset_btns[i] as Button).button_pressed = i + 1 == sel
	_fill_list()
	_fill_picker()
	var eff_sum = 0.0
	for id in _ids:
		eff_sum += efficiency(_by_id.get(str(id), {})) * float(_by_id.get(str(id), {}).get("cost", 0))
	var cost = total_cost()
	_foot.text = "共 %d 件   总价 %d 金   综合效率 %d%%" % [_ids.size(), cost, int(round(eff_sum / maxf(1.0, float(cost)) * 100.0))]
	_warn.text = "\n".join(PackedStringArray(warnings()))


func _fill_list() -> void:
	for c in _list_box.get_children():
		_list_box.remove_child(c)
		c.queue_free()
	for i in range(_ids.size()):
		_list_box.add_child(_make_row(i))
	if _ids.is_empty():
		_list_box.add_child(MetaUI.label("（空）在右侧选择装备加入", 15, MetaUI.DIM))


func _make_row(i: int) -> Control:
	var id = str(_ids[i])
	var it: Dictionary = _by_id.get(id, {})
	var row = _Row.new()
	row.editor = self
	row.index = i
	row.name = "BuildRow%d" % i
	row.custom_minimum_size = Vector2(0, ROW_H)
	row.add_theme_stylebox_override("panel", MetaUI.box(Color(0.1, 0.075, 0.14, 0.9), MetaUI.GOLD_DIM if i < MAX_SLOTS else Color(0.8, 0.4, 0.3), 1, 4, 4))
	var h = MetaUI.hbox(6)
	row.add_child(h)
	var n = MetaUI.label("%d" % (i + 1), 18, MetaUI.GOLD_HI if i < MAX_SLOTS else Color(0.9, 0.5, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
	n.custom_minimum_size = Vector2(22, 0)
	h.add_child(n)
	h.add_child(_icon(id, 38))
	var tv = MetaUI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_child(MetaUI.label("%s   %d 金" % [it.get("name", id), int(it.get("cost", 0))], 15, MetaUI.CREAM))
	var sm = MetaUI.label(ShopPanel.item_summary(it), 12, MetaUI.DIM)
	sm.clip_text = true
	sm.custom_minimum_size = Vector2(150, 0)
	tv.add_child(sm)
	h.add_child(tv)
	h.add_child(_btn("▲", move.bind(i, -1), i > 0, "BuildUp%d" % i))
	h.add_child(_btn("▼", move.bind(i, 1), i < _ids.size() - 1, "BuildDown%d" % i))
	h.add_child(_btn("✕", remove_at.bind(i), true, "BuildDel%d" % i))
	return row


func _btn(text: String, cb: Callable, enabled: bool, nm: String) -> Button:
	var b = MetaButton.new(text, MetaButton.Kind.NORMAL, Vector2(44, 44))
	b.name = nm
	b.disabled = not enabled
	b.pressed.connect(cb)
	return b


func _icon(id: String, sz: float) -> Control:
	var t = TextureRect.new()
	t.texture = ShopPanel.item_icon(id)
	t.custom_minimum_size = Vector2(sz, sz)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## Items matching the category / search filter, cheapest tier first.
func filtered_items() -> Array:
	var out: Array = []
	for it in MetaData.items():
		if _filter != "all" and str(it.get("cat", "")) != _filter:
			continue
		if _search != "":
			var comps = []
			for c in it.get("build_from", []):
				comps.append(str(_by_id.get(str(c), {}).get("name", c)))
			var hay = ("%s %s %s %s %s" % [it.get("name", ""), it.get("id", ""), ShopPanel.item_summary(it), " ".join(PackedStringArray(comps)), it.get("desc", "")]).to_lower()
			if hay.find(_search) == -1:
				continue
		out.append(it)
	out.sort_custom(func(a, b): return int(a.get("tier", 1)) < int(b.get("tier", 1)) if int(a.get("tier", 1)) != int(b.get("tier", 1)) else int(a.get("cost", 0)) < int(b.get("cost", 0)))
	return out


func _fill_picker() -> void:
	if _pick_box == null:
		return
	for c in _pick_box.get_children():
		_pick_box.remove_child(c)
		c.queue_free()
	var list = filtered_items()
	for it in list:
		_pick_box.add_child(_pick_row(it))
	if list.is_empty():
		_pick_box.add_child(MetaUI.label("没有符合条件的装备", 16, MetaUI.DIM))


func _pick_row(it: Dictionary) -> Control:
	var id = str(it["id"])
	var inb = _ids.has(id)
	var row = MetaUI.panel(Color(0.08, 0.06, 0.11, 0.85), MetaUI.GOLD if not inb else Color(0.35, 0.6, 0.4), 1, 4, 4)
	row.name = "Pick_" + id
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var h = MetaUI.hbox(8)
	row.add_child(h)
	h.add_child(_icon(id, 42))
	var tv = MetaUI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cat_col = ShopPanel.CAT_COLORS.get(str(it.get("cat", "")), MetaUI.CREAM)
	var eff = efficiency(it)
	tv.add_child(MetaUI.label("%s  %s   %d 金%s" % [it.get("name", id), ShopPanel.TIER_TEXT[clampi(int(it.get("tier", 1)), 1, 3)], int(it.get("cost", 0)),
		("   效率 %d%%" % int(round(eff * 100.0))) if eff > 0.0 else ""], 15, cat_col))
	var sm = MetaUI.label(ShopPanel.item_summary(it), 12, MetaUI.DIM)
	sm.clip_text = true
	sm.custom_minimum_size = Vector2(120, 0)
	tv.add_child(sm)
	if it.has("build_from"):
		var names = []
		for c in it["build_from"]:
			names.append(str(_by_id.get(str(c), {}).get("name", c)))
		var rl = MetaUI.label("配方：" + " + ".join(PackedStringArray(names)), 12, Color(0.7, 0.6, 0.4))
		rl.clip_text = true
		rl.custom_minimum_size = Vector2(120, 0)
		tv.add_child(rl)
	h.add_child(tv)
	var ab = MetaButton.new("已加入" if inb else "加入", MetaButton.Kind.NORMAL, Vector2(76, 44))
	ab.name = "Add_" + id
	ab.disabled = inb or _ids.size() >= ProfileStore.BUILD_MAX
	ab.pressed.connect(add_item.bind(id))
	h.add_child(ab)
	return row


func close_editor() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if TouchMode.is_cancel_key(event):
		get_viewport().set_input_as_handled()
		close_editor()


## Draggable list row (drop on another row to move the item there).
class _Row extends PanelContainer:
	var editor = null
	var index := 0

	func _get_drag_data(_pos: Vector2):
		var p = Label.new()
		p.text = "  %d  " % (index + 1)
		p.add_theme_font_size_override("font_size", 22)
		set_drag_preview(p)
		return {"build_idx": index}

	func _can_drop_data(_pos: Vector2, data) -> bool:
		return data is Dictionary and data.has("build_idx")

	func _drop_data(_pos: Vector2, data) -> void:
		editor.move_to(int(data["build_idx"]), index)
