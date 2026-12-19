class_name HudExtras
extends Control
## HUD widgets around the skill bar: summoner spell buttons (D / F), skill level "+" buttons and free-point badge,
## recall channel bar, tower-lock warning banner. Reads state from the arena; learns skills through the Unit API.

const SPELL_SIZE = 52.0

var arena = null
var player = null
var tip = null
var slots = []             ## SkillSlot controls built by Hud (same order as player.skills)
var _spell_btns = []
var _plus = []
var _plus_keys = []        ## small key hint labels under each "+" button (learn_N binding)
var _badge = null
var _badge_label = null
var _recall = null
var _warn = null
var _t = 0.0
var touch := false         ## touch mode: the touch controls draw their own spell / "+" buttons


## `compact` = desktop bottom bar (docs/hud-layout.md): spell buttons stacked vertically at `spell_origin` (bar-local), the "+"
## buttons sit inside the skill slot, and the tower warning goes to `overlay_parent` (the HUD frame) instead of this control.
func setup(p_arena, p_slots, p_tip, spell_origin, compact := false, overlay_parent = null):
	arena = p_arena
	player = arena.player
	slots = p_slots
	tip = p_tip
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# summoner spells
	for i in range(player.spells.size()):
		var b = SpellButton.new()
		if compact:
			b.compact = true
			b.position = spell_origin + Vector2(0, i * (HudBar.SPELL + 8.0))
			b.size = Vector2(HudBar.SPELL, HudBar.SPELL)
			b.mouse_filter = Control.MOUSE_FILTER_STOP
		else:
			b.position = spell_origin + Vector2(i * (SPELL_SIZE + 8.0), 0)
			b.size = Vector2(SPELL_SIZE, SPELL_SIZE + 16.0)
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(b)
		_spell_btns.append(b)
		tip.add_region(b, spell_tip.bind(i))
	# learn buttons + points badge
	for i in range(slots.size()):
		var bt = Button.new()
		bt.text = "+"
		bt.size = Vector2(26, 26)
		bt.position = slots[i].position + Vector2(slots[i].size.x - 24, -10)
		if compact:
			bt.size = Vector2(44, 20)
			bt.position = slots[i].position + Vector2((slots[i].size.x - 44.0) * 0.5, 0)
		bt.add_theme_font_size_override("font_size", 20 if not compact else 18)
		bt.add_theme_color_override("font_color", Color(0.1, 0.06, 0.02))
		bt.add_theme_color_override("font_hover_color", Color(0.1, 0.06, 0.02))
		bt.add_theme_color_override("font_pressed_color", Color(0.1, 0.06, 0.02))
		for st in ["normal", "hover", "pressed"]:
			var sb = StyleBoxFlat.new()
			sb.bg_color = Color(1.0, 0.82, 0.3) if st != "hover" else Color(1.0, 0.95, 0.6)
			sb.border_color = Color(0.45, 0.3, 0.1)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(13 if not compact else 5)
			sb.set_content_margin_all(0)
			if compact:
				sb.content_margin_left = 8
			bt.add_theme_stylebox_override(st, sb)
		if compact:
			bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
		bt.visible = false
		bt.pressed.connect(_learn.bind(i))
		var kl = Label.new()
		kl.add_theme_font_size_override("font_size", 11)
		kl.add_theme_color_override("font_color", Color(1, 0.95, 0.7))
		kl.add_theme_constant_override("outline_size", 5)
		kl.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0, 0.95))
		kl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kl.size = Vector2(40, 14)
		kl.position = Vector2(-7, 25)   # under the + button (the badge sits above)
		if compact:
			kl.size = Vector2(22, 20)
			kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			kl.position = Vector2(20, 0)
			kl.add_theme_font_size_override("font_size", 10)
		bt.add_child(kl)
		add_child(bt)
		_plus.append(bt)
		_plus_keys.append(kl)
		tip.add_region(slots[i], skill_tip.bind(i))
	_badge = PanelContainer.new()
	var bsb = StyleBoxFlat.new()
	bsb.bg_color = Color(0.2, 0.12, 0.04, 0.95)
	bsb.border_color = Color(1.0, 0.82, 0.3)
	bsb.set_border_width_all(2)
	bsb.set_corner_radius_all(11)
	bsb.content_margin_left = 6
	bsb.content_margin_right = 6
	bsb.content_margin_top = 0
	bsb.content_margin_bottom = 0
	_badge.add_theme_stylebox_override("panel", bsb)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_label = Label.new()
	_badge_label.add_theme_font_size_override("font_size", 14)
	_badge_label.add_theme_color_override("font_color", Color(1, 0.88, 0.4))
	_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.add_child(_badge_label)
	_badge.position = slots[0].position + Vector2(0, -32 if not compact else -26)
	_badge.visible = false
	add_child(_badge)
	# recall bar
	_recall = RecallBar.new()
	_recall.position = Vector2(640 - 130, 516) if not compact else Vector2(HudBar.W * 0.5 - 130.0, -66.0)
	_recall.size = Vector2(260, 24)
	_recall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recall.visible = false
	add_child(_recall)
	# tower warning
	_warn = Label.new()
	_warn.text = "⚠ 防御塔锁定你！"
	_warn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_warn.position = Vector2(-200, 46)
	_warn.size = Vector2(400, 30)
	_warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn.add_theme_font_size_override("font_size", 22)
	_warn.add_theme_color_override("font_color", Color(1, 0.28, 0.22))
	_warn.add_theme_constant_override("outline_size", 8)
	_warn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_warn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warn.visible = false
	if compact and overlay_parent != null:
		overlay_parent.add_child(_warn)
	else:
		add_child(_warn)


