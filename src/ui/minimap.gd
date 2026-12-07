class_name Minimap
extends Control
## Corner minimap: draws every living unit as a dot. Display only; reads arena state.

var arena = null
var _half = [46.0, 26.0]


func setup(p_arena):
	arena = p_arena
	_half = arena._half()
	custom_minimum_size = Vector2(230, 140)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta):
	queue_redraw()


func _to_map(p):
	return Vector2((p.x / _half[0] * 0.5 + 0.5) * size.x, (p.z / _half[1] * 0.5 + 0.5) * size.y)


func _draw():
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.03, 0.06, 0.8))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.5, 0.45, 0.6, 0.9), false, 2.0)
	var lane_h = float(arena.balance["map"]["lane_width"]) / (_half[1] * 2.0) * size.y
	draw_rect(Rect2(0, size.y * 0.5 - lane_h * 0.5, size.x, lane_h), Color(0.25, 0.25, 0.3, 0.8))
	if arena == null:
		return
	for u in arena.units:
		if not is_instance_valid(u) or u.dead or not u.visible:
			continue
		var col = Color(0.7, 0.4, 0.9)
		if u.team != -1:
			col = Color(0.35, 0.65, 1.0) if u.team == arena.player_team else Color(1.0, 0.3, 0.3)
		var r = 2.0
		match u.kind:
			"hero":
				r = 5.0
			"tower":
				r = 4.0
			"throne":
				r = 7.0
			"boss":
				r = 6.0
			"camp":
				r = 3.0
		var pt = _to_map(u.global_position)
		draw_circle(pt, r, col)
		if u.is_player:
			draw_arc(pt, r + 3.0, 0.0, TAU, 16, Color(1, 1, 1), 1.5)
