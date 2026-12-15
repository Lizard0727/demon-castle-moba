class_name MetaSkillIcon
extends Control
## Skill icon with gold frame and key badge. Placeholder (key letter) when the art is missing.

var hero_id: String = ""
var key: String = "Q"
var selected: bool = false
var icon_key: String = ""   ## texture suffix when it differs from the key badge (form skills: "AQ", enhanced: "R2")


func _init(p_hero: String = "", p_key: String = "Q", p_size: float = 48.0) -> void:
	hero_id = p_hero
	key = p_key
	custom_minimum_size = Vector2(p_size, p_size)
	size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.05, 0.035, 0.08))
	var t = MetaUI.skill_icon(hero_id, icon_key if icon_key != "" else key)
	if t != null:
		draw_texture_rect(t, r.grow(-2.0), false)
	else:
		var f = MetaUI.font()
		var fs = int(size.y * 0.5)
		var sz = f.get_string_size(key, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, Vector2((size.x - sz.x) * 0.5, (size.y + sz.y * 0.5) * 0.5), key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.6, 0.5, 0.35))
	draw_rect(r, MetaUI.GOLD_HI if selected else MetaUI.GOLD_DIM, false, 2.0)
	# key badge
	var bs = maxf(14.0, size.x * 0.32)
	var br = Rect2(size.x - bs, size.y - bs + 2.0, bs, bs - 2.0)
	draw_rect(br, Color(0.06, 0.04, 0.08, 0.92))
	draw_rect(br, MetaUI.GOLD_DIM, false, 1.0)
	var f2 = MetaUI.font()
	var fs2 = int(bs * 0.7)
	var ks = f2.get_string_size(key, HORIZONTAL_ALIGNMENT_CENTER, -1, fs2)
	draw_string(f2, Vector2(br.position.x + (bs - ks.x) * 0.5, br.position.y + bs * 0.75), key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, MetaUI.CREAM)
