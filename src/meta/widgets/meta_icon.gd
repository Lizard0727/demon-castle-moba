class_name MetaIcon
extends Control
## Tiny vector icons drawn in code: "gold" (旧印 coin), "essence" (精粹 crystal), "lock", "shield", "mail" (envelope), "gift" (attachment box), "check".

var kind: String = "gold"


func _init(p_kind: String = "gold", p_size: float = 20.0) -> void:
	kind = p_kind
	custom_minimum_size = Vector2(p_size, p_size)
	size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c = size * 0.5
	var r = minf(size.x, size.y) * 0.5 - 1.0
	match kind:
		"gold":
			draw_circle(c, r, Color(0.45, 0.3, 0.1))
			draw_circle(c, r - 1.5, Color(0.92, 0.72, 0.3))
			draw_arc(c, r * 0.62, 0.0, TAU, 20, Color(0.45, 0.3, 0.1), 1.5, true)
			draw_line(c + Vector2(0, -r * 0.45), c + Vector2(0, r * 0.45), Color(0.45, 0.3, 0.1), 1.5)
			draw_line(c + Vector2(-r * 0.45, 0), c + Vector2(r * 0.45, 0), Color(0.45, 0.3, 0.1), 1.5)
		"essence":
			var pts = PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.72, 0), c + Vector2(0, r), c + Vector2(-r * 0.72, 0)])
			draw_colored_polygon(pts, Color(0.35, 0.72, 0.85))
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.72, 0), c + Vector2(0, 0)]), Color(0.7, 0.95, 1.0))
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.15, 0.35, 0.45), 1.3)
		"lock":
			draw_rect(Rect2(c.x - r * 0.6, c.y - r * 0.1, r * 1.2, r * 0.9), Color(0.82, 0.68, 0.4))
			draw_arc(Vector2(c.x, c.y - r * 0.1), r * 0.45, PI, TAU, 12, Color(0.82, 0.68, 0.4), 2.0)
		"mail":
			var er = Rect2(c.x - r * 0.95, c.y - r * 0.62, r * 1.9, r * 1.24)
			draw_rect(er, Color(0.9, 0.8, 0.6))
			draw_rect(er, Color(0.45, 0.3, 0.1), false, 1.5)
			draw_polyline(PackedVector2Array([er.position, c + Vector2(0, r * 0.12), er.position + Vector2(er.size.x, 0)]), Color(0.45, 0.3, 0.1), 1.5)
		"gift":
			var gr = Rect2(c.x - r * 0.75, c.y - r * 0.35, r * 1.5, r * 1.1)
			draw_rect(gr, Color(0.7, 0.25, 0.3))
			draw_rect(Rect2(c.x - r * 0.85, c.y - r * 0.7, r * 1.7, r * 0.4), Color(0.85, 0.35, 0.4))
			draw_rect(Rect2(c.x - r * 0.12, c.y - r * 0.7, r * 0.24, r * 1.45), Color(0.95, 0.8, 0.4))
		"check":
			draw_polyline(PackedVector2Array([c + Vector2(-r * 0.6, 0), c + Vector2(-r * 0.15, r * 0.5), c + Vector2(r * 0.65, -r * 0.5)]), MetaUI.GREEN, 2.5, true)
		"shield":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.7, -r * 0.8), c + Vector2(r * 0.7, -r * 0.8), c + Vector2(r * 0.7, 0), c + Vector2(0, r), c + Vector2(-r * 0.7, 0)]), MetaUI.GOLD)
