class_name MetaRuneScreen
extends MetaScreen
## 铭文徽记 (src/meta/runes.gd, docs/runes.md): one rune per lane. Left: the five runes with their levels.
## Middle: the selected rune's level, xp, main stats at the current level and the 精粹 upgrade buttons.
## Right: the equipped gems (1 effect + 2 stat) above the gem lists; a click equips a gem (stat gems: the
## clicked gem replaces the older of the two). Locked gems show the rune level that unlocks them.

signal runes_changed

var lane: String = "top"
var _tabs: VBoxContainer
var _mid: VBoxContainer
var _right: VBoxContainer
var _essence_label: Label


## Small drawn gem (MetaRuneBadge.draw_gem): an effect gem in its own shape, a stat gem as a diamond.
class GemIcon extends Control:
	var color := Color.WHITE
	var shape: Array = ["poly", 4, "none"]
	var locked := false

	func _init(c: Color, p_shape: Array, lock: bool, sz: float = 34.0) -> void:
		color = c
		shape = p_shape
		locked = lock
		custom_minimum_size = Vector2(sz, sz)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		MetaRuneBadge.draw_gem(self, size * 0.5, minf(size.x, size.y) * 0.44, color, shape, locked)


func _build() -> void:
	if Runes.for_lane(lane).is_empty():
		lane = str(Runes.all()[0]["lane"])
	add_background(Color(0.22, 0.12, 0.36), Color(0.08, 0.22, 0.3), 0.35)
	add_content(true, "铭文徽记")
	var ess = make_currency("essence", profile.essence())
	_essence_label = ess["label"]
	(ess["box"] as Control).tooltip_text = "精粹：可换铭文经验"
	_header.add_child(ess["box"])
	var row = MetaUI.hbox(14)
	_content.add_child(row)
	var left = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 10)
	left.custom_minimum_size = Vector2(230, 0)
	row.add_child(left)
	_tabs = MetaUI.vbox(8)
	left.add_child(_tabs)
	var midp = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	midp.custom_minimum_size = Vector2(360, 0)
	row.add_child(midp)
	_mid = MetaUI.vbox(10)
	midp.add_child(_mid)
	var rightp = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 12)
	rightp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rightp)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rightp.add_child(scroll)
	_right = MetaUI.vbox(8)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_right)
	refresh()


func refresh() -> void:
	_essence_label.text = str(profile.essence())
	_fill_tabs()
	_fill_mid()
	_fill_right()


func select(p_lane: String) -> void:
	lane = p_lane
	refresh()


func _lane_name(l: String) -> String:
	return str(GameData.load_json("res://assets/data/role_names.json").get("lanes", {}).get(l, {}).get("name", l))


func _clear(c: Control) -> void:
	for ch in c.get_children():
		ch.queue_free()


