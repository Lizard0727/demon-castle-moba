class_name MetaLensRing
extends Control
## Circular progress ring styled as a lighthouse lens (boot screen): a dim track, a gold arc for `value` (0..1)
## with a bright head, and an outer ring of ticks that turns slowly. Draws only; ignores the mouse.

var value: float = 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()
var radius: float = 92.0
var _t: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var c = size * 0.5
	var r = radius
	# soft inner glow
	for i in range(6):
		var f = float(i) / 6.0
		draw_circle(c, r * (0.95 - f * 0.12), Color(0.95, 0.7, 0.35, 0.012 + 0.01 * value))
	draw_arc(c, r, 0, TAU, 96, Color(0.36, 0.28, 0.2, 0.9), 3.0, true)
	if value > 0.0:
		var a0 = -PI / 2.0
		var a1 = a0 + TAU * value
		draw_arc(c, r, a0, a1, 96, Color(0.95, 0.72, 0.35, 0.25), 14.0, true)   # glow under the arc
		draw_arc(c, r, a0, a1, 96, MetaUI.GOLD_HI, 6.0, true)
		var head = c + Vector2(cos(a1), sin(a1)) * r
		draw_circle(head, 9.0, Color(1.0, 0.85, 0.5, 0.25))
		draw_circle(head, 4.5, Color(1.0, 0.95, 0.8))
	# outer ticks, turning slowly like a lens assembly
	var spin = _t * 0.25
	for i in range(24):
		var a = spin + TAU * i / 24.0
		var long = i % 2 == 0
		var r1 = r + 12.0
		var r2 = r + (24.0 if long else 17.0)
		var col = Color(0.62, 0.48, 0.3, 0.8 if long else 0.45)
		draw_line(c + Vector2(cos(a), sin(a)) * r1, c + Vector2(cos(a), sin(a)) * r2, col, 2.0 if long else 1.0, true)
	# inner thin ring
	draw_arc(c, r - 14.0, 0, TAU, 72, Color(0.5, 0.4, 0.28, 0.35), 1.0, true)