func _learn(i):
	if player.learn_skill(i):
		arena.sfx("level_up")


func skill_tip(i):
	if i >= player.skills.size():
		return ""
	return HudSkillPanel.tip_bb(player, i, Settings.key_name("skill_%d" % (i + 1)))


func spell_tip(i):
	if i >= player.spells.size():
		return ""
	var sp = player.spells[i]
	var def = SummonerSpells.get_spell(sp["id"])
	var cd_total = float(def.get("cd", 0))
	var s = "[b][color=#f0cc70]%s[/color][/b]  [%s]    冷却 %d 秒\n%s" % [def.get("name", "?"), Settings.key_name("spell_%d" % (i + 1)), int(cd_total), def.get("desc", "")]
	if sp["cd_left"] > 0.0:
		s += "\n[color=#e08a7a]冷却中：%d 秒[/color]" % int(ceil(sp["cd_left"]))
	return s


func _process(delta):
	if player == null:
		return
	_t += delta
	for i in range(_spell_btns.size()):
		var sp = player.spells[i]
		var def = SummonerSpells.get_spell(sp["id"])
		var b = _spell_btns[i]
		b.glyph = str(def.get("icon", "?"))
		b.col = Color.from_string(str(def.get("color", "#cccccc")), Color(0.8, 0.8, 0.8))
		b.key_text = Settings.key_name("spell_%d" % (i + 1))
		b.cd_total = float(def.get("cd", 1))
		b.cd_left = sp["cd_left"]
	var pts = player.skill_points()
	for i in range(slots.size()):
		var lvl = player.skill_level(i)
		slots[i].level = lvl
		slots[i].innate = bool(player.skills[i]["data"].get("innate", false))
		slots[i].max_level = HudSkillPanel.max_level(player, i)
		slots[i].can_learn = player.can_learn(i)
		_plus[i].visible = player.can_learn(i) and not player.dead
		_plus[i].modulate.a = 0.75 + 0.25 * sin(_t * 6.0)
	_badge.visible = pts > 0 and not touch
	if touch:
		for b in _spell_btns:
			b.visible = false
		for bt in _plus:
			bt.visible = false
	_badge_label.text = "技能点 %d  [%s] 一键加点" % [pts, Settings.key_name("learn_all")]
	for i in range(_plus_keys.size()):
		_plus_keys[i].text = Settings.key_name("learn_%d" % (i + 1))
	var rl = player.recall_left
	_recall.visible = rl > 0.0
	if rl > 0.0:
		var total = float(arena.balance["hero"]["recall_secs"])
		_recall.frac = clampf(1.0 - rl / total, 0.0, 1.0)
		_recall.text = "回城中 %.1f s" % rl
	var warn = arena.tower_rings != null and arena.tower_rings.warn_you and not player.dead
	_warn.visible = warn
	if warn:
		_warn.modulate.a = 0.65 + 0.35 * sin(_t * 8.0)
		_warn.text = "⚠ 水晶锁定你！" if str(arena.tower_rings.get("warn_by")) == "throne" else "⚠ 防御塔锁定你！"


