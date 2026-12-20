class_name Hud
extends CanvasLayer
## In-match HUD: vitals, skill cooldowns, shop, sanity vignette and result screen.
## Reads state from the arena; never drives gameplay except through unit.buy_item.

const HudTopStrip = preload("res://src/ui/hud_top_strip.gd")

var arena = null
var player = null
var _theme = null
var _info_label = null
var _notice_label = null
var _notice_left = 0.0
var _toast_left = -1.0
var _vignette = null
var _shop_panel = null   # ShopPanel
var _end_panel = null
var _end_label = null
var _post = null
var _time = 0.0
var _skill_cd = []
var _item_bar = null
var _hp_orb = null
var _san_orb = null
var _slots = []
signal quit_requested   ## emitted when the player chooses 回到大厅 / after the match; MetaFlow listens

var _events = null
var _pause = null
var _tip = null          # HudTip (shared tooltip)
var _extras = null       # HudExtras (spell buttons, learn buttons, recall bar, tower warning)
var _buffs = null        # HudBuffs (neutral buff strip + codex)
var _skill_panel = null  # HudSkillPanel (K)
var _inspect = null      # HudInspect (hold C / click scoreboard row)
var _minimap = null
var _recommend = null    # HudRecommend (build order, no visible strip; keys 1/2/3 buy the next items)
var _quick = null        # HudQuickBuy (pops up above the item area only while the next item is affordable)
var _level_text = null
var _xp_bar = null
var _xp_label = null
var _portrait = null
var _form_n := 0   ## SkillForm swap counter last shown
var _screen = null       # full-viewport root (post effect, vignette, touch controls)
var _frame = null        # 1280x720 design-size frame centred in the viewport (all desktop HUD widgets live here)
var _touch = null        # TouchControls (phones / tablets, src/ui/touch_controls.gd) or null
var _passive = null       # HudPassive (passive icon / meter next to the skill bar)
var _touch_mode := false
var _deco = null         # HudDeco (touch layout only: bottom plate, portrait frame)
var _bottom = null          # desktop bottom bar (HudBar, docs/hud-layout.md); null in touch mode
var _plate = null
var _stats = null        # HudBar.StatPanel
var _item_cells = []     # HudBar.ItemCell x6
var _score = null        # HudBar.ScoreStrip (top right)
var _obj_label = null    # HudTopStrip: team kills, towers destroyed and objective timers, top centre (desktop and touch)
var _btn_recall = null
var _btn_shop = null
var _obj_acc := 0.0
var _hud_scale_applied := -1.0


func setup(p_arena):
	arena = p_arena
	player = arena.player
	_theme = Theme.new()
	_theme.default_font = load(GameData.FONT_PATH)
	_theme.default_font_size = 18
	_style_theme()
	_touch_mode = TouchMode.enabled()
	var root = Control.new()
	root.theme = _theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_screen = root
	_build_post(root)
	_build_vignette(root)
	# The desktop HUD is laid out for 1280x720. On wider / taller screens (phones in touch mode use an expanding
	# viewport instead of black bars) it stays in a centred frame of exactly that size; the touch cluster hugs the
	# real screen edges instead.
	_frame = Control.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.size = TouchMode.BASE_SIZE
	root.add_child(_frame)
	_fit_frame()
	root = _frame
	_build_minimap(root)
	_tip = HudTip.new()
	_build_top(root)
	_build_bottom(root)
	_build_end(root)
	_build_widgets(root)
	_build_shop_panel(root)
	_recommend = HudRecommend.new()
	root.add_child(_recommend)
	_recommend.setup(arena, _shop_panel, _tip)
	_recommend.buy_pressed.connect(_on_recommend_buy)
	_build_quick_buy(root)
	_screen.add_child(_tip)
	_pause = MetaPauseMenu.new()
	_pause.handle_escape = false
	add_child(_pause)
	_pause.surrender_requested.connect(func(): arena.surrender(arena.player_team))
	_pause.quit_requested.connect(func(): quit_requested.emit())
	_events = HudEvents.new()
	root.add_child(_events)
	_events.setup(arena, _theme)
	_events.tip = _tip
	_events.notice_label = _notice_label
	_events.inspect_requested.connect(func(h): _inspect.show_hero(h, true))
	_inspect.blocked_fn = _events.is_chat_open
	_minimap.clicked.connect(_on_minimap_click)
	arena.match_ended.connect(_on_match_ended)
	arena.notice.connect(_show_notice)
	var overhead = OverheadLayout.new()   # staggers piled-up hero bars, hides their name tags
	add_child(overhead)
	overhead.setup(arena)
	if _touch_mode:
		_enter_touch_mode()


## Keeps the 1280x720 frame centred in the (possibly larger) viewport.
func _fit_frame() -> void:
	if _frame == null:
		return
	var vs = get_viewport().get_visible_rect().size
	var want = ((vs - TouchMode.BASE_SIZE) * 0.5).floor()
	if _frame.position != want:
		_frame.position = want


