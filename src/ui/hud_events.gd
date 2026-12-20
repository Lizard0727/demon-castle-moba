class_name HudEvents
extends Control
## In-match event presentation: announcer banner, kill feed, death/spectate overlay, team chat
## (log + text input) and the large command map with pings / orders to AI teammates.

var arena = null
var announcer = null
var _theme = null
var _font = null
var _banner_box = null
var _banner_title = null
var _banner_sub = null
var _banner_left = 0.0
var _banner_prio = 0
var _banner_queue = []
var _feed_box = null
var _dead_overlay = null
var _dead_title = null
var _dead_timer = null
var _dead_box = null      ## the death panel: sits in the top-centre column (never over the spectated hero)
var _dead_by = null
var _dead_me = null       ## death panel portraits: your hero (left) and the killer (right; ☠ for towers / minions / monsters)
var _dead_killer = null
var _dead_killer_skull = null
var _dead_shown_slot := -2
var _chat_log = null
var _chat_input = null
var _chat_lines = []
var _map_panel = null
var _map_close = null
var _map_back = null      ## full-screen dim behind the command map: a tap outside the panel closes it
var _chat_close = null    ## ✕ button next to the chat line (touch has no Esc)
var _map = null
var _cmd = "attack"
var _cmd_buttons = {}
var _map_hint = null
var _score_panel = null
var _score_t = 0.0
var _fps_label = null
var kill_banner = null
var notice_label: Label = null   ## Hud's toast line at the top centre; the banners below make room for it
var covered := false             ## Hud: a full panel (the shop) is open, hide the banners over it

const COMMANDS = [["attack", "进攻"], ["retreat", "撤退"], ["gather", "集合"], ["defend", "防守"], ["push", "推塔"], ["objective", "打巨兽/魔王"], ["farm", "发育"], ["danger", "小心"]]


func setup(p_arena, p_theme):
	arena = p_arena
	_theme = p_theme
	_font = load(GameData.FONT_PATH)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_dead()   # first: its dim shade lies under the banners and the kill feed
	_build_banner()
	_build_feed()
	kill_banner = KillBanner.new()
	add_child(kill_banner)
	kill_banner.setup(arena)
	kill_banner.death_to_panel = true
	_build_chat()
	_build_map()
	_build_scoreboard()
	announcer = arena.announcer
	announcer.banner.connect(_on_banner)
	announcer.feed.connect(_on_feed)
	arena.game_event.connect(_on_game_event)


# ------------------------------------------------------------------- banner

func _build_banner():
	_banner_box = VBoxContainer.new()
	_banner_box.set_anchors_preset(Control.PRESET_CENTER_TOP, true)
	_banner_box.anchor_left = 0.5
	_banner_box.anchor_right = 0.5
	_banner_box.offset_left = -400
	_banner_box.offset_right = 400
	_banner_box.offset_top = 96
	_banner_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box.modulate.a = 0.0
	add_child(_banner_box)
	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 54)
	_banner_title.add_theme_constant_override("outline_size", 12)
	_banner_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_banner_box.add_child(_banner_title)
	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 22)
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_banner_box.add_child(_banner_sub)


func _on_banner(text, sub, color, prio):
	if _banner_left > 0.0 and prio < _banner_prio:
		if _banner_queue.size() < 2:
			_banner_queue.append([text, sub, color, prio])
		return
	_show_banner(text, sub, color, prio)


func _show_banner(text, sub, color, prio):
	_banner_title.text = text
	_banner_title.add_theme_color_override("font_color", color)
	_banner_sub.text = sub
	_banner_sub.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.5))
	_banner_prio = prio
	_banner_left = [1.5, 2.0, 2.5, 3.0, 4.0][clampi(prio - 1, 0, 4)]
	_banner_box.pivot_offset = Vector2(400, 40)
	_banner_box.scale = Vector2(1.5, 1.5)
	_banner_box.modulate.a = 0.0
	var tw = create_tween()
	tw.set_parallel(true)
	tw.tween_property(_banner_box, "scale", Vector2.ONE, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_banner_box, "modulate:a", 1.0, 0.12)


const BANNER_MIN_K := 0.55
var _banner_k := 1.0
const BANNER_MAX_BOTTOM := 0.30   ## the announcement banner's bottom stays above this fraction of the height (centre band)