func _fill_tabs() -> void:
	_clear(_tabs)
	_tabs.add_child(MetaUI.label("各路铭文", 15, MetaUI.DIM))
	for r in Runes.all():
		var l := str(r["lane"])
		var e := profile.rune_entry(l)
		var on := l == lane
		var b = Button.new()
		b.name = "RuneTab_" + l
		b.custom_minimum_size = Vector2(206, 64)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var bg := MetaUI.box(Color(0.16, 0.11, 0.22) if on else Color(0.08, 0.06, 0.12), MetaUI.GOLD_HI if on else MetaUI.GOLD_DIM, 2 if on else 1, 5, 6)
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, bg)
		var h = MetaUI.hbox(10)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		MetaUI.fill(h)
		h.offset_left = 10
		b.add_child(h)
		h.add_child(_badge(r, 44))
		var v = MetaUI.vbox(0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_child(v)
		v.add_child(MetaUI.label(str(r["name"]), 17, MetaUI.CREAM if on else Color(0.85, 0.78, 0.66)))
		v.add_child(MetaUI.label("%s · %d 级" % [_lane_name(l), int(e["level"])], 13, MetaUI.DIM))
		b.pressed.connect(func():
			MetaUI.sfx("click")
			select(l))
		_tabs.add_child(b)


## Round badge with the rune's one-character icon.
func _badge(r: Dictionary, sz: int) -> Control:
	var col := Color(str(r.get("color", "#c8a060")))
	var p = MetaUI.panel(col.darkened(0.55), col, 2, int(sz / 2), 0)
	p.custom_minimum_size = Vector2(sz, sz)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t = MetaUI.label(str(r.get("icon", "?")), int(sz * 0.5), col.lightened(0.35), HORIZONTAL_ALIGNMENT_CENTER)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(t)
	return p


func _fill_mid() -> void:
	_clear(_mid)
	var r := Runes.for_lane(lane)
	var e := profile.rune_entry(lane)
	var pr := Runes.progress(int(e["xp"]))
	var top = MetaUI.hbox(14)
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	_mid.add_child(top)
	top.add_child(_badge(r, 72))
	var tv = MetaUI.vbox(2)
	top.add_child(tv)
	tv.add_child(MetaUI.label(str(r["name"]), 26, MetaUI.GOLD_HI))
	tv.add_child(MetaUI.label("分路：%s" % _lane_name(lane), 14, MetaUI.DIM))
	top.add_child(MetaUI.spacer())
	var pv = MetaUI.vbox(2)
	pv.add_child(MetaRuneBadge.new({"level": e["level"], "effect": e["effect"], "stats": e["stats"]}, lane, 40))
	pv.add_child(MetaUI.label("别人看到的", 11, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	top.add_child(pv)
	var desc = MetaUI.label(str(r.get("desc", "")), 14, Color(0.82, 0.76, 0.66))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(320, 0)
	_mid.add_child(desc)
	_mid.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var lv = MetaUI.label("%d / %d 级" % [int(pr["level"]), Runes.level_cap()], 24, MetaUI.CREAM)
	lv.name = "RuneLevel"
	_mid.add_child(lv)
	var bar = MetaUI.bar(Color(str(r.get("color", "#c8a060"))), 12)
	bar.value = float(pr["frac"])
	_mid.add_child(bar)
	_mid.add_child(MetaUI.label("已满级" if pr["maxed"] else "经验 %d / %d" % [int(pr["into"]), int(pr["need"])], 13, MetaUI.DIM))
	_mid.add_child(MetaUI.label("以%s的位置打一局可得铭文经验（赢了更多）。" % _lane_name(lane), 13, MetaUI.DIM))
	_mid.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_mid.add_child(MetaUI.label("当前主属性", 15, MetaUI.DIM))
	var frac := float(pr["level"]) / float(Runes.level_cap())
	var main: Dictionary = r.get("main", {})
	for k in main.keys():
		var line = MetaUI.hbox(8)
		line.add_child(MetaUI.label(Runes.stat_text(str(k), float(main[k]) * frac), 17, MetaUI.CREAM))
		line.add_child(MetaUI.label("（40 级 %s）" % Runes.stat_text(str(k), float(main[k])).split(" ")[1], 13, MetaUI.DIM))
		_mid.add_child(line)
	_mid.add_child(MetaUI.spacer(false))
	if not pr["maxed"]:
		var need_lv := int(ceil(float(int(pr["need"]) - int(pr["into"])) / float(Runes.essence_xp())))
		var ub = MetaButton.new("用 %d 精粹升 1 级" % need_lv, MetaButton.Kind.PRIMARY, Vector2(320, 44))
		ub.name = "RuneUpgrade"
		ub.disabled = profile.essence() < need_lv
		ub.pressed.connect(func():
			if profile.buy_rune_xp(lane, need_lv) > 0:
				MetaUI.sfx("buy")
				MetaUI.toast(self, "%s 升到 %d 级" % [str(r["name"]), int(profile.rune_entry(lane)["level"])], MetaUI.GREEN)
				runes_changed.emit()
				refresh())
		_mid.add_child(ub)
		_mid.add_child(MetaUI.label("1 精粹 = %d 铭文经验" % Runes.essence_xp(), 12, MetaUI.DIM))


func _fill_right() -> void:
	_clear(_right)
	var r := Runes.for_lane(lane)
	var e := profile.rune_entry(lane)
	var lvl := int(e["level"])
	var col := Color(str(r.get("color", "#c8a060")))
	_right.add_child(MetaUI.label("已装宝石", 15, MetaUI.DIM))
	var eq = MetaUI.hbox(10)
	_right.add_child(eq)
	eq.add_child(_slot(Runes.effect_gem(r, str(e["effect"])), col, true))
	for sid in e["stats"]:
		eq.add_child(_slot(Runes.stat_gem(r, str(sid)), col, false))
	_right.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_right.add_child(MetaUI.label("效果宝石（装 1 个）", 15, MetaUI.GOLD))
	for g in r["effects"]:
		_right.add_child(_gem_row(g, col, true, lvl, str(g["id"]) == str(e["effect"])))
	_right.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_right.add_child(MetaUI.label("数值宝石（装 2 个不同的）", 15, MetaUI.GOLD))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_right.add_child(grid)
	for g in r["stats"]:
		var row = _gem_row(g, col, false, lvl, (e["stats"] as Array).has(str(g["id"])))
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(row)


func _slot(g: Dictionary, col: Color, hex: bool) -> Control:
	var p = MetaUI.panel(Color(0.1, 0.07, 0.14), col, 1, 5, 6)
	p.custom_minimum_size = Vector2(150, 0)
	var h = MetaUI.hbox(6)
	p.add_child(h)
	h.add_child(GemIcon.new(col, g.get("shape", ["poly", 6, "none"]) if hex else ["poly", 4, "none"], false, 30))
	var v = MetaUI.vbox(0)
	h.add_child(v)
	v.add_child(MetaUI.label(str(g.get("name", "—")), 15, MetaUI.CREAM))
	v.add_child(MetaUI.label("效果宝石" if hex else Runes.bonus_text(g.get("bonus", {})), 12, MetaUI.DIM))
	return p


func _gem_row(g: Dictionary, col: Color, hex: bool, lvl: int, equipped: bool) -> Control:
	var locked := not Runes.unlocked(g, lvl)
	var b = Button.new()
	b.name = "Gem_" + str(g["id"])
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = locked
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not locked else Control.CURSOR_ARROW
	var bg := MetaUI.box(Color(0.15, 0.11, 0.2) if equipped else Color(0.07, 0.055, 0.1), MetaUI.GOLD_HI if equipped else Color(0.3, 0.25, 0.2), 2 if equipped else 1, 4, 6)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(st, bg)
	var h = MetaUI.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.position = Vector2(8, 6)
	h.add_child(GemIcon.new(col, g.get("shape", ["poly", 6, "none"]) if hex else ["poly", 4, "none"], locked, 30))
	var v = MetaUI.vbox(1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var head = MetaUI.label(str(g["name"]) + ("　已装" if equipped else ("　%d 级解锁" % int(g["unlock"]) if locked else "")), 15,
		MetaUI.GOLD_HI if equipped else (MetaUI.DIM if locked else MetaUI.CREAM))
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	var txt = MetaUI.label(str(g.get("desc", "")) if hex else Runes.bonus_text(g.get("bonus", {})), 12, Color(0.75, 0.7, 0.62) if not locked else MetaUI.DIM)
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.custom_minimum_size = Vector2(500 if hex else 200, 0)
	v.add_child(txt)
	b.custom_minimum_size = Vector2(0, 46)
	b.resized.connect(func(): b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, h.get_combined_minimum_size().y + 12))
	b.pressed.connect(func(): _equip(str(g["id"]), hex))
	return b


func _equip(id: String, hex: bool) -> void:
	var e := profile.rune_entry(lane)
	if hex:
		profile.set_rune_gems(lane, id, e["stats"])
	else:
		var st: Array = (e["stats"] as Array).duplicate()
		if st.has(id):
			return
		st = [st[1], id] if st.size() >= 2 else st + [id]
		profile.set_rune_gems(lane, str(e["effect"]), st)
	MetaUI.sfx("click")
	runes_changed.emit()
	refresh()
