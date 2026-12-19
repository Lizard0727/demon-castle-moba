class_name HudBar
extends RefCounted
## Desktop bottom bar (League-style, docs/hud-layout.md): layout constants and the small widgets it is made of.
## All coordinates are bar-local, in 1280x720 design units; the bar is H tall (12% of 720) and W wide, centred at the bottom.

const W := 650.0
const H := 86.0
const STAT_X := 0.0
const STAT_W := 100.0
const MAIN_X := 106.0          ## portrait + spells + skills + gauges panel
const MAIN_W := 370.0
const PORTRAIT := Rect2(112, 8, 70, 70)
const SPELL_X := 191.0
const SPELL := 34.0
const SKILL_X := 236.0
const SKILL_W := 52.0
const SKILL_H := 62.0
const SKILL_ICON := 40.0
const SKILL_TOP := 14.0   ## room above the icon for the "+" button
const SKILL_GAP := 8.0
const GAUGE_Y := 64.0
const GAUGE_H := 10.0
const ITEM_PANEL_X := 484.0
const ITEM_X := 492.0
const ITEM_CELL := 30.0
const ITEM_GAP := 8.0
const BTN_X := 608.0
const BTN_W := 34.0
const BTN_H := 30.0
const GOLD := Color(0.8, 0.62, 0.3)
const BG := Color(0.06, 0.045, 0.09, 0.95)


static func skill_pos(i: int) -> Vector2:
	return Vector2(SKILL_X + i * (SKILL_W + SKILL_GAP), 2.0)


static func item_pos(i: int) -> Vector2:
	return Vector2(ITEM_X + (i % 3) * (ITEM_CELL + ITEM_GAP), 4.0 + (i / 3) * (ITEM_CELL + 8.0))


static func outline_text(c: CanvasItem, f: Font, pos: Vector2, text: String, fs: int, col: Color) -> void:
	c.draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.9))
	c.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## Background: three bordered panels (stats | hero + skills | items). Swallows every click on the bar, gaps included.
class Plate extends Control:
	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw():
		for r in [Rect2(HudBar.STAT_X, 0, HudBar.STAT_W, HudBar.H), Rect2(HudBar.MAIN_X, 0, HudBar.MAIN_W, HudBar.H), Rect2(HudBar.ITEM_PANEL_X, 0, HudBar.W - HudBar.ITEM_PANEL_X, HudBar.H)]:
			var cut = 6.0
			var pts = PackedVector2Array([r.position + Vector2(0, cut), r.position + Vector2(cut, 0), r.position + Vector2(r.size.x - cut, 0), r.position + Vector2(r.size.x, cut), r.position + r.size, r.position + Vector2(0, r.size.y)])
			draw_colored_polygon(pts, HudBar.BG)
			draw_polyline(pts + PackedVector2Array([pts[0]]), HudBar.GOLD, 2.0, true)
			draw_line(r.position + Vector2(cut + 2, 4), r.position + Vector2(r.size.x - cut - 2, 4), Color(0.8, 0.62, 0.3, 0.25), 1.0)