## Touch layout: the on-screen controls replace the skill bar, spell buttons and "+" buttons.
func _enter_touch_mode() -> void:
	for sl in _slots:
		sl.visible = false
	_extras.touch = true
	# Compact status strip: the skill bar, big plate and spell buttons are replaced by the touch controls, so the
	# bottom keeps only HP / sanity orbs (small), the item row, a small portrait and a thin XP bar.
	_item_bar.position = Vector2(640.0 - 114.0, 720.0 - 44.0)
	for o in [_hp_orb, _san_orb]:
		o.custom_minimum_size = Vector2(64, 64)
		o.size = Vector2(64, 64)
		o._label.add_theme_font_size_override("font_size", 13)
	_hp_orb.position = Vector2(640.0 - 114.0 - 8.0 - 64.0, 720.0 - 72.0)
	_san_orb.position = Vector2(640.0 + 114.0 + 8.0, 720.0 - 72.0)
	_portrait.position = Vector2(640.0 - 26.0, 720.0 - 100.0)
	_portrait.size = Vector2(52, 52)
	_level_text.position = Vector2(640.0 + 14.0, 720.0 - 56.0)
	_level_text.size = Vector2(26, 20)
	_level_text.add_theme_font_size_override("font_size", 15)
	_xp_bar.position = Vector2(640.0 - 114.0, 720.0 - 8.0)
	_xp_bar.size = Vector2(228, 6)
	_xp_label.visible = false
	_info_label.position = Vector2(640.0 - 190.0, 720.0 - 128.0)   # frame coordinates (the label is already laid out)
	_deco.touch = true
	_deco.portrait_rect = Rect2(640.0 - 28.0, 720.0 - 102.0, 56, 56)
	_deco.badge_pos = Vector2(640.0 + 27.0, 720.0 - 47.0)
	_tip.touch = true
	_buffs.position = Vector2(292, 720 - 190)   # clear of the joystick
	_passive.position = Vector2(292, 720 - 50)
	_passive.custom_minimum_size = Vector2(156, 46)   # minimum first: the 190 px one would keep it wide, under the hp orb
	_passive.size = _passive.custom_minimum_size
	_touch = TouchControls.new()
	_screen.add_child(_touch)
	_touch.setup(self, arena)
	arena.attack_held_fn = _touch.attack_held
	_tip.block_fn = func(): return _touch.has_fingers()
	apply_minimap_corner()


## Shows a toast line (also used by the touch controls).
func notify(text, secs = 2.5) -> void:
	_show_notice(text, secs)


## Online matches: the pause menu must not pause the world, and a network status label is added (src/ui/net_status.gd).
func set_online(on: bool) -> void:
	if _pause != null:
		_pause.online = on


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
	apply_minimap_corner(true)
	if not _touch_mode:
		mm.desktop_peek = true
		mm.peek.connect(_on_minimap_peek)
		mm.peek_ended.connect(_on_minimap_peek_end)


## Puts the minimap in the corner chosen in Settings (0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right).
func apply_minimap_corner(quiet := false) -> void:
	var mm = _minimap
	var corner = clampi(int(Settings.get_value("minimap_corner")), 0, 3)
	if _touch_mode:
		corner = 0   # the right / bottom corners belong to the touch cluster
	var w = mm.size.x if mm.size.x > 50.0 else 252.0
	var h = mm.size.y if mm.size.y > 50.0 else 154.0
	var right = corner == 1 or corner == 3
	var bottom = corner >= 2
	mm.anchor_left = 1.0 if right else 0.0
	mm.anchor_right = mm.anchor_left
	mm.anchor_top = 1.0 if bottom else 0.0
	mm.anchor_bottom = mm.anchor_top
	mm.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	mm.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	var mx = 10.0
	# right column: below the kill feed at the top, above the bottom bar at the bottom
	var my_top = 8.0 if not right else 104.0
	var my_bottom = 138.0
	if not _touch_mode:
		# desktop: the bar is centred, the corner is free; below the score strip at the top right
		my_top = 8.0 if not right else 44.0
		my_bottom = 10.0
		mx = 10.0
	mm.offset_left = -(mx + w) if right else mx
	mm.offset_right = -mx if right else mx + w
	mm.offset_top = (-(my_bottom + h)) if bottom else my_top
	mm.offset_bottom = -my_bottom if bottom else my_top + h
	mm.pivot_offset = Vector2(w if right else 0.0, h if bottom else 0.0)
	var msc = _hud_scale() if not _touch_mode else 1.0
	if bottom and not _touch_mode:
		# bottom corners: never grow into the (scaled) bar
		msc = minf(msc, (640.0 - HudBar.W * 0.5 * _hud_scale() - 22.0) / w)
	mm.scale = Vector2.ONE * msc
	if _minimap_hint_ready and not quiet:
		_show_notice("小地图位置：%s" % ["左上", "右上", "左下", "右下"][corner], 1.5)


var _minimap_hint_ready := false


func cycle_minimap_corner() -> void:
	var order = [3, 2, 0, 1]
	var cur = clampi(int(Settings.get_value("minimap_corner")), 0, 3)
	Settings.set_value("minimap_corner", order[(order.find(cur) + 1) % 4])
	Settings.save()
	_minimap_hint_ready = true
	apply_minimap_corner()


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
	if not _touch_mode:
		_build_top_desktop(root)
	else:
		_build_top_touch(root)