## Top centre holds what can show at once, in this order: Hud's notice line (it can wrap), the death panel (while
## dead), the kill banners and the big announcement banner. Lay them out as one column so they never print over each
## other; the kill banners keep their bottom above KillBanner.MAX_BOTTOM (they wait in their queue for room) and the
## announcement waits while it would come down into the fight.
func _stack_top() -> bool:
	kill_banner.visible = not covered
	var y = 0.0
	if notice_label != null and notice_label.text != "" and notice_label.is_visible_in_tree():
		y = notice_label.get_rect().end.y - position.y + 4.0   # both live in the HUD's 1280x720 frame
	if _dead_box != null and _dead_box.is_visible_in_tree():
		var dt = maxf(y, kill_banner.base_top())
		_dead_box.offset_top = dt
		_dead_box.offset_bottom = dt
		y = dt + _dead_box.get_combined_minimum_size().y + 4.0
	kill_banner.push = maxf(0.0, y - kill_banner.base_top())
	var kb = kill_banner.shown_bottom()
	if kb >= 0.0:
		y = maxf(y, kb + 6.0)
	# the banner never comes down into the fight (centre band from 30% of the height): it waits for the rows above
	var top = maxf(y, 96.0)
	var lowest = minf(BANNER_MAX_BOTTOM * size.y, kill_banner.hero_top() - 8.0)   # and above the followed hero's bar / name
	# where the room is short (tall 4:3 screens, a long notice) the banner is set smaller rather than covering the hero
	# laid-out height at scale k: title (54k + 2) + sub line (22 * max(k, 0.75) + 2) + 2 px separation
	var room = lowest - top
	var k = (room - 8.0) / 76.0 if room >= 65.0 else (room - 24.5) / 54.0   # 2 px spare
	k = clampf(k, BANNER_MIN_K, 1.0)
	if absf(k - _banner_k) > 0.02:
		_banner_k = k
		_banner_title.add_theme_font_size_override("font_size", int(round(54.0 * k)))
		_banner_sub.add_theme_font_size_override("font_size", int(round(22.0 * maxf(k, 0.75))))
	var hold = top + _banner_box.get_combined_minimum_size().y > lowest
	_banner_box.offset_top = top if not hold else 96.0
	_banner_box.visible = not covered and not hold
	return hold


# ---------------------------------------------------------------- kill feed

const FEED_W := 290.0       ## feed column width (right edge of the 1280 frame, clear of the kill banner ribbon)
const FEED_MAX_H := 232.0   ## oldest rows drop before the column reaches y 290 (kept from the old recommended strip; the right side stays clear)
const FEED_TOP_TOUCH := 220.0   ## touch: the strip is at the top right (8-94) with the quick-buy card under it (102-212)
const FEED_MAX_H_TOUCH := 180.0 ## touch: ends near y 400, above the touch cluster

func _build_feed():
	_feed_box = VBoxContainer.new()
	_feed_box.set_anchors_preset(Control.PRESET_TOP_RIGHT, true)
	_feed_box.anchor_left = 1.0
	_feed_box.anchor_right = 1.0
	_feed_box.offset_left = -14 - FEED_W   # stays right of the kill banner ribbon (centre +-330)
	_feed_box.offset_right = -14
	_feed_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_feed_box.offset_top = FEED_TOP_TOUCH if TouchMode.enabled() else 46
	_feed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed_box.add_theme_constant_override("separation", 3)
	add_child(_feed_box)


func _on_feed(text, color):
	var pc = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.02, 0.05, 0.78)
	sb.border_color = Color(color.r, color.g, color.b, 0.9)
	sb.border_width_left = 3
	sb.set_content_margin_all(5)
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_horizontal = Control.SIZE_SHRINK_END
	var l = Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.35))
	# long lines (assists, long names) wrap inside the column instead of running off the screen edge; the assist list
	# starts its own row (a wrap inside 「助攻」 split the word over two rows)
	var inner = FEED_W - 13.0
	var fw = func(t): return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x if _font != null else 0.0
	if fw.call(text) > inner and text.find("（") > 0:
		text = text.replace("（", "\n（")
	l.text = text
	var rows = 0.0
	var widest = 0.0
	for ln in text.split("\n"):
		var w = fw.call(ln)
		widest = maxf(widest, w)
		rows += ceilf(maxf(w, 1.0) / inner)
	if widest > inner:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = inner
	pc.set_meta("feed_h", rows * 19.0 + 13.0)   # rows of ~19 px + margins + separation
	pc.add_child(l)
	_feed_box.add_child(pc)
	while _feed_box.get_child_count() > 6 or (_feed_box.get_child_count() > 1 and _feed_height() > (FEED_MAX_H_TOUCH if TouchMode.enabled() else FEED_MAX_H)):
		_feed_box.get_child(0).queue_free()
		_feed_box.remove_child(_feed_box.get_child(0))
	var tw = create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(pc, "modulate:a", 0.0, 1.0)
	tw.tween_callback(pc.queue_free)


