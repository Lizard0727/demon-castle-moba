class_name ShopPanel
extends Control
## Shop UI: category tabs, searchable item grid, detail pane with recipe tree, equipment slots.
## The panel never owns game state. The HUD calls `refresh(player, items_data, gold, owned_items)`
## whenever it wants the view updated (cheap, call it every frame while open) and listens to
## `buy_requested(item_id)` / `sell_requested(slot_index)`.
##
## Recipe discount contract (the engine must mirror `discounted_price`): every owned copy of a DIRECT
## component of `build_from` is consumed once and its cost is deducted from the full price.

signal buy_requested(item_id: String)
signal sell_requested(slot_index: int)
signal opened
signal closed

const ART_DIR := "res://assets/art/"
const ROLE_NAMES_PATH := "res://assets/data/role_names.json"
const BALANCE_PATH := "res://assets/data/match_balance.json"
const CELL_SIZE := Vector2(112, 124)
const DETAIL_WIDTH := 350.0
const TAB_ALL := "all"
const TAB_RECOMMEND := "recommend"

## Display order and Chinese labels of every stat key. fmt: n = number, p = percent, s = per second.
const STAT_INFO := {
	"hp": ["生命", "n"], "atk": ["攻击力", "n"], "armor": ["护甲", "n"], "mr": ["法抗", "n"],
	"skill_dmg": ["技能伤害", "p"], "atk_speed": ["攻击速度", "p"], "cdr": ["冷却缩减", "p"],
	"lifesteal": ["物理吸血", "p"], "spell_vamp": ["法术吸血", "p"],
	"armor_pen": ["物穿", "p"], "magic_pen": ["法穿", "p"],
	"hp_regen": ["生命回复", "s"], "sanity_regen": ["理智回复", "s"], "sanity_max": ["理智上限", "n"],
	"speed": ["移动速度", "n"], "heal_power": ["治疗强度", "p"], "tenacity": ["韧性", "p"], "thorns": ["反伤", "p"],
	"jungle_dmg": ["打野伤害", "p"], "camp_gold": ["野怪金币", "p"],
}
const STAT_KEYS := ["hp", "atk", "armor", "mr", "skill_dmg", "atk_speed", "cdr", "lifesteal", "spell_vamp", "armor_pen",
	"magic_pen", "hp_regen", "sanity_regen", "sanity_max", "speed", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
## Rough ranking weights (gold-ish value per stat unit) used ONLY to order the "推荐" tab.
const REC_WEIGHT := {
	"hp": 2.0, "atk": 25.0, "armor": 20.0, "mr": 20.0, "skill_dmg": 3800.0, "atk_speed": 2200.0, "cdr": 4000.0,
	"lifesteal": 5500.0, "spell_vamp": 4500.0, "hp_regen": 60.0, "sanity_regen": 200.0, "sanity_max": 8.0, "speed": 600.0,
	"armor_pen": 3500.0, "magic_pen": 3500.0, "heal_power": 1400.0, "tenacity": 1200.0, "thorns": 1000.0,
	"jungle_dmg": 600.0, "camp_gold": 800.0,
}
const CAT_COLORS := {
	"attack": Color(0.78, 0.31, 0.26), "spell": Color(0.62, 0.40, 0.88), "armor": Color(0.76, 0.60, 0.34),
	"resist": Color(0.30, 0.70, 0.74), "lamp": Color(0.90, 0.72, 0.30), "scavenger": Color(0.55, 0.68, 0.30),
	"move": Color(0.45, 0.60, 0.80), "consumable": Color(0.70, 0.70, 0.70),
}
const TIER_TEXT := ["", "Ⅰ", "Ⅱ", "Ⅲ"]
const COL_GOLD := Color(1.0, 0.85, 0.5)
const COL_BAD := Color(0.95, 0.42, 0.38)
const COL_GOOD := Color(0.55, 0.88, 0.5)
const COL_DIM := Color(0.62, 0.60, 0.66)

## Refund fraction when selling. < 0 reads hero.sell_ratio from match_balance.json (default 0.7).
var sell_ratio: float = -1.0
## Equipment slots. < 1 reads hero.max_items from match_balance.json (default 6).
var max_slots: int = 0

static var _icon_cache: Dictionary = {}
static var _cat_names: Dictionary = {}
static var _cat_order: Array = []

var _items: Array = []
var _by_id: Dictionary = {}
var _owned: Array = []
var _owned_ids: Array = []
var _gold: int = 0
var _hero: Dictionary = {}
var _tab: String = TAB_ALL
var _query: String = ""
var _sel_id: String = ""
var _sel_slot: int = -1
var _notice: String = ""
var _cells: Array = []
var _tab_buttons: Dictionary = {}
var _tab_group: ButtonGroup = ButtonGroup.new()
var _detail_sig: String = ""
var _slots_sig: String = ""
var _items_sig: int = 0
var _is_built: bool = false
var _balance: Dictionary = {}

var _backdrop: ColorRect
var _panel: PanelContainer
var _search: LineEdit
var _gold_label: Label
var _slot_label: Label
var _tabs_box: HFlowContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _empty_label: Label
var _detail_box: VBoxContainer
var _slot_buttons: Array = []
var _notice_label: Label


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	get_viewport().size_changed.connect(_layout)
	resized.connect(_layout)
	_layout()


# ---------------------------------------------------------------- public API

func open() -> void:
	if visible:
		return
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout()
	_rebuild_grid()
	_update_all(true)
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _search != null:
		_search.release_focus()
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


## Feeds the latest game state (cheap; call every frame while open). `player` is the hero Unit
## (its `hero_data`, `gold` and `items` are read), or a Dictionary of hero data, or null.
## `gold` / `owned_items` default to player.gold / player.items; owned entries may be item dicts or ids.
func refresh(player, items_data: Array, gold = null, owned_items = null) -> void:
	if gold == null:
		gold = player.get("gold") if player is Object else 0
	if owned_items == null:
		owned_items = player.get("items") if player is Object else []
	var hero: Dictionary = {}
	if player is Dictionary:
		hero = player
	elif player is Object and player.get("hero_data") is Dictionary:
		hero = player.get("hero_data")
	var sig := items_data.size() * 7919 + (hash(str(items_data[0]["id"]) + str(items_data[-1]["id"])) if not items_data.is_empty() else 0)
	var catalog_changed: bool = sig != _items_sig or _items.is_empty()
	if catalog_changed:
		_items = items_data
		_items_sig = sig
		_by_id.clear()
		for it in _items:
			_by_id[str(it["id"])] = it
	_hero = hero
	_gold = int(gold)
	_owned = []
	_owned_ids = []
	for o in owned_items:
		var oid: String = str(o["id"]) if o is Dictionary else str(o)
		_owned_ids.append(oid)
		_owned.append(_by_id.get(oid, {"id": oid, "name": oid, "cost": 0, "cat": ""}))
	if not _is_built:
		return
	if catalog_changed:
		_rebuild_tabs()
		_rebuild_grid()
	if visible:
		_update_all(catalog_changed)


## Shows a one-line message (for example "需要回到基地才能购买") under the buy button.
func set_notice(text: String) -> void:
	_notice = text
	if _notice_label != null:
		_notice_label.text = text


func select_item(item_id: String) -> void:
	_sel_id = item_id
	_sel_slot = -1
	_detail_sig = ""
	if _is_built:
		_update_all(false)


func get_sell_ratio() -> float:
	if sell_ratio >= 0.0:
		return sell_ratio
	return float(_balance_get("hero", "sell_ratio", 0.7))


func get_max_slots() -> int:
	if max_slots >= 1:
		return max_slots
	return int(_balance_get("hero", "max_items", 6))


func sell_price(item: Dictionary) -> int:
	return int(floor(float(item.get("cost", 0)) * get_sell_ratio()))


## Empty string when the item can be bought, otherwise the Chinese reason it cannot.
func buy_blocker(item: Dictionary) -> String:
	var info := discounted_price(item, _by_id, _owned_ids)
	if _owned_ids.size() - info["owned_components"].size() + 1 > get_max_slots():
		return "装备栏已满"
	if _gold < int(info["price"]):
		return "金币不足（还差 %d）" % (int(info["price"]) - _gold)
	return ""


# ---------------------------------------------------------------- static helpers (reusable by the HUD)

static func format_stat(key: String, value) -> String:
	var info: Array = STAT_INFO.get(key, [key, "n"])
	var v: float = float(value)
	var text: String
	match info[1]:
		"p":
			var p := v * 100.0
			text = ("%d%%" % int(round(p))) if absf(p - round(p)) < 0.05 else ("%.1f%%" % p)
		_:
			text = ("%d" % int(round(v))) if absf(v - round(v)) < 0.005 else String.num(v, 1)
	if info[1] == "s":
		text += "/秒"
	return "%s +%s" % [info[0], text]


static func stat_lines(item: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in STAT_KEYS:
		if item.has(k) and absf(float(item[k])) > 0.00001:
			out.append(format_stat(k, item[k]))
	return out


## Compact one-line stat summary ("攻击力 +12 攻击速度 +20%").
static func item_summary(item: Dictionary) -> String:
	return "  ".join(PackedStringArray(stat_lines(item)))


## Multi-line tooltip: name, price, stats, recipe (needs `items_data` to resolve component names), flavour text.
static func item_tooltip(item: Dictionary, items_data: Array = []) -> String:
	var lines: Array[String] = []
	lines.append("%s  [%s%s]  %d 金" % [item.get("name", item.get("id", "?")), category_name(str(item.get("cat", ""))),
		(" " + TIER_TEXT[clampi(int(item.get("tier", 1)), 1, 3)]), int(item.get("cost", 0))])
	lines.append_array(stat_lines(item))
	if item.has("unique"):
		lines.append("特效：%s" % item["unique"])
	if item.has("build_from") and not items_data.is_empty():
		var by_id := {}
		for it in items_data:
			by_id[str(it["id"])] = it
		var names: Array[String] = []
		for c in item["build_from"]:
			names.append(str(by_id[c]["name"]) if by_id.has(c) else str(c))
		lines.append("配方：%s" % " + ".join(PackedStringArray(names)))
	if item.has("desc"):
		lines.append(str(item["desc"]))
	return "\n".join(PackedStringArray(lines))


## Price after consuming owned direct components. Returns {price, discount, owned_components, missing}.
static func discounted_price(item: Dictionary, by_id: Dictionary, owned_ids: Array) -> Dictionary:
	var pool: Array = owned_ids.duplicate()
	var have: Array = []
	var missing: Array = []
	var discount := 0
	for c in item.get("build_from", []):
		var idx := pool.find(c)
		if idx >= 0 and by_id.has(c):
			pool.remove_at(idx)
			have.append(c)
			discount += int(by_id[c].get("cost", 0))
		else:
			missing.append(c)
	return {"price": maxi(0, int(item.get("cost", 0)) - discount), "discount": discount, "owned_components": have, "missing": missing}


static func category_name(cat: String) -> String:
	_load_role_names()
	if _cat_names.has(cat):
		return str(_cat_names[cat]["name"])
	return cat


static func category_order() -> Array:
	_load_role_names()
	return _cat_order


static func item_icon(item_id: String) -> Texture2D:
	if _icon_cache.has(item_id):
		return _icon_cache[item_id]
	var path := "%sitem_%s.png" % [ART_DIR, item_id]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	_icon_cache[item_id] = tex
	return tex


## Items suggested for a hero: ranked by the hero's `ai_build` stat weights (and dmg_type) per gold.
static func recommended(items_data: Array, hero: Dictionary, owned_ids: Array = [], limit: int = 24) -> Array:
	var prefs: Dictionary = hero.get("ai_build", {})
	if prefs.is_empty():
		return []
	var dmg_type: String = str(hero.get("dmg_type", ""))
	if dmg_type == "":
		dmg_type = "magic" if float(prefs.get("skill_dmg", 0.0)) > float(prefs.get("atk", 0.0)) else "phys"
	var jungler: bool = str(hero.get("lane", "")) == "jungle"
	var scored: Array = []
	for it in items_data:
		var cat: String = str(it.get("cat", ""))
		if cat == "consumable" or (cat == "scavenger" and not jungler):
			continue
		if dmg_type == "magic" and it.has("atk") and not it.has("skill_dmg") and cat == "attack":
			continue
		if dmg_type != "magic" and cat == "spell":
			continue
		var s := 0.0
		for k in prefs.keys():
			if it.has(k):
				s += float(prefs[k]) * float(it[k]) * float(REC_WEIGHT.get(k, 1.0))
		if s <= 0.0:
			continue
		s = s / maxf(1.0, float(it["cost"])) + float(it.get("tier", 1)) * 0.02
		scored.append([s, it])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []
	for e in scored:
		if owned_ids.count(e[1]["id"]) > 0:
			continue
		out.append(e[1])
		if out.size() >= limit:
			break
	return out


static func _load_role_names() -> void:
	if not _cat_names.is_empty():
		return
	var d = _read_json(ROLE_NAMES_PATH)
	if d is Dictionary and d.has("item_categories"):
		_cat_names = d["item_categories"]
		_cat_order = _cat_names.keys()


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _balance_get(section: String, key: String, default):
	if _balance.is_empty():
		var d = _read_json(BALANCE_PATH)
		_balance = d if d is Dictionary else {"_": true}
	var sec = _balance.get(section, {})
	if sec is Dictionary:
		return sec.get(key, default)
	return default


# ---------------------------------------------------------------- construction

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 4, margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	if margin > 0:
		sb.set_content_margin_all(margin)
	return sb


func _build() -> void:
	_load_role_names()
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0, 0, 0, 0.55)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _style(Color(0.075, 0.062, 0.085, 0.98), Color(0.62, 0.48, 0.25), 2, 6, 12))
	add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	_panel.add_child(root)

	# header
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	var title := Label.new()
	title.text = "黑市商人"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", COL_GOLD)
	head.add_child(title)
	_search = LineEdit.new()
	_search.placeholder_text = "搜索道具 / 属性…"
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(220, 0)
	_search.text_changed.connect(_on_search)
	head.add_child(_search)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_gold_label = Label.new()
	_gold_label.add_theme_color_override("font_color", COL_GOLD)
	_gold_label.add_theme_font_size_override("font_size", 18)
	head.add_child(_gold_label)
	var close_btn := Button.new()
	close_btn.text = "关闭 (Esc)"
	close_btn.pressed.connect(close)
	head.add_child(close_btn)

	# tabs
	_tabs_box = HFlowContainer.new()
	_tabs_box.add_theme_constant_override("h_separation", 6)
	_tabs_box.add_theme_constant_override("v_separation", 4)
	root.add_child(_tabs_box)

	# body
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)

	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_stylebox_override("panel", _style(Color(0.045, 0.04, 0.055), Color(0.25, 0.2, 0.28), 1, 4, 6))
	body.add_child(left)
	var left_stack := VBoxContainer.new()
	left.add_child(left_stack)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_stack.add_child(_scroll)
	var grid_wrap := VBoxContainer.new()
	grid_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(grid_wrap)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	grid_wrap.add_child(_grid)
	_empty_label = Label.new()
	_empty_label.text = "没有符合条件的道具"
	_empty_label.add_theme_color_override("font_color", COL_DIM)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.visible = false
	grid_wrap.add_child(_empty_label)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(DETAIL_WIDTH, 0)
	right.add_theme_stylebox_override("panel", _style(Color(0.055, 0.045, 0.065), Color(0.45, 0.35, 0.2), 1, 4, 8))
	body.add_child(right)
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(dscroll)
	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 6)
	dscroll.add_child(_detail_box)

	# bottom bar: equipment slots
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	var eq := Label.new()
	eq.text = "装备栏"
	eq.add_theme_color_override("font_color", COL_DIM)
	bottom.add_child(eq)
	for i in range(get_max_slots()):
		var b := Button.new()
		b.custom_minimum_size = Vector2(60, 60)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 48)
		b.pressed.connect(_on_slot_pressed.bind(i))
		bottom.add_child(b)
		_slot_buttons.append(b)
	_slot_label = Label.new()
	_slot_label.add_theme_color_override("font_color", COL_DIM)
	bottom.add_child(_slot_label)
	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer2)
	_notice_label = Label.new()
	_notice_label.add_theme_color_override("font_color", COL_BAD)
	_notice_label.text = _notice
	bottom.add_child(_notice_label)

	_is_built = true
	_rebuild_tabs()
	_rebuild_grid()
	_update_all(true)