## Desktop: score strip (K/D/A, CS, clock) top right, the match info strip top centre (HudTopStrip), notice line below.
func _build_top_desktop(root):
	_score = HudBar.ScoreStrip.new()
	_score.position = Vector2(1280.0 - 236.0 - 10.0, 8.0)
	_score.pivot_offset = Vector2(236.0, 0.0)
	root.add_child(_score)
	_tip.add_region(_score, func(): return "[b][color=#f0cc70]战绩[/color][/b]\n击杀 / 死亡 / 助攻，补刀数（小兵 + 野怪），比赛时间。按 %s 查看完整战绩面板。" % Settings.key_name("scoreboard"))
	_obj_label = _make_top_strip(root)
	_tip.add_region(_obj_label, func(): return "[b][color=#f0cc70]比分[/color][/b]\n大字：我方击杀 : 敌方击杀；两边小字：双方已摧毁的防御塔数。\n下面一行：深渊巨兽、魔王的刷新倒计时。")
	_notice_label = Label.new()
	_notice_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice_label.position = Vector2(-330, 52)   # wide enough that long tips take two lines, clear of the kill feed
	_notice_label.size = Vector2(660, 28)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.modulate = Color(1, 0.9, 0.6)
	_notice_label.add_theme_constant_override("outline_size", 6)
	_notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notice_label)


## Top-centre info strip (both layouts): x centre +-170, y 4-48, so the notice line (y 50/52) and the kill banners
## (y 96) stay below it, the desktop score strip / kill feed (x >= 976) to the right and the touch minimap / buttons
## in the corners.
func _make_top_strip(root) -> Control:
	var strip = HudTopStrip.new()
	strip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	strip.position = Vector2(-HudTopStrip.W * 0.5, 4)
	strip.size = Vector2(HudTopStrip.W, HudTopStrip.H)
	strip.name = "TopStrip"
	root.add_child(strip)
	return strip


func _sync_top_strip(clock: String) -> void:
	var me = arena.player_team
	_obj_label.set_values([arena.team_kills[me], arena.team_kills[1 - me]], [arena.team_towers[me], arena.team_towers[1 - me]],
		_objective_text(), clock)


func _build_top_touch(root):
	_obj_label = _make_top_strip(root)
	_notice_label = Label.new()
	_notice_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice_label.position = Vector2(-260, 50)   # right under the timer pill (8-44): the kill banners below need the room
	_notice_label.size = Vector2(520, 28)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.modulate = Color(1, 0.9, 0.6)
	_notice_label.add_theme_constant_override("outline_size", 6)
	_notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notice_label)


func _build_bottom(root):
	if _touch_mode:
		_build_bottom_touch(root)
	else:
		_build_bottom_desktop(root)


## Desktop bottom bar: stats | portrait + spells + skills + gauges | items + shop (see docs/hud-layout.md).
func _build_bottom_desktop(root):
	var hero_id = player.hero_data["id"]
	_bottom = Control.new()
	_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom.size = Vector2(HudBar.W, HudBar.H)
	_bottom.position = Vector2((1280.0 - HudBar.W) * 0.5, 720.0 - HudBar.H)
	_bottom.pivot_offset = Vector2(HudBar.W * 0.5, HudBar.H)
	root.add_child(_bottom)
	_plate = HudBar.Plate.new()
	_plate.size = _bottom.size
	_bottom.add_child(_plate)
	_stats = HudBar.StatPanel.new()
	_stats.player = player
	_stats.position = Vector2(HudBar.STAT_X, 0)
	_stats.size = Vector2(HudBar.STAT_W, HudBar.H)
	_bottom.add_child(_stats)
	_stats.refresh()
	_tip.add_region(_stats, _stats.tip_text)
	var pic = HudBar.Portrait.new()
	pic.tex = load("res://assets/art/portrait_%s.png" % hero_id)
	pic.position = HudBar.PORTRAIT.position
	pic.size = HudBar.PORTRAIT.size
	_bottom.add_child(pic)
	_portrait = pic
	var n = player.skills.size()
	for i in range(n):
		var slot = SkillSlot.new()
		slot.size = Vector2(HudBar.SKILL_W, HudBar.SKILL_H)
		slot.position = HudBar.skill_pos(i)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		var sk = player.skills[i]["data"]
		slot.key_text = sk["key"]
		slot.cd_total = sk["cd"]
		slot.icon = load(SkillForm.icon_path(hero_id, sk))   # dual-form heroes: per-form icon
		_bottom.add_child(slot)
		_slots.append(slot)
	var gw = n * HudBar.SKILL_W + (n - 1) * HudBar.SKILL_GAP
	_hp_orb = HudBar.Gauge.new()
	_hp_orb.setup(Color(0.78, 0.1, 0.14))
	_hp_orb.position = Vector2(HudBar.SKILL_X, HudBar.GAUGE_Y)
	_hp_orb.size = Vector2(gw, HudBar.GAUGE_H)
	_bottom.add_child(_hp_orb)
	_san_orb = HudBar.Gauge.new()
	_san_orb.setup(Color(0.5, 0.28, 0.85))
	_san_orb.position = Vector2(HudBar.SKILL_X, HudBar.GAUGE_Y + HudBar.GAUGE_H + 1.0)
	_san_orb.size = Vector2(gw, HudBar.GAUGE_H)
	_bottom.add_child(_san_orb)
	for i in 6:
		var c = HudBar.ItemCell.new()
		c.position = HudBar.item_pos(i)
		_bottom.add_child(c)
		_item_cells.append(c)
		_tip.add_region(c, func():
			return HudItems.tip_bb(player.items[i], arena.items_data) if i < player.items.size() else "")
	_info_label = Label.new()
	_info_label.position = Vector2(HudBar.ITEM_X, HudBar.H - 16.0)   # glyphs end ~2 px above the screen edge
	_info_label.size = Vector2(108, 14)
	_info_label.add_theme_font_size_override("font_size", 12)
	_info_label.add_theme_color_override("font_color", Color(1, 0.88, 0.45))
	_info_label.add_theme_constant_override("outline_size", 4)
	_info_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom.add_child(_info_label)
	_btn_recall = _bar_button("回城", Vector2(HudBar.BTN_X, 6), func():
		if not player.dead:
			player.start_recall())
	_btn_shop = _bar_button("商店", Vector2(HudBar.BTN_X, 6 + HudBar.BTN_H + 8), func():
		_shop_panel.toggle()
		arena.sfx("click"))
	_tip.add_region(_btn_recall, func(): return "[b][color=#f0cc70]回城[/color][/b]  [%s]\n引导 %d 秒后传送回泉水；受到伤害会被打断。" % [Settings.key_name("recall"), int(arena.balance["hero"]["recall_secs"])])
	_tip.add_region(_btn_shop, func(): return "[b][color=#f0cc70]商店[/color][/b]  [%s]\n打开装备商店（仅在泉水 / 基地可以购买）。" % Settings.key_name("shop"))
	_tip.add_region(_portrait, func():
		var cfg = arena.balance["hero"]
		var maxed = player.level >= int(cfg["level_cap"])
		var rate = float(cfg["xp_passive_per_sec"]) * (float(cfg["xp_support_passive_mult"]) if arena.is_support_hero(player) else 1.0)
		var st = "已满级" if maxed else "经验 %d / %d" % [int(player.xp), int(arena.xp_needed(player.level))]
		return "[b][color=#f0cc70]%s  等级 %d[/color][/b]\n%s\n经验来源：随时间自动获得（约 %.1f/秒）、附近小兵与野怪、击杀与助攻。双击头像：视角回到英雄。" % [player.hero_data["name"], player.level, st, rate])