func _feed_height() -> float:
	var h = 0.0
	for c in _feed_box.get_children():
		h += float(c.get_meta("feed_h", 32.0))
	return h


# ------------------------------------------------------------ death overlay

func _build_dead():
	_dead_overlay = Control.new()
	_dead_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dead_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dead_overlay.visible = false
	add_child(_dead_overlay)
	var shade = ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.0, 0.03, 0.52)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dead_overlay.add_child(shade)
	# One compact panel in the top band: 「你已阵亡 · N 秒后复活」 over 「被 X 击杀 · 观战中：Y」. It replaces the big red
	# kill ribbon for your own death (KillBanner.death_to_panel), so the message is written once.
	_dead_box = PanelContainer.new()
	_dead_box.set_anchors_preset(Control.PRESET_CENTER_TOP, true)
	_dead_box.anchor_left = 0.5
	_dead_box.anchor_right = 0.5
	_dead_box.offset_left = -330
	_dead_box.offset_right = 330
	_dead_box.grow_vertical = Control.GROW_DIRECTION_END
	_dead_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.03, 0.05, 0.82)
	sb.border_color = Color(0.9, 0.25, 0.28)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_dead_box.add_theme_stylebox_override("panel", sb)
	_dead_overlay.add_child(_dead_box)
	# [your hero]  你已阵亡 · N 秒后复活 / 被 X 击杀 · 观战中  [killer] (the portraits sit beside the two text rows, so
	# the panel is no taller than the text)
	var outer = HBoxContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.alignment = BoxContainer.ALIGNMENT_CENTER
	outer.add_theme_constant_override("separation", 12)
	_dead_box.add_child(outer)
	_dead_me = _dead_pic()
	outer.add_child(_dead_me)
	var v = VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(v)
	var kbox = Control.new()
	kbox.custom_minimum_size = Vector2(DEAD_PIC, DEAD_PIC)
	kbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	outer.add_child(kbox)
	_dead_killer = _dead_pic()
	_dead_killer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	kbox.add_child(_dead_killer)
	_dead_killer_skull = _dead_label("☠", 30, Color(0.85, 0.85, 0.9), 6)
	_dead_killer_skull.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dead_killer_skull.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kbox.add_child(_dead_killer_skull)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	_dead_title = _dead_label("你已阵亡", 28, Color(0.95, 0.25, 0.28), 8)
	row.add_child(_dead_title)
	_dead_timer = _dead_label("", 28, Color(1, 0.9, 0.7), 8)
	row.add_child(_dead_timer)
	_dead_by = _dead_label("", 15, Color(1.0, 0.78, 0.74), 4)
	_dead_by.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dead_by.clip_text = true
	_dead_by.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_dead_by)


const DEAD_PIC := 46.0


func _dead_pic() -> TextureRect:
	var pic = TextureRect.new()
	pic.custom_minimum_size = Vector2(DEAD_PIC, DEAD_PIC)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pic


static func _portrait_tex(u) -> Texture2D:
	if u == null or not is_instance_valid(u) or not ("hero_data" in u) or not u.hero_data.has("id"):
		return null
	var path = "res://assets/art/portrait_%s.png" % str(u.hero_data["id"])
	return load(path) if ResourceLoader.exists(path) else null


