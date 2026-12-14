class_name MetaHeroScreen
extends MetaScreen
## Hero collection + shop: filterable card grid and a detail panel (concept art, stats, skills, mastery, buy).

signal profile_changed

var _filter: String = "all"
var _search: String = ""
var _owned_only: bool = false
var initial_hero: String = ""   ## preselected hero (e.g. from the event hub)
var _selected: String = ""
var _grid: GridContainer
var _cards: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _detail: PanelContainer
var _gold_label: Label
var _gold_box: Control
var _count_label: Label


func _build() -> void:
	add_background(Color(0.3, 0.12, 0.4), Color(0.1, 0.25, 0.3), 0.35)
	add_content(true, "英雄")
	# currency chip in header
	var g = make_currency("gold", profile.gold() if profile else 0)
	_gold_label = g["label"]
	_gold_box = g["box"]
	_header.add_child(_gold_box)
	var split = MetaUI.hbox(16)
	_content.add_child(split)
	var left = MetaUI.vbox(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	_build_filters(left)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	_detail = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 12)
	_detail.custom_minimum_size = Vector2(530, 0)
	split.add_child(_detail)
	_rebuild_grid()
	var ids = MetaData.hero_ids()
	if initial_hero != "" and ids.has(initial_hero):
		select_hero(initial_hero)
	elif not ids.is_empty():
		select_hero(ids[0])


## Selects a hero and shows its details.
func select_hero(id: String) -> void:
	_selected = id
	for k in _cards.keys():
		(_cards[k] as MetaHeroCard).selected = (k == id)
	_rebuild_detail()


func _build_filters(parent: Control) -> void:
	var row = MetaUI.hbox(6)
	parent.add_child(row)
	var all_btn = MetaButton.new("全部", MetaButton.Kind.TAB, Vector2(62, 34))
	all_btn.button_pressed = true
	all_btn.pressed.connect(_set_filter.bind("all"))
	row.add_child(all_btn)
	_tab_buttons["all"] = all_btn
	for t in MetaData.role_tabs_in_use():
		var b = MetaButton.new(str(t["name"]), MetaButton.Kind.TAB, Vector2(62, 34))
		b.pressed.connect(_set_filter.bind(str(t["id"])))
		row.add_child(b)
		_tab_buttons[str(t["id"])] = b
	var row2 = MetaUI.hbox(8)
	parent.add_child(row2)
	var search = LineEdit.new()
	search.placeholder_text = "搜索英雄…"
	search.custom_minimum_size = Vector2(200, 34)
	search.clear_button_enabled = true
	search.text_changed.connect(func(t: String):
		_search = t.strip_edges().to_lower()
		_rebuild_grid())
	row2.add_child(search)
	var own = MetaButton.new("仅已拥有", MetaButton.Kind.TAB, Vector2(96, 34))
	own.pressed.connect(func():
		_owned_only = own.button_pressed
		_rebuild_grid())
	row2.add_child(own)
	_count_label = MetaUI.label("", 14, MetaUI.DIM)
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row2.add_child(_count_label)


func _set_filter(id: String) -> void:
	_filter = id
	for k in _tab_buttons.keys():
		(_tab_buttons[k] as Button).button_pressed = (k == id)
	_rebuild_grid()


func _matches(h: Dictionary) -> bool:
	var id = str(h["id"])
	if _filter != "all" and MetaData.role_category(h) != _filter:
		return false
	if _owned_only and profile != null and not profile.owns(id):
		return false
	if _search != "":
		var hay = ("%s %s %s %s" % [h.get("name", ""), h.get("cls", ""), h.get("role", ""), id]).to_lower()
		if hay.find(_search) == -1:
			return false
	return true


func _rebuild_grid() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_cards.clear()
	var shown = 0
	for h in MetaData.heroes():
		if not _matches(h):
			continue
		var id = str(h["id"])
		var card = MetaHeroCard.new(id, false)
		var owned = profile == null or profile.owns(id)
		card.locked = not owned
		if owned:
			card.sub_text = "本周免费" if (profile != null and profile.is_free(id) and not (profile.data["heroes"] as Array).has(id)) else "已拥有"
			card.sub_color = MetaUI.GREEN
		else:
			card.sub_text = "%d 旧印" % (profile.hero_price(id) if profile != null else MetaData.hero_price(id))
			card.sub_color = MetaUI.GOLD_HI
		if profile != null and profile.is_free(id):
			card.tag_text = "免费"
		card.selected = id == _selected
		card.pressed.connect(select_hero)
		_grid.add_child(card)
		card.refresh()
		_cards[id] = card
		shown += 1
	_count_label.text = "共 %d 位，已拥有 %d 位" % [MetaData.heroes().size(), profile.owned_ids().size() if profile else 0]
	if shown == 0:
		var empty = MetaUI.label("没有符合条件的英雄", 18, MetaUI.DIM)
		_grid.add_child(empty)


func _stat_max(key: String) -> float:
	var m = 1.0
	for h in MetaData.heroes():
		m = maxf(m, float(h.get(key, 0.0)))
	return m


