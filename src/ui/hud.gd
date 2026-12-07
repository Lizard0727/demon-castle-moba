class_name Hud
extends CanvasLayer
## In-match HUD: vitals, skill cooldowns, shop, sanity vignette and result screen.
## Reads state from the arena; never drives gameplay except through unit.buy_item.

var arena = null
var player = null
var _theme = null
var _info_label = null
var _timer_label = null
var _notice_label = null
var _notice_left = 0.0
var _vignette = null
var _shop_panel = null
var _end_panel = null
var _end_label = null
var _post = null
var _time = 0.0
var _skill_cd = []
var _shop_gold = null
var _shop_buttons = []
var _item_bar = null
var _hp_orb = null
var _san_orb = null
var _slots = []
signal quit_requested   ## emitted when the player chooses 回到大厅 / after the match; MetaFlow listens

var _events = null
var _pause = null
var _tip = null
var _tip_label = null
var _minimap = null
var _level_text = null


func setup(p_arena):
	arena = p_arena
	player = arena.player
	_theme = Theme.new()
	_theme.default_font = load(GameData.FONT_PATH)
	_theme.default_font_size = 18
	_style_theme()
	var root = Control.new()
	root.theme = _theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_post(root)
	_build_vignette(root)
	_build_minimap(root)
	_build_top(root)
	_build_bottom(root)
	_build_shop(root)
	_build_end(root)
	_build_tip(root)
	_pause = MetaPauseMenu.new()
	_pause.handle_escape = false
	add_child(_pause)
	_pause.surrender_requested.connect(func(): arena.surrender(arena.player_team))
	_pause.quit_requested.connect(func(): quit_requested.emit())
	_events = HudEvents.new()
	root.add_child(_events)
	_events.setup(arena, _theme)
	_minimap.clicked.connect(_on_minimap_click)
	arena.match_ended.connect(_on_match_ended)
	arena.notice.connect(_show_notice)


func _style_theme():
	var panel = StyleBoxFlat.new()
	panel.bg_color = Color(0.06, 0.045, 0.09, 0.95)
	panel.border_color = Color(0.78, 0.6, 0.3)
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(5)
	panel.set_content_margin_all(8)
	_theme.set_stylebox("panel", "PanelContainer", panel)
	for st in ["normal", "hover", "pressed"]:
		var b = StyleBoxFlat.new()
		b.bg_color = Color(0.12, 0.09, 0.17) if st == "normal" else Color(0.22, 0.16, 0.3)
		b.border_color = Color(0.6, 0.48, 0.28) if st != "hover" else Color(0.95, 0.78, 0.4)
		b.set_border_width_all(2)
		b.set_corner_radius_all(4)
		b.set_content_margin_all(6)
		_theme.set_stylebox(st, "Button", b)


func _build_post(root):
	_post = ColorRect.new()
	_post.set_anchors_preset(Control.PRESET_FULL_RECT)
	_post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m = ShaderMaterial.new()
	m.shader = load("res://assets/shaders/fx_sanity_post.gdshader")
	_post.material = m
	root.add_child(_post)


func _build_minimap(root):
	var mm = Minimap.new()
	_minimap = mm
	root.add_child(mm)
	mm.setup(arena)
	mm.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mm.position = Vector2(1280 - 240, 720 - 130 - 140)
	mm.anchor_left = 1.0
	mm.anchor_right = 1.0
	mm.anchor_top = 1.0
	mm.anchor_bottom = 1.0
	mm.offset_left = -262
	mm.offset_right = -10
	mm.offset_top = -284
	mm.offset_bottom = -130


func _bar(color):
	var b = ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(320, 16)
	var fill = StyleBoxFlat.new()
	fill.bg_color = color
	b.add_theme_stylebox_override("fill", fill)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _build_vignette(root):
	var g = Gradient.new()
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0.35, 0.0, 0.25, 0.95)])
	g.offsets = PackedFloat32Array([0.35, 1.0])
	var tex = GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 256
	_vignette = TextureRect.new()
	_vignette.texture = tex
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	root.add_child(_vignette)


