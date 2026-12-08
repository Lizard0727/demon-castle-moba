class_name MetaRankBadge
extends Control
## Procedurally drawn rank badge (no image assets): a shield in the tier colour with a tier glyph
## (mist / candle / lantern / seal / whisper / wave / star / eye / abyss), wings and glow growing with the tier,
## and the division numeral on a ribbon. `tier` / `div` come from a Ranked state; `pulse` (0..1) brightens the glow.

var tier: int = 0
var div: int = 0
var pulse: float = 0.0
var show_numeral: bool = true
var animate: bool = true
var _t: float = 0.0


func _init(p_tier: int = 0, p_div: int = 0, p_size: float = 96.0) -> void:
	tier = p_tier
	div = p_div
	custom_minimum_size = Vector2(p_size, p_size)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_rank(p_tier: int, p_div: int) -> void:
	tier = p_tier
	div = p_div
	queue_redraw()


func _process(delta: float) -> void:
	if animate and tier >= 3:
		_t += delta
		queue_redraw()


## Regular star polygon points around `c` (outer radius `r`, `inner` ratio), rotated so a point faces up.
static func star_points(c: Vector2, r: float, inner: float = 0.45, n: int = 5) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for i in range(n * 2):
		var a = -PI * 0.5 + PI * float(i) / float(n)
		var rr = r if i % 2 == 0 else r * inner
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	return pts


## Draws one 5-point star (filled or hollow).
static func draw_star(ci: CanvasItem, c: Vector2, r: float, color: Color, filled: bool = true) -> void:
	var pts = star_points(c, r)
	if filled:
		ci.draw_colored_polygon(pts, color)
		ci.draw_polyline(_closed(pts), color.lightened(0.35), maxf(r * 0.08, 1.0), true)
	else:
		ci.draw_polyline(_closed(pts), Color(color.r, color.g, color.b, 0.55), maxf(r * 0.1, 1.0), true)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out = pts.duplicate()
	out.append(pts[0])
	return out


func _poly(pts: Array, c: Vector2, r: float, mirror: bool = false) -> PackedVector2Array:
	var out = PackedVector2Array()
	for p in pts:
		var v: Vector2 = p
		if mirror:
			v.x = -v.x
		out.append(c + v * r)
	return out


