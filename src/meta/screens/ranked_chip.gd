class_name MetaRankChip
extends HBoxContainer
## Compact rank display: badge + "tier division" title + stars (or ladder points). Used by the main menu, the queue and
## the profile. `set_state(ranked_state)` refreshes it.

var badge: MetaRankBadge
var title: Label
var stars: MetaRankStars
var sub: Label
var _badge_size: float


func _init(p_badge_size: float = 56.0, p_font: int = 17) -> void:
	_badge_size = p_badge_size
	add_theme_constant_override("separation", 8)
	mouse_filter = Control.MOUSE_FILTER_PASS
	badge = MetaRankBadge.new(0, 0, p_badge_size)
	add_child(badge)
	var v = MetaUI.vbox(1)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(v)
	title = MetaUI.label("", p_font, MetaUI.CREAM)
	v.add_child(title)
	stars = MetaRankStars.new(0, 0, maxf(p_badge_size * 0.17, 7.0))
	v.add_child(stars)
	sub = MetaUI.label("", maxi(p_font - 5, 11), MetaUI.DIM)
	v.add_child(sub)


func set_state(s: Dictionary) -> void:
	var t = int(s.get("tier", 0))
	badge.set_rank(t, int(s.get("div", 0)))
	title.text = Ranked.rank_title(s)
	title.add_theme_color_override("font_color", Ranked.tier_color(t).lightened(0.25))
	stars.set_value(t, int(s.get("stars", 0)), int(s.get("points", 0)))
	var streak = int(s.get("win_streak", 0))
	if Ranked.is_ladder(t):
		sub.text = "深渊榜 第 %d 名" % Ranked.ladder_rank(int(s.get("points", 0)))
	elif streak >= 2:
		sub.text = "%d 连胜" % streak
	else:
		sub.text = "赛季 %d 胜 / %d 场" % [int(s.get("wins", 0)), int(s.get("games", 0))]
