class_name HudInspect
extends PanelContainer
## Floating hero inspect panel: name, level, K/D/A, six equipment cells with tooltips, main stats, summoner spells and
## skill levels. Shown while the "inspect" key (C) is held over a hero in the world, or pinned by clicking a hero row of
## the Tab scoreboard (`show_hero(h, true)`; closed with the X button or Esc).

var arena = null
var tip = null
var blocked_fn = null      ## optional Callable returning true while typing in chat
var target = null
var pinned = false
var _built_for = null
var _built_pinned = false
var _r = {}
var _t = 0.0


func setup(p_arena, p_tip):
	arena = p_arena
	tip = p_tip
	visible = false
	z_index = 45
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.035, 0.08, 0.96)
	sb.border_color = Color(0.78, 0.6, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", sb)


## Nearest living hero under the mouse that the player may see (allies always, enemies when seen).
func pick_hero(screen_pos = null):
	if arena.camera == null:
		return null
	var p = arena.ground_point(screen_pos)
	if p == null:
		return null
	var best = null
	var best_d = 1.6
	for h in arena.heroes:
		if h.dead or not is_instance_valid(h):
			continue
		if h.team != arena.player_team and not (h.seen and h.visible_to(arena.player)):
			continue
		var d = Vector2(h.global_position.x - p.x, h.global_position.z - p.z).length() - h.radius
		if d < best_d:
			best_d = d
			best = h
	return best


func show_hero(h, pin = false):
	if h == null or not is_instance_valid(h):
		return
	var look = SkillExt.look_hero(h)   # an enemy in disguise inspects as the hero it impersonates (no identity leak)
	if look != null:
		h = look
	target = h
	pinned = pin
	mouse_filter = Control.MOUSE_FILTER_STOP if pin else Control.MOUSE_FILTER_IGNORE
	if _built_for != h or _built_pinned != pin:
		_build(h)
	visible = true
	_update()
	_place()


func hide_hero():
	visible = false
	pinned = false
	target = null


func _unhandled_input(event):
	if visible and pinned and TouchMode.is_cancel_key(event):
		hide_hero()
		get_viewport().set_input_as_handled()


func _process(delta):
	if arena == null or arena.player == null:
		return
	if pinned:
		if target == null or not is_instance_valid(target):
			hide_hero()
			return
	else:
		var hold = Input.is_key_pressed(Settings.key_for("inspect")) and not (blocked_fn != null and blocked_fn.call())
		var h = pick_hero() if hold else null
		if h != null:
			if h != target or not visible:
				show_hero(h, false)
		elif visible:
			hide_hero()
	if visible:
		_t -= delta
		if _t <= 0.0:
			_t = 0.2
			_update()
		_place()


func _place():
	var vs = get_viewport().get_visible_rect().size
	if pinned:
		position = Vector2(16, 92)
	else:
		var mp = get_viewport().get_mouse_position()
		var off = get_parent_control().global_position if get_parent_control() != null else Vector2.ZERO
		position = Vector2(clampf(mp.x + 30, 6, vs.x - size.x - 6), clampf(mp.y - 40, 6, vs.y - size.y - 6)) - off


func _label(text, fs = 14, col = Color(0.92, 0.88, 0.8)):
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build(h):
	_built_for = h
	_built_pinned = pinned
	if tip != null:
		tip.remove_regions_in(self)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_r.clear()
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var head = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var pic = TextureRect.new()
	pic.texture = load("res://assets/art/portrait_%s.png" % h.hero_data["id"])
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.custom_minimum_size = Vector2(64, 64)
	head.add_child(pic)
	var vb = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(vb)
	_r["name"] = _label("", 19, Color(1, 0.85, 0.5))
	vb.add_child(_r["name"])
	_r["sub"] = _label("", 13, Color(0.7, 0.66, 0.74))
	vb.add_child(_r["sub"])
	_r["kda"] = _label("", 15)
	vb.add_child(_r["kda"])
	if pinned:
		var close = Button.new()
		close.text = "✕"
		close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		close.pressed.connect(hide_hero)
		head.add_child(close)
	box.add_child(_label("装备（鼠标悬停看属性）" if pinned else "装备", 13, Color(0.95, 0.8, 0.45)))
	var grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	_r["cells"] = []
	_r["names"] = []
	for i in range(6):
		var cv = VBoxContainer.new()
		cv.add_theme_constant_override("separation", 1)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cell = HudItems.ItemCell.new()
		cell.custom_minimum_size = Vector2(50, 50)
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cv.add_child(cell)
		var nl = _label("", 11, Color(0.8, 0.76, 0.7))
		nl.custom_minimum_size = Vector2(92, 0)
		nl.clip_text = true
		cv.add_child(nl)
		grid.add_child(cv)
		_r["cells"].append(cell)
		_r["names"].append(nl)
		if tip != null:
			tip.add_region(cell, func(): return HudItems.tip_bb(cell.item, arena.items_data))
	box.add_child(_label("属性", 13, Color(0.95, 0.8, 0.45)))
	var sg = GridContainer.new()
	sg.columns = 3
	sg.add_theme_constant_override("h_separation", 16)
	sg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sg)
	_r["stats"] = {}
	for k in ["hp", "atk", "armor", "mr", "speed", "cdr"]:
		var l = _label("", 14)
		l.custom_minimum_size = Vector2(96, 0)
		sg.add_child(l)
		_r["stats"][k] = l
	box.add_child(_label("召唤师技能", 13, Color(0.95, 0.8, 0.45)))
	_r["spells"] = []
	for i in range(h.spells.size()):
		var rt = RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.custom_minimum_size = Vector2(300, 0)
		rt.add_theme_font_size_override("normal_font_size", 14)
		rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(rt)
		_r["spells"].append(rt)
	box.add_child(_label("技能等级", 13, Color(0.95, 0.8, 0.45)))
	var sk = HBoxContainer.new()
	sk.add_theme_constant_override("separation", 10)
	sk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sk)
	_r["skills"] = []
	for i in range(h.skills.size()):
		var l = _label("", 14)
		sk.add_child(l)
		_r["skills"].append(l)
	reset_size()