func _build_top(root):
	var pill = PanelContainer.new()
	pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pill.position = Vector2(-110, 8)
	pill.size = Vector2(220, 36)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pill)
	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(_timer_label)
	_notice_label = Label.new()
	_notice_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice_label.position = Vector2(-200, 56)
	_notice_label.size = Vector2(400, 28)
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.modulate = Color(1, 0.9, 0.6)
	_notice_label.add_theme_constant_override("outline_size", 6)
	_notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notice_label)


func _build_bottom(root):
	var deco = HudDeco.new()
	deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(deco)
	var hero_id = player.hero_data["id"]
	# portrait
	var pic = TextureRect.new()
	pic.texture = load("res://assets/art/portrait_%s.png" % hero_id)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.position = Vector2(22, 720 - 138)
	pic.size = Vector2(112, 112)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pic)
	_level_text = Label.new()
	_level_text.position = Vector2(112, 720 - 52)
	_level_text.size = Vector2(36, 28)
	_level_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_text.add_theme_font_size_override("font_size", 20)
	_level_text.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	_level_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_level_text)
	# orbs
	_hp_orb = Orb.new()
	root.add_child(_hp_orb)
	_hp_orb.setup(Color(0.85, 0.1, 0.15))
	_hp_orb.position = Vector2(282, 720 - 128)
	_san_orb = Orb.new()
	root.add_child(_san_orb)
	_san_orb.setup(Color(0.6, 0.3, 0.95))
	_san_orb.position = Vector2(878, 720 - 128)
	# info line
	_info_label = Label.new()
	_info_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_info_label.position = Vector2(-300, -150)
	_info_label.size = Vector2(600, 24)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.add_theme_color_override("font_color", Color(1, 0.9, 0.7))
	_info_label.add_theme_constant_override("outline_size", 6)
	_info_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_info_label)
	_item_bar = ItemBar.new()
	_item_bar.position = Vector2(1040, 720 - 56)
	_item_bar.size = Vector2(230, 40)
	_item_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_item_bar)
	# skill slots
	var n = player.skills.size()
	var slot_w = 74.0
	var gap = 12.0
	var x0 = 640.0 - (n * slot_w + (n - 1) * gap) * 0.5
	for i in range(n):
		var slot = SkillSlot.new()
		slot.size = Vector2(slot_w, slot_w + 6)
		slot.position = Vector2(x0 + i * (slot_w + gap), 720 - slot_w - 22)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sk = player.skills[i]["data"]
		slot.key_text = sk["key"]
		slot.cd_total = sk["cd"]
		slot.icon = load("res://assets/art/skill_%s_%s.png" % [hero_id, sk["key"]])
		root.add_child(slot)
		_slots.append(slot)


