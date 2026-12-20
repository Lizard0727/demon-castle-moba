class_name MetaMainMenu
extends MetaScreen
## Lobby (灯塔守夜, laid out like a MOBA client):
## - top bar: big 开始对战 button (opens the mode picker), nav (首页 / 英雄 / 铭文 / 战绩 / 个人资料 / 活动 / 信箱),
##   currencies, 更新 / 设置 / 退出, and the player block (avatar, name, level, rank) above the social column;
## - home: featured hero banner (rotating concept art), 夜之公告 cards, 今日轮换英雄 strip, 小提示;
## - right: 好友 column (presence list when a PresenceClient is given, 添加好友 opens the FriendsPanel), my friend code,
##   邀请 on each online friend (one click: creates a 组队 party and invites), the party box (members, 队长, 离开队伍);
## - mode picker overlay: 5v5 匹配 / 排位赛 / 练习模式 / 联机对战 (创建房间, 输入房间码加入).
## Background: the title screen's lighthouse scene, dimmed.

signal play_5v5
signal play_practice
signal play_online      ## kept for callers that open the 联机 screen directly
signal create_room      ## 联机对战 -> 创建房间 (mode picker)
signal join_room(code: String)   ## 联机对战 -> 输入房间码加入 (mode picker)
signal open_friends     ## 好友 (friend list / presence / invites, FriendsPanel)
signal invite_friend(fc: String)   ## 邀请 on a friend row: invite into my 组队 party (MetaFlow creates it if needed)
signal leave_party      ## 离开队伍 (party box)
signal play_ranked
signal open_heroes
signal open_history
signal open_profile
signal open_runes       ## 铭文徽记 (src/meta/screens/rune_screen.gd)
signal open_mailbox     ## 信箱 (Mailbox, docs/mailbox.md)
signal open_settings
signal open_events      ## 活动 hub (LiveEvents, docs/events.md)
signal open_update      ## 更新 screen (src/meta/screens/update_screen.gd)
signal quit_game

const TOP_H := 72.0
const MODE_ART := "res://assets/ui/modes/%s.png"
const SOCIAL_X := 1040.0

## Optional: live friend list in the social column (MetaFlow passes its PresenceClient).
var presence: PresenceClient = null
## Optional: the shared NetSession; while it is a 组队 party the column shows the party and the mode cards start a
## party queue (leader) or wait for the leader (members).
var party: NetSession = null

var _name_label: Label
var _level_label: Label
var _xp_bar: ProgressBar
var _xp_text: Label
var _gold_label: Label
var _essence_label: Label
var _avatar_label: Label
var _art_a: TextureRect
var _art_b: TextureRect
var _art_ids: Array = []
var _art_idx: int = 0
var _art_front_is_a: bool = true
var _feat_name: Label
var _feat_cls: Label
var _feat_lore: Label
var _feat_dots: HBoxContainer
var _feat_box: Control
var _rot_portraits: Array = []
var _rot_idx: int = 0
var _tip_label: Label
var _tip_idx: int = 0
var _rank_chip: MetaRankChip
var _rank_label: Label
var _ranked_btn: MetaButton
var _ranked_title: Label
var _mail_btn: Button
var _mail_badge: PanelContainer
var _mail_badge_label: Label
var _update_dot: PanelContainer
var _event_btn: Button
var _event_dot: PanelContainer
var _friend_list: VBoxContainer
var _friend_count: Label
var _my_code_label: Label
var _party_box: VBoxContainer
var _party_hint: Label
var _play5_btn: MetaButton
var _practice_btn: MetaButton
var _online_ctrls: Array = []
var _invited: Dictionary = {}      ## fc -> msec of the last 邀请 (button shows 已邀请 for a while)
var _modes: Control
var _code_edit: LineEdit
var _code_err: Label
var _home: Control


func _build() -> void:
	var bg = LighthouseScene.new()
	bg.dim = 0.42
	bg.castle_x = 720.0
	bg.lightning_every = Vector2(14.0, 24.0)
	add_child(bg)
	_home = Control.new()
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(_home)
	add_child(_home)
	_build_featured()
	_build_news()
	_build_rotation()
	_build_tip()
	_build_social()
	_build_top_bar()
	_build_modes()
	_build_version()
	refresh()
	if profile != null:
		profile.changed.connect(refresh)   # new mail (remote fetch) updates the 信箱 badge
	if presence != null:
		presence.changed.connect(_refresh_friends)
	if party != null:
		party.roster_changed.connect(_refresh_party)
		party.party_changed.connect(_refresh_party)
	_refresh_friends()
	_refresh_party()
	var tw = create_tween().set_loops()
	tw.tween_interval(7.0)
	tw.tween_callback(_cycle_art)
	var tw2 = create_tween().set_loops()
	tw2.tween_interval(2.2)
	tw2.tween_callback(_cycle_rotation)
	var tw3 = create_tween().set_loops()
	tw3.tween_interval(6.5)
	tw3.tween_callback(_cycle_tip)
	_intro()
	if profile != null and not profile.ranked_pending_season().is_empty():
		_show_season_summary.call_deferred(profile.ranked_pending_season())