func _bar_button(text: String, pos: Vector2, action: Callable) -> Button:
	var b = Button.new()
	b.text = text
	b.position = pos
	b.size = Vector2(HudBar.BTN_W, HudBar.BTN_H)
	b.focus_mode = Control.FOCUS_NONE
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE   # fires on release with the cursor still inside
	b.add_theme_font_size_override("font_size", 12)
	for st in ["normal", "hover", "pressed"]:
		var sb = _theme.get_stylebox(st, "Button").duplicate()
		sb.set_content_margin_all(1)
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(action)
	_bottom.add_child(b)
	return b


func _build_bottom_touch(root):
	var deco = HudDeco.new()
	_deco = deco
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
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.position = Vector2(18, 720 - 20)
	_xp_bar.size = Vector2(120, 14)
	var xfill = StyleBoxFlat.new()
	xfill.bg_color = Color(0.85, 0.7, 0.25)
	_xp_bar.add_theme_stylebox_override("fill", xfill)
	var xbg = StyleBoxFlat.new()
	xbg.bg_color = Color(0.05, 0.04, 0.08, 0.9)
	xbg.border_color = Color(0.6, 0.48, 0.28)
	xbg.set_border_width_all(1)
	_xp_bar.add_theme_stylebox_override("background", xbg)
	_xp_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_xp_bar)
	_xp_label = Label.new()
	_xp_label.position = Vector2(18, 720 - 22)
	_xp_label.size = Vector2(120, 16)
	_xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_xp_label.add_theme_font_size_override("font_size", 11)
	_xp_label.add_theme_color_override("font_color", Color(1, 1, 0.9))
	_xp_label.add_theme_constant_override("outline_size", 4)
	_xp_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_xp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_xp_label)
	_tip.add_region(_xp_bar, func():
		var cfg = arena.balance["hero"]
		var rate = float(cfg["xp_passive_per_sec"]) * (float(cfg["xp_support_passive_mult"]) if arena.is_support_hero(player) else 1.0)
		return "[b][color=#f0cc70]经验[/color][/b]\n等级 %d：%d / %d\n满级 %d。经验来源：随时间自动获得（约 %.1f/秒）、附近小兵与野怪死亡（队友共享）、击杀与助攻。落后于对方平均等级时获得额外经验。" % [player.level, int(player.xp), int(arena.xp_needed(player.level)), int(cfg["level_cap"]), rate])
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
	_info_label.position = Vector2(-190, -150)
	_info_label.size = Vector2(380, 24)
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
	# skill slots: group of 4 slots + 2 summoner spell buttons, centred between the two orbs (x 412..868)
	var n = player.skills.size()
	var slot_w = 74.0
	var gap = 12.0
	var x0 = 412.0
	for i in range(n):
		var slot = SkillSlot.new()
		slot.size = Vector2(slot_w, 92)
		slot.position = Vector2(x0 + i * (slot_w + gap), 720 - 92 - 6)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sk = player.skills[i]["data"]
		slot.key_text = sk["key"]
		slot.cd_total = sk["cd"]
		slot.icon = load(SkillForm.icon_path(hero_id, sk))
		root.add_child(slot)
		_slots.append(slot)
	_portrait = pic