func _item_summary(item):
	var parts = []
	var names = {"hp": "生命", "atk": "攻击", "armor": "护甲", "speed": "移速", "atk_speed": "攻速", "cdr": "冷却缩减", "sanity_regen": "理智回复",
		"hp_regen": "生命回复", "skill_dmg": "技能伤害", "lifesteal": "吸血", "mr": "法抗", "spell_vamp": "法术吸血", "sanity_max": "理智上限",
		"armor_pen": "物穿", "magic_pen": "法穿", "heal_power": "治疗强度", "tenacity": "韧性", "thorns": "反伤", "jungle_dmg": "打野伤害", "camp_gold": "野怪金币"}
	var pct = ["atk_speed", "cdr", "skill_dmg", "lifesteal", "spell_vamp", "armor_pen", "magic_pen", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
	for k in names.keys():
		if item.has(k):
			var v = float(item[k])
			if k in pct:
				parts.append("%s +%d%%" % [names[k], int(round(v * 100.0))])
			elif v == floor(v):
				parts.append("%s +%d" % [names[k], int(v)])
			else:
				parts.append("%s +%s" % [names[k], String.num(v, 1)])
	return " ".join(parts)


func _build_shop(root):
	_shop_panel = PanelContainer.new()
	_shop_panel.anchor_left = 0.5
	_shop_panel.anchor_right = 0.5
	_shop_panel.anchor_top = 0.5
	_shop_panel.anchor_bottom = 0.5
	_shop_panel.offset_left = 0
	_shop_panel.offset_right = 0
	_shop_panel.offset_top = 0
	_shop_panel.offset_bottom = 0
	_shop_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_shop_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_shop_panel.visible = false
	root.add_child(_shop_panel)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_shop_panel.add_child(box)
	var title = Label.new()
	title.text = "黑市商人  ·  在基地内购买（%s 键关闭）" % Settings.key_name("shop")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
	box.add_child(title)
	_shop_gold = Label.new()
	_shop_gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_shop_gold)
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(860, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var grid = GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var cat_order = ["attack", "spell", "armor", "resist", "lamp", "scavenger", "move", "consumable"]
	var sorted_items = arena.items_data.duplicate()
	sorted_items.sort_custom(func(a, b):
		var ca = cat_order.find(a.get("cat", ""))
		var cb = cat_order.find(b.get("cat", ""))
		if ca != cb:
			return ca < cb
		return a["cost"] < b["cost"])
	var cat_names = {"attack": "锋刃", "spell": "秘术", "armor": "铁甲", "resist": "咒护", "lamp": "守灯", "scavenger": "拾荒", "move": "行装", "consumable": "消耗品"}
	for item in sorted_items:
		var b = Button.new()
		b.custom_minimum_size = Vector2(130, 150)
		b.icon = load("res://assets/art/item_%s.png" % item["id"])
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 72)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.text = "[%s] %s\n%d 金\n%s" % [cat_names.get(item.get("cat", ""), ""), item["name"], int(item["cost"]), _item_summary(item)]
		b.add_theme_font_size_override("font_size", 12)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(134, 150)
		b.size_flags_horizontal = Control.SIZE_FILL
		b.tooltip_text = "%s\n%s%s" % [_item_summary(item), item.get("desc", ""), ("\n合成：" + " + ".join(PackedStringArray(item["build_from"]))) if item.has("build_from") else ""]
		b.pressed.connect(_buy.bind(item))
		grid.add_child(b)
		_shop_buttons.append({"button": b, "item": item})


func _build_end(root):
	_end_panel = PanelContainer.new()
	_end_panel.set_anchors_preset(Control.PRESET_CENTER)
	_end_panel.position = Vector2(-150, -80)
	_end_panel.visible = false
	root.add_child(_end_panel)
	var box = VBoxContainer.new()
	_end_panel.add_child(box)
	_end_label = Label.new()
	_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_label)
	var again = Button.new()
	again.text = "再来一局"
	again.pressed.connect(func(): get_tree().reload_current_scene())
	box.add_child(again)


func _buy(item):
	var result = arena.request_buy(player, item)
	if result == "far":
		_show_notice("需要回到基地才能购买")
	elif result == "poor":
		_show_notice("金币不足或装备栏已满")


func _show_notice(text):
	_notice_label.text = text
	_notice_left = 3.0


func _build_tip(root):
	_tip = PanelContainer.new()
	_tip.visible = false
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.z_index = 20
	root.add_child(_tip)
	_tip_label = RichTextLabel.new()
	_tip_label.bbcode_enabled = true
	_tip_label.fit_content = true
	_tip_label.custom_minimum_size = Vector2(320, 0)
	_tip_label.scroll_active = false
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_label)