## Death panel portraits: your hero on the left, whoever killed you on the right (☠ when it was not a hero).
func _sync_dead_pics() -> void:
	if _dead_me == null:
		return
	if _dead_me.texture == null:
		_dead_me.texture = _portrait_tex(arena.player)
	var m = kill_banner.last_death if kill_banner != null else {}
	var ks = int(m.get("killer_slot", -1)) if not m.is_empty() else -1
	if ks == _dead_shown_slot:
		return
	_dead_shown_slot = ks
	var t = _portrait_tex(arena.hero_by_slot.get(ks, null)) if ks >= 0 else null
	_dead_killer.texture = t
	_dead_killer.visible = t != null
	_dead_killer_skull.visible = t == null


func _dead_label(text, size, col, outline) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Second line of the death panel: who killed you and whom the camera follows.
func death_line(spectating: String) -> String:
	var parts = []
	var m = kill_banner.last_death if kill_banner != null else {}
	if not m.is_empty() and str(m.get("killer", "")) != "":
		parts.append("被 %s 击杀" % m["killer"])
	if spectating != "":
		if TouchMode.enabled():
			parts.append("观战中：%s（点「观战 ▶」切换）" % spectating)
		else:
			parts.append("观战中：%s（%s 切换）" % [spectating, Settings.key_name("spectate_next")])
	return "    ".join(parts)


# --------------------------------------------------------------------- chat

func _build_chat():
	_chat_log = VBoxContainer.new()
	_chat_log.set_anchors_preset(Control.PRESET_BOTTOM_LEFT, true)
	_chat_log.anchor_top = 1.0
	_chat_log.anchor_bottom = 1.0
	_chat_log.offset_left = 12
	_chat_log.offset_right = 430
	_chat_log.offset_top = -366
	_chat_log.offset_bottom = -186
	_chat_log.alignment = BoxContainer.ALIGNMENT_END
	_chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_log.add_theme_constant_override("separation", 2)
	add_child(_chat_log)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "输入聊天或指令（进攻 / 撤退 / 集合 / 防守 / 推塔 / 打巨兽 / 发育），回车发送，Esc 取消"
	_chat_input.set_anchors_preset(Control.PRESET_BOTTOM_LEFT, true)
	_chat_input.anchor_top = 1.0
	_chat_input.anchor_bottom = 1.0
	_chat_input.offset_left = 12
	_chat_input.offset_right = 520
	_chat_input.offset_top = -144
	_chat_input.offset_bottom = -112
	_chat_input.visible = false
	_chat_input.max_length = 60
	if TouchMode.enabled():
		_chat_input.placeholder_text = "输入聊天或指令（进攻 / 撤退 / 集合 / 防守 / 推塔 / 打巨兽 / 发育）"
		_chat_input.offset_top = -176
		_chat_input.offset_bottom = -120
		_chat_input.add_theme_font_size_override("font_size", 22)
		_chat_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	_chat_input.text_submitted.connect(_on_chat_submit)
	_chat_input.gui_input.connect(_on_chat_key)
	add_child(_chat_input)
	_chat_close = Button.new()
	_chat_close.text = "✕"
	_chat_close.visible = false
	_chat_close.anchor_top = 1.0
	_chat_close.anchor_bottom = 1.0
	_chat_close.offset_left = _chat_input.offset_right + 6.0
	_chat_close.offset_right = _chat_close.offset_left + (56.0 if TouchMode.enabled() else 40.0)
	_chat_close.offset_top = _chat_input.offset_top
	_chat_close.offset_bottom = _chat_input.offset_bottom
	_chat_close.focus_mode = Control.FOCUS_NONE
	_chat_close.pressed.connect(_close_chat)
	add_child(_chat_close)


func _on_chat_key(event):
	if TouchMode.is_cancel_key(event):
		_close_chat()
		get_viewport().set_input_as_handled()


func _open_chat():
	_chat_input.visible = true
	_chat_close.visible = true
	_chat_input.text = ""
	_chat_input.grab_focus()
	if TouchMode.enabled() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show("", Rect2(_chat_input.global_position, _chat_input.size), DisplayServer.KEYBOARD_TYPE_DEFAULT, 60)


## Opens the chat line (touch button); the OS keyboard comes up with the focus.
func open_chat():
	if not _chat_input.visible:
		_open_chat()


## Touch: shows / hides the scoreboard (the Tab key does the same while held).
func toggle_scoreboard():
	force_scoreboard = not force_scoreboard


func is_scoreboard_open():
	return force_scoreboard or (_score_panel != null and _score_panel.visible)