func _intro() -> void:
	_home.modulate.a = 0.0
	_home.position.y = 10
	var tw = create_tween().set_parallel()
	tw.tween_property(_home, "modulate:a", 1.0, 0.45).set_delay(0.1)
	tw.tween_property(_home, "position:y", 0.0, 0.5).set_delay(0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Re-reads the profile into the player block, ranked, badges.
func refresh() -> void:
	if profile == null:
		return
	var nm = profile.account_name()
	_name_label.text = nm
	_avatar_label.text = nm.substr(0, 1) if nm != "" else "魔"
	var lp = profile.level_progress(profile.xp_total())
	_level_label.text = "Lv.%d" % int(lp["level"])
	_xp_bar.value = float(lp["frac"])
	_xp_text.text = "%d / %d" % [int(lp["into"]), int(lp["need"])] if int(lp["need"]) > 0 else "满级"
	_gold_label.text = str(profile.gold())
	_essence_label.text = str(profile.essence())
	_refresh_ranked()
	_refresh_mail()
	_refresh_events()


# ----------------------------------------------------------------------------- panels

func _panel(rect: Rect2, alpha: float = 0.86) -> PanelContainer:
	var p = MetaUI.panel(Color(0.04, 0.035, 0.07, alpha), Color(0.42, 0.33, 0.21, 0.9), 1, 3, 12)
	p.position = rect.position
	p.size = rect.size
	p.custom_minimum_size = rect.size
	_home.add_child(p)
	return p


func _heading(text: String, size: int = 18) -> Label:
	return MetaUI.label(text, size, MetaUI.GOLD_HI)


# ----------------------------------------------------------------------------- top bar

func _build_top_bar() -> void:
	var bar = ColorRect.new()
	bar.color = Color(0.025, 0.02, 0.045, 0.94)
	bar.position = Vector2.ZERO
	bar.size = Vector2(1280, TOP_H)
	bar.anchor_right = 1.0
	add_child(bar)
	var line = ColorRect.new()
	line.color = Color(0.62, 0.48, 0.27, 0.85)
	line.anchor_right = 1.0
	line.offset_top = TOP_H - 1
	line.offset_bottom = TOP_H
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(line)
	# 开始对战
	var play = MetaButton.new("开始对战", MetaButton.Kind.PRIMARY, Vector2(176, 48))
	play.name = "PlayButton"
	play.position = Vector2(16, 12)
	play.size = play.custom_minimum_size
	play.hover_sound = true
	play.pressed.connect(toggle_modes)
	add_child(play)
	# nav
	var nav = MetaUI.hbox(2)
	nav.position = Vector2(208, 0)
	nav.size = Vector2(450, TOP_H)
	add_child(nav)
	nav.add_child(_nav_button("首页", true, func(): close_modes()))
	nav.add_child(_nav_button("英雄", false, func(): open_heroes.emit()))
	nav.add_child(_nav_button("铭文", false, func(): open_runes.emit()))
	nav.add_child(_nav_button("战绩", false, func(): open_history.emit()))
	nav.add_child(_nav_button("个人资料", false, func(): open_profile.emit()))
	_event_btn = _nav_button("活动", false, func(): open_events.emit())
	_event_btn.name = "EventButton"
	nav.add_child(_event_btn)
	_event_dot = _dot(_event_btn, "EventDot", 12, -10, 18)
	_mail_btn = _nav_button("信箱", false, func(): open_mailbox.emit())
	_mail_btn.name = "MailButton"
	nav.add_child(_mail_btn)
	_mail_badge = MetaUI.panel(Color(0.85, 0.2, 0.25), Color(1, 0.85, 0.8), 1, 10, 0)
	_mail_badge.name = "MailBadge"
	_mail_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mail_badge.custom_minimum_size = Vector2(20, 20)
	_mail_badge.anchor_left = 1.0
	_mail_badge.anchor_right = 1.0
	_mail_badge.offset_left = -16
	_mail_badge.offset_top = 12
	_mail_badge.offset_right = 4
	_mail_badge.offset_bottom = 32
	_mail_btn.add_child(_mail_badge)
	_mail_badge_label = MetaUI.label("0", 13, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER)
	_mail_badge_label.name = "MailBadgeCount"
	_mail_badge.add_child(_mail_badge_label)
	# currencies + small buttons
	var right = MetaUI.hbox(10)
	right.alignment = BoxContainer.ALIGNMENT_END
	right.position = Vector2(660, 0)
	right.size = Vector2(SOCIAL_X - 12 - 660, TOP_H)
	add_child(right)
	var g = make_currency("gold", 0)
	_gold_label = g["label"]
	(g["box"] as Control).tooltip_text = "旧印：解锁英雄"
	right.add_child(g["box"])
	var e = make_currency("essence", 0)
	_essence_label = e["label"]
	(e["box"] as Control).tooltip_text = "精粹：换铭文经验"
	right.add_child(e["box"])
	right.add_child(_vline(36))
	var up = _small_button("更新", func(): open_update.emit())
	up.name = "UpdateButton"
	right.add_child(up)
	_update_dot = _dot(up, "UpdateDot", 12, 4, 8)
	refresh_update_dot()
	right.add_child(_small_button("设置", func(): open_settings.emit()))
	if not (TouchMode.is_mobile_os() or OS.has_feature("web")):   # phones / browsers have no "quit"
		right.add_child(_small_button("退出", func(): quit_game.emit()))
	_build_player_block()


## Text-only nav entry with a gold underline when active or hovered.
func _nav_button(text: String, active: bool, cb: Callable) -> Button:
	var b = Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(60 if text.length() <= 2 else 92, TOP_H)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", MetaUI.CREAM if active else Color(0.72, 0.65, 0.56))
	b.add_theme_color_override("font_hover_color", Color(1, 0.94, 0.78))
	b.add_theme_color_override("font_pressed_color", MetaUI.GOLD_HI)
	b.set_meta("active", active)
	b.draw.connect(func():
		var on = bool(b.get_meta("active")) or b.is_hovered()
		if on:
			var w = 28.0 if not bool(b.get_meta("active")) else 40.0
			var y = b.size.y - 10
			b.draw_line(Vector2((b.size.x - w) * 0.5, y), Vector2((b.size.x + w) * 0.5, y), MetaUI.GOLD_HI, 2.0))
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	b.pressed.connect(func():
		MetaUI.sfx("click")
		cb.call())
	return b


func _small_button(text: String, cb: Callable) -> Button:
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(52, 40)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	TouchMode.ensure_target(b, 52.0)   # phones: 48 tall
	b.add_theme_stylebox_override("normal", MetaUI.box(Color(0.07, 0.055, 0.1, 0.9), Color(0.36, 0.29, 0.2), 1, 3, 6))
	b.add_theme_stylebox_override("hover", MetaUI.box(Color(0.15, 0.11, 0.2), MetaUI.GOLD_HI, 1, 3, 6))
	b.add_theme_stylebox_override("pressed", MetaUI.box(Color(0.1, 0.07, 0.14), MetaUI.GOLD, 1, 3, 6))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color(0.82, 0.75, 0.64))
	b.add_theme_color_override("font_hover_color", Color(1, 0.94, 0.78))
	b.pressed.connect(func():
		MetaUI.sfx("click")
		cb.call())
	return b