func _stat_row(label: String, value: float, vmax: float, text: String, color: Color) -> Control:
	var row = MetaUI.hbox(8)
	var l = MetaUI.label(label, 14, MetaUI.DIM)
	l.custom_minimum_size = Vector2(44, 0)
	row.add_child(l)
	var b = MetaUI.bar(color, 10)
	b.value = clampf(value / vmax, 0.0, 1.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	var v = MetaUI.label(text, 14, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_RIGHT)
	v.custom_minimum_size = Vector2(46, 0)
	row.add_child(v)
	return row


func _rebuild_detail() -> void:
	for c in _detail.get_children():
		c.queue_free()
	var h = MetaData.hero(_selected)
	if h.is_empty():
		return
	var id = _selected
	var v = MetaUI.vbox(8)
	_detail.add_child(v)
	var top = MetaUI.hbox(14)
	v.add_child(top)
	var art = MetaPortrait.new(id, Vector2(190, 253))
	art.use_concept = true
	art.border = MetaUI.GOLD
	top.add_child(art)
	var info = MetaUI.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(info)
	var nm = MetaUI.label(str(h["name"]), 24, MetaUI.GOLD_HI)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.custom_minimum_size = Vector2(240, 0)
	info.add_child(nm)
	info.add_child(MetaUI.label("%s  ·  %s" % [h.get("cls", ""), h.get("role", "")], 15, MetaUI.DIM))
	info.add_child(MetaUI.hsep(MetaUI.GOLD))
	info.add_child(_stat_row("生命", float(h["hp"]), _stat_max("hp"), str(int(h["hp"])), Color(0.8, 0.25, 0.3)))
	info.add_child(_stat_row("攻击", float(h["atk"]), _stat_max("atk"), str(int(h["atk"])), Color(0.9, 0.6, 0.25)))
	info.add_child(_stat_row("射程", float(h["range"]), _stat_max("range"), "%.1f" % float(h["range"]), Color(0.4, 0.65, 0.95)))
	info.add_child(_stat_row("移速", float(h["speed"]), _stat_max("speed"), "%.1f" % float(h["speed"]), Color(0.45, 0.8, 0.55)))
	if profile != null:
		var m = profile.hero_mastery(id)
		var mh = MetaUI.hbox(6)
		mh.add_child(MetaUI.label("熟练度", 14, MetaUI.ESSENCE))
		mh.add_child(MetaUI.label("Lv.%d" % int(m["level"]), 16, MetaUI.GOLD_HI))
		info.add_child(mh)
		var mb = MetaUI.bar(MetaUI.ESSENCE, 8)
		mb.value = float(m["frac"])
		info.add_child(mb)
		info.add_child(MetaUI.label(("%d / %d" % [int(m["into"]), int(m["need"])]) if int(m["need"]) > 0 else "已满级", 12, MetaUI.DIM))
	if h.has("lore") and str(h["lore"]) != "":
		var lore = MetaUI.label(str(h["lore"]), 13, Color(0.8, 0.74, 0.66))
		lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lore.custom_minimum_size = Vector2(470, 0)
		v.add_child(lore)
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	for sk in h.get("skills", []):
		var row = MetaUI.hbox(10)
		row.add_child(MetaSkillIcon.new(id, str(sk.get("key", "Q")), 46))
		var col = MetaUI.vbox(1)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(MetaUI.label("%s  [%s]" % [sk.get("name", ""), sk.get("key", "")], 16, MetaUI.CREAM))
		var d = MetaUI.label(MetaData.skill_desc(sk), 13, MetaUI.DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(380, 0)
		col.add_child(d)
		row.add_child(col)
		v.add_child(row)
	v.add_child(MetaUI.spacer(false))
	v.add_child(_build_buy_row(id))


func _build_buy_row(id: String) -> Control:
	var row = MetaUI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	if profile == null:
		return row
	if profile.owns(id):
		var txt = "本周免费轮换，可直接使用" if (profile.is_free(id) and not (profile.data["heroes"] as Array).has(id)) else "已拥有"
		var p = MetaUI.panel(Color(0.08, 0.16, 0.1), Color(0.3, 0.6, 0.4), 2, 4, 8)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.add_child(MetaUI.label(txt, 18, MetaUI.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
		row.add_child(p)
	else:
		var price = profile.hero_price(id)
		var cp = LiveEvents.coupon_pct(profile, id)
		var b = MetaButton.new("购买   %d 旧印%s" % [price, "（折扣券 -%d%%）" % cp if cp > 0 else ""], MetaButton.Kind.PRIMARY, Vector2(0, 48))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_buy.bind(id))
		row.add_child(b)
	return row


func _on_buy(id: String) -> void:
	var price = profile.hero_price(id)
	if not profile.can_afford(id):
		MetaUI.shake(_gold_box)
		_gold_label.add_theme_color_override("font_color", MetaUI.RED)
		var tw = create_tween()
		tw.tween_interval(0.8)
		tw.tween_callback(func(): _gold_label.add_theme_color_override("font_color", MetaUI.GOLD_HI))
		MetaUI.toast(self, "旧印不足，还差 %d" % (price - profile.gold()), MetaUI.RED)
		return
	var d = MetaDialog.ask(self, "解锁英雄", "花费 %d 旧印解锁「%s」？" % [price, MetaData.hero_name(id)], "解锁", "取消")
	d.confirmed.connect(func():
		if profile.buy_hero(id):
			MetaUI.sfx("buy")
			MetaUI.toast(self, "已解锁：%s" % MetaData.hero_name(id), MetaUI.GREEN)
			_gold_label.text = str(profile.gold())
			_rebuild_grid()
			_rebuild_detail()
			profile_changed.emit())


## Updates currency display (call when profile changes externally).
func refresh() -> void:
	if _gold_label != null and profile != null:
		_gold_label.text = str(profile.gold())