## Closes the chat line (touch ✕ button, Esc / back, after sending).
func close_chat():
	_close_chat()


func _close_chat():
	_chat_input.release_focus()
	_chat_input.visible = false
	_chat_close.visible = false
	if TouchMode.enabled() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()


func _on_chat_submit(text):
	_close_chat()
	if arena.player != null:
		arena.send_chat(arena.player.slot, text, true)


func _on_game_event(type, d):
	if type == "chat":
		if d["team"] != arena.player_team and d["team_only"]:
			return
		var nm = _name_of(d["slot"])
		var l = Label.new()
		l.text = "[%s] %s" % [nm, d["text"]]
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		l.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0) if d["team"] == arena.player_team else Color(1.0, 0.5, 0.45))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_chat_log.add_child(l)
		while _chat_log.get_child_count() > 8:
			var old = _chat_log.get_child(0)
			_chat_log.remove_child(old)
			old.queue_free()
		var tw = create_tween()
		tw.tween_interval(9.0)
		tw.tween_property(l, "modulate:a", 0.0, 1.0)
		tw.tween_callback(l.queue_free)
	elif type == "ping":
		pass


func _name_of(slot):
	if arena.hero_by_slot.has(slot):
		var h = arena.hero_by_slot[slot]
		return h.display_name if h.display_name != "" else h.unit_name
	return "?"


# -------------------------------------------------------------- command map

func _build_map():
	_map_back = ColorRect.new()
	_map_back.color = Color(0, 0, 0.02, 0.45)
	_map_back.position = Vector2(-3000, -3000)
	_map_back.size = Vector2(7280, 6720)
	_map_back.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_back.visible = false
	_map_back.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			toggle_map(false)
			_map_back.accept_event())
	add_child(_map_back)
	_map_panel = PanelContainer.new()
	_map_panel.set_anchors_preset(Control.PRESET_CENTER, true)
	_map_panel.anchor_left = 0.5
	_map_panel.anchor_right = 0.5
	_map_panel.anchor_top = 0.5
	_map_panel.anchor_bottom = 0.5
	_map_panel.offset_left = -480
	_map_panel.offset_right = 480
	_map_panel.offset_top = -330
	_map_panel.offset_bottom = 330
	_map_panel.visible = false
	add_child(_map_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_map_panel.add_child(vb)
	var head = HBoxContainer.new()
	vb.add_child(head)
	var title = Label.new()
	title.text = "战术地图 · 点击地图向 AI 队友发出指令"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_map_close = Button.new()
	_map_close.text = "✕ 关闭"
	_map_close.custom_minimum_size = Vector2(110, 40)
	_map_close.pressed.connect(func(): toggle_map(false))
	TouchMode.ensure_target(_map_close, 110.0, 48.0)
	head.add_child(_map_close)
	_map = Minimap.new()
	_map.setup(arena, true)
	_map.custom_minimum_size = Vector2(936, 520)
	_map.clicked.connect(_on_map_clicked)
	vb.add_child(_map)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	vb.add_child(row)
	for c in COMMANDS:
		var b = Button.new()
		b.text = c[1]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(100, 34)
		TouchMode.ensure_target(b, 100.0, 48.0)
		b.pressed.connect(_select_cmd.bind(c[0]))
		row.add_child(b)
		_cmd_buttons[c[0]] = b
	_map_hint = Label.new()
	_map_hint.add_theme_font_size_override("font_size", 15)
	_map_hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.85))
	_map_hint.text = "M / Esc / 返回键 / 点击空白处 / ✕ 关闭 · 选择指令后点击地图位置 · 也可在聊天中输入指令词（如“打巨兽”“撤退”）"
	vb.add_child(_map_hint)
	_select_cmd("attack")


func _select_cmd(c):
	_cmd = c
	for k in _cmd_buttons.keys():
		_cmd_buttons[k].button_pressed = k == c


func toggle_map(v = null):
	_map_panel.visible = (not _map_panel.visible) if v == null else v
	_map_back.visible = _map_panel.visible
	arena.sfx("click")


func is_chat_open():
	return _chat_input.visible


func is_map_open():
	return _map_panel.visible