func _layout() -> void:
	if not _is_built:
		return
	var vp: Vector2 = size if size.x > 64.0 and size.y > 64.0 else get_viewport_rect().size
	var w: float = minf(1240.0, vp.x - 48.0)
	var h: float = minf(780.0, vp.y - 36.0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -w * 0.5
	_panel.offset_right = w * 0.5
	_panel.offset_top = -h * 0.5
	_panel.offset_bottom = h * 0.5
	var avail: float = w - DETAIL_WIDTH - 24.0 - 12.0 - 22.0
	_grid.columns = maxi(3, int(floor((avail + 8.0) / (CELL_SIZE.x + 8.0))))


func _rebuild_tabs() -> void:
	for c in _tabs_box.get_children():
		c.queue_free()
	_tab_buttons.clear()
	var present := {}
	for it in _items:
		present[str(it.get("cat", ""))] = true
	var defs: Array = [[TAB_RECOMMEND, "推荐"], [TAB_ALL, "全部"]]
	for cat in _cat_order:
		if present.has(cat):
			defs.append([cat, category_name(cat)])
	for d in defs:
		var b := Button.new()
		b.text = d[1]
		b.toggle_mode = true
		b.button_group = _tab_group
		b.custom_minimum_size = Vector2(72, 30)
		b.button_pressed = (d[0] == _tab)
		if CAT_COLORS.has(d[0]):
			b.add_theme_color_override("font_color", CAT_COLORS[d[0]].lerp(Color.WHITE, 0.35))
		b.pressed.connect(_on_tab.bind(d[0]))
		_tabs_box.add_child(b)
		_tab_buttons[d[0]] = b


func _visible_items() -> Array:
	var out: Array = []
	var q := _query.strip_edges().to_lower()
	if q != "":
		for it in _items:
			if _matches(it, q):
				out.append(it)
	elif _tab == TAB_RECOMMEND:
		out = recommended(_items, _hero, _owned_ids)
	elif _tab == TAB_ALL:
		out = _items.duplicate()
	else:
		for it in _items:
			if str(it.get("cat", "")) == _tab:
				out.append(it)
	if _tab != TAB_RECOMMEND or q != "":
		var order := _cat_order
		out.sort_custom(func(a, b):
			var ca: int = order.find(str(a.get("cat", "")))
			var cb: int = order.find(str(b.get("cat", "")))
			if _tab == TAB_ALL or q != "":
				if ca != cb:
					return ca < cb
			if int(a.get("tier", 1)) != int(b.get("tier", 1)):
				return int(a.get("tier", 1)) < int(b.get("tier", 1))
			return int(a["cost"]) < int(b["cost"]))
	return out


func _matches(it: Dictionary, q: String) -> bool:
	if str(it.get("name", "")).to_lower().contains(q) or str(it["id"]).to_lower().contains(q):
		return true
	if str(it.get("desc", "")).to_lower().contains(q) or category_name(str(it.get("cat", ""))).contains(q):
		return true
	return item_summary(it).to_lower().contains(q)


func _rebuild_grid() -> void:
	if not _is_built:
		return
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_cells.clear()
	var list := _visible_items()
	_empty_label.visible = list.is_empty()
	if list.is_empty() and _tab == TAB_RECOMMEND and _query == "":
		_empty_label.text = "该英雄暂无推荐，试试“全部”页"
	else:
		_empty_label.text = "没有符合条件的道具"
	for it in list:
		var cell := _make_cell(it)
		_grid.add_child(cell["btn"])
		_cells.append(cell)
	_scroll.scroll_vertical = 0
	_layout()
	_update_cells()


func _make_cell(it: Dictionary) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size = CELL_SIZE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.tooltip_text = item_tooltip(it, _items)
	var cat: String = str(it.get("cat", ""))
	var col: Color = CAT_COLORS.get(cat, Color(0.6, 0.6, 0.6))
	b.add_theme_stylebox_override("normal", _style(Color(0.1, 0.085, 0.115), col.darkened(0.55), 1, 4))
	b.add_theme_stylebox_override("hover", _style(Color(0.16, 0.13, 0.18), col, 2, 4))
	b.add_theme_stylebox_override("pressed", _style(Color(0.2, 0.16, 0.12), COL_GOLD, 2, 4))
	b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_GOLD, 2, 4))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 1)
	b.add_child(v)
	var icon := TextureRect.new()
	icon.texture = item_icon(str(it["id"]))
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	var nm := Label.new()
	nm.text = str(it["name"])
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 14)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nm)
	var cost := Label.new()
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost.add_theme_font_size_override("font_size", 14)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cost)
	var tier := Label.new()
	tier.text = TIER_TEXT[clampi(int(it.get("tier", 1)), 1, 3)]
	tier.add_theme_font_size_override("font_size", 12)
	tier.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.3))
	tier.position = Vector2(6, 2)
	tier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tier)
	b.pressed.connect(_on_cell_pressed.bind(str(it["id"])))
	return {"btn": b, "item": it, "cost": cost, "name": nm}