func _dot(host: Control, nm: String, sz: int, top: int, right_in: int) -> PanelContainer:
	var d = MetaUI.panel(Color(0.9, 0.18, 0.22), Color(1, 0.85, 0.8), 1, int(sz / 2.0), 0)
	d.name = nm
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.custom_minimum_size = Vector2(sz, sz)
	d.anchor_left = 1.0
	d.anchor_right = 1.0
	d.offset_left = -right_in - sz * 0.5
	d.offset_right = -right_in + sz * 0.5
	d.offset_top = top if top >= 0 else 20
	d.offset_bottom = d.offset_top + sz
	host.add_child(d)
	return d


func _vline(h: float) -> Control:
	var c = ColorRect.new()
	c.color = Color(0.42, 0.33, 0.21, 0.7)
	c.custom_minimum_size = Vector2(1, h)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


## Avatar, name, level + XP and rank, above the social column.
func _build_player_block() -> void:
	var blk = Control.new()
	blk.position = Vector2(SOCIAL_X, 0)
	blk.size = Vector2(1280 - SOCIAL_X, TOP_H)
	add_child(blk)
	var sep = ColorRect.new()
	sep.color = Color(0.42, 0.33, 0.21, 0.8)
	sep.position = Vector2(0, 10)
	sep.size = Vector2(1, TOP_H - 20)
	blk.add_child(sep)
	var av = Control.new()
	av.position = Vector2(14, 10)
	av.size = Vector2(52, 52)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.draw.connect(func():
		var c = av.size * 0.5
		av.draw_circle(c, 25, Color(0.16, 0.1, 0.22))
		av.draw_arc(c, 25, 0, TAU, 48, MetaUI.GOLD, 2.0, true)
		av.draw_arc(c, 21, 0, TAU, 48, Color(0.42, 0.33, 0.21, 0.8), 1.0, true))
	blk.add_child(av)
	_avatar_label = MetaUI.label("魔", 22, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_avatar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_avatar_label.position = Vector2.ZERO
	_avatar_label.size = av.size
	av.add_child(_avatar_label)
	var col = MetaUI.vbox(2)
	col.position = Vector2(76, 8)
	col.size = Vector2(108, 56)
	blk.add_child(col)
	_name_label = MetaUI.label("", 16, MetaUI.CREAM)
	_name_label.clip_text = true
	_name_label.custom_minimum_size = Vector2(108, 0)
	col.add_child(_name_label)
	var sub = MetaUI.hbox(6)
	col.add_child(sub)
	_level_label = MetaUI.label("Lv.1", 13, MetaUI.GOLD_HI)
	sub.add_child(_level_label)
	_xp_text = MetaUI.label("", 11, MetaUI.DIM)
	sub.add_child(_xp_text)
	_xp_bar = MetaUI.bar(MetaUI.GOLD, 4)
	_xp_bar.custom_minimum_size = Vector2(104, 4)
	col.add_child(_xp_bar)
	_rank_label = MetaUI.label("", 12, MetaUI.GOLD)
	_rank_label.clip_text = true
	_rank_label.custom_minimum_size = Vector2(108, 0)
	col.add_child(_rank_label)
	col.move_child(_rank_label, 1)
	# badge only: the tier title sits under the name
	_rank_chip = MetaRankChip.new(40.0, 14)
	_rank_chip.sub.visible = false
	_rank_chip.title.visible = false
	_rank_chip.stars.visible = false
	_rank_chip.set_state(profile.ranked_state() if profile != null else Ranked.default_state(1))
	_rank_chip.position = Vector2(190, 14)
	_rank_chip.tooltip_text = "排位段位"
	blk.add_child(_rank_chip)


# ----------------------------------------------------------------------------- home

## Featured hero: concept art on the right half, name / class / lore on the left, 查看英雄.
func _build_featured() -> void:
	var r = Rect2(20, TOP_H + 16, 680, 400)
	var p = _panel(r, 0.9)
	p.clip_contents = true
	_feat_box = p
	var inner = Control.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(inner)
	for h in MetaData.heroes():
		if MetaUI.concept(str(h["id"])) != null:
			_art_ids.append(str(h["id"]))
	_art_ids.shuffle()
	_art_a = _make_art_rect(inner)
	_art_b = _make_art_rect(inner)
	_art_b.modulate.a = 0.0
	# left side shade so the text stays readable over the art edge
	var shade = TextureRect.new()
	var grad = Gradient.new()
	grad.set_color(0, Color(0.03, 0.025, 0.055, 0.95))
	grad.set_color(1, Color(0.03, 0.025, 0.055, 0.0))
	var gt = GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.45, 0)
	gt.fill_to = Vector2(0.72, 0)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.position = Vector2(-12, -12)
	shade.size = r.size
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(shade)
	var v = MetaUI.vbox(8)
	v.position = Vector2(20, 26)
	v.size = Vector2(330, 340)
	inner.add_child(v)
	v.add_child(MetaUI.label("本周推荐英雄", 15, MetaUI.GOLD))
	_feat_name = MetaUI.label("", 40, Color(1.0, 0.9, 0.66))
	_feat_name.add_theme_color_override("font_outline_color", Color(0.12, 0.04, 0.16, 0.95))
	_feat_name.add_theme_constant_override("outline_size", 8)
	v.add_child(_feat_name)
	_feat_cls = MetaUI.label("", 17, Color(0.82, 0.74, 0.62))
	v.add_child(_feat_cls)
	var ln = ColorRect.new()
	ln.color = Color(0.62, 0.48, 0.27, 0.8)
	ln.custom_minimum_size = Vector2(120, 1)
	ln.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(ln)
	_feat_lore = MetaUI.label("", 15, Color(0.86, 0.8, 0.72))
	_feat_lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feat_lore.custom_minimum_size = Vector2(320, 0)
	_feat_lore.max_lines_visible = 5
	v.add_child(_feat_lore)
	v.add_child(MetaUI.spacer(false))
	var row = MetaUI.hbox(14)
	v.add_child(row)
	var see = MetaButton.new("查看英雄", MetaButton.Kind.NORMAL, Vector2(132, 42))
	see.name = "FeaturedHeroButton"
	see.pressed.connect(func(): open_heroes.emit())
	row.add_child(see)
	_feat_dots = MetaUI.hbox(6)
	_feat_dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_feat_dots)
	if not _art_ids.is_empty():
		_set_art(_art_a, _art_ids[0])
		_art_a.modulate.a = 0.0
		var tw = create_tween()
		tw.tween_property(_art_a, "modulate:a", 1.0, 1.2)
		_set_feature_text(_art_ids[0])
	_refresh_dots()


