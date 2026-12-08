class_name MetaRankStars
extends Control
## Row of rank stars for one division (filled / hollow), or "N 点" text for the ladder tier. `stars` can be tweened;
## `pop_index` (>= 0) draws that star enlarged (used by the result animation).

var tier: int = 0
var stars: float = 0.0 : set = _set_stars
var points: int = 0
var star_size: float = 11.0
var pop_index: int = -1
var pop: float = 0.0
var lost_index: int = -1   # star shown as a fading ghost (a star that was just lost)
var lost_fade: float = 0.0
var align_center: bool = false


func _init(p_tier: int = 0, p_stars: int = 0, p_size: float = 11.0) -> void:
	tier = p_tier
	stars = float(p_stars)
	star_size = p_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fit()


func _set_stars(v: float) -> void:
	stars = v
	queue_redraw()


## Re-targets to another tier / star count.
func set_value(p_tier: int, p_stars: int, p_points: int = 0) -> void:
	tier = p_tier
	stars = float(p_stars)
	points = p_points
	_fit()
	queue_redraw()


func _fit() -> void:
	if Ranked.is_ladder(tier):
		custom_minimum_size = Vector2(star_size * 7.0, star_size * 2.4)
	else:
		custom_minimum_size = Vector2(Ranked.stars_cap(tier) * star_size * 2.3, star_size * 2.4)


func _draw() -> void:
	var col = Ranked.tier_color(tier)
	var f = MetaUI.font()
	if Ranked.is_ladder(tier):
		var txt = "%d 点" % points
		draw_string(f, Vector2(0, star_size * 1.8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(star_size * 1.8), col.lightened(0.2))
		return
	var cap = Ranked.stars_cap(tier)
	var step = star_size * 2.3
	var x0 = (size.x - cap * step) * 0.5 if align_center else 0.0
	for i in range(cap):
		var c = Vector2(x0 + step * (i + 0.5), size.y * 0.5)
		var r = star_size
		if i == pop_index:
			r *= 1.0 + 0.7 * pop
		if i == lost_index and lost_fade > 0.0:
			MetaRankBadge.draw_star(self, c, r, Color(0.9, 0.3, 0.3, lost_fade), true)
			continue
		MetaRankBadge.draw_star(self, c, r, col.lightened(0.15), i < int(round(stars)))
