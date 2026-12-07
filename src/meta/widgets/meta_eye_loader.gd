class_name MetaEyeLoader
extends Control
## Animated eldritch loader: counter-rotating rune rings around a slit-pupil eye that slowly looks around.

var _t: float = 0.0


func _init(p_size: float = 200.0) -> void:
	custom_minimum_size = Vector2(p_size, p_size)
	size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var c = size * 0.5
	var R = minf(size.x, size.y) * 0.5
	# outer ring of ticks
	for i in range(48):
		var a = TAU * i / 48.0 + _t * 0.25
		var long = i % 6 == 0
		var p0 = c + Vector2(cos(a), sin(a)) * (R - (14.0 if long else 8.0))
		var p1 = c + Vector2(cos(a), sin(a)) * (R - 2.0)
		draw_line(p0, p1, Color(0.78, 0.6, 0.3, 0.9 if long else 0.45), 2.0 if long else 1.2)
	# broken arcs rotating the other way
	for k in range(3):
		var a0 = -_t * (0.7 + 0.3 * k) + k * 2.1
		draw_arc(c, R * (0.78 - 0.1 * k), a0, a0 + 1.7, 24, Color(0.55, 0.3, 0.75, 0.85), 3.0, true)
	draw_arc(c, R * 0.46, 0.0, TAU, 40, Color(0.78, 0.6, 0.3, 0.5), 1.5, true)
	# eye
	var w = R * 0.42
	var h = R * 0.2 * (0.55 + 0.45 * absf(sin(_t * 0.8)) ** 0.2)
	var pts_top = PackedVector2Array()
	var pts_bot = PackedVector2Array()
	for i in range(21):
		var u = float(i) / 20.0
		var x = lerpf(-w, w, u)
		var y = h * sin(u * PI)
		pts_top.append(c + Vector2(x, -y))
		pts_bot.append(c + Vector2(x, y))
	var poly = PackedVector2Array()
	poly.append_array(pts_top)
	var rev = pts_bot.duplicate()
	rev.reverse()
	poly.append_array(rev)
	draw_colored_polygon(poly, Color(0.1, 0.05, 0.12))
	var look = Vector2(sin(_t * 0.6) * w * 0.35, cos(_t * 0.45) * h * 0.2)
	draw_circle(c + look, h * 0.95, Color(0.55, 0.12, 0.18))
	draw_circle(c + look, h * 0.95, Color(0.85, 0.35, 0.2, 0.3 + 0.2 * sin(_t * 2.0)))
	draw_colored_polygon(PackedVector2Array([c + look + Vector2(0, -h * 0.9), c + look + Vector2(h * 0.18, 0), c + look + Vector2(0, h * 0.9), c + look + Vector2(-h * 0.18, 0)]), Color(0.02, 0.0, 0.03))
	draw_polyline(pts_top, Color(0.9, 0.7, 0.35), 2.0, true)
	draw_polyline(pts_bot, Color(0.9, 0.7, 0.35), 2.0, true)
