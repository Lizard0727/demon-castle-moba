class_name SkillSlot
extends Control
## One ability slot: round icon, gold ring, cooldown sweep with number, key badge and level pips.
## Unlearned skills (level 0) are greyed out. Size 74 x 92: circle on top, key badge on its rim, pips underneath.

var icon = null
var key_text = "Q"
var cd_total = 1.0
var cd_left = 0.0
var level = 1
var max_level = 4
var innate = false   ## castable at level 0 (SkillForm switch key): never greyed out
var can_learn = false
var _t = 0.0

var locked = false   ## batch-E fusion skill outside its unlock window (dimmed, chain glyph)
var glow = 0.0       ## batch-E fusion window left 0..1: violet-gold pulsing ring + shrinking arc

func _process(delta):
	_t += delta
	queue_redraw()


func _draw():
	var compact = size.y < 70.0   # desktop bottom bar: smaller icon with the "+" button above it
	var d = minf(size.x, 74.0) if not compact else HudBar.SKILL_ICON
	var top = HudBar.SKILL_TOP if compact else 0.0
	var c = Vector2(size.x * 0.5, top + d * 0.5)
	var r = d * 0.5 - 4.0
	var learned = level > 0 or innate
	draw_circle(c, r + 3.0, Color(0.05, 0.03, 0.07))
	if icon != null:
		draw_texture_rect(icon, Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), false, Color.WHITE if learned else Color(0.32, 0.32, 0.36))
	if not learned:
		draw_circle(c, r, Color(0, 0, 0, 0.35))
	var ready = cd_left <= 0.0 and learned
	if cd_left > 0.0 and learned:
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
	var ring = Color(0.45, 0.38, 0.3) if learned else Color(0.3, 0.28, 0.3)
	var width = 2.5
	if ready:
		var pulse = 0.5 + 0.5 * sin(_t * 4.0)
		ring = Color(0.95, 0.78, 0.4).lerp(Color(1, 0.95, 0.7), pulse)
		width = 2.5 if compact else 3.0
	elif can_learn:
		ring = Color(1.0, 0.82, 0.3).lerp(Color(1, 1, 0.7), 0.5 + 0.5 * sin(_t * 6.0))
		width = 3.0
	draw_arc(c, r + 1.5, 0.0, TAU, 48, ring, width, true)
	# diamond studs at the cardinal points
	if locked and learned:
		draw_circle(c, r, Color(0.02, 0.0, 0.06, 0.62))
		for k in [-1.0, 1.0]:   # crossed seal strokes
			draw_line(c + Vector2(-r * 0.45, -r * 0.45 * k), c + Vector2(r * 0.45, r * 0.45 * k), Color(0.6, 0.5, 0.75, 0.7), 2.0, true)
	if glow > 0.0:
		var gp = 0.5 + 0.5 * sin(_t * 12.0)
		var gc = Color(0.75, 0.45, 1.0).lerp(Color(1.0, 0.85, 0.45), gp)
		draw_circle(c, r, Color(gc.r, gc.g, gc.b, 0.16 + 0.12 * gp))
		draw_arc(c, r + 3.5, 0.0, TAU, 48, Color(gc.r, gc.g, gc.b, 0.55), 2.0, true)
		draw_arc(c, r + 1.5, -PI * 0.5, -PI * 0.5 + TAU * glow, 48, Color(1.0, 0.9, 0.55), 4.0, true)
	for ang in ([] if compact else [0.0, PI * 0.5, PI, PI * 1.5]):
		var p = c + Vector2(cos(ang), sin(ang)) * (r + 2.5)
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -3), p + Vector2(3, 0), p + Vector2(0, 3), p + Vector2(-3, 0)]), ring)
	# key badge on the lower rim
	var kb = Rect2(Vector2(c.x - 11, top + d - 12), Vector2(22, 16))
	draw_rect(kb, Color(0.06, 0.04, 0.08))
	draw_rect(kb, ring, false, 1.5)
	var f2 = get_theme_default_font()
	var ks = f2.get_string_size(key_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
	draw_string(f2, Vector2(c.x - ks.x * 0.5, top + d), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.9, 0.7) if learned else Color(0.6, 0.58, 0.62))
	# level pips under the slot
	var pw = 9.0
	var gap = 3.0
	var total = max_level * pw + (max_level - 1) * gap
	var x0 = c.x - total * 0.5
	var y = top + d + (1.5 if compact else 8.0)   # compact desktop bar: pips hug the icon
	for i in range(max_level):
		var pr = Rect2(Vector2(x0 + i * (pw + gap), y), Vector2(pw, 6))
		if i < level:
			draw_rect(pr, Color(1.0, 0.82, 0.3))
		else:
			draw_rect(pr, Color(0.12, 0.09, 0.14))
		draw_rect(pr, Color(0.55, 0.42, 0.22), false, 1.0)
