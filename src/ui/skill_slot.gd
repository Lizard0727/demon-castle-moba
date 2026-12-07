class_name SkillSlot
extends Control
## One ability slot: round icon, gold ring, cooldown sweep with number and key badge.

var icon = null
var key_text = "Q"
var cd_total = 1.0
var cd_left = 0.0
var _t = 0.0


func _process(delta):
	_t += delta
	queue_redraw()


func _draw():
	var c = size * 0.5
	var r = min(size.x, size.y) * 0.5 - 4.0
	draw_circle(c, r + 3.0, Color(0.05, 0.03, 0.07))
	if icon != null:
		draw_texture_rect(icon, Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), false)
	var ready = cd_left <= 0.0
	if not ready:
		var frac = clamp(cd_left / max(cd_total, 0.01), 0.0, 1.0)
		var pts = PackedVector2Array([c])
		var a0 = -PI * 0.5 + TAU * (1.0 - frac)
		var a1 = -PI * 0.5 + TAU
		var steps = 40
		for i in range(steps + 1):
			var a = lerp(a0, a1, float(i) / steps)
			pts.append(c + Vector2(cos(a), sin(a)) * (r - 1.0))
		draw_colored_polygon(pts, Color(0, 0, 0, 0.68))
		var f = get_theme_default_font()
		var txt = "%.1f" % cd_left if cd_left < 10.0 else "%d" % int(ceil(cd_left))
		var ts = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 20)
		draw_string_outline(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, Color(0, 0, 0))
		draw_string(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 0.95, 0.85))
	var ring = Color(0.45, 0.38, 0.3)
	var width = 2.5
	if ready:
		var pulse = 0.5 + 0.5 * sin(_t * 4.0)
		ring = Color(0.95, 0.78, 0.4).lerp(Color(1, 0.95, 0.7), pulse)
		width = 3.0
	draw_arc(c, r + 1.5, 0.0, TAU, 48, ring, width, true)
	# diamond studs at the cardinal points
	for ang in [0.0, PI * 0.5, PI, PI * 1.5]:
		var p = c + Vector2(cos(ang), sin(ang)) * (r + 2.5)
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -3), p + Vector2(3, 0), p + Vector2(0, 3), p + Vector2(-3, 0)]), ring)
	# key badge
	var kb = Rect2(Vector2(c.x - 11, size.y - 15), Vector2(22, 16))
	draw_rect(kb, Color(0.06, 0.04, 0.08))
	draw_rect(kb, ring, false, 1.5)
	var f2 = get_theme_default_font()
	var ks = f2.get_string_size(key_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
	draw_string(f2, Vector2(c.x - ks.x * 0.5, size.y - 3), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.9, 0.7))