func _make_art_rect(host: Control) -> TextureRect:
	var r = TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.position = Vector2(338, -12)
	r.size = Vector2(342, 400)
	var m = ShaderMaterial.new()
	m.shader = load("res://assets/shaders/ui_feather.gdshader")
	r.material = m
	host.add_child(r)
	return r


func _set_art(rect: TextureRect, id: String) -> void:
	rect.texture = MetaUI.concept(id)


func _set_feature_text(id: String) -> void:
	var h = MetaData.hero(id)
	_feat_name.text = str(h.get("name", ""))
	var bits = [str(h.get("cls", "")), str(h.get("role", ""))].filter(func(s): return s != "")
	_feat_cls.text = "  ·  ".join(bits)
	_feat_lore.text = str(h.get("lore", ""))


func _refresh_dots() -> void:
	if _feat_dots == null:
		return
	for c in _feat_dots.get_children():
		c.queue_free()
	var n = mini(_art_ids.size(), 6)
	for i in range(n):
		var d = ColorRect.new()
		var on = i == _art_idx % maxi(n, 1)
		d.color = MetaUI.GOLD_HI if on else Color(0.45, 0.37, 0.27, 0.8)
		d.custom_minimum_size = Vector2(18 if on else 8, 3)
		d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_feat_dots.add_child(d)


func _cycle_art() -> void:
	if _art_ids.size() < 2:
		return
	_art_idx = (_art_idx + 1) % _art_ids.size()
	var front = _art_a if _art_front_is_a else _art_b
	var back = _art_b if _art_front_is_a else _art_a
	_set_art(back, _art_ids[_art_idx])
	back.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(front, "modulate:a", 0.0, 1.2)
	tw.parallel().tween_property(back, "modulate:a", 1.0, 1.2)
	_art_front_is_a = not _art_front_is_a
	var id = _art_ids[_art_idx]
	var texts: Array[Control] = [_feat_name, _feat_cls, _feat_lore]
	var tt = create_tween()
	for t in texts:
		tt.parallel().tween_property(t, "modulate:a", 0.0, 0.4)
	tt.tween_callback(func():
		_set_feature_text(id)
		_refresh_dots())
	for t in texts:
		tt.parallel().tween_property(t, "modulate:a", 1.0, 0.5)


## 夜之公告: one card per news entry (title + first line), right of the banner.
func _build_news() -> void:
	var x = 716.0
	var y = TOP_H + 16
	var head = _heading("夜之公告")
	head.position = Vector2(x + 2, y - 2)
	_home.add_child(head)
	y += 32
	var news: Array = MetaData.config().get("news", [])
	var n = maxi(news.size(), 1)
	var h_each = (400.0 - 32.0 - 10.0 * (n - 1)) / float(n)
	for item in news:
		var p = _panel(Rect2(x, y, 308, h_each))
		var v = MetaUI.vbox(6)
		p.add_child(v)
		v.add_child(MetaUI.label(str(item.get("title", "")), 17, MetaUI.GOLD))
		var lines: Array = item.get("lines", [])
		var body = "\n".join(lines.slice(0, 3))
		var l = MetaUI.label(body, 13, Color(0.84, 0.78, 0.7))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(282, 0)
		l.max_lines_visible = int((h_each - 52.0) / 19.0)
		v.add_child(l)
		y += h_each + 10.0