func _update():
	var h = target
	if h == null or not is_instance_valid(h) or _built_for != h:
		return
	var ally = h.team == arena.player_team
	var col = Color(0.55, 0.85, 1.0) if ally else Color(1.0, 0.55, 0.5)
	_r["name"].text = "%s·%s" % [h.hero_data["name"], h.hero_data["cls"]]
	_r["name"].add_theme_color_override("font_color", col)
	var nm = h.display_name if h.display_name != "" and h.display_name != h.hero_data["name"] else ""
	_r["sub"].text = "%s%s%s" % ["我方" if ally else "敌方", ("  ·  " + nm) if nm != "" else "", "  ·  已阵亡" if h.dead else ""]
	_r["kda"].text = "Lv %d    击杀/死亡/助攻  %d / %d / %d" % [h.level, h.stats["kills"], h.stats["deaths"], h.stats["assists"]]
	for i in range(6):
		var it = h.items[i] if i < h.items.size() else null
		_r["cells"][i].item = it
		_r["cells"][i].queue_redraw()
		_r["names"][i].text = it["name"] if it != null else "—"
	var cdr = minf(float(h.item_bonus.get("cdr", 0.0)), float(arena.balance["hero"].get("cdr_cap", 0.4)))
	var st = _r["stats"]
	st["hp"].text = "生命 %d/%d" % [int(h.hp), int(h.max_hp)]
	st["atk"].text = "攻击 %d" % int(h.atk)
	st["armor"].text = "护甲 %d" % int(h.armor)
	st["mr"].text = "法抗 %d" % int(h.mr)
	st["speed"].text = "移速 %s" % String.num(h.speed, 2)
	st["cdr"].text = "冷却缩减 %d%%" % int(round(cdr * 100.0))
	for i in range(_r["spells"].size()):
		var sp = h.spells[i]
		var def = SummonerSpells.get_spell(sp["id"])
		var c = str(def.get("color", "#cccccc"))
		var cd = "[color=#8fe08a]就绪[/color]" if sp["cd_left"] <= 0.0 else "[color=#e08a7a]冷却 %d 秒[/color]" % int(ceil(sp["cd_left"]))
		_r["spells"][i].text = "[color=%s][b]%s[/b][/color]  %s    %s" % [c, def.get("icon", "?"), def.get("name", "?"), cd]
	for i in range(_r["skills"].size()):
		var lvl = h.skill_level(i)
		var mx = HudSkillPanel.max_level(h, i)
		_r["skills"][i].text = "%s %s" % [h.skills[i]["data"]["key"], "●".repeat(lvl) + "○".repeat(maxi(mx - lvl, 0))]
		_r["skills"][i].add_theme_color_override("font_color", Color(1, 0.85, 0.4) if lvl > 0 else Color(0.5, 0.48, 0.52))
