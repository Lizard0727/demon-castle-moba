class_name Hud
extends CanvasLayer
## In-match HUD: vitals, skill cooldowns, shop, sanity vignette and result screen.
## Reads state from the arena; never drives gameplay except through unit.buy_item.

var arena = null
var player = null
var _theme = null
var _hp_bar = null
var _san_bar = null
var _info_label = null
var _timer_label = null
var _notice_label = null
var _notice_left = 0.0
var _skill_labels = []
var _vignette = null
var _shop_panel = null
var _end_panel = null
var _end_label = null
var _post = null
var _time = 0.0
var _skill_cd = []


func setup(p_arena):
	arena = p_arena
	player = arena.player
	_theme = Theme.new()
	_theme.default_font = load(GameData.FONT_PATH)
	_theme.default_font_size = 18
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
	arena.match_ended.connect(_on_match_ended)
	arena.notice.connect(_show_notice)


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
	root.add_child(mm)
	mm.setup(arena)
	mm.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mm.position = Vector2(1280 - 240, 720 - 130 - 140)
	mm.anchor_left = 1.0
	mm.anchor_right = 1.0
	mm.anchor_top = 1.0
	mm.anchor_bottom = 1.0
	mm.offset_left = -240
	mm.offset_right = -10
	mm.offset_top = -270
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
	_timer_label = Label.new()
	_timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer_label.position = Vector2(-120, 8)
	_timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_timer_label)
	_notice_label = Label.new()
	_notice_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice_label.position = Vector2(-160, 48)
	_notice_label.modulate = Color(1, 0.9, 0.6)
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notice_label)


func _build_bottom(root):
	var panel = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_top = -128
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.08, 0.92)
	sb.border_color = Color(0.45, 0.35, 0.55)
	sb.border_width_top = 2
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var frame = PanelContainer.new()
	var fsb = StyleBoxFlat.new()
	fsb.bg_color = Color(0, 0, 0)
	fsb.border_color = Color(0.8, 0.65, 0.35)
	fsb.set_border_width_all(3)
	frame.add_theme_stylebox_override("panel", fsb)
	var pic = TextureRect.new()
	pic.texture = load("res://assets/art/portrait_%s.png" % player.hero_data["id"])
	pic.custom_minimum_size = Vector2(108, 108)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(pic)
	row.add_child(frame)
	var left = VBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	_info_label = Label.new()
	left.add_child(_info_label)
	_hp_bar = _bar(Color(0.75, 0.15, 0.2))
	left.add_child(_hp_bar)
	_san_bar = _bar(Color(0.65, 0.35, 0.9))
	left.add_child(_san_bar)
	for i in range(player.skills.size()):
		var slot = PanelContainer.new()
		var ssb = StyleBoxFlat.new()
		ssb.bg_color = Color(0.1, 0.08, 0.14)
		ssb.border_color = Color(0.55, 0.45, 0.65)
		ssb.set_border_width_all(2)
		ssb.set_corner_radius_all(4)
		slot.add_theme_stylebox_override("panel", ssb)
		slot.custom_minimum_size = Vector2(130, 100)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l = Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(l)
		row.add_child(slot)
		_skill_labels.append(l)
		_skill_cd.append(ssb)


func _item_summary(item):
	var parts = []
	var names = {"hp": "生命", "atk": "攻击", "speed": "移速", "sanity_regen": "理智回复", "skill_dmg": "技能伤害", "lifesteal": "吸血"}
	for k in names.keys():
		if item.has(k):
			parts.append(names[k] + " +" + str(item[k]))
	return " ".join(parts)


func _build_shop(root):
	_shop_panel = PanelContainer.new()
	_shop_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_shop_panel.position = Vector2(-460, -240)
	_shop_panel.visible = false
	root.add_child(_shop_panel)
	var box = VBoxContainer.new()
	_shop_panel.add_child(box)
	var title = Label.new()
	title.text = "商店（在基地内购买，B 键关闭）"
	box.add_child(title)
	for item in arena.items_data:
		var b = Button.new()
		b.text = item["name"] + "  " + str(item["cost"]) + "金  " + _item_summary(item)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_buy.bind(item))
		box.add_child(b)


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


func _on_match_ended(winner):
	_end_label.text = "胜利！" if winner == arena.player_team else "失败……"
	_end_panel.visible = true


func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		_shop_panel.visible = not _shop_panel.visible


func _process(delta):
	if player == null:
		return
	var t = int(arena.elapsed)
	_timer_label.text = "时间 %02d:%02d   击杀 %d" % [t / 60, t % 60, player.kills]
	_info_label.text = "%s·%s  Lv%d  金币 %d  装备 %d/6" % [player.hero_data["name"], player.unit_name, player.level, int(player.gold), player.items.size()]
	if player.dead:
		_info_label.text += "  （复活 %d 秒）" % int(ceil(player.respawn_left))
	_hp_bar.max_value = player.max_hp
	_hp_bar.value = player.hp
	_san_bar.max_value = arena.balance["sanity"]["max"]
	_san_bar.value = player.sanity
	for i in range(_skill_labels.size()):
		var s = player.skills[i]
		var cd = s["cd_left"]
		_skill_labels[i].text = "%s %s\n%s" % [s["data"]["key"], s["data"]["name"], "冷却 %.1f" % cd if cd > 0.0 else "就绪"]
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