## Sends the selected command at a world position (also used by the corner minimap).
func send_command(pos, cmd = ""):
	if cmd == "":
		cmd = _cmd
	var pl = arena.player
	if pl == null:
		return
	var lane = arena.geo.nearest_lane(pos) if arena.geo.dist_to_lanes(pos) < 14.0 else -1
	arena.add_ping(pos, cmd, pl.team, pl.slot)
	if cmd != "danger":
		arena.issue_command(pl.team, cmd, pos, pl.slot, lane)
	var names = {"attack": "进攻", "retreat": "撤退", "gather": "集合", "defend": "防守", "push": "推塔", "objective": "打目标", "farm": "发育", "danger": "小心"}
	arena.send_chat(pl.slot, "【信号】%s" % names.get(cmd, cmd), true)


func _on_map_clicked(pos, button):
	if button == MOUSE_BUTTON_LEFT:
		send_command(pos)


# --------------------------------------------------------------- scoreboard

const SB_W = [168, 124, 40, 120, 50, 60, 64, 183]
const SB_SPELL_W = 70     ## summoner spells column (both teams), between 位置 and 装备
const SB_RUNE_W = 34      ## 铭文徽记 badge column (MetaRuneBadge: effect gem shape, hover for the three gems)

signal inspect_requested(hero)
var force_scoreboard = false   ## tests / screenshots: keep the scoreboard open
var tip = null              ## HudTip shared with the HUD (item tooltips); set by Hud after setup
var _score_box = null
var _score_rows = []
var _score_foot = null
var _score_econ = null    ## 经济差 (ally minus enemy gold earned), right of the team totals
static var _lane_names := {}
var _score_was = false


func _build_scoreboard():
	_score_panel = PanelContainer.new()
	_score_panel.set_anchors_preset(Control.PRESET_CENTER, true)
	_score_panel.anchor_left = 0.5
	_score_panel.anchor_right = 0.5
	_score_panel.anchor_top = 0.5
	_score_panel.anchor_bottom = 0.5
	_score_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_score_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_score_panel.visible = false
	_score_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_score_panel)
	_score_box = VBoxContainer.new()
	_score_box.add_theme_constant_override("separation", 3)
	_score_panel.add_child(_score_box)
	_fps_label = Label.new()
	_fps_label.position = Vector2(10, 40)
	_fps_label.add_theme_font_size_override("font_size", 14)
	_fps_label.visible = false
	add_child(_fps_label)


func _sb_cell(text, col, w, fs = 16):
	var l = Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(w, 0)
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	return l


