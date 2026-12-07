class_name MetaPortrait
extends Control
## Framed hero portrait. Falls back to a placeholder (initial letter or "?") when art is missing.
## Options: locked (padlock overlay), selected (gold frame), dim (darken), border colour.

var hero_id: String = ""
var locked: bool = false
var selected: bool = false
var dim: float = 0.0
var border: Color = MetaUI.GOLD_DIM
var use_concept: bool = false
var circle_corners: bool = false


func _init(p_hero: String = "", p_size: Vector2 = Vector2(64, 64)) -> void:
	hero_id = p_hero
	custom_minimum_size = p_size
	size = p_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_hero(id: String) -> void:
	hero_id = id
	queue_redraw()


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.05, 0.035, 0.08))
	var t: Texture2D = null
	if hero_id != "":
		t = MetaUI.concept(hero_id) if use_concept else MetaUI.portrait(hero_id)
	if t != null:
		var ts = t.get_size()
		var src = Rect2(Vector2.ZERO, ts)
		# cover-crop: keep aspect, show the upper part for tall concept art
		var want = size.x / size.y
		var have = ts.x / ts.y
		if have < want:
			var h = ts.x / want
			src = Rect2(0, 0 if use_concept else (ts.y - h) * 0.5, ts.x, h)
		elif have > want:
			var w = ts.y * want
			src = Rect2((ts.x - w) * 0.5, 0, w, ts.y)
		draw_texture_rect_region(t, r.grow(-1.0), src)
	else:
		var g = Color(0.14, 0.1, 0.2)
		draw_rect(r.grow(-1.0), g)
		var f = MetaUI.font()
		var txt = "?"
		if hero_id != "":
			var n = MetaData.hero_name(hero_id)
			txt = n.substr(0, 1) if n != "" else "?"
		var fs = int(size.y * 0.5)
		var sz = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, Vector2((size.x - sz.x) * 0.5, (size.y + sz.y * 0.55) * 0.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.5, 0.42, 0.3, 0.85))
	if dim > 0.0:
		draw_rect(r, Color(0.02, 0.01, 0.04, dim))
	if locked:
		draw_rect(r, Color(0.02, 0.01, 0.04, 0.5))
		var c = size * 0.5
		var u = minf(size.x, size.y) * 0.14
		draw_rect(Rect2(c.x - u, c.y - u * 0.3, u * 2.0, u * 1.5), Color(0.82, 0.68, 0.4))
		draw_arc(Vector2(c.x, c.y - u * 0.3), u * 0.75, PI, TAU, 14, Color(0.82, 0.68, 0.4), maxf(2.0, u * 0.28))
		draw_circle(Vector2(c.x, c.y + u * 0.3), u * 0.2, Color(0.1, 0.06, 0.04))
	var bc = MetaUI.GOLD_HI if selected else border
	draw_rect(r, bc, false, 3.0 if selected else 2.0)
	if selected:
		for p in [Vector2(0, 0), Vector2(size.x, 0), Vector2(0, size.y), size]:
			draw_circle(p, 3.5, MetaUI.GOLD_HI)