## Shows the hovered skill's description (and passive when hovering the portrait).
func _update_tip():
	var mp = get_viewport().get_mouse_position()
	var text = ""
	for i in range(_slots.size()):
		if _slots[i].get_global_rect().has_point(mp):
			var sk = player.skills[i]["data"]
			text = "[b][color=#f0cc70]%s  [%s][/color][/b]    冷却 %d 秒\n%s" % [sk["name"], Settings.key_name("skill_%d" % (i + 1)), int(sk["cd"]), sk.get("desc", "")]
	if text == "" and _portrait_rect().has_point(mp):
		var ps = player.hero_data.get("passive", null)
		if ps != null:
			text = "[b][color=#f0cc70]被动 · %s[/color][/b]\n%s" % [ps.get("name", ""), ps.get("desc", "")]
	_tip.visible = text != ""
	if text != "":
		_tip_label.text = text
		_tip.reset_size()
		_tip.position = Vector2(clampf(mp.x - 20, 8, 1280 - _tip.size.x - 8), mp.y - _tip.size.y - 14)


func _portrait_rect():
	return Rect2(16, 576, 124, 124)


func _on_minimap_click(pos, button):
	if button == MOUSE_BUTTON_RIGHT:
		if not arena.player.dead:
			arena.player.attack_target = null
			arena.player.move_target = arena.clamp_point(pos)
	elif button == MOUSE_BUTTON_LEFT:
		_events.send_command(pos, "danger")


func _on_match_ended(result):
	var winner = result["winner"] if result is Dictionary else result
	_end_label.text = "胜利！" if winner == arena.player_team else "失败……"
	# The meta flow shows its own result screen; the built-in panel is only a fallback without it.
	_end_panel.visible = not _has_meta_flow()


func _has_meta_flow() -> bool:
	return quit_requested.get_connections().size() > 0


func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _shop_panel.visible:
			_shop_panel.visible = false
		elif not _events.is_map_open() and not _events.is_chat_open() and not arena.finished:
			_pause.toggle()
		return
	if Settings.is_pressed(event, "shop"):
		_shop_panel.visible = not _shop_panel.visible
		arena.sfx("click")


func _process(delta):
	if player == null:
		return
	var t = int(arena.elapsed)
	_timer_label.text = "%02d:%02d  ·  击杀 %d" % [t / 60, t % 60, player.stats["kills"]]
	_info_label.text = "%s·%s    金币 %d    装备 %d/6" % [player.hero_data["name"], player.unit_name, int(player.gold), player.items.size()]
	if player.dead:
		_info_label.text += "    复活 %d 秒" % int(ceil(player.respawn_left))
	var sp_txt = ""
	for i in range(player.spells.size()):
		var sp = player.spells[i]
		var def = SummonerSpells.get_spell(sp["id"])
		sp_txt += "   [%s] %s%s" % [Settings.key_name("spell_%d" % (i + 1)), def.get("name", "?"), "" if sp["cd_left"] <= 0.0 else " %ds" % int(ceil(sp["cd_left"]))]
	_info_label.text += sp_txt
	if player.recall_left > 0.0:
		_info_label.text += "    回城中 %.1f" % player.recall_left
	if arena.tower_rings != null and arena.tower_rings.warn_you:
		_info_label.text += "    ⚠ 防御塔锁定你！"
		_info_label.add_theme_color_override("font_color", Color(1, 0.3, 0.25))
	else:
		_info_label.add_theme_color_override("font_color", Color(1, 0.9, 0.7))
	if player.skill_points() > 0:
		_info_label.text += "    技能点 %d (Ctrl+技能键)" % player.skill_points()
	_level_text.text = str(player.level)
	_item_bar.items = player.items
	if _shop_panel.visible:
		_shop_gold.text = "金币 %d    装备 %d/6" % [int(player.gold), player.items.size()]
		for e in _shop_buttons:
			e["button"].modulate = Color(1, 1, 1) if player.gold >= player.price_of(e["item"]) else Color(0.55, 0.5, 0.55)
	var san_max = arena.balance["sanity"]["max"]
	_hp_orb.set_value(player.hp, player.max_hp, 1.0 if player.hp / player.max_hp < 0.25 else 0.0)
	_san_orb.set_value(player.sanity, san_max, 1.0 if player.sanity < arena.balance["sanity"]["low_threshold"] else 0.0)
	for i in range(_slots.size()):
		_slots[i].cd_left = player.skills[i]["cd_left"]
	_update_tip()
	var low = arena.balance["sanity"]["low_threshold"]
	var a = clamp((low - player.sanity) / low, 0.0, 1.0) * 0.9
	if player.madness_left > 0.0:
		a = 1.0
	_vignette.modulate.a = a
	_time += delta
	_post.material.set_shader_parameter("strength", a)
	_post.material.set_shader_parameter("time_s", _time)
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0:
			_notice_label.text = ""