## Rebuilds the scoreboard rows (called when the panel opens); `_score_update` then refreshes values in place.
func _score_rebuild():
	if tip != null:
		tip.remove_regions_in(_score_box)
	for c in _score_box.get_children():
		_score_box.remove_child(c)
		c.queue_free()
	_score_rows.clear()
	var head = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var heads = ["英雄", "玩家", "等级", "击杀/死亡/助攻", "补刀", "金币", "位置", "装备"]
	for i in range(heads.size()):
		if i == 7:
			head.add_child(_sb_cell("召唤师技能", Color(0.95, 0.8, 0.45), SB_SPELL_W, 13))
			head.add_child(_sb_cell("铭文", Color(0.95, 0.8, 0.45), SB_RUNE_W, 13))
		head.add_child(_sb_cell(heads[i], Color(0.95, 0.8, 0.45), SB_W[i]))
	_score_box.add_child(head)
	for team in [arena.player_team, 1 - arena.player_team]:
		for h in arena.heroes:
			if h.team != team:
				continue
			var row = PanelContainer.new()
			row.mouse_filter = Control.MOUSE_FILTER_STOP
			row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var sb = StyleBoxFlat.new()
			sb.bg_color = Color(0.1, 0.075, 0.14, 0.0)
			sb.set_content_margin_all(2)
			sb.set_corner_radius_all(3)
			row.add_theme_stylebox_override("panel", sb)
			row.tooltip_text = "%s\n%s" % [str(h.hero_data.get("name", "")), str(h.hero_data.get("cls", ""))]
			row.mouse_entered.connect(func(): sb.bg_color = Color(0.25, 0.18, 0.1, 0.8))
			row.mouse_exited.connect(func(): sb.bg_color = Color(0.1, 0.075, 0.14, 0.0))
			row.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					inspect_requested.emit(h))
			var hb = HBoxContainer.new()
			hb.add_theme_constant_override("separation", 8)
			hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(hb)
			var first = HBoxContainer.new()
			first.add_theme_constant_override("separation", 4)
			first.custom_minimum_size = Vector2(SB_W[0], 0)
			first.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pic = TextureRect.new()
			pic.texture = load("res://assets/art/portrait_%s.png" % h.hero_data["id"])
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pic.custom_minimum_size = Vector2(28, 28)
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			first.add_child(pic)
			var cls = _sb_cell("", Color.WHITE, SB_W[0] - 32)
			first.add_child(cls)
			hb.add_child(first)
			var labels = [cls]
			for i in range(1, 7):
				var l = _sb_cell("", Color.WHITE, SB_W[i])
				hb.add_child(l)
				labels.append(l)
			hb.add_child(_sb_spells(h))
			var rb = MetaRuneBadge.from_unit(h, 28)
			rb.name = "RuneBadge"
			rb.custom_minimum_size = Vector2(SB_RUNE_W, 28)
			hb.add_child(rb)
			var items_row = HudItems.make_row(28, tip, arena.items_data)
			items_row.custom_minimum_size = Vector2(SB_W[7], 28)
			hb.add_child(items_row)
			_score_box.add_child(row)
			_score_rows.append({"hero": h, "labels": labels, "items": items_row, "sig": ""})
	var foot = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 28)
	_score_foot = Label.new()
	_score_foot.add_theme_font_size_override("font_size", 16)
	foot.add_child(_score_foot)
	_score_econ = Label.new()
	_score_econ.name = "Econ"
	_score_econ.add_theme_font_size_override("font_size", 16)
	_score_econ.tooltip_text = "我方全队获得的金币减去敌方全队获得的金币"
	_score_econ.mouse_filter = Control.MOUSE_FILTER_PASS
	foot.add_child(_score_econ)
	_score_box.add_child(foot)
	var hint = Label.new()
	hint.text = "点击一行可查看该英雄的装备、属性与技能（按住 %s 悬停场上英雄也可查看）" % Settings.key_name("inspect")
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.7, 0.66, 0.74))
	_score_box.add_child(hint)
	_score_update()


## Two small chips (icon in the spell's colour) with a tooltip naming both spells.
func _sb_spells(h):
	var box = HBoxContainer.new()
	box.name = "Spells"
	box.add_theme_constant_override("separation", 3)
	box.custom_minimum_size = Vector2(SB_SPELL_W, 28)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var names = []
	for sp in h.spells:
		var def = SummonerSpells.get_spell(sp["id"])
		names.append(str(def.get("name", "?")))
		var chip = PanelContainer.new()
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.03, 0.07, 0.95)
		var c = Color.from_string(str(def.get("color", "#cccccc")), Color(0.8, 0.8, 0.8))
		sb.border_color = c.darkened(0.2)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		chip.add_theme_stylebox_override("panel", sb)
		chip.custom_minimum_size = Vector2(26, 26)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l = Label.new()
		l.text = str(def.get("icon", "?"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", c)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(l)
		box.add_child(chip)
	box.tooltip_text = "召唤师技能：" + "、".join(names)
	return box


func _score_update():
	for r in _score_rows:
		var h = r["hero"]
		if not is_instance_valid(h):
			continue
		var ally = h.team == arena.player_team
		var col = Color(0.55, 0.85, 1.0) if ally else Color(1.0, 0.55, 0.5)
		if h.dead:
			col = col.darkened(0.5)
		var vals = [str(h.hero_data["name"]), h.display_name, str(h.level), "%d / %d / %d" % [h.stats["kills"], h.stats["deaths"], h.stats["assists"]],
			str(h.stats["minions"] + h.stats["monsters"]), str(int(h.gold)) if ally else "—",
			lane_label(h)]
		for i in range(7):
			r["labels"][i].text = vals[i]
			r["labels"][i].add_theme_color_override("font_color", col)
		var sig = ""
		for it in h.items:
			sig += str(it["id"]) + ","
		if sig != r["sig"]:
			r["sig"] = sig
			HudItems.set_row(r["items"], h.items)
	var me = arena.player_team
	var en = 1 - me
	_score_foot.text = "击杀 %d : %d     防御塔 %d : %d     祭坛 %d : %d     深渊巨兽 %d : %d     魔王 %d : %d" % [
		arena.team_kills[me], arena.team_kills[en], arena.team_towers[me], arena.team_towers[en], arena.team_altars[me], arena.team_altars[en],
		arena.team_dragons[me], arena.team_dragons[en], arena.team_bosses[me], arena.team_bosses[en]]
	var tg = arena.team_gold_totals()
	var diff = int(tg[me]) - int(tg[en])
	_score_econ.text = "经济 " + gold_diff_text(diff)
	_score_econ.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0) if diff > 0 else (Color(1.0, 0.55, 0.5) if diff < 0 else Color(0.85, 0.85, 0.9)))