## Summoner spell button: coloured disc with the icon character, key badge, cooldown sweep with seconds.
class SpellButton extends Control:
	var glyph = "?"
	var col = Color(0.8, 0.8, 0.8)
	var key_text = "D"
	var cd_total = 1.0
	var cd_left = 0.0
	var compact := false   ## desktop bar: 36 px disc, key letter on the lower-right rim

	func _process(_d):
		queue_redraw()

	func _draw():
		if compact:
			_draw_compact()
			return
		var c = Vector2(size.x * 0.5, size.x * 0.5)
		var r = size.x * 0.5 - 3.0
		draw_circle(c, r + 2.0, Color(0.05, 0.03, 0.07))
		draw_circle(c, r, col.darkened(0.55))
		draw_arc(c, r - 3.0, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.45), 2.0, true)
		var f = get_theme_default_font()
		var fs = 28
		var gs = f.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string_outline(f, c + Vector2(-gs.x * 0.5, gs.y * 0.3), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, 0.9))
		draw_string(f, c + Vector2(-gs.x * 0.5, gs.y * 0.3), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.35))
		var ready = cd_left <= 0.0
		if not ready:
			var frac = clampf(cd_left / maxf(cd_total, 0.01), 0.0, 1.0)
			var pts = PackedVector2Array([c])
			var a0 = -PI * 0.5 + TAU * (1.0 - frac)
			var a1 = -PI * 0.5 + TAU
			for i in range(41):
				var a = lerpf(a0, a1, float(i) / 40.0)
				pts.append(c + Vector2(cos(a), sin(a)) * (r - 1.0))
			draw_colored_polygon(pts, Color(0, 0, 0, 0.7))
			var txt = "%.1f" % cd_left if cd_left < 10.0 else "%d" % int(ceil(cd_left))
			var ts = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 18)
			draw_string_outline(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0))
			draw_string(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 0.95, 0.85))
		var ring = Color(0.45, 0.38, 0.3) if not ready else col.lightened(0.2)
		draw_arc(c, r + 1.0, 0.0, TAU, 40, ring, 2.5, true)
		var kb = Rect2(Vector2(c.x - 11, size.x - 4), Vector2(22, 16))
		draw_rect(kb, Color(0.06, 0.04, 0.08))
		draw_rect(kb, ring, false, 1.5)
		var ks = f.get_string_size(key_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
		draw_string(f, Vector2(c.x - ks.x * 0.5, size.x + 9), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.9, 0.7))

	func _draw_compact():
		var c = size * 0.5
		var r = size.x * 0.5 - 2.0
		var f = get_theme_default_font()
		var ready = cd_left <= 0.0
		draw_circle(c, r + 1.0, Color(0.05, 0.03, 0.07))
		draw_circle(c, r - 1.0, col.darkened(0.55))
		var gs = f.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, 20)
		draw_string_outline(f, c + Vector2(-gs.x * 0.5, gs.y * 0.3), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 4, Color(0, 0, 0, 0.9))
		draw_string(f, c + Vector2(-gs.x * 0.5, gs.y * 0.3), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col.lightened(0.35))
		if not ready:
			var frac = clampf(cd_left / maxf(cd_total, 0.01), 0.0, 1.0)
			var pts = PackedVector2Array([c])
			var a0 = -PI * 0.5 + TAU * (1.0 - frac)
			for i in range(33):
				var a = lerpf(a0, -PI * 0.5 + TAU, float(i) / 32.0)
				pts.append(c + Vector2(cos(a), sin(a)) * (r - 1.0))
			draw_colored_polygon(pts, Color(0, 0, 0, 0.7))
			var txt = "%.1f" % cd_left if cd_left < 10.0 else "%d" % int(ceil(cd_left))
			var ts = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
			draw_string_outline(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0))
			draw_string(f, c + Vector2(-ts.x * 0.5, ts.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.95, 0.85))
		var ring = Color(0.45, 0.38, 0.3) if not ready else col.lightened(0.2)
		draw_arc(c, r, 0.0, TAU, 32, ring, 2.0, true)
		var kb = Rect2(Vector2(size.x - 14, size.y - 13), Vector2(14, 13))
		draw_rect(kb, Color(0.06, 0.04, 0.08))
		draw_rect(kb, ring, false, 1.0)
		var ks = f.get_string_size(key_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		draw_string(f, Vector2(kb.position.x + (14.0 - ks.x) * 0.5, size.y - 3), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 0.9, 0.7))



## Horizontal channel bar with centred text.
class RecallBar extends Control:
	var frac = 0.0
	var text = ""

	func _process(_d):
		queue_redraw()

	func _draw():
		var r = Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.05, 0.035, 0.08, 0.92))
		draw_rect(Rect2(Vector2(2, 2), Vector2((size.x - 4.0) * frac, size.y - 4.0)), Color(0.45, 0.7, 1.0, 0.9))
		draw_rect(Rect2(Vector2(2, 2), Vector2((size.x - 4.0) * frac, (size.y - 4.0) * 0.4)), Color(1, 1, 1, 0.18))
		draw_rect(r, Color(0.8, 0.62, 0.3), false, 2.0)
		var f = get_theme_default_font()
		var ts = f.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 16)
		var p = Vector2((size.x - ts.x) * 0.5, size.y * 0.5 + ts.y * 0.3)
		draw_string_outline(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.95))
		draw_string(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 0.95, 0.85))