func _build_rotation() -> void:
	var p = _panel(Rect2(20, TOP_H + 432, 680, 200))
	var v = MetaUI.vbox(10)
	p.add_child(v)
	var hr = MetaUI.hbox(10)
	v.add_child(hr)
	hr.add_child(_heading("今日轮换英雄"))
	hr.add_child(MetaUI.label("免费试用", 14, MetaUI.DIM))
	var row = MetaUI.hbox(16)
	v.add_child(row)
	for id in MetaData.free_rotation_ids():
		var cell = MetaUI.vbox(4)
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		var pt = MetaPortrait.new(str(id), Vector2(84, 84))
		cell.add_child(pt)
		var nm = MetaUI.label(MetaData.hero_short_name(str(id)), 13, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
		nm.custom_minimum_size = Vector2(84, 0)
		cell.add_child(nm)
		row.add_child(cell)
		_rot_portraits.append(pt)
	if not _rot_portraits.is_empty():
		_rot_portraits[0].selected = true


func _cycle_rotation() -> void:
	if _rot_portraits.is_empty():
		return
	_rot_portraits[_rot_idx].selected = false
	_rot_portraits[_rot_idx].queue_redraw()
	_rot_idx = (_rot_idx + 1) % _rot_portraits.size()
	_rot_portraits[_rot_idx].selected = true
	_rot_portraits[_rot_idx].queue_redraw()
	var pt: Control = _rot_portraits[_rot_idx]
	pt.pivot_offset = pt.size * 0.5
	var tw = create_tween()
	tw.tween_property(pt, "scale", Vector2(1.08, 1.08), 0.15)
	tw.tween_property(pt, "scale", Vector2.ONE, 0.25)


func _build_tip() -> void:
	var p = _panel(Rect2(716, TOP_H + 432, 308, 200))
	var v = MetaUI.vbox(8)
	p.add_child(v)
	v.add_child(_heading("小提示"))
	_tip_label = MetaUI.label("", 15, MetaUI.CREAM)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.custom_minimum_size = Vector2(282, 0)
	v.add_child(_tip_label)
	var tips = MetaData.config().get("tips", [])
	if not tips.is_empty():
		_tip_idx = randi() % tips.size()
		_tip_label.text = tip_text(_tip_idx)


## Tip `i` with its key placeholders filled (MetaData.tip).
static func tip_text(i: int) -> String:
	return MetaData.tip(i)


func _cycle_tip() -> void:
	var tips = MetaData.config().get("tips", [])
	if tips.is_empty():
		return
	_tip_idx = (_tip_idx + 1) % tips.size()
	var tw = create_tween()
	tw.tween_property(_tip_label, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): _tip_label.text = tip_text(_tip_idx))
	tw.tween_property(_tip_label, "modulate:a", 1.0, 0.3)


# ----------------------------------------------------------------------------- social column

func _build_social() -> void:
	var col = ColorRect.new()
	col.color = Color(0.025, 0.02, 0.045, 0.9)
	col.position = Vector2(SOCIAL_X, TOP_H)
	col.size = Vector2(1280 - SOCIAL_X, 720 - TOP_H)
	col.anchor_bottom = 1.0
	col.offset_bottom = 0
	add_child(col)
	var edge = ColorRect.new()
	edge.color = Color(0.42, 0.33, 0.21, 0.8)
	edge.size = Vector2(1, 720 - TOP_H)
	edge.anchor_bottom = 1.0
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(edge)
	var v = MetaUI.vbox(10)
	v.position = Vector2(16, 14)
	v.size = Vector2(1280 - SOCIAL_X - 32, 720 - TOP_H - 28)
	col.add_child(v)
	var head = MetaUI.hbox(8)
	v.add_child(head)
	head.add_child(_heading("好友"))
	_friend_count = MetaUI.label("", 14, MetaUI.DIM)
	_friend_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_friend_count)
	head.add_child(MetaUI.spacer())
	var add = _small_button("添加", func(): open_friends.emit())
	add.name = "AddFriendButton"
	head.add_child(add)
	_my_code_label = MetaUI.label("", 13, MetaUI.DIM)
	_my_code_label.name = "LobbyMyCode"
	_my_code_label.tooltip_text = "把好友码发给朋友，朋友在「添加」里输入就能加你"
	_my_code_label.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(_my_code_label)
	_party_box = MetaUI.vbox(4)
	_party_box.name = "PartyBox"
	v.add_child(_party_box)
	v.add_child(MetaUI.hsep(Color(0.42, 0.33, 0.21, 0.8)))
	var sc = ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_friend_list = MetaUI.vbox(6)
	_friend_list.name = "LobbyFriendList"
	_friend_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_friend_list)
	var all = MetaButton.new("好友与邀请", MetaButton.Kind.NORMAL, Vector2(0, 42))
	all.name = "FriendsButton"
	all.pressed.connect(func(): open_friends.emit())
	v.add_child(all)