# ---------------------------------------------------------------- updating

func _update_all(force: bool) -> void:
	_gold_label.text = "金币 %d" % _gold
	_slot_label.text = "%d/%d" % [_owned_ids.size(), get_max_slots()]
	_update_cells()
	_update_slots(force)
	_update_detail(force)


func _update_cells() -> void:
	for c in _cells:
		var it: Dictionary = c["item"]
		var info := discounted_price(it, _by_id, _owned_ids)
		var blocker := buy_blocker(it)
		var label: Label = c["cost"]
		var shown: String = "%d 金" % int(info["price"])
		if int(info["discount"]) > 0:
			shown = "%d 金（合成）" % int(info["price"])
			label.add_theme_color_override("font_color", COL_GOOD)
		else:
			label.add_theme_color_override("font_color", COL_GOLD)
		if label.text != shown:
			label.text = shown
		var btn: Button = c["btn"]
		var selected: bool = str(it["id"]) == _sel_id and _sel_slot < 0
		btn.modulate = Color(1, 1, 1) if blocker == "" else Color(0.5, 0.46, 0.5)
		btn.add_theme_stylebox_override("normal", _style(Color(0.17, 0.14, 0.09) if selected else Color(0.1, 0.085, 0.115),
			COL_GOLD if selected else CAT_COLORS.get(str(it.get("cat", "")), Color(0.5, 0.5, 0.5)).darkened(0.55), 2 if selected else 1, 4))