## Horizontal gauge with "cur / max" text (health, sanity).
class Gauge extends Control:
	var col := Color(0.8, 0.12, 0.15)
	var value := 1.0
	var max_value := 1.0
	var alarm := 0.0
	var shield := 0.0          # hp gauge only: shield amount, drawn as a white segment after the fill
	var text := ""
	var _t := 0.0
	var _sh_trail := 0.0       # lagging shield (fraction of max) so a soaked hit shows briefly

	func setup(c: Color) -> void:
		col = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v, m, a, sh = 0.0) -> void:
		value = float(v)
		max_value = maxf(float(m), 1.0)
		alarm = float(a)
		shield = maxf(float(sh), 0.0)
		text = "%d / %d" % [int(ceil(value)), int(max_value)]
		if shield >= 1.0:
			text += "  +%d" % int(ceil(shield))
		queue_redraw()

	func _process(d):
		_t += d
		var prev = _sh_trail
		_sh_trail = maxf(shield / max_value, _sh_trail - d * 0.6)
		if alarm > 0.0 or _sh_trail != prev:
			queue_redraw()

	func _draw():
		var r = Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.03, 0.02, 0.05, 0.95))
		var f = clampf(value / max_value, 0.0, 1.0)
		var sh = shield / max_value
		var k = 1.0 / maxf(1.0, f + sh)   # hp + shield over max: squeeze both so they fit
		var w = size.x - 2.0
		var h = size.y - 2.0
		var fc = col
		if alarm > 0.0:
			fc = col.lerp(Color.WHITE, 0.25 + 0.25 * sin(_t * 8.0))
		draw_rect(Rect2(1, 1, w * f * k, h), fc)
		draw_rect(Rect2(1, 1, w * f * k, h * 0.4), Color(1, 1, 1, 0.16))
		var x0 = 1.0 + w * f * k
		var tr = minf(f * k + _sh_trail * k, 1.0) * w + 1.0
		var x1 = minf(f * k + sh * k, 1.0) * w + 1.0
		if tr > x1 + 0.5:
			draw_rect(Rect2(x1, 1, tr - x1, h), Color(0.75, 0.82, 0.9, 0.5))
		if x1 > x0 + 0.5:
			draw_rect(Rect2(x0, 1, x1 - x0, h), Color(0.93, 0.95, 1.0))
			draw_rect(Rect2(x0, 1 + h * 0.6, x1 - x0, h * 0.4), Color(0.7, 0.76, 0.85, 0.6))
			draw_line(Vector2(x0, 1), Vector2(x0, 1 + h), Color(0.1, 0.05, 0.08, 0.8), 1.0)
		draw_rect(r, Color(0.55, 0.43, 0.25), false, 1.0)
		var font = get_theme_default_font()
		var ts = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		HudBar.outline_text(self, font, Vector2((size.x - ts.x) * 0.5, size.y * 0.5 + 3.5), text, 10, Color(1, 1, 0.95))


## Circular hero portrait with an XP ring and the level badge. STOP: double click recentres the camera, tooltip = passive.
class Portrait extends Control:
	var tex = null
	var level := 1
	var xp_ratio := 0.0
	var dead_text := ""
	var dead := false

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw():
		var c = size * 0.5
		var r = minf(size.x, size.y) * 0.5 - 4.0
		draw_circle(c, r + 3.0, Color(0.04, 0.03, 0.06))
		if tex != null:
			var pts = PackedVector2Array()
			var uvs = PackedVector2Array()
			for i in 48:
				var a = TAU * float(i) / 48.0
				pts.append(c + Vector2(cos(a), sin(a)) * r)
				uvs.append(Vector2(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a)))
			draw_colored_polygon(pts, Color(0.45, 0.45, 0.5) if dead else Color.WHITE, uvs, tex)
		draw_arc(c, r + 2.0, 0.0, TAU, 48, Color(0.2, 0.16, 0.1), 3.0, true)
		if xp_ratio > 0.0:
			draw_arc(c, r + 2.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(xp_ratio, 0.0, 1.0), 48, Color(0.95, 0.78, 0.3), 3.0, true)
		draw_arc(c, r + 4.5, 0.0, TAU, 48, HudBar.GOLD, 1.5, true)
		var font = get_theme_default_font()
		if dead:
			var ts = font.get_string_size(dead_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 22)
			HudBar.outline_text(self, font, c + Vector2(-ts.x * 0.5, 8), dead_text, 22, Color(1, 0.9, 0.8))
		var bc = c + Vector2(r * 0.78, r * 0.78)
		draw_circle(bc, 11.0, Color(0.06, 0.04, 0.09))
		draw_arc(bc, 11.0, 0.0, TAU, 24, HudBar.GOLD, 2.0, true)
		var lt = str(level)
		var ls = font.get_string_size(lt, HORIZONTAL_ALIGNMENT_CENTER, -1, 14)
		draw_string(font, bc + Vector2(-ls.x * 0.5, 5), lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.9, 0.6))