func _refresh_friends() -> void:
	if _friend_list == null:
		return
	for c in _friend_list.get_children():
		_friend_list.remove_child(c)
		c.queue_free()
	if _my_code_label != null:
		_my_code_label.text = "我的好友码  %s" % presence.store.my_code if presence != null and presence.store != null else ""
	var friends: Array = presence.store.friends if presence != null and presence.store != null else []
	var online = 0
	var rows: Array = []
	for f in friends:
		var fc = str(f.get("fc", ""))
		var st = presence.status_of(fc)
		var on = bool(st.get("on", false))
		if on:
			online += 1
		rows.append({"fc": fc, "name": str(f.get("name", "")) if str(f.get("name", "")) != "" else fc, "on": on, "st": str(st.get("st", "off")),
			"room": str(st.get("room", ""))})
	rows.sort_custom(func(a, b): return int(a["on"]) > int(b["on"]))
	_friend_count.text = "%d / %d 在线" % [online, friends.size()] if not friends.is_empty() else ""
	if rows.is_empty():
		var e = MetaUI.label("还没有好友。点「添加」，输入朋友的好友码。", 14, MetaUI.DIM)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		e.custom_minimum_size = Vector2(200, 0)
		_friend_list.add_child(e)
		return
	var names = {"menu": "在大厅", "party": "组队中", "game": "对战中", "room": "组队中", "match": "对战中", "off": "离线"}
	var my_room = party.room_code if party != null and party.in_party() else ""
	for r in rows:
		var row = MetaUI.hbox(8)
		row.name = "LobbyFriend_" + str(r["fc"])
		var dot = Control.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var c = MetaUI.GREEN if bool(r["on"]) else Color(0.4, 0.37, 0.35)
		dot.draw.connect(func(): dot.draw_circle(Vector2(5, 5), 4, c))
		row.add_child(dot)
		var cv = MetaUI.vbox(0)
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nl = MetaUI.label(str(r["name"]), 15, MetaUI.CREAM if bool(r["on"]) else MetaUI.DIM)
		nl.clip_text = true                       # long names never run under the 邀请 button
		nl.custom_minimum_size = Vector2(60, 0)
		cv.add_child(nl)
		var teammate = my_room != "" and str(r["room"]) == my_room
		var stl = MetaUI.label("队友" if teammate else (str(names.get(r["st"], "在线")) if bool(r["on"]) else "离线"), 12, MetaUI.GREEN if bool(r["on"]) else Color(0.48, 0.44, 0.4))
		stl.clip_text = true
		cv.add_child(stl)
		row.add_child(cv)
		if bool(r["on"]) and presence.online and not teammate and str(r["st"]) != "game":
			var fc = str(r["fc"])
			var recent = Time.get_ticks_msec() - int(_invited.get(fc, -100000)) < 30000
			var ib = _small_button("已邀请" if recent else "邀请", func(): _on_invite_pressed(fc))
			ib.name = "InviteFriend_" + fc
			ib.disabled = recent
			ib.tooltip_text = "邀请 %s 加入你的队伍，一起匹配或排位" % str(r["name"])
			row.add_child(ib)
		_friend_list.add_child(row)


func _on_invite_pressed(fc: String) -> void:
	_invited[fc] = Time.get_ticks_msec()
	invite_friend.emit(fc)
	_refresh_friends()


# ----------------------------------------------------------------------------- party (组队)

func in_party() -> bool:
	return party != null and party.in_party()


func _party_leader() -> bool:
	return in_party() and party.is_host()


## Members other than me (0 = alone in my own party).
func _party_others() -> int:
	return party.human_count() - 1 if in_party() else 0


func _refresh_party() -> void:
	if _party_box == null:
		return
	for c in _party_box.get_children():
		_party_box.remove_child(c)
		c.queue_free()
	var creating = party != null and party.party_creating()
	if in_party() or creating:
		var head = MetaUI.hbox(6)
		_party_box.add_child(head)
		var n = maxi(1, party.human_count())
		head.add_child(MetaUI.label("队伍  %d / %d" % [n, NetSession.PARTY_MAX], 16, MetaUI.GOLD_HI))
		head.add_child(MetaUI.spacer())
		var lv = _small_button("离开", func(): leave_party.emit())
		lv.name = "LeavePartyButton"
		lv.tooltip_text = "离开队伍" if not party.is_host() else "解散队伍"
		head.add_child(lv)
		var ms: Array = party.humans()
		if ms.is_empty() and creating:
			ms = [{"name": profile.account_name() if profile != null else party.my_name, "peer": 1, "slot": 0}]
		for e in ms:
			var row = MetaUI.hbox(6)
			row.name = "PartyMember_%d" % int(e.get("slot", 0))
			var tag = MetaUI.label("队长" if int(e["peer"]) == 1 else "队员", 11, MetaUI.GOLD if int(e["peer"]) == 1 else MetaUI.DIM)
			tag.custom_minimum_size = Vector2(28, 0)
			row.add_child(tag)
			var me = int(e.get("slot", 0)) == party.my_slot or creating
			var nl = MetaUI.label(str(e["name"]) + ("（你）" if me else ""), 14, MetaUI.GOLD_HI if me else MetaUI.CREAM)
			nl.clip_text = true
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(nl)
			_party_box.add_child(row)
		var ph = str(party.party_info.get("phase", "idle"))
		var txt = ""
		if creating:
			txt = "正在创建队伍 …"
		elif ph == "game":
			txt = "队伍对局中 / 结算中"
		elif party.is_host():
			txt = "点「开始对战」选匹配或排位，全队一起进。" if n > 1 else "等待好友接受邀请 …"
		else:
			txt = "等待队长开始匹配"
		var hl = MetaUI.label(txt, 12, MetaUI.DIM)
		hl.name = "PartyHint"
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hl.custom_minimum_size = Vector2(200, 0)
		_party_box.add_child(hl)
	_refresh_mode_buttons()
	_refresh_friends()


## Mode cards while in a party: leader -> 组队匹配 / 组队排位; members wait; practice and custom rooms need leaving first.
func _refresh_mode_buttons() -> void:
	if _play5_btn == null:
		return
	var member = in_party() and not party.is_host()
	var group = _party_leader() and _party_others() > 0
	_play5_btn.text = "等待队长" if member else ("组队匹配" if group else "开始匹配")
	_play5_btn.disabled = member
	if _ranked_btn != null and (member or group) and bool(profile.ranked_gate()["ok"] if profile != null else true):
		_ranked_btn.text = "等待队长" if member else "组队排位"
	if _ranked_btn != null:
		_ranked_btn.disabled = member
	var busy = in_party() and (member or group)
	if _practice_btn != null:
		_practice_btn.disabled = busy
		_practice_btn.tooltip_text = "组队中不能练习（先离开队伍）" if busy else ""
	for c in _online_ctrls:
		if c is BaseButton:
			(c as BaseButton).disabled = busy
		elif c is LineEdit:
			(c as LineEdit).editable = not busy
	if _party_hint != null:
		_party_hint.visible = in_party()
		_party_hint.text = ("队员在等待队长选择模式。" if member else "组队中：开始匹配或排位后，队伍里的玩家都在同一边，其余位置由匹配到的玩家补齐。") if in_party() else ""


