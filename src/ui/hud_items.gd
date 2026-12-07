class_name HudItems
extends RefCounted
## Item display helpers for the HUD: a row of six small item cells (scoreboard / inspect panel) and BBCode tooltips.
## Stat text comes from ShopPanel so the whole game formats items the same way.

const BORDER = [Color(0.45, 0.4, 0.35), Color(0.65, 0.5, 0.28), Color(0.55, 0.75, 0.95), Color(0.9, 0.6, 1.0)]


## BBCode tooltip: name (gold) + category/tier/price, stat lines (green), recipe and flavour text (dim).
static func tip_bb(item, items_data = []):
	if item == null or item.is_empty():
		return ""
	var lines = ["[b][color=#f0cc70]%s[/color][/b]  [color=#9a9aa8]%s · %d 金[/color]" % [item.get("name", "?"), ShopPanel.category_name(str(item.get("cat", ""))), int(item.get("cost", 0))]]
	for s in ShopPanel.stat_lines(item):
		lines.append("[color=#8fe08a]%s[/color]" % s)
	if item.has("unique"):
		lines.append("[color=#e8c070]特效：%s[/color]" % item["unique"])
	if item.has("build_from"):
		var by_id = {}
		for it in items_data:
			by_id[str(it["id"])] = it
		var names = []
		for c in item["build_from"]:
			names.append(str(by_id[c]["name"]) if by_id.has(c) else str(c))
		lines.append("[color=#9a9aa8]配方：%s[/color]" % " + ".join(PackedStringArray(names)))
	if item.has("desc"):
		lines.append("[color=#b8b0c0]%s[/color]" % item["desc"])
	return "\n".join(PackedStringArray(lines))


## Row of 6 cells. `px` icon size. If `tip` (HudTip) is given each cell registers a tooltip.
static func make_row(px, tip = null, items_data = []):
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(6):
		var c = ItemCell.new()
		c.custom_minimum_size = Vector2(px, px)
		c.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(c)
		if tip != null:
			tip.add_region(c, func(): return HudItems.tip_bb(c.item, items_data))
	return row


## Writes the items (array of item dictionaries) into a row made by make_row.
static func set_row(row, items):
	var i = 0
	for c in row.get_children():
		c.item = items[i] if i < items.size() else null
		c.queue_redraw()
		i += 1


class ItemCell extends Control:
	var item = null

	func _draw():
		var r = Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.05, 0.04, 0.08, 0.95))
		var col = Color(0.3, 0.27, 0.3)
		if item != null:
			var tex = ShopPanel.item_icon(str(item["id"]))
			if tex != null:
				draw_texture_rect(tex, r.grow(-2), false)
			col = HudItems.BORDER[clampi(int(item.get("tier", 1)), 0, 3)]
		draw_rect(r, col, false, 2.0)