func _update_slots(force: bool) -> void:
	var sig := "%s|%d" % [",".join(PackedStringArray(_owned_ids)), _sel_slot]
	if sig == _slots_sig and not force:
		return
	_slots_sig = sig
	for i in range(_slot_buttons.size()):
		var b: Button = _slot_buttons[i]
		if i < _owned.size():
			var it: Dictionary = _owned[i]
			b.icon = item_icon(str(it["id"]))
			b.text = ""
			b.tooltip_text = item_tooltip(it, _items) + "\n点击查看 / 出售"
			b.modulate = Color(1, 1, 1)
		else:
			b.icon = null
			b.text = "空"
			b.tooltip_text = "空装备栏"
			b.modulate = Color(0.55, 0.55, 0.6)
		var sel: bool = i == _sel_slot
		b.add_theme_stylebox_override("normal", _style(Color(0.12, 0.1, 0.13), COL_GOLD if sel else Color(0.3, 0.25, 0.32), 2 if sel else 1, 4))
	if _sel_slot >= _owned.size():
		_sel_slot = -1


func _update_detail(force: bool) -> void:
	var item: Dictionary = {}
	if _sel_slot >= 0 and _sel_slot < _owned.size():
		item = _owned[_sel_slot]
	elif _by_id.has(_sel_id):
		item = _by_id[_sel_id]
	var sig := "%s|%d|%s|%d|%d" % [str(item.get("id", "")), _sel_slot, ",".join(PackedStringArray(_owned_ids)), _gold, get_max_slots()]
	if item.is_empty():
		sig = "none"
	if sig == _detail_sig and not force:
		return
	_detail_sig = sig
	for c in _detail_box.get_children():
		_detail_box.remove_child(c)
		c.queue_free()
	if item.is_empty():
		var hint := Label.new()
		hint.text = "点击左侧道具查看详情与配方\n点击下方装备栏可出售道具"
		hint.add_theme_color_override("font_color", COL_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(hint)
		return
	_fill_detail(item)


func _fill_detail(item: Dictionary) -> void:
	var cat: String = str(item.get("cat", ""))
	var col: Color = CAT_COLORS.get(cat, Color(0.6, 0.6, 0.6))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_detail_box.add_child(head)
	var icon := TextureRect.new()
	icon.texture = item_icon(str(item["id"]))
	icon.custom_minimum_size = Vector2(76, 76)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(icon)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	var nm := Label.new()
	nm.text = str(item["name"])
	nm.add_theme_font_size_override("font_size", 20)
	nm.add_theme_color_override("font_color", COL_GOLD)
	hv.add_child(nm)
	var sub := Label.new()
	sub.text = "%s · %s阶 · 原价 %d 金" % [category_name(cat), TIER_TEXT[clampi(int(item.get("tier", 1)), 1, 3)], int(item["cost"])]
	sub.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.3))
	hv.add_child(sub)

	_detail_box.add_child(HSeparator.new())
	for line in stat_lines(item):
		var l := Label.new()
		l.text = line
		l.add_theme_color_override("font_color", Color(0.85, 0.92, 0.8))
		_detail_box.add_child(l)
	if item.has("unique"):
		var u := Label.new()
		u.text = "特效：%s" % item["unique"]
		u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		u.add_theme_color_override("font_color", Color(0.9, 0.7, 1.0))
		_detail_box.add_child(u)
	if item.has("desc"):
		var d := Label.new()
		d.text = str(item["desc"])
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.add_theme_color_override("font_color", COL_DIM)
		d.add_theme_font_size_override("font_size", 13)
		_detail_box.add_child(d)

	# recipe tree
	if item.has("build_from"):
		_detail_box.add_child(HSeparator.new())
		var rt := Label.new()
		rt.text = "合成配方"
		rt.add_theme_color_override("font_color", COL_GOLD)
		_detail_box.add_child(rt)
		var info := discounted_price(item, _by_id, _owned_ids)
		var pool: Array = _owned_ids.duplicate()
		for c in item["build_from"]:
			_detail_box.add_child(_recipe_row(str(c), 0, pool))
		var price := Label.new()
		if int(info["discount"]) > 0:
			price.text = "合成价 %d 金（已抵扣 %d，原价 %d）" % [info["price"], info["discount"], item["cost"]]
			price.add_theme_color_override("font_color", COL_GOOD)
		else:
			price.text = "合成价 %d 金（未持有部件）" % int(info["price"])
			price.add_theme_color_override("font_color", COL_GOLD)
		price.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(price)

	# upgrades
	var ups: Array = []
	for it in _items:
		if it.has("build_from") and str(item["id"]) in it["build_from"]:
			ups.append(it)
	if not ups.is_empty():
		_detail_box.add_child(HSeparator.new())
		var ut := Label.new()
		ut.text = "可合成为"
		ut.add_theme_color_override("font_color", COL_GOLD)
		_detail_box.add_child(ut)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		_detail_box.add_child(flow)
		for u in ups:
			var ub := Button.new()
			ub.icon = item_icon(str(u["id"]))
			ub.expand_icon = true
			ub.add_theme_constant_override("icon_max_width", 40)
			ub.custom_minimum_size = Vector2(48, 48)
			ub.tooltip_text = item_tooltip(u, _items)
			ub.pressed.connect(_on_pick.bind(str(u["id"])))
			flow.add_child(ub)

	# actions
	_detail_box.add_child(HSeparator.new())
	var info2 := discounted_price(item, _by_id, _owned_ids)
	var blocker := buy_blocker(item)
	var buy := Button.new()
	buy.text = "购买  %d 金" % int(info2["price"])
	buy.custom_minimum_size = Vector2(0, 40)
	buy.disabled = blocker != ""
	buy.pressed.connect(_on_buy.bind(str(item["id"])))
	_detail_box.add_child(buy)
	if blocker != "":
		var bl := Label.new()
		bl.text = blocker
		bl.add_theme_color_override("font_color", COL_BAD)
		_detail_box.add_child(bl)
	if _sel_slot >= 0:
		var sell := Button.new()
		sell.text = "出售  +%d 金（%d%%）" % [sell_price(item), int(round(get_sell_ratio() * 100.0))]
		sell.custom_minimum_size = Vector2(0, 40)
		sell.pressed.connect(_on_sell.bind(_sel_slot))
		_detail_box.add_child(sell)