# ----------------------------------------------------------------------------- mode picker

func _build_modes() -> void:
	_modes = Control.new()
	_modes.name = "ModePicker"
	_modes.position = Vector2(0, TOP_H)
	_modes.size = Vector2(SOCIAL_X, 720 - TOP_H)
	_modes.mouse_filter = Control.MOUSE_FILTER_STOP
	_modes.visible = false
	add_child(_modes)
	var dimr = ColorRect.new()
	dimr.color = Color(0.01, 0.008, 0.02, 0.95)
	MetaUI.fill(dimr)
	dimr.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			close_modes())
	_modes.add_child(dimr)
	var title = MetaUI.label("选择模式", 28, MetaUI.GOLD_HI)
	title.position = Vector2(40, 30)
	_modes.add_child(title)
	_party_hint = MetaUI.label("", 15, MetaUI.GREEN)
	_party_hint.name = "PartyModeHint"
	_party_hint.position = Vector2(200, 40)
	_party_hint.size = Vector2(SOCIAL_X - 320, 24)
	_party_hint.clip_text = true
	_party_hint.visible = false
	_modes.add_child(_party_hint)
	var close = _small_button("关闭", close_modes)
	close.position = Vector2(SOCIAL_X - 92, 32)
	_modes.add_child(close)
	var specs = [
		{"title": "5v5 匹配", "art": "mode_5v5", "desc": "和 AI 队友一起推塔，打碎对面的水晶。", "btn": "开始匹配", "cb": func(): _pick(play_5v5)},
		{"title": "排位赛", "art": "mode_ranked", "desc": "对战 AI，赢了升星晋级，赛季结束领奖励。", "ranked": true},
		{"title": "练习模式", "art": "mode_practice", "desc": "自由试英雄和技能，不计战绩。", "btn": "开始练习", "cb": func(): _pick(play_practice)},
		{"title": "联机对战", "art": "mode_online", "desc": "和朋友一起玩。创建房间后把房间码发给朋友。", "online": true},
	]
	var x = 40.0
	for i in range(specs.size()):
		var sp: Dictionary = specs[i]
		var card = _mode_card(sp)
		card.position = Vector2(x, 90)
		_modes.add_child(card)
		x += 240.0


