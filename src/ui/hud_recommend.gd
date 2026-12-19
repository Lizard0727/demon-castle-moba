class_name HudRecommend
extends Control
## Top-right strip: the next items of the player's loadout (custom build or the system recommendation).
## Press the bound key (default 1/2/3) or click a cell to buy it — works at the fountain/base or while dead.
## Under it, the quick-buy card (HudQuickBuy) pops up with the name and a short summary once one of them is affordable.

signal buy_pressed(item)

const CELLS := 3
const CELL := 58.0
const TOP := 290.0   ## right edge, below the kill feed and clear of the minimap (any corner)

var arena = null
var player = null
var shop_panel = null      # ShopPanel (get_build)
var _cells = []
var _next = []             # item dictionaries currently shown
var _acc := 0.0
var _font = null
var quick = null           # HudQuickBuy card (child, under the cells)


## Wires the strip to the arena/player and the shop panel that owns the loadout.
func setup(p_arena, p_shop_panel, tip) -> void:
	arena = p_arena
	player = arena.player
	shop_panel = p_shop_panel
	_font = load(GameData.FONT_PATH)
	mouse_filter = Control.MOUSE_FILTER_IGNORE if TouchMode.enabled() else Control.MOUSE_FILTER_STOP   # desktop: the strip (gaps included) swallows clicks
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	var gap = 8.0   # dead margin between the cells
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -(CELL * CELLS + gap * (CELLS - 1) + 24.0) - 14.0
	offset_right = -14.0
	var top = 8.0 if TouchMode.enabled() else TOP   # touch layout unchanged
	offset_top = top
	offset_bottom = top + CELL + 28.0
	for i in range(CELLS):
		var c = _Cell.new()
		c.position = Vector2(12.0 + i * (CELL + gap), 22.0)
		c.size = Vector2(CELL, CELL)
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.owner_strip = self
		c.index = i
		c.gui_input.connect(func(ev):
			# buys on RELEASE with the cursor still inside the cell (a press that slides away does nothing)
			if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
				if ev.pressed:
					c.armed = true
				elif c.armed:
					c.armed = false
					if Rect2(Vector2.ZERO, c.size).has_point(ev.position):
						buy_index(i))
		add_child(c)
		_cells.append(c)
		if tip != null:
			tip.add_region(c, func(): return _tip_for(i))
	quick = HudQuickBuy.new()
	add_child(quick)
	quick.setup(self, tip)
	visible = bool(Settings.get_value("show_recommend"))


func _tip_for(i):
	if i >= _next.size():
		return ""
	return HudItems.tip_bb(_next[i]["item"], arena.items_data)


## Buys the i-th recommended item (emits `buy_pressed`).
func buy_index(i: int) -> void:
	if i >= 0 and i < _next.size():
		buy_pressed.emit(_next[i]["item"])
		refresh()   # at once: a second press must not offer (and buy) the same item again


## Recomputes the next items now (normally every 0.25 s).
func refresh() -> void:
	if player == null or not is_instance_valid(player):
		return
	_acc = 0.0
	_next = compute_next(_loadout(), arena.items_data, player.items)
	for c in _cells:
		c.queue_redraw()
	queue_redraw()


