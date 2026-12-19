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
var _dg_memo := {}   ## DisguiseView.toast_for state (enter / leave / reveal toasts)
var _portraits := {}
var last_toast := ""   ## last disguise toast text (tests)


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
	var t = DisguiseView.toast_for(player, _dg_memo)
	if t != "":
		last_toast = t
		var n = get_parent()
		while n != null and not n.has_method("notify"):
			n = n.get_parent()
		if n != null:
			n.notify(t, 2.5)
	queue_redraw()


func _portrait(id: String):
	if id == "":
		return null
	if not _portraits.has(id):
		var path = "res://assets/art/portrait_%s.png" % id
		_portraits[id] = load(path) if ResourceLoader.exists(path) else null
	return _portraits[id]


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
	if kind == "stacks" or info.get("pips", false):   # pips: batch-E 墨魂 (kind "ext")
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
	var txt = str(info["text"])
	var fs = 12
	while fs > 9 and font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > tw:   # 奈亚「稳定度 100/100」不被截成 100/10
		fs -= 1
	draw_string(font, Vector2(x0, h - 3), txt, HORIZONTAL_ALIGNMENT_LEFT, tw, fs, Color(0.95, 0.95, 1.0, 0.95))
	_draw_key_hint(font)
	if info.has("disguise"):
		_draw_disguise(font, info["disguise"], pulse)


## "T 拟态" / "T 解除" chip on the slot's top-right corner (passives with an active key).
func _draw_key_hint(font) -> void:
	var kh = str(info.get("key_hint", ""))
	if kh == "":
		return
	var on = info.has("disguise")
	var w = 14.0 + 12.0 * kh.length()
	var r = Rect2(size.x - w - 2.0, -17.0, w, 16.0)
	draw_rect(r, Color(0.35, 0.2, 0.5, 0.92) if on else Color(0.12, 0.1, 0.16, 0.9))
	draw_rect(r, Color(0.95, 0.8, 0.3) if on else Color(0.6, 0.55, 0.45), false, 1.0)
	draw_string(font, Vector2(r.position.x, r.position.y + 13.0), kh, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color(1, 0.95, 0.8))


## Disguise state: violet-gold frame around the slot and a "拟态中" card above it with the impersonated hero's
## portrait, name and the time left (the frenzy meter stays in the slot below).
func _draw_disguise(font, dg: Dictionary, pulse: float) -> void:
	var gold = Color(0.95, 0.8, 0.3)
	var violet = Color(0.65, 0.45, 1.0)
	draw_rect(Rect2(-2, -2, size.x + 4, size.y + 4), gold.lerp(Color.WHITE, 0.3 * pulse), false, 2.0)
	draw_rect(Rect2(-5, -5, size.x + 10, size.y + 10), Color(violet, 0.5 + 0.4 * pulse), false, 2.0)
	var ch = 44.0
	var card = Rect2(0, -ch - 22.0, maxf(size.x, 220.0), ch)
	draw_rect(card, Color(0.1, 0.06, 0.16, 0.92))
	draw_rect(card, violet, false, 1.5)
	var pr = Rect2(card.position.x + 3, card.position.y + 3, ch - 6, ch - 6)
	var tex = _portrait(str(dg.get("as_id", "")))
	if tex != null:
		draw_texture_rect(tex, pr, false)
	else:
		draw_rect(pr, Color(0.3, 0.2, 0.4))
	draw_rect(pr, Color(0.9, 0.25, 0.25), false, 1.0)   # red edge: the face the enemy sees
	var tx = pr.end.x + 6.0
	var tw = card.end.x - tx - 4.0
	draw_string(font, Vector2(tx, card.position.y + 15), "拟态中", HORIZONTAL_ALIGNMENT_LEFT, tw, 13, gold.lerp(Color.WHITE, 0.4 * pulse))
	draw_string(font, Vector2(tx, card.position.y + 29), "敌方看到：%s" % str(dg.get("as_name", "")), HORIZONTAL_ALIGNMENT_LEFT, tw, 11, Color(1, 0.85, 0.85))
	var left = float(dg.get("left", 0.0))
	draw_string(font, Vector2(tx, card.position.y + 41), "剩余 %ds · 出手即现形" % int(ceil(left)) if left > 0.0 else "出手即现形", HORIZONTAL_ALIGNMENT_LEFT, tw, 10, Color(0.85, 0.82, 0.95))
