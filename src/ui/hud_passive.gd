class_name HudPassive
extends Control
## Passive slot of the HUD: icon tile (first character of the passive name), name, meter / stack pips / cooldown sweep,
## "被动" badge for always-on passives, highlight while the active form / ready state holds. Tooltip (hover, long press
## on touch) = passive text. Reads PassiveInfo. Also owns the small world meter above the player's hero.

var arena = null
var player = null
var info: Dictionary = {}
var _t := 0.0
var world = null   ## PassiveMeter3D


## `tip` = HudTip; `size_hint` lets touch layout use a more compact tile.
func setup(p_arena, tip, compact := false) -> void:
	arena = p_arena
	player = arena.player
	custom_minimum_size = Vector2(190, 46) if not compact else Vector2(150, 34)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	tip.add_region(self, tip_text)
	info = PassiveInfo.read(player)
	visible = bool(info.get("has", false))
	if visible and str(info["kind"]) != "passive":
		world = PassiveMeter3D.new()
		player.add_child(world)


func tip_text() -> String:
	if not info.get("has", false):
		return ""
	var c = (info["color"] as Color).to_html(false)
	var s = "[b][color=#f0cc70]被动 · %s[/color][/b]\n%s" % [info["name"], info["desc"]]
	if str(info["kind"]) != "passive":
		s += "\n[color=#%s]当前：%s[/color]" % [c, info["text"]]
	return s


func _process(delta: float) -> void:
	_t += delta
	if player == null:
		return
	info = PassiveInfo.read(player)
	if world != null:
		world.update_info(info, player)
	queue_redraw()


func _draw() -> void:
	if not info.get("has", false):
		return
	var font = get_theme_default_font()
	var col: Color = info["color"]
	var h = size.y
	var active = bool(info["active"])
	var pulse = 0.5 + 0.5 * sin(_t * 5.0)
	draw_rect(Rect2(0, 0, size.x, h), Color(0.05, 0.035, 0.08, 0.82))
	var border = col.lerp(Color.WHITE, 0.3 * pulse) if active else Color(0.55, 0.45, 0.3)
	draw_rect(Rect2(0, 0, size.x, h), border, false, 2.0 if active else 1.0)
	# icon tile
	var tile = Rect2(3, 3, h - 6, h - 6)
	draw_rect(tile, col.darkened(0.5 if not active else 0.1))
	var nm = str(info["name"])
	draw_string(font, Vector2(tile.position.x, tile.position.y + tile.size.y * 0.72), nm.substr(0, 1), HORIZONTAL_ALIGNMENT_CENTER, tile.size.x, int(h * 0.5), Color(1, 1, 1))
	var x0 = h + 2.0
	var tw = size.x - x0 - 4.0
	var kind = str(info["kind"])
	draw_string(font, Vector2(x0, 14), nm, HORIZONTAL_ALIGNMENT_LEFT, tw, 13, Color(1, 0.92, 0.7))
	if kind == "passive":
		draw_string(font, Vector2(x0, h - 6), "被动 · 常驻", HORIZONTAL_ALIGNMENT_LEFT, tw, 11, Color(0.7, 0.7, 0.8))
		return
	var by = h - 19.0
	if kind == "stacks":
		var n = int(info["value"])
		var mx = maxi(int(info["max"]), 1)
		var pw = minf(14.0, (tw - (mx - 1) * 2.0) / float(mx))
		for i in range(mx):
			var r = Rect2(x0 + i * (pw + 2.0), by, pw, 7)
			draw_rect(r, col if i < n else Color(0.15, 0.12, 0.2))
	else:
		draw_rect(Rect2(x0, by, tw, 7), Color(0.12, 0.1, 0.18))
		var fc = col if kind != "cooldown" else (Color(0.5, 0.95, 0.5) if info["ready"] else col.darkened(0.3))
		draw_rect(Rect2(x0, by, tw * float(info["ratio"]), 7), fc)
		if kind == "meter" and active:
			draw_rect(Rect2(x0, by, tw * float(info["ratio"]), 7), Color(1, 1, 1, 0.25 * pulse))
	draw_string(font, Vector2(x0, h - 3), str(info["text"]), HORIZONTAL_ALIGNMENT_LEFT, tw, 12, Color(0.95, 0.95, 1.0, 0.95))