## Widgets that live in their own files: spell buttons, level-up buttons, recall bar, buff strip, K panel, inspect panel.
func _build_widgets(root):
	_extras = HudExtras.new()
	_passive = HudPassive.new()
	_buffs = HudBuffs.new()
	if _bottom != null:
		_bottom.add_child(_extras)
		_extras.setup(arena, _slots, _tip, Vector2(HudBar.SPELL_X, 6.0), true, root)
		# passive slot: above the portrait / spell block (left of the skills), never above the skill keys
		_passive.position = Vector2(HudBar.MAIN_X, -40.0)
		_bottom.add_child(_passive)
		_passive.setup(arena, _tip, true)
		_passive.custom_minimum_size = Vector2(122, 34)
		_passive.size = Vector2(122, 34)
		_buffs.position = Vector2(14, 720 - 54)
	else:
		root.add_child(_extras)
		_extras.setup(arena, _slots, _tip, Vector2(412.0 + 4 * 86.0, 720 - 92 - 6 + 11))
		_passive.position = Vector2(282, 720 - 128 - 50)
		root.add_child(_passive)
		_passive.setup(arena, _tip)
		_buffs.position = Vector2(150, 720 - 180)
	root.add_child(_buffs)
	_buffs.setup(arena, _tip, root)
	_skill_panel = HudSkillPanel.new()
	root.add_child(_skill_panel)
	_skill_panel.setup(arena, player)
	_inspect = HudInspect.new()
	root.add_child(_inspect)
	_inspect.setup(arena, _tip)
	_portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	_portrait.gui_input.connect(_on_portrait_input)
	if _bottom == null:
		_tip.add_region(_portrait, func():
			var ps = player.hero_data.get("passive", null)
			if ps == null:
				return ""
			return "[b][color=#f0cc70]被动 · %s[/color][/b]\n%s" % [ps.get("name", ""), ps.get("desc", "")])


## Double click / double tap on the hero portrait: the camera goes back to the hero (same as Space).
func _on_portrait_input(event) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
		arena.cam_recenter()
		arena.sfx("click")
		_portrait.accept_event()


## New ShopPanel (src/ui/shop_panel.gd, docs/items.md). P toggles it, Esc closes it (handled by the panel itself).
func _build_shop_panel(root):
	_shop_panel = ShopPanel.new()
	root.add_child(_shop_panel)
	_shop_panel.buy_requested.connect(_on_buy_requested)
	_shop_panel.sell_requested.connect(_on_sell_requested)
	_wire_shop_build()
	_shop_panel.opened.connect(func(): _tip.suppressed = true)
	_shop_panel.closed.connect(func(): _tip.suppressed = false)


func _find_item(item_id):
	for it in arena.items_data:
		if str(it["id"]) == str(item_id):
			return it
	return null


func _shop_result(result):
	if result == "far":
		_shop_panel.set_notice("当前不能使用商店")
	elif result == "poor":
		_shop_panel.set_notice("金币或装备栏不足")
	elif result == "none":
		_shop_panel.set_notice("该装备栏没有装备")
	else:
		_shop_panel.set_notice("")


func _on_buy_requested(item_id):
	var item = _find_item(item_id)
	if item != null:
		var result = arena.request_buy(player, item)
		_shop_result(result)
		if result == "far":
			_shop_panel.set_notice("当前不能购买（需在泉水/基地）")


func _on_recommend_buy(item):
	var result = arena.request_buy(player, item)
	if result == "far":
		_show_notice("当前只能在泉水/基地购买：回城（%s）后再按键购买" % Settings.key_name("recall"), 2.5)
	elif result == "poor":
		_show_notice("金币或装备栏不足", 1.5)
	elif result == "" or result == "ok":
		arena.sfx("buy")


func _on_replace_requested(slot_index, item_id):
	var item = _find_item(item_id)
	if item != null:
		_shop_result(arena.request_buy(player, item, int(slot_index)))


func _on_sell_requested(idx):
	var result = arena.request_sell(player, idx)
	_shop_result(result)
	if result == "far":
		_shop_panel.set_notice("当前不能出售（需在泉水/基地）")


## Custom build (我的出装) storage and the match-start recommendation toast. Only active when ShopPanel provides the API.
func _wire_shop_build():
	var hid = str(player.hero_data["id"])
	if _shop_panel.has_signal("replace_requested"):
		_shop_panel.replace_requested.connect(_on_replace_requested)
	if _shop_panel.has_signal("build_changed"):
		_shop_panel.build_changed.connect(func(hero_id, ids): ProfileStore.shared().set_build(str(hero_id), ids))
	if _shop_panel.has_method("set_build"):
		var ids = ProfileStore.shared().get_build(hid)
		if ids.is_empty() and _shop_panel.has_method("recommended_build"):
			ids = _shop_panel.recommended_build(player.hero_data, arena.items_data)
		_shop_panel.set_build(hid, ids)
	_toast_left = 3.0


