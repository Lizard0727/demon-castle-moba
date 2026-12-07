class_name MetaRing
extends Control
## Circular progress ring with centred text. progress 0..1 (1 = full).

var progress: float = 1.0 : set = set_progress
var ring_color: Color = MetaUI.GOLD_HI
var text: String = "" : set = set_text
var font_size: int = 22
var thickness: float = 5.0
var track_color: Color = Color(0.15, 0.12, 0.2)


func _init(p_size: float = 56.0) -> void:
	custom_minimum_size = Vector2(p_size, p_size)
	size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_progress(v: float) -> void:
	progress = clampf(v, 0.0, 1.0)
	queue_redraw()


func set_text(v: String) -> void:
	text = v
	queue_redraw()


func _draw() -> void:
	var c = size * 0.5
	var r = minf(size.x, size.y) * 0.5 - thickness
	draw_circle(c, r + thickness * 0.5, Color(0.04, 0.03, 0.07, 0.9))
	draw_arc(c, r, 0.0, TAU, 64, track_color, thickness, true)
	if progress > 0.0:
		var col = ring_color
		if progress < 0.25:
			col = ring_color.lerp(MetaUI.RED, 1.0 - progress / 0.25)
		draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * progress, 64, col, thickness, true)
	if text != "":
		var f = MetaUI.font()
		var sz = f.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		draw_string(f, Vector2(c.x - sz.x * 0.5, c.y + sz.y * 0.3), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, MetaUI.CREAM)