## "+2.3k" / "-850" / "0": team gold difference as the scoreboard shows it (no per-hero enemy gold anywhere).
static func gold_diff_text(diff: int) -> String:
	var a = absi(diff)
	var sg = "+" if diff > 0 else ("-" if diff < 0 else "")
	if a >= 1000:
		return "%s%.1fk" % [sg, a / 1000.0]
	return "%s%d" % [sg, a]


## Position column: the lane the hero plays (深渊路 / 祭坛路 / 海潮路 / 拾荒者 / 守灯人, assets/data/role_names.json).
## Host: the AI / draft role; client: the lane the host synced with the hero's rune, else the roster lane.
static func lane_label(h) -> String:
	if _lane_names.is_empty():
		var d = GameData.load_json("res://assets/data/role_names.json")
		if d is Dictionary:
			_lane_names = d.get("lanes", {})
	var r = ""
	if h.has_meta("ai_role"):
		r = str(h.get_meta("ai_role"))
	if r == "" and "rune_info" in h and h.rune_info is Dictionary:
		r = str(h.rune_info.get("lane", ""))
	if r == "" and "brain" in h and h.brain is Dictionary:
		r = str(h.brain.get("role", ""))
	if r == "":
		r = str(h.hero_data.get("lane", ""))
	return str(_lane_names.get(r, {}).get("name", "—"))


# ------------------------------------------------------------------ per frame

func _process(delta):
	if arena == null or arena.player == null:
		return
	var pc = get_parent_control()
	var want = pc.size if pc != null else get_viewport_rect().size
	if size != want:
		size = want
	var held = _stack_top()
	if _banner_left > 0.0 and not held:
		_banner_left -= delta
		if _banner_left <= 0.0:
			var tw = create_tween()
			tw.tween_property(_banner_box, "modulate:a", 0.0, 0.25)
			if not _banner_queue.is_empty():
				var q = _banner_queue.pop_front()
				tw.tween_callback(_show_banner.bind(q[0], q[1], q[2], q[3]))
	var show_sb = (Input.is_key_pressed(Settings.key_for("scoreboard")) and not _chat_input.visible) or force_scoreboard
	_score_panel.visible = show_sb
	if show_sb:
		if not _score_was:
			_score_rebuild()
			_score_t = 0.4
		_score_t -= delta
		if _score_t <= 0.0:
			_score_t = 0.4
			_score_update()
	_score_was = show_sb
	_fps_label.visible = Settings.get_value("show_fps")
	if _fps_label.visible:
		_fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	var pl = arena.player
	var dead = pl.dead and not arena.finished
	_dead_overlay.visible = dead
	if dead:
		_dead_timer.text = "%d 秒后复活" % int(ceil(pl.respawn_left))
		var tgt = arena.camera_target()
		var nm = ""
		if tgt != null and tgt != pl:
			nm = tgt.display_name if tgt.display_name != "" else tgt.unit_name
		_dead_by.text = death_line(nm)
		_sync_dead_pics()
		_dead_by.visible = _dead_by.text != ""


func _unhandled_input(event):
	if arena == null:
		return
	if Settings.is_pressed(event, "map"):
		toggle_map()
		get_viewport().set_input_as_handled()
	elif _map_panel.visible and TouchMode.is_cancel_key(event):
		toggle_map(false)
		get_viewport().set_input_as_handled()
	elif Settings.is_pressed(event, "chat") and not _chat_input.visible:
		_open_chat()
		get_viewport().set_input_as_handled()
	elif Settings.is_pressed(event, "ping") and arena.player != null:
		var gp = arena.ground_point()
		if gp != null:
			send_command(gp, "danger")
		get_viewport().set_input_as_handled()