func _show_build_toast():
	if _touch_mode and _shop_panel.has_method("recommendation_text"):
		_show_notice("%s\n钱够时物品栏上方会弹出下一件装备，点一下即可购买；长按图标查看说明" % _shop_panel.recommendation_text(player.hero_data, arena.items_data), 8.0)
		return
	if _shop_panel.has_method("recommendation_text"):
		_show_notice("%s\n钱够时物品栏上方弹出下一件装备，点击或按 %s 购买；%s 打开商店，%s 切换小地图位置" % [_shop_panel.recommendation_text(player.hero_data, arena.items_data), Settings.key_name("buy_rec_1"), Settings.key_name("shop"), Settings.key_name("minimap_pos")], 8.0)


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


func _show_notice(text, secs = 3.0):
	_notice_label.text = text
	_notice_left = secs
	# a line that would wrap at the normal size is set a little smaller, so tips like the start-of-match build line
	# keep one row per line (a word wrapped onto a row of its own pushed the kill banners down into the fight)
	var fs = 18
	var f = _theme.default_font if _theme != null else null
	if f != null:
		for ln in str(text).split("\n"):
			while fs > 14 and f.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > _notice_label.size.x - 4.0:
				fs -= 1
	_notice_label.add_theme_font_size_override("font_size", fs)


func _on_minimap_click(pos, button):
	if button == MOUSE_BUTTON_RIGHT:
		if not arena.player.dead:
			arena.player.attack_target = null
			arena.player.move_target = arena.clamp_point(pos)
	elif button == MOUSE_BUTTON_LEFT:
		_events.send_command(pos, "danger")


## Desktop minimap: left press / drag = look there (the hero keeps its order); a short click stays, a hold snaps back on release.
func _on_minimap_peek(pos) -> void:
	arena.cam_peek(pos)


func _on_minimap_peek_end(held: float) -> void:
	if held >= PEEK_HOLD_SECS:
		arena.cam_recenter()


const PEEK_HOLD_SECS := 0.3


func _hud_scale() -> float:
	return clampf(float(Settings.get_value("hud_scale")), 0.8, 1.2)


## Quick-buy card (LoL / Wild Rift style, docs/controls.md 快速购买). Desktop: a child of the bottom bar, right-aligned
## with it just above the item / shop area (so it follows hud_scale and stays clear of the skill-point badge, the
## minimap and the screen centre). Touch: above the info line over the item row, centred, clear of the joystick and
## the skill buttons.
func _build_quick_buy(root) -> void:
	_quick = HudQuickBuy.new()
	var base = Vector2.ZERO
	if not _touch_mode and _bottom != null:
		_bottom.add_child(_quick)
		base = Vector2(HudBar.W - HudQuickBuy.W, -HudQuickBuy.H - HudQuickBuy.GAP)
	else:
		root.add_child(_quick)
		root.move_child(_quick, _shop_panel.get_index())   # the shop / overlays stay above the card
		base = Vector2(640.0 - HudQuickBuy.W * 0.5, 720.0 - 150.0 - 8.0 - HudQuickBuy.H)
	_quick.setup(_recommend, _tip, base)
	_recommend.quick = _quick


## Applies the 界面大小 setting (bar, minimap, score strip scale around their screen corner / edge; the quick-buy card
## is a child of the bar).
func _apply_hud_scale() -> void:
	var sc = _hud_scale()
	if _touch_mode or is_equal_approx(sc, _hud_scale_applied):
		return
	_hud_scale_applied = sc
	if _bottom != null:
		_bottom.scale = Vector2.ONE * sc
	if _score != null:
		_score.scale = Vector2.ONE * sc
	apply_minimap_corner(true)


## True when `p` (viewport pixels) lies on a HUD panel: world clicks there must be swallowed.
func blocks_point(p: Vector2) -> bool:
	for c in blocking_controls():
		if c.is_visible_in_tree() and (c.get_global_transform() * Rect2(Vector2.ZERO, c.size)).has_point(p):
			return true
	return false


## Panels that swallow clicks (STOP). Pure decoration is not listed.
func blocking_controls() -> Array:
	var out = [_minimap, _quick]
	if _plate != null:
		out.append(_plate)
	if _score != null:
		out.append(_score)
	return out


## Every control a player can hover / click on the desktop bar and its neighbours (hit-rect separation tests, docs/hud-layout.md).
func interactive_controls() -> Array:
	var out = []
	out.append_array(_slots)
	out.append_array(_extras._spell_btns)
	out.append_array(_extras._plus)
	out.append_array(_item_cells)
	for c in [_btn_recall, _btn_shop, _portrait, _stats, _passive, _score, _minimap]:
		if c != null:
			out.append(c)
	out.append(_quick)
	return out


func _on_match_ended(result):
	var winner = result["winner"] if result is Dictionary else result
	_end_label.text = "胜利！" if winner == arena.player_team else "失败……"
	# The meta flow shows its own result screen; the built-in panel is only a fallback without it.
	_end_panel.visible = not _has_meta_flow()


func _has_meta_flow() -> bool:
	return quit_requested.get_connections().size() > 0