func _recipe_row(item_id: String, depth: int, pool: Array) -> Control:
	var it: Dictionary = _by_id.get(item_id, {"id": item_id, "name": item_id, "cost": 0})
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)
	var owned := false
	if depth == 0:
		var idx := pool.find(item_id)
		if idx >= 0:
			owned = true
			pool.remove_at(idx)
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 46)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var ec: Color = COL_GOOD if owned else Color(0.3, 0.26, 0.34)
	row.add_theme_stylebox_override("normal", _style(Color(0.1, 0.16, 0.1) if owned else Color(0.09, 0.08, 0.1), ec, 2 if owned else 1, 4))
	row.pressed.connect(_on_pick.bind(item_id))
	row.tooltip_text = item_tooltip(it, _items)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 4.0
	h.offset_right = -10.0
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var ic := TextureRect.new()
	ic.texture = item_icon(item_id)
	ic.custom_minimum_size = Vector2(38, 38)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(ic)
	var nl := Label.new()
	nl.text = "%s%s" % [it["name"], "  已拥有" if owned else ""]
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.add_theme_color_override("font_color", COL_GOOD if owned else Color.WHITE)
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(nl)
	var cl := Label.new()
	cl.text = "%d 金" % int(it["cost"])
	cl.add_theme_color_override("font_color", COL_GOOD if owned else COL_GOLD)
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(cl)
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", depth * 18)
	indent.add_child(row)
	wrap.add_child(indent)
	if depth == 0 and not owned and it.has("build_from"):
		var sub := Label.new()
		sub.text = "  ↳ 需要先合成"
		sub.add_theme_color_override("font_color", COL_DIM)
		sub.add_theme_font_size_override("font_size", 12)
		wrap.add_child(sub)
		for c in it["build_from"]:
			wrap.add_child(_recipe_row_plain(str(c), 1))
	return wrap


func _recipe_row_plain(item_id: String, depth: int) -> Control:
	return _recipe_row(item_id, depth, [])


# ---------------------------------------------------------------- input

func _on_tab(tab: String) -> void:
	_tab = tab
	_query = ""
	if _search != null:
		_search.text = ""
	_rebuild_grid()


func _on_search(text: String) -> void:
	_query = text
	_rebuild_grid()


func _on_cell_pressed(item_id: String) -> void:
	_sel_id = item_id
	_sel_slot = -1
	_update_all(false)


func _on_pick(item_id: String) -> void:
	_sel_id = item_id
	_sel_slot = -1
	_update_all(false)
	_detail_sig = ""
	_update_detail(true)


func _on_slot_pressed(index: int) -> void:
	if index >= _owned.size():
		return
	_sel_slot = index
	_sel_id = str(_owned[index]["id"])
	_update_all(true)


func _on_buy(item_id: String) -> void:
	set_notice("")
	buy_requested.emit(item_id)


func _on_sell(slot: int) -> void:
	set_notice("")
	sell_requested.emit(slot)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
