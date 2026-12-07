class_name HudRecommend
extends Control
## Top-right strip: the next items of the player's loadout (custom build or the system recommendation).
## Press the bound key (default 1/2/3) or click a cell to buy it — works at the fountain/base or while dead.

signal buy_pressed(item)

const CELLS := 3
const CELL := 58.0

var arena = null
var player = null
var shop_panel = null      # ShopPanel (get_build)
var _cells = []
var _next = []             # item dictionaries currently shown
var _acc := 0.0
var _font = null


## Wires the strip to the arena/player and the shop panel that owns the loadout.
func setup(p_arena, p_shop_panel, tip) -> void:
	arena = p_arena
	player = arena.player
	shop_panel = p_shop_panel
	_font = load(GameData.FONT_PATH)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -(CELL * CELLS + 4.0 * (CELLS - 1) + 24.0) - 14.0
	offset_right = -14.0
	offset_top = 8.0
	offset_bottom = 8.0 + CELL + 28.0
	for i in range(CELLS):
		var c = _Cell.new()
		c.position = Vector2(12.0 + i * (CELL + 4.0), 22.0)
		c.size = Vector2(CELL, CELL)
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.owner_strip = self
		c.index = i
		c.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				buy_index(i))
		add_child(c)
		_cells.append(c)
		if tip != null:
			tip.add_region(c, func(): return _tip_for(i))
	visible = bool(Settings.get_value("show_recommend"))


func _tip_for(i):
	if i >= _next.size():
		return ""
	return HudItems.tip_bb(_next[i], arena.items_data)


## Buys the i-th recommended item (emits `buy_pressed`).
func buy_index(i: int) -> void:
	if i >= 0 and i < _next.size():
		buy_pressed.emit(_next[i])


## Computes the first CELLS loadout items the player does not hold yet.
func compute_next(build: Array, items_data: Array, owned: Array) -> Array:
	var have = {}
	var satisfied = {}
	for o in owned:
		have[str(o["id"])] = true
		for cid in o.get("build_from", []):
			satisfied[str(cid)] = true
	var out = []
	for id in build:
		var sid = str(id)
		if have.has(sid) or satisfied.has(sid):
			continue
		for it in items_data:
			if str(it["id"]) == sid:
				out.append(it)
				break
		if out.size() >= CELLS:
			break
	return out


var _default_build = []


## The player's saved custom loadout, or the system recommendation when none is saved.
func _loadout() -> Array:
	var saved = ProfileStore.shared().get_build(str(player.hero_data["id"]))
	if not saved.is_empty():
		return saved
	if _default_build.is_empty():
		_default_build = ShopPanel.recommended_build(player.hero_data, arena.items_data)
	return _default_build


func _process(delta) -> void:
	if player == null or not is_instance_valid(player):
		return
	visible = bool(Settings.get_value("show_recommend")) and not arena.finished
	_acc += delta
	if _acc >= 0.25:
		_acc = 0.0
		_next = compute_next(_loadout(), arena.items_data, player.items)
		for c in _cells:
			c.queue_redraw()
		queue_redraw()


func _unhandled_input(event) -> void:
	if not visible:
		return
	for i in range(CELLS):
		if Settings.is_pressed(event, "buy_rec_%d" % (i + 1)):
			buy_index(i)
			get_viewport().set_input_as_handled()
			return


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.03, 0.02, 0.05, 0.72))
	draw_rect(r, Color(0.78, 0.6, 0.3, 0.8), false, 1.5)
	if _font != null:
		var txt = "推荐出装" if not _next.is_empty() else "出装已齐"
		draw_string(_font, Vector2(12, 16), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.8, 0.45))
		if not _next.is_empty():
			var near = arena.near_base(player) or player.dead
			var hint = "按键购买" if near else "回泉水后购买"
			draw_string(_font, Vector2(size.x - 12, 16), hint, HORIZONTAL_ALIGNMENT_RIGHT, size.x * 0.55, 11, Color(0.6, 0.85, 0.6) if near else Color(0.7, 0.62, 0.55))


class _Cell extends Control:
	var owner_strip = null
	var index = 0

	func _draw() -> void:
		var a = owner_strip
		var rect = Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.05, 0.04, 0.08, 0.95))
		var item = a._next[index] if index < a._next.size() else null
		var col = Color(0.3, 0.27, 0.3, 0.6)
		if item != null:
			var tex = ShopPanel.item_icon(str(item["id"]))
			if tex != null:
				draw_texture_rect(tex, rect.grow(-3), false)
			var price = int(a.player.price_of(item))
			var can = a.player.gold >= price and a.player.items.size() < 6
			col = Color(0.5, 0.9, 0.5) if can else Color(0.55, 0.45, 0.4)
			if not can:
				draw_rect(rect, Color(0, 0, 0, 0.35))
			var f = a._font
			if f != null:
				draw_rect(Rect2(0, size.y - 15, size.x, 15), Color(0, 0, 0, 0.7))
				draw_string(f, Vector2(0, size.y - 3), str(price), HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(1, 0.88, 0.4) if can else Color(0.8, 0.5, 0.45))
				draw_rect(Rect2(0, 0, 18, 16), Color(0, 0, 0, 0.75))
				draw_string(f, Vector2(0, 13), Settings.key_name("buy_rec_%d" % (index + 1)), HORIZONTAL_ALIGNMENT_CENTER, 18, 12, Color(1, 1, 0.8))
		draw_rect(rect, col, false, 2.0)