## Compact stat panel: two columns of label / value pairs read from the hero.
class StatPanel extends Control:
	var player = null
	var rows: Array = []   ## [[label, value text, tip]]
	var _acc := 0.0

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP

	func refresh() -> void:
		if player == null:
			return
		var p = player
		var asp = 1.0 / maxf(p.attack_interval(), 0.01)
		rows = [
			["攻击", "%d" % int(p.atk), "攻击力：基础攻击伤害"],
			["攻速", "%.2f" % asp, "攻击速度：每秒普攻次数"],
			["护甲", "%d" % int(p.armor), "护甲：减免物理伤害"],
			["魔抗", "%d" % int(p.mr), "魔法抗性：减免魔法伤害"],
			["射程", "%.1f" % p.atk_range, "普攻射程"],
			["移速", String.num(p.speed, 2), "移动速度"],
			["冷缩", "%d%%" % int(round(float(p.item_bonus["cdr"]) * 100.0)), "冷却缩减：技能冷却更快"],
			["吸血", "%d%%" % int(round(float(p.item_bonus["lifesteal"]) * 100.0)), "物理吸血：普攻回复生命"],
		]
		queue_redraw()

	func _process(d):
		_acc += d
		if _acc >= 0.2:
			_acc = 0.0
			refresh()

	func tip_text() -> String:
		var lines = ["[b][color=#f0cc70]属性[/color][/b]"]
		for r in rows:
			lines.append("%s %s    [color=#9a9aa8]%s[/color]" % [r[0], r[1], r[2]])
		return "\n".join(PackedStringArray(lines))

	func _draw():
		var font = get_theme_default_font()
		var colw = (size.x - 6.0) * 0.5
		for i in rows.size():
			var col = i % 2
			var row = i / 2
			var x = 5.0 + col * colw
			var y = 19.0 + row * 17.0
			draw_string(font, Vector2(x, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.78, 0.66, 0.42))
			# 22 px after the label: four characters ("0.92", "3.95") fit whole at 11 px (at 12 px they were cut to "0.9")
			draw_string(font, Vector2(x + 23.0, y), rows[i][1], HORIZONTAL_ALIGNMENT_LEFT, colw - 24.0, 11, Color(0.96, 0.95, 0.9))


## One owned-item cell (3 x 2 grid). STOP so clicks never reach the world; the tooltip comes from the HudTip region.
class ItemCell extends Control:
	var item = null
	static var _cache = {}

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(HudBar.ITEM_CELL, HudBar.ITEM_CELL)
		size = custom_minimum_size

	func _draw():
		var r = Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.04, 0.03, 0.07, 0.95))
		var border = Color(0.45, 0.37, 0.24)
		if item != null:
			var id = item["id"]
			if not _cache.has(id):
				_cache[id] = load("res://assets/art/item_%s.png" % id)
			draw_texture_rect(_cache[id], r.grow(-2), false)
			border = Color(0.7, 0.54, 0.3)
		draw_rect(r, border, false, 2.0)


## Top-right score strip: kills / deaths / assists, creep score and the match clock. STOP so clicks there never walk the hero.
class ScoreStrip extends Control:
	var kda := "0 / 0 / 0"
	var cs := 0
	var clock := "00:00"

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP
		size = Vector2(236, 28)

	func _draw():
		draw_rect(Rect2(Vector2.ZERO, size), HudBar.BG)
		draw_rect(Rect2(Vector2.ZERO, size), HudBar.GOLD, false, 2.0)
		var f = get_theme_default_font()
		draw_string(f, Vector2(9, 19), kda, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.92, 0.7))
		draw_string(f, Vector2(112, 19), "补刀 %d" % cs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.85, 0.9))
		draw_string(f, Vector2(size.x - 56, 19), clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.95, 0.85))