func _mode_card(sp: Dictionary) -> Control:
	var card = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.98), Color(0.55, 0.43, 0.27), 1, 3, 0)
	card.custom_minimum_size = Vector2(224, 470)
	card.size = card.custom_minimum_size
	card.clip_contents = true
	var v = MetaUI.vbox(10)
	card.add_child(v)
	var art = TextureRect.new()
	art.custom_minimum_size = Vector2(224, 180)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture = MetaUI.tex(MODE_ART % str(sp["art"]))   # painted scenes, not hero art
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art)
	var body = MarginContainer.new()
	for side in ["left", "right"]:
		body.add_theme_constant_override("margin_" + side, 16)
	body.add_theme_constant_override("margin_bottom", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var bv = MetaUI.vbox(10)
	body.add_child(bv)
	bv.add_child(MetaUI.label(str(sp["title"]), 22, Color(1.0, 0.9, 0.66)))
	var d = MetaUI.label(str(sp["desc"]), 14, Color(0.8, 0.74, 0.66))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(192, 0)
	bv.add_child(d)
	if sp.get("ranked", false):
		_ranked_title = MetaUI.label("", 15, MetaUI.GOLD)
		bv.add_child(_ranked_title)
	bv.add_child(MetaUI.spacer(false))
	(bv.get_child(bv.get_child_count() - 1) as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	if sp.get("ranked", false):
		_ranked_btn = MetaButton.new("开始排位", MetaButton.Kind.PRIMARY, Vector2(192, 46))
		_ranked_btn.name = "RankedButton"
		_ranked_btn.pressed.connect(_on_ranked_pressed)
		bv.add_child(_ranked_btn)
	elif sp.get("online", false):
		var cr = MetaButton.new("创建房间", MetaButton.Kind.PRIMARY, Vector2(192, 46))
		cr.name = "CreateRoomButton"
		_online_ctrls.append(cr)
		cr.pressed.connect(func():
			close_modes()
			create_room.emit())
		bv.add_child(cr)
		_code_edit = LineEdit.new()
		_code_edit.name = "LobbyRoomCode"
		_code_edit.placeholder_text = "输入房间码"
		_code_edit.max_length = int(NetConfig.room("code_length", 5)) + 4
		_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_code_edit.custom_minimum_size = Vector2(192, 42)
		_code_edit.add_theme_font_size_override("font_size", 18)
		_code_edit.text_submitted.connect(func(_t): _submit_code())
		bv.add_child(_code_edit)
		_online_ctrls.append(_code_edit)
		var j = MetaButton.new("加入房间", MetaButton.Kind.NORMAL, Vector2(192, 42))
		j.name = "JoinRoomButton"
		_online_ctrls.append(j)
		j.pressed.connect(_submit_code)
		bv.add_child(j)
		_code_err = MetaUI.label("", 13, MetaUI.RED, HORIZONTAL_ALIGNMENT_CENTER)
		_code_err.custom_minimum_size = Vector2(192, 18)
		bv.add_child(_code_err)
	else:
		var b = MetaButton.new(str(sp["btn"]), MetaButton.Kind.PRIMARY, Vector2(192, 46))
		b.pressed.connect(sp["cb"])
		bv.add_child(b)
		if str(sp["art"]) == "mode_5v5":
			b.name = "Play5v5Button"
			_play5_btn = b
		else:
			b.name = "PracticeButton"
			_practice_btn = b
	return card


func _pick(sig: Signal) -> void:
	close_modes()
	sig.emit()


func _submit_code() -> void:
	var n = int(NetConfig.room("code_length", 5))
	var code = RoomLink.normalize_code(_code_edit.text)
	if code.length() != n:
		_code_err.text = "房间码是 %d 位字母或数字" % n
		MetaUI.shake(_code_edit)
		return
	_code_err.text = ""
	close_modes()
	join_room.emit(code)


func open_modes() -> void:
	if _modes.visible:
		return
	_modes.visible = true
	_modes.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(_modes, "modulate:a", 1.0, 0.18)


func close_modes() -> void:
	if _modes != null:
		_modes.visible = false


func toggle_modes() -> void:
	if _modes.visible:
		close_modes()
	else:
		open_modes()


# ----------------------------------------------------------------------------- ranked

func _refresh_ranked() -> void:
	if _ranked_btn == null or profile == null:
		return
	var st = profile.ranked_state()
	_rank_chip.set_state(st)
	_rank_label.text = Ranked.rank_title(st)
	_rank_label.add_theme_color_override("font_color", Ranked.tier_color(int(st["tier"])).lightened(0.25))
	var gate = profile.ranked_gate()
	_ranked_btn.accent = Ranked.tier_color(int(st["tier"]))
	if bool(gate["ok"]):
		_ranked_title.text = "当前段位：%s" % Ranked.rank_title(st)
		_ranked_btn.text = "开始排位"
		_ranked_btn.tooltip_text = "5v5 排位赛（对战 AI）：升星晋级，赛季奖励。"
	elif str(gate.get("kind", "")) == "level":
		_ranked_title.text = "账号 Lv.%d 开放（当前 Lv.%d）" % [int(gate["need_level"]), int(gate["level"])]
		_ranked_btn.text = "Lv.%d 开放" % int(gate["need_level"])
		_ranked_btn.tooltip_text = str(gate["hint"])
	else:
		_ranked_title.text = "需要 %d 位英雄才能参加" % int(gate["need"])
		_ranked_btn.text = "暂未开放"
		_ranked_btn.tooltip_text = str(gate["message"])
	_refresh_mode_buttons()


func _on_ranked_pressed() -> void:
	var gate = profile.ranked_gate() if profile != null else {"ok": true}
	if bool(gate["ok"]):
		close_modes()
		play_ranked.emit()
		return
	if str(gate.get("kind", "")) == "level":
		var dl = MetaDialog.ask(self, "暂时无法进入排位赛", "%s\n\n%s" % [gate["message"], gate["hint"]], "开始匹配", "知道了")
		dl.confirmed.connect(func(): _pick(play_5v5))
		return
	var d = MetaDialog.ask(self, "暂时无法进入排位赛", "%s\n\n%s" % [gate["message"], gate["hint"]], "前往英雄页", "知道了")
	d.confirmed.connect(func(): open_heroes.emit())


func _show_season_summary(sm: Dictionary) -> void:
	var rw: Dictionary = sm.get("rewards", {})
	var best = int(sm.get("best_tier", 0))
	var text = "「%s」结束。最高段位：%s\n新赛季段位：%s\n赛季奖励：旧印 +%d  精粹 +%d  保星卡 +%d" % [sm.get("season_name", ""), Ranked.tier_name(best),
		Ranked.rank_title(sm.get("to", {})), int(rw.get("gold", 0)), int(rw.get("essence", 0)), int(rw.get("shields", 0))]
	var d = MetaDialog.ask(self, "新赛季开始", text, "继续", "")
	d.confirmed.connect(func():
		profile.ranked_clear_pending_season()
		refresh())


# ----------------------------------------------------------------------------- badges

func _refresh_events() -> void:
	if _event_btn == null or profile == null:
		return
	_event_btn.visible = not LiveEvents.visible(profile).is_empty()
	_event_dot.visible = LiveEvents.has_claimable(profile)
	_event_btn.tooltip_text = "活动：有奖励可领取" if _event_dot.visible else "活动"


func refresh_update_dot() -> void:
	if _update_dot != null:
		_update_dot.visible = Updater.has_update()


func _refresh_mail() -> void:
	if _mail_btn == null or profile == null:
		return
	var n = Mailbox.badge_count(profile)
	_mail_badge.visible = n > 0
	_mail_badge_label.text = "9+" if n > 9 else str(n)
	_mail_btn.tooltip_text = "信箱：%d 封未读或未领取" % n if n > 0 else "信箱"


## Version text (assets/data/version.json) in the bottom-left corner.
func _build_version() -> void:
	var l = MetaUI.label(Updater.version_text(), 12, Color(0.7, 0.65, 0.6, 0.9))
	l.name = "VersionLabel"
	l.anchor_top = 1.0
	l.anchor_bottom = 1.0
	l.offset_left = 22
	l.offset_top = -20
	l.offset_bottom = -4
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)


func on_escape() -> void:
	close_modes()


## The lobby itself ignores Esc (MetaFlow), but Esc closes the mode picker.
func _unhandled_input(event: InputEvent) -> void:
	if _modes != null and _modes.visible and TouchMode.is_cancel_key(event):
		get_viewport().set_input_as_handled()
		close_modes()


func _exit_tree() -> void:
	if profile != null and profile.changed.is_connected(refresh):
		profile.changed.disconnect(refresh)
	if presence != null and presence.changed.is_connected(_refresh_friends):
		presence.changed.disconnect(_refresh_friends)
	if party != null:
		if party.roster_changed.is_connected(_refresh_party):
			party.roster_changed.disconnect(_refresh_party)
		if party.party_changed.is_connected(_refresh_party):
			party.party_changed.disconnect(_refresh_party)