## Decorative bottom plate and portrait frame (pure drawing).
class HudDeco extends Control:
	func _draw():
		var w = size.x
		var h = size.y
		var gold = Color(0.8, 0.62, 0.3)
		# soft darkening strip along the bottom edge
		draw_rect(Rect2(0, h - 90, w, 90), Color(0, 0, 0, 0.35))
		# central plate with chamfered top corners
		var x0 = 262.0
		var x1 = 1018.0
		var top = h - 104.0
		var c = 34.0
		var plate = PackedVector2Array([Vector2(x0, h), Vector2(x0, top + c), Vector2(x0 + c, top), Vector2(x1 - c, top), Vector2(x1, top + c), Vector2(x1, h)])
		draw_colored_polygon(plate, Color(0.06, 0.045, 0.09, 0.96))
		draw_polyline(plate, gold, 2.5, true)
		draw_line(Vector2(x0 + c + 6, top + 8), Vector2(x1 - c - 6, top + 8), Color(0.8, 0.62, 0.3, 0.35), 1.5)
		# centre emblem: diamond with eye
		var cx = w * 0.5
		var cy = top - 2.0
		draw_colored_polygon(PackedVector2Array([Vector2(cx, cy - 9), Vector2(cx + 14, cy), Vector2(cx, cy + 9), Vector2(cx - 14, cy)]), Color(0.08, 0.05, 0.12))
		draw_polyline(PackedVector2Array([Vector2(cx, cy - 9), Vector2(cx + 14, cy), Vector2(cx, cy + 9), Vector2(cx - 14, cy), Vector2(cx, cy - 9)]), gold, 2.0)
		draw_circle(Vector2(cx, cy), 3.0, Color(0.7, 0.3, 0.95))
		# portrait frame (chamfered gold border)
		var pr = Rect2(18, h - 142, 120, 120)
		var cc = 14.0
		var frame = PackedVector2Array([pr.position + Vector2(cc, 0), pr.position + Vector2(pr.size.x, 0), pr.position + Vector2(pr.size.x, pr.size.y - cc), pr.position + Vector2(pr.size.x - cc, pr.size.y), pr.position + Vector2(0, pr.size.y), pr.position + Vector2(0, cc)])
		draw_polyline(frame + PackedVector2Array([frame[0]]), gold, 3.5, true)
		# level badge
		var bc = Vector2(130, h - 38)
		draw_circle(bc, 19, Color(0.06, 0.04, 0.09))
		draw_arc(bc, 19, 0, TAU, 32, gold, 2.5, true)


## Row of six owned-item slots.
class ItemBar extends Control:
	var items = []
	var _cache = {}

	func _process(_d):
		queue_redraw()

	func _draw():
		for i in range(6):
			var r = Rect2(i * 38, 0, 34, 34)
			draw_rect(r, Color(0.05, 0.04, 0.08, 0.95))
			if i < items.size():
				var id = items[i]["id"]
				if not _cache.has(id):
					_cache[id] = load("res://assets/art/item_%s.png" % id)
				draw_texture_rect(_cache[id], r.grow(-2), false)
			draw_rect(r, Color(0.65, 0.5, 0.28), false, 2.0)