## True while any in-match overlay (pause menu, chat line, pinned inspect, command map, scoreboard, shop, skill panel,
## buff codex / popup) is open.
func has_overlay_open() -> bool:
	if _pause != null and _pause.is_open():
		return true
	if _events != null and (_events.is_chat_open() or _events.is_map_open() or _events.force_scoreboard):
		return true
	if _inspect != null and _inspect.visible and _inspect.pinned:
		return true
	if _shop_panel != null and _shop_panel.is_open():
		return true
	if _skill_panel != null and _skill_panel.visible:
		return true
	if _buffs != null and (_buffs.is_popup_open() or _buffs.is_codex_open()):
		return true
	return false


## Esc / Android back: closes ONE overlay, the top-most first. Order: settings (handled by itself) > pause menu > chat
## line > pinned inspect > command map > scoreboard > shop > skill panel > buff codex / popup > mouse skill aim >
## running channel. Returns true when something was closed or cancelled (nothing is left for the pause menu then).
func close_top_overlay() -> bool:
	if _pause != null and _pause.is_open():
		if _pause.is_settings_open():
			return false
		_pause.close()
		return true
	if _events != null and _events.is_chat_open():
		_events.close_chat()
		return true
	if _inspect != null and _inspect.visible and _inspect.pinned:
		_inspect.hide_hero()
		return true
	if _events != null and _events.is_map_open():
		_events.toggle_map(false)
		return true
	if _events != null and _events.force_scoreboard:
		_events.force_scoreboard = false
		return true
	if _shop_panel != null and _shop_panel.is_open():
		_shop_panel.close()
		return true
	if _skill_panel != null and _skill_panel.visible:
		_skill_panel.open_panel(false)
		return true
	if _buffs != null and _buffs.is_codex_open():
		_buffs.close_codex()
		return true
	if _buffs != null and _buffs.is_popup_open():
		_buffs.close_popup()
		return true
	if arena != null and arena.aim_idx >= 0:
		return arena.cancel_aim()
	if player != null and is_instance_valid(player) and player.is_channeling():
		return player.cancel_cast()
	return false


## Runs before every other handler so the close order above is authoritative when several overlays are open.
func _input(event):
	if TouchMode.is_cancel_key(event) and not arena.finished:
		if _pause != null and _pause.is_settings_open():
			return
		if close_top_overlay():
			get_viewport().set_input_as_handled()


func _unhandled_input(event):
	if TouchMode.is_cancel_key(event):
		if not arena.finished and not has_overlay_open():
			_pause.toggle()
		return
	if _events.is_chat_open():
		return
	if Settings.is_pressed(event, "shop"):
		_shop_panel.toggle()
		arena.sfx("click")
	elif Settings.is_pressed(event, "minimap_pos"):
		cycle_minimap_corner()
	elif Settings.is_pressed(event, "skill_info"):
		_skill_panel.open_panel()
		arena.sfx("click")
	elif player != null and not player.dead and _learn_key(event):
		get_viewport().set_input_as_handled()


## Keyboard level-up: learn_1..learn_4 spend a point on that skill, learn_all follows the hero's build order.
## (Ctrl + skill key is handled by the arena.) Returns true when the key was a learn key.
func _learn_key(event) -> bool:
	if Settings.is_pressed(event, "learn_all"):
		SkillLearn.learn_all(player)
		return true
	for i in 4:
		if Settings.is_pressed(event, "learn_%d" % (i + 1)):
			SkillLearn.learn_one(player, i)
			return true
	return false


func _process(delta):
	if player == null:
		return
	var t = int(arena.elapsed)
	var need = arena.xp_needed(player.level)
	var maxed = player.level >= int(arena.balance["hero"]["level_cap"])
	if _bottom != null:
		_score.kda = "%d / %d / %d" % [player.stats["kills"], player.stats["deaths"], player.stats["assists"]]
		_score.cs = int(player.stats["minions"]) + int(player.stats["monsters"])
		_score.clock = "%02d:%02d" % [t / 60, t % 60]
		_score.queue_redraw()
		_info_label.text = "金币 %d" % int(player.gold)
		_portrait.level = player.level
		_portrait.xp_ratio = 1.0 if maxed else clampf(float(player.xp) / maxf(float(need), 1.0), 0.0, 1.0)
		_portrait.dead = player.dead
		_portrait.dead_text = "%d" % int(ceil(player.respawn_left)) if player.dead else ""
		_portrait.queue_redraw()
		for i in 6:
			var it = player.items[i] if i < player.items.size() else null
			if _item_cells[i].item != it:
				_item_cells[i].item = it
				_item_cells[i].queue_redraw()
		_obj_acc += delta
		if _obj_acc >= 0.25:
			_obj_acc = 0.0
			_sync_top_strip("")
		_apply_hud_scale()
	else:
		_obj_acc += delta
		if _obj_acc >= 0.25:
			_obj_acc = 0.0
			_sync_top_strip("%02d:%02d" % [t / 60, t % 60])
		_info_label.text = "%s    %d / %d / %d    金币 %d    装备 %d/6" % [player.hero_data["name"], player.stats["kills"], player.stats["deaths"],
			player.stats["assists"], int(player.gold), player.items.size()]
		if player.dead:
			_info_label.text += "    复活 %d 秒" % int(ceil(player.respawn_left))
		_info_label.add_theme_color_override("font_color", Color(1, 0.9, 0.7))
		_level_text.text = str(player.level)
		_xp_bar.max_value = need
		_xp_bar.value = need if maxed else player.xp
		_xp_label.text = "满级" if maxed else "经验 %d/%d" % [int(player.xp), int(need)]
		_item_bar.items = player.items
	_events.covered = _shop_panel.is_open()
	if _shop_panel.is_open():
		_shop_panel.refresh(player, arena.items_data)
	var san_max = arena.balance["sanity"]["max"]
	var shown = SkillExt.shown_hp(player)   # curse illusion mirrors the cursed player's own hp
	_hp_orb.set_value(shown, player.max_hp, 1.0 if shown / player.max_hp < 0.25 else 0.0, player.shield)
	_san_orb.visible = player.uses_sanity   # heroes without sanity in their kit show no sanity gauge
	_san_orb.set_value(player.sanity, san_max, 1.0 if player.sanity < arena.balance["sanity"]["low_threshold"] else 0.0)
	for i in range(_slots.size()):
		_slots[i].cd_left = player.skills[i]["cd_left"]
	_sync_form()
	var low = arena.balance["sanity"]["low_threshold"]
	_sync_ext_e()
	var a = clamp((low - player.sanity) / low, 0.0, 1.0) * 0.9
	if player.madness_left > 0.0:
		a = 1.0
	_vignette.modulate.a = a
	_time += delta
	_fit_frame()
	_post.visible = a > 0.01   # skip the full-screen sanity shader pass while sane (big win on phone GPUs)
	_post.material.set_shader_parameter("strength", a)
	_post.material.set_shader_parameter("time_s", _time)
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			_show_build_toast()
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0:
			_notice_label.text = ""