func _draw() -> void:
	var col = Ranked.tier_color(tier)
	var r = minf(size.x, size.y) * 0.5
	var c = size * 0.5 + Vector2(0, -r * 0.04)
	var dark = col.darkened(0.72)
	var mid = col.darkened(0.45)
	var lite = col.lightened(0.35)
	var glow = (0.10 + 0.05 * tier / 8.0) + pulse * 0.25 + (0.04 * sin(_t * 2.2) if tier >= 3 else 0.0)
	# glow rings (higher tiers glow more)
	if tier >= 2:
		for i in range(4):
			draw_circle(c, r * (0.98 - i * 0.07), Color(col.r, col.g, col.b, glow * (0.35 + 0.15 * i)))
	# wings (tier >= 3): feathers grow with tier
	var feathers = 0 if tier < 3 else (1 + (tier - 3) / 2)
	for side in [false, true]:
		for i in range(feathers):
			var y0 = -0.30 + i * 0.17
			var wing = [Vector2(0.50, y0), Vector2(0.98 - i * 0.05, y0 - 0.30 + i * 0.03), Vector2(0.86 - i * 0.05, y0 + 0.05), Vector2(0.52, y0 + 0.20)]
			var pts = _poly(wing, c, r, side)
			draw_colored_polygon(pts, Color(mid.r, mid.g, mid.b, 0.95))
			draw_polyline(_closed(pts), lite, maxf(r * 0.025, 1.0), true)
	# crown spikes on the ladder tier, horns on tier >= 6
	if tier >= 6:
		var spikes = 3 if tier < 8 else 5
		for i in range(spikes):
			var x = -0.36 + 0.72 * float(i) / float(maxi(spikes - 1, 1))
			var h = 0.30 if (i % 2 == 0) else 0.2
			var sp = [Vector2(x - 0.07, -0.58), Vector2(x, -0.58 - h), Vector2(x + 0.07, -0.58)]
			var pts2 = _poly(sp, c, r)
			draw_colored_polygon(pts2, lite)
			draw_polyline(_closed(pts2), col, maxf(r * 0.02, 1.0), true)
	# shield
	var shield = [Vector2(-0.62, -0.55), Vector2(0, -0.70), Vector2(0.62, -0.55), Vector2(0.64, 0.06), Vector2(0.38, 0.5), Vector2(0, 0.80), Vector2(-0.38, 0.5), Vector2(-0.64, 0.06)]
	var sp_pts = _poly(shield, c, r)
	draw_colored_polygon(sp_pts, dark)
	var inner = []
	for v in shield:
		inner.append((v as Vector2) * 0.84)
	var in_pts = _poly(inner, c, r)
	draw_colored_polygon(in_pts, mid.darkened(0.2))
	# top highlight
	var hl = [Vector2(-0.52, -0.44) * 0.84, Vector2(0, -0.58) * 0.84, Vector2(0.52, -0.44) * 0.84, Vector2(0.52, -0.1), Vector2(0, -0.2), Vector2(-0.52, -0.1)]
	draw_colored_polygon(_poly(hl, c, r), Color(col.r, col.g, col.b, 0.18))
	draw_polyline(_closed(sp_pts), lite if tier >= 2 else col, maxf(r * 0.045, 1.5), true)
	draw_polyline(_closed(in_pts), Color(col.r, col.g, col.b, 0.7), maxf(r * 0.02, 1.0), true)
	# gem on top for high tiers
	if tier >= 4:
		draw_colored_polygon(_poly([Vector2(-0.07, -0.70), Vector2(0, -0.82), Vector2(0.07, -0.70), Vector2(0, -0.62)], c, r), lite)
	_draw_glyph(c + Vector2(0, -r * 0.06), r * 0.40, col, lite)
	# division ribbon
	if show_numeral and not Ranked.is_ladder(tier):
		var lab = Ranked.division_label(tier, div)
		var f = MetaUI.font()
		var fs = int(maxf(r * 0.34, 9.0))
		var sz = f.get_string_size(lab, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		var rc = Rect2(c.x - sz.x * 0.5 - r * 0.14, c.y + r * 0.62, sz.x + r * 0.28, fs + r * 0.06)
		draw_rect(rc, Color(0.04, 0.03, 0.06, 0.95))
		draw_rect(rc, col, false, maxf(r * 0.025, 1.0))
		draw_string(f, Vector2(c.x - sz.x * 0.5, rc.position.y + fs * 0.92), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, lite)


func _sine(c: Vector2, w: float, amp: float, y: float, phase: float, n: int = 16) -> PackedVector2Array:
	var out = PackedVector2Array()
	for i in range(n + 1):
		var u = float(i) / float(n)
		out.append(c + Vector2((u - 0.5) * 2.0 * w, y + sin(u * TAU + phase) * amp))
	return out


func _draw_glyph(c: Vector2, g: float, col: Color, lite: Color) -> void:
	var line = maxf(g * 0.14, 1.5)
	match Ranked.tier_glyph(tier):
		"mist":
			for i in range(3):
				draw_polyline(_sine(c, g * 0.9, g * 0.16, (i - 1) * g * 0.42, i * 1.3), lite if i == 1 else col, line, true)
		"candle":
			draw_rect(Rect2(c.x - g * 0.22, c.y - g * 0.1, g * 0.44, g * 0.95), lite.darkened(0.15))
			draw_colored_polygon(_poly([Vector2(0, -1.0), Vector2(0.2, -0.45), Vector2(0.14, -0.2), Vector2(-0.14, -0.2), Vector2(-0.2, -0.45)], c, g), Color(1.0, 0.8, 0.35))
			draw_line(c + Vector2(0, -g * 0.2), c + Vector2(0, -g * 0.08), Color(0.2, 0.1, 0.05), line * 0.6)
		"lantern":
			draw_arc(c + Vector2(0, -g * 0.62), g * 0.34, PI, TAU, 12, lite, line * 0.7, true)
			draw_colored_polygon(_poly([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.36, -0.7), Vector2(-0.36, -0.7)], c, g), lite)
			draw_rect(Rect2(c.x - g * 0.46, c.y - g * 0.5, g * 0.92, g * 1.2), Color(0.1, 0.06, 0.03))
			draw_rect(Rect2(c.x - g * 0.46, c.y - g * 0.5, g * 0.92, g * 1.2), lite, false, line * 0.7)
			draw_colored_polygon(_poly([Vector2(0, -0.35), Vector2(0.2, 0.12), Vector2(0.1, 0.4), Vector2(-0.1, 0.4), Vector2(-0.2, 0.12)], c, g), Color(1.0, 0.82, 0.38))
			draw_rect(Rect2(c.x - g * 0.5, c.y + g * 0.7, g, g * 0.14), lite)
		"seal":
			draw_arc(c, g * 0.95, 0.0, TAU, 28, lite, line, true)
			for flip in [1.0, -1.0]:
				var tri = PackedVector2Array()
				for i in range(3):
					var a = -PI * 0.5 * flip + TAU * i / 3.0
					tri.append(c + Vector2(cos(a), sin(a) * flip) * g * 0.8)
				draw_polyline(_closed(tri), col.lightened(0.15), line * 0.8, true)
			draw_circle(c, g * 0.2, lite)
		"whisper":
			for i in range(4):
				var rr = g * (0.25 + 0.22 * i)
				draw_arc(c + Vector2(-g * 0.35, 0), rr, -PI * 0.38, PI * 0.38, 12, lite if i % 2 == 0 else col, line, true)
			draw_circle(c + Vector2(-g * 0.35, 0), g * 0.14, lite)
		"wave":
			for i in range(3):
				draw_polyline(_sine(c, g * 0.95, g * 0.2, (i - 1) * g * 0.5, i * 0.9 + _t * 0.6), lite if i == 1 else col, line, true)
			draw_colored_polygon(_poly([Vector2(0, -1.0), Vector2(0.18, -0.55), Vector2(-0.18, -0.55)], c, g), lite)
		"star":
			draw_arc(c + Vector2(-g * 0.05, g * 0.05), g * 1.05, PI * 0.55, PI * 1.25, 10, Color(col.r, col.g, col.b, 0.5), line * 0.8, true)
			draw_colored_polygon(star_points(c, g, 0.42), lite)
			draw_polyline(_closed(star_points(c, g, 0.42)), col, line * 0.6, true)
			draw_circle(c, g * 0.18, Color(1, 1, 1, 0.9))
		"eye":
			_draw_eye(c, g, col, lite, line)
		"abyss":
			_draw_eye(c + Vector2(0, -g * 0.12), g * 0.85, col, lite, line)
			for i in range(5):
				var u = -1.0 + 0.5 * i
				var pts = PackedVector2Array()
				for k in range(9):
					var v = float(k) / 8.0
					pts.append(c + Vector2(u * g * 0.22 + sin(v * 5.0 + i + _t * 2.0) * g * 0.12 * v + u * g * 0.35 * v, g * 0.42 + v * g * 0.5))
				draw_polyline(pts, lite if i % 2 == 0 else col, line * (1.0 - 0.0), true)


func _draw_eye(c: Vector2, g: float, col: Color, lite: Color, line: float) -> void:
	var top = PackedVector2Array()
	var bot = PackedVector2Array()
	for i in range(13):
		var u = -1.0 + 2.0 * float(i) / 12.0
		var h = (1.0 - u * u) * g * 0.55
		top.append(c + Vector2(u * g * 1.05, -h))
		bot.append(c + Vector2(u * g * 1.05, h))
	var shape = PackedVector2Array(top)
	for i in range(bot.size() - 1, -1, -1):
		shape.append(bot[i])
	draw_colored_polygon(shape, Color(0.9, 0.85, 0.8))
	draw_polyline(top, lite, line, true)
	draw_polyline(bot, lite, line, true)
	draw_circle(c, g * 0.38, col)
	draw_circle(c, g * 0.22, Color(0.04, 0.02, 0.05))
	draw_circle(c + Vector2(-g * 0.08, -g * 0.08), g * 0.06, Color(1, 1, 1, 0.9))