## Computes the first CELLS purchases of the loadout. A recipe item is split into its missing components first;
## once every component is held the item itself is offered as "合成" (the engine consumes the components at a discount).
## Returns [{"item": Dictionary, "tag": "" | "部件" | "合成", "for"?: name of the recipe a 部件 belongs to}].
func compute_next(build: Array, items_data: Array, owned: Array) -> Array:
	var by_id = {}
	for it in items_data:
		by_id[str(it["id"])] = it
	var have = {}
	var satisfied = {}
	for o in owned:
		have[str(o["id"])] = int(have.get(str(o["id"]), 0)) + 1
		for cid in o.get("build_from", []):
			satisfied[str(cid)] = true
	var out = []
	for id in build:
		var sid = str(id)
		if have.has(sid) or satisfied.has(sid) or not by_id.has(sid):
			continue
		var target = by_id[sid]
		var comps = target.get("build_from", [])
		if comps.is_empty():
			out.append({"item": target, "tag": ""})
		else:
			var pool = have.duplicate()
			var missing = []
			for cid in comps:
				var c = str(cid)
				if int(pool.get(c, 0)) > 0:
					pool[c] = int(pool[c]) - 1
				elif by_id.has(c):
					missing.append(by_id[c])
			if missing.is_empty():
				out.append({"item": target, "tag": "合成"})
			else:
				for m in missing:
					out.append({"item": m, "tag": "部件", "for": str(target.get("name", ""))})
		if out.size() >= CELLS:
			break
	return out.slice(0, CELLS)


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
	# a hero standing behind the strip / quick-buy card (right side of the screen): fade them so its bar stays readable
	var see = 0.35 if visible and _covers_hero() else 1.0
	modulate.a = move_toward(modulate.a, see, delta * 4.0)
	_acc += delta
	if _acc >= 0.25:
		refresh()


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
			var near = arena.can_shop(player)
			var hint = "按键购买" if near else "回泉水后购买"
			draw_string(_font, Vector2(size.x - 12, 16), hint, HORIZONTAL_ALIGNMENT_RIGHT, size.x * 0.55, 11, Color(0.6, 0.85, 0.6) if near else Color(0.7, 0.62, 0.55))


class _Cell extends Control:
	var owner_strip = null
	var index = 0
	var armed := false   ## pressed inside; buys on release inside

	func _draw() -> void:
		var a = owner_strip
		var rect = Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.05, 0.04, 0.08, 0.95))
		var entry = a._next[index] if index < a._next.size() else null
		var item = entry["item"] if entry != null else null
		var col = Color(0.3, 0.27, 0.3, 0.6)
		if item != null:
			var tex = ShopPanel.item_icon(str(item["id"]))
			if tex != null:
				draw_texture_rect(tex, rect.grow(-3), false)
			var price = int(a.player.price_of(item))
			var can = a.player.gold >= price and (a.player.items.size() < 6 or entry["tag"] == "合成")
			col = Color(0.5, 0.9, 0.5) if can else Color(0.55, 0.45, 0.4)
			if not can:
				draw_rect(rect, Color(0, 0, 0, 0.35))
			var f = a._font
			if f != null:
				draw_rect(Rect2(0, size.y - 15, size.x, 15), Color(0, 0, 0, 0.7))
				draw_string(f, Vector2(0, size.y - 3), str(price), HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(1, 0.88, 0.4) if can else Color(0.8, 0.5, 0.45))
				if entry["tag"] != "":
					draw_rect(Rect2(size.x - 30, 0, 30, 15), Color(0.1, 0.35, 0.12, 0.9) if entry["tag"] == "合成" else Color(0.25, 0.2, 0.1, 0.9))
					draw_string(f, Vector2(size.x - 30, 12), entry["tag"], HORIZONTAL_ALIGNMENT_CENTER, 30, 11, Color(1, 1, 0.8))
				draw_rect(Rect2(0, 0, 18, 16), Color(0, 0, 0, 0.75))
				draw_string(f, Vector2(0, 13), Settings.key_name("buy_rec_%d" % (index + 1)), HORIZONTAL_ALIGNMENT_CENTER, 18, 12, Color(1, 1, 0.8))
		draw_rect(rect, col, false, 2.0)


## True when a living, visible hero's sprite or overhead bar is under the strip or the shown quick-buy card on screen.
func _covers_hero() -> bool:
	if arena == null or arena.camera == null or not ("heroes" in arena):
		return false
	var cam: Camera3D = arena.camera
	var rects = [get_global_rect()]
	if quick != null and quick.visible:
		rects.append(quick.get_global_rect())
	var up = cam.global_transform.basis.orthonormalized().y
	for h in arena.heroes:
		if not is_instance_valid(h) or h.dead or not h.visible or h == player:
			continue
		var foot: Vector3 = h.global_position
		var head: Vector3 = OverheadLayout.head_point(h, 0.8)
		if cam.is_position_behind(foot) or cam.is_position_behind(head):
			continue
		var a = cam.unproject_position(foot)
		var b = cam.unproject_position(head)
		var hw = maxf(absf(a.y - b.y) * 0.35, 24.0)
		var hr = Rect2(Vector2(b.x - hw, b.y), Vector2(hw * 2.0, maxf(a.y - b.y, 1.0)))
		for r in rects:
			if r.intersects(hr):
				return true
	return false