## "深渊巨兽 1:32   魔王 已刷新" objective timers, second row of the top strip.
func _objective_text() -> String:
	var parts = []
	for sl in arena.slots:
		var k = str(sl["kind"])
		if k != "boss" and k != "beast":
			continue
		var alive = sl["unit"] != null and is_instance_valid(sl["unit"])
		var nm = "魔王" if k == "boss" else "深渊巨兽"
		if alive:
			parts.append("%s 已刷新" % nm)
		else:
			var tl = int(ceil(float(sl["timer"])))
			parts.append("%s %d:%02d" % [nm, tl / 60, tl % 60])
	return "   ".join(PackedStringArray(parts))


## Decorative bottom plate and portrait frame, touch layout only (pure drawing).
class HudDeco extends Control:
	var touch := false
	var portrait_rect := Rect2()
	var badge_pos := Vector2.ZERO

	func _draw():
		var w = size.x
		var h = size.y
		if touch:
			var g = Color(0.8, 0.62, 0.3)
			draw_rect(Rect2(0, h - 60, w, 60), Color(0, 0, 0, 0.18))
			draw_rect(portrait_rect, g, false, 2.0)
			draw_circle(badge_pos, 12, Color(0.06, 0.04, 0.09))
			draw_arc(badge_pos, 12, 0, TAU, 24, g, 2.0, true)
			return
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


## Dual-form heroes (SkillForm, e.g. 烬): the skill bar swaps icons / cooldown totals and the portrait with the form.
func _sync_form() -> void:
	var n = int(player.passive_state.get("x_dual_n", 0))
	if n == _form_n:
		return
	_form_n = n
	var hid = str(player.hero_data["id"])
	for i in range(_slots.size()):
		var sk = player.skills[i]["data"]
		_slots[i].icon = load(SkillForm.icon_path(hid, sk))
		_slots[i].cd_total = Skills.cooldown_of(player, player.skills[i])
		_slots[i].queue_redraw()
	var pp = SkillForm.portrait_path(player)
	if _portrait != null and ResourceLoader.exists(pp):
		if "tex" in _portrait:
			_portrait.tex = load(pp)
		elif _portrait is TextureRect:
			_portrait.texture = load(pp)
		_portrait.queue_redraw()


## Batch-E heroes (SkillExtE.slot_view): fusion skill locked / lit (司空曜 E glows for its 3 s window), evolved skill icon and
## its own cooldown (墨渊 R -> 刑天降世).
func _sync_ext_e() -> void:
	var hid = str(player.hero_data["id"])
	for i in range(_slots.size()):
		var v = SkillExtE.slot_view(player, i)
		var sl = _slots[i]
		sl.locked = v.get("locked", false)
		sl.glow = float(v.get("glow", 0.0))
		var suf = str(v.get("icon_suffix", ""))
		if suf != str(sl.get_meta("x_suf", "")):
			sl.set_meta("x_suf", suf)
			var path = "res://assets/art/skill_%s_%s%s.png" % [hid, player.skills[i]["data"]["key"], suf]
			if ResourceLoader.exists(path):
				sl.icon = load(path)
		if v.has("cd_left"):
			if not sl.has_meta("x_cdt0"):
				sl.set_meta("x_cdt0", sl.cd_total)
			sl.cd_left = float(v["cd_left"])
			sl.cd_total = float(v["cd_total"])
		elif sl.has_meta("x_cdt0"):
			sl.cd_total = float(sl.get_meta("x_cdt0"))
			sl.remove_meta("x_cdt0")
