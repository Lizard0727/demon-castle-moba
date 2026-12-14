class_name MetaMainMenu
extends MetaScreen
## Lobby: animated background with rotating concept art, title, main buttons, account bar,
## 今日轮换英雄 strip and a news / rules / tips panel.

signal play_5v5
signal play_practice
signal play_online
signal open_friends     ## 好友 (friend list / presence / invites, FriendsPanel)
signal play_ranked
signal open_heroes
signal open_history
signal open_profile
signal open_mailbox     ## 信箱 (Mailbox, docs/mailbox.md)
signal open_settings
signal open_events      ## 活动 hub (LiveEvents, docs/events.md)
signal open_update      ## 更新 screen (src/meta/screens/update_screen.gd)
signal quit_game

var _name_label: Label
var _level_label: Label
var _xp_bar: ProgressBar
var _xp_text: Label
var _gold_label: Label
var _essence_label: Label
var _art_a: TextureRect
var _art_b: TextureRect
var _art_caption: Label
var _art_ids: Array = []
var _art_idx: int = 0
var _art_front_is_a: bool = true
var _rot_portraits: Array = []
var _rot_idx: int = 0
var _tip_label: Label
var _tip_idx: int = 0
var _title: Label
var _rank_chip: MetaRankChip
var _ranked_btn: MetaButton
var _mail_btn: MetaButton
var _mail_badge: PanelContainer
var _mail_badge_label: Label
var _update_dot: PanelContainer
var _event_btn: MetaButton
var _event_dot: PanelContainer


func _build() -> void:
	add_background()
	_build_art()
	_build_top_bar()
	_build_left()
	_build_news()
	_build_rotation()
	_build_ranked()
	_build_version()
	refresh()
	if profile != null:
		profile.changed.connect(refresh)   # new mail (remote fetch) updates the 信箱 badge
	# rotating things
	var tw = create_tween().set_loops()
	tw.tween_interval(7.0)
	tw.tween_callback(_cycle_art)
	var tw2 = create_tween().set_loops()
	tw2.tween_interval(2.2)
	tw2.tween_callback(_cycle_rotation)
	var tw3 = create_tween().set_loops()
	tw3.tween_interval(6.5)
	tw3.tween_callback(_cycle_tip)
	var tw4 = create_tween().set_loops()
	tw4.tween_property(_title, "modulate", Color(1.0, 1.0, 1.0), 2.4).set_trans(Tween.TRANS_SINE)
	tw4.tween_property(_title, "modulate", Color(0.82, 0.78, 0.8), 2.4).set_trans(Tween.TRANS_SINE)
	_intro()


func _intro() -> void:
	var lefts = []
	for c in _menu_box.get_children():
		lefts.append(c)
	for i in range(lefts.size()):
		var b: Control = lefts[i]
		b.modulate.a = 0.0
		var tw = create_tween()
		tw.tween_interval(0.05 * i + 0.1)
		tw.tween_property(b, "modulate:a", 1.0, 0.25)


var _menu_box: VBoxContainer


## Re-reads the profile into the account bar.
func refresh() -> void:
	if profile == null:
		return
	_name_label.text = profile.account_name()
	var lp = profile.level_progress(profile.xp_total())
	_level_label.text = "Lv.%d" % int(lp["level"])
	_xp_bar.value = float(lp["frac"])
	_xp_text.text = "%d / %d" % [int(lp["into"]), int(lp["need"])] if int(lp["need"]) > 0 else "满级"
	_gold_label.text = str(profile.gold())
	_essence_label.text = str(profile.essence())
	_refresh_ranked()
	_refresh_mail()
	_refresh_events()


func _build_art() -> void:
	for h in MetaData.heroes():
		if MetaUI.concept(str(h["id"])) != null:
			_art_ids.append(str(h["id"]))
	_art_ids.shuffle()
	_art_a = _make_art_rect()
	_art_b = _make_art_rect()
	_art_b.modulate.a = 0.0
	_art_caption = MetaUI.label("", 16, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_art_caption.offset_left = 380
	_art_caption.offset_right = 850
	_art_caption.offset_top = 570
	_art_caption.offset_bottom = 598
	add_child(_art_caption)
	if not _art_ids.is_empty():
		_set_art(_art_a, _art_ids[0])
		_art_a.modulate.a = 0.0
		var tw = create_tween()
		tw.tween_property(_art_a, "modulate:a", 0.8, 1.2)
		_art_caption.text = _caption_for(_art_ids[0])


func _make_art_rect() -> TextureRect:
	var r = TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.offset_left = 405
	r.offset_right = 825
	r.offset_top = 36
	r.offset_bottom = 596
	var m = ShaderMaterial.new()
	m.shader = load("res://assets/shaders/ui_feather.gdshader")
	r.material = m
	add_child(r)
	return r


func _set_art(rect: TextureRect, id: String) -> void:
	rect.texture = MetaUI.concept(id)


func _caption_for(id: String) -> String:
	var h = MetaData.hero(id)
	return "%s  ·  %s" % [str(h.get("name", "")), str(h.get("cls", ""))]


func _cycle_art() -> void:
	if _art_ids.size() < 2:
		return
	_art_idx = (_art_idx + 1) % _art_ids.size()
	var front = _art_a if _art_front_is_a else _art_b
	var back = _art_b if _art_front_is_a else _art_a
	_set_art(back, _art_ids[_art_idx])
	back.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(front, "modulate:a", 0.0, 1.4)
	tw.parallel().tween_property(back, "modulate:a", 0.8, 1.4)
	_art_front_is_a = not _art_front_is_a
	var cap_tw = create_tween()
	cap_tw.tween_property(_art_caption, "modulate:a", 0.0, 0.5)
	cap_tw.tween_callback(func(): _art_caption.text = _caption_for(_art_ids[_art_idx]))
	cap_tw.tween_property(_art_caption, "modulate:a", 1.0, 0.5)


func _build_top_bar() -> void:
	var bar = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.88), MetaUI.GOLD_DIM, 1, 0, 8)
	bar.anchor_right = 1.0
	bar.offset_bottom = 56
	add_child(bar)
	var row = MetaUI.hbox(14)
	bar.add_child(row)
	var av = MetaUI.panel(Color(0.2, 0.12, 0.28), MetaUI.GOLD, 2, 4, 0)
	av.custom_minimum_size = Vector2(38, 38)
	row.add_child(av)
	var av_l = MetaUI.label("魔", 22, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	av_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	av.add_child(av_l)
	var col = MetaUI.vbox(0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	_name_label = MetaUI.label("", 18, MetaUI.CREAM)
	col.add_child(_name_label)
	var sub = MetaUI.hbox(8)
	col.add_child(sub)
	_level_label = MetaUI.label("Lv.1", 14, MetaUI.GOLD_HI)
	sub.add_child(_level_label)
	_xp_bar = MetaUI.bar(MetaUI.GOLD, 10)
	_xp_bar.custom_minimum_size = Vector2(170, 10)
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sub.add_child(_xp_bar)
	_xp_text = MetaUI.label("", 12, MetaUI.DIM)
	sub.add_child(_xp_text)
	row.add_child(MetaUI.spacer())
	_build_event_button(row)
	_build_update_button(row)
	_build_mail_button(row)
	var g = make_currency("gold", 0)
	_gold_label = g["label"]
	var gwrap = MetaUI.hbox(6)
	gwrap.add_child(MetaUI.label("旧印", 14, MetaUI.DIM))
	gwrap.add_child(g["box"])
	row.add_child(gwrap)
	var e = make_currency("essence", 0)
	_essence_label = e["label"]
	var ewrap = MetaUI.hbox(6)
	ewrap.add_child(MetaUI.label("精粹", 14, MetaUI.DIM))
	ewrap.add_child(e["box"])
	row.add_child(ewrap)


## 信箱 button in the top bar with a red unread badge (Mailbox.badge_count).
func _build_mail_button(row: HBoxContainer) -> void:
	_mail_btn = MetaButton.new("信箱", MetaButton.Kind.NORMAL, Vector2(104, 40))
	_mail_btn.name = "MailButton"
	_mail_btn.pressed.connect(func(): open_mailbox.emit())
	row.add_child(_mail_btn)
	_mail_badge = MetaUI.panel(Color(0.85, 0.2, 0.25), Color(1, 0.85, 0.8), 1, 10, 0)
	_mail_badge.name = "MailBadge"
	_mail_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mail_badge.custom_minimum_size = Vector2(22, 22)
	_mail_badge.anchor_left = 1.0
	_mail_badge.anchor_right = 1.0
	_mail_badge.offset_left = -18
	_mail_badge.offset_top = -8
	_mail_badge.offset_right = 6
	_mail_badge.offset_bottom = 16
	_mail_btn.add_child(_mail_badge)
	_mail_badge_label = MetaUI.label("0", 14, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER)
	_mail_badge_label.name = "MailBadgeCount"
	_mail_badge.add_child(_mail_badge_label)


## 活动 button in the top bar with a red dot while an event reward can be claimed; hidden when no event is running.
func _build_event_button(row: HBoxContainer) -> void:
	_event_btn = MetaButton.new("活动", MetaButton.Kind.NORMAL, Vector2(88, 40))
	_event_btn.name = "EventButton"
	_event_btn.pressed.connect(func(): open_events.emit())
	row.add_child(_event_btn)
	_event_dot = MetaUI.panel(Color(0.9, 0.18, 0.22), Color(1, 0.85, 0.8), 1, 7, 0)
	_event_dot.name = "EventDot"
	_event_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_dot.custom_minimum_size = Vector2(14, 14)
	_event_dot.anchor_left = 1.0
	_event_dot.anchor_right = 1.0
	_event_dot.offset_left = -12
	_event_dot.offset_top = -4
	_event_dot.offset_right = 2
	_event_dot.offset_bottom = 10
	_event_btn.add_child(_event_dot)


func _refresh_events() -> void:
	if _event_btn == null or profile == null:
		return
	_event_btn.visible = not LiveEvents.visible(profile).is_empty()
	_event_dot.visible = LiveEvents.has_claimable(profile)
	_event_btn.tooltip_text = "活动：有奖励可领取" if _event_dot.visible else "活动"


## 更新 button in the top bar with a red dot while a newer, not skipped build is known (Updater.has_update).
func _build_update_button(row: HBoxContainer) -> void:
	var b = MetaButton.new("更新", MetaButton.Kind.NORMAL, Vector2(88, 40))
	b.name = "UpdateButton"
	b.pressed.connect(func(): open_update.emit())
	row.add_child(b)
	_update_dot = MetaUI.panel(Color(0.9, 0.18, 0.22), Color(1, 0.85, 0.8), 1, 7, 0)
	_update_dot.name = "UpdateDot"
	_update_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_dot.custom_minimum_size = Vector2(14, 14)
	_update_dot.anchor_left = 1.0
	_update_dot.anchor_right = 1.0
	_update_dot.offset_left = -12
	_update_dot.offset_top = -4
	_update_dot.offset_right = 2
	_update_dot.offset_bottom = 10
	b.add_child(_update_dot)
	refresh_update_dot()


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
	var l = MetaUI.label(Updater.version_text(), 13, Color(0.85, 0.8, 0.9, 0.95))
	l.name = "VersionLabel"
	l.anchor_top = 1.0
	l.anchor_bottom = 1.0
	l.offset_left = 12
	l.offset_top = -26
	l.offset_bottom = -6
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)


func _build_left() -> void:
	var box = MetaUI.vbox(0)
	box.offset_left = 48
	box.offset_top = 70
	box.offset_right = 340
	add_child(box)
	_title = MetaUI.label("魔王城", 64 if TouchMode.enabled() else 84, Color(1.0, 0.88, 0.62))
	_title.add_theme_color_override("font_outline_color", Color(0.2, 0.04, 0.3, 0.95))
	_title.add_theme_constant_override("outline_size", 12)
	box.add_child(_title)
	var sub = MetaUI.label("D E M O N   C A S T L E", 14, MetaUI.GOLD)
	box.add_child(sub)
	box.add_child(MetaUI.spacer(false))
	(box.get_child(box.get_child_count() - 1) as Control).custom_minimum_size = Vector2(0, 16)
	_menu_box = MetaUI.vbox(6)
	box.add_child(_menu_box)
	var defs = [
		["开始对战   5v5 匹配", MetaButton.Kind.PRIMARY, play_5v5, 62],
		["练习模式", MetaButton.Kind.MENU, play_practice, 46],
		["联机对战", MetaButton.Kind.MENU, play_online, 46, true],
		["好友", MetaButton.Kind.MENU, open_friends, 46],
		["英雄", MetaButton.Kind.MENU, open_heroes, 46, true],
		["战绩", MetaButton.Kind.MENU, open_history, 46],
		["个人资料", MetaButton.Kind.MENU, open_profile, 46, true],
		["设置", MetaButton.Kind.MENU, open_settings, 46],
		["退出", MetaButton.Kind.MENU, quit_game, 46],
	]
	if TouchMode.is_mobile_os() or OS.has_feature("web"):
		defs.pop_back()   # phones / browsers have no "quit" (the OS owns the app lifecycle)
	var pair_row: HBoxContainer = null   # entries flagged `true` share a row with the next one (keeps the column short)
	for d in defs:
		var paired = d.size() > 4 and bool(d[4])
		var half = pair_row != null or paired
		var b = MetaButton.new(d[0], d[1], Vector2(143 if half else 292, d[3]))
		var sig: Signal = d[2]
		b.pressed.connect(func(): sig.emit())
		if d[1] == MetaButton.Kind.PRIMARY:
			b.hover_sound = true
		if paired:
			pair_row = MetaUI.hbox(6)
			_menu_box.add_child(pair_row)
			pair_row.add_child(b)
		elif pair_row != null:
			pair_row.add_child(b)
			pair_row = null
		else:
			_menu_box.add_child(b)


## 排位赛: rank chip in the top bar and a button under the main play button (gate message when under 4 heroes).
func _build_ranked() -> void:
	_rank_chip = MetaRankChip.new(46.0, 15)
	_rank_chip.sub.visible = false
	_rank_chip.set_state(profile.ranked_state() if profile != null else Ranked.default_state(1))
	var bar_row: HBoxContainer = _name_label.get_parent().get_parent()
	bar_row.add_child(_rank_chip)
	bar_row.move_child(_rank_chip, 2)
	_ranked_btn = MetaButton.new("排位赛", MetaButton.Kind.MENU, Vector2(292, 46))
	_ranked_btn.accent = Ranked.tier_color(int(profile.ranked_state()["tier"])) if profile != null else MetaUI.GOLD_HI
	_ranked_btn.pressed.connect(_on_ranked_pressed)
	_menu_box.add_child(_ranked_btn)
	_menu_box.move_child(_ranked_btn, 1)
	_refresh_ranked()
	if profile != null and not profile.ranked_pending_season().is_empty():
		_show_season_summary.call_deferred(profile.ranked_pending_season())


func _refresh_ranked() -> void:
	if _ranked_btn == null or profile == null:
		return
	var st = profile.ranked_state()
	_rank_chip.set_state(st)
	var gate = profile.ranked_gate()
	if bool(gate["ok"]):
		_ranked_btn.text = "排位赛   %s" % Ranked.rank_title(st)
		_ranked_btn.tooltip_text = "5v5 排位赛（对战 AI）：升星晋级，赛季奖励。"
	else:
		_ranked_btn.text = "排位赛   需 %d 位英雄" % int(gate["need"])
		_ranked_btn.tooltip_text = str(gate["message"])


func _on_ranked_pressed() -> void:
	var gate = profile.ranked_gate() if profile != null else {"ok": true}
	if bool(gate["ok"]):
		play_ranked.emit()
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


func _build_news() -> void:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.86), MetaUI.GOLD_DIM, 2, 5, 14)
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.offset_left = -330
	p.offset_right = -24
	p.offset_top = 72
	p.offset_bottom = 560
	add_child(p)
	var v = MetaUI.vbox(8)
	p.add_child(v)
	v.add_child(MetaUI.label("夜之公告", 24, MetaUI.GOLD_HI))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	for n in MetaData.config().get("news", []):
		v.add_child(MetaUI.label("◆ " + str(n["title"]), 17, MetaUI.GOLD))
		for ln in n["lines"]:
			var l = MetaUI.label(str(ln), 14, Color(0.88, 0.82, 0.72))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(270, 0)
			v.add_child(l)
	v.add_child(MetaUI.spacer(false))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	v.add_child(MetaUI.label("小提示", 16, MetaUI.ESSENCE))
	_tip_label = MetaUI.label("", 14, MetaUI.CREAM)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.custom_minimum_size = Vector2(270, 62)
	v.add_child(_tip_label)
	var tips = MetaData.config().get("tips", [])
	if not tips.is_empty():
		_tip_idx = randi() % tips.size()
		_tip_label.text = str(tips[_tip_idx])


func _cycle_tip() -> void:
	var tips = MetaData.config().get("tips", [])
	if tips.is_empty():
		return
	_tip_idx = (_tip_idx + 1) % tips.size()
	var tw = create_tween()
	tw.tween_property(_tip_label, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): _tip_label.text = str(tips[_tip_idx]))
	tw.tween_property(_tip_label, "modulate:a", 1.0, 0.3)


func _build_rotation() -> void:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.86), MetaUI.GOLD_DIM, 2, 5, 8)
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = 48
	p.offset_right = 930
	p.offset_top = -112
	p.offset_bottom = -14
	add_child(p)
	var row = MetaUI.hbox(14)
	p.add_child(row)
	var head = MetaUI.vbox(2)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.custom_minimum_size = Vector2(120, 0)
	head.add_child(MetaUI.label("今日轮换英雄", 18, MetaUI.GOLD_HI))
	head.add_child(MetaUI.label("免费试用", 13, MetaUI.DIM))
	row.add_child(head)
	row.add_child(MetaUI.hsep(MetaUI.GOLD))
	(row.get_child(row.get_child_count() - 1) as Control).custom_minimum_size = Vector2(1, 60)
	for id in MetaData.free_rotation_ids():
		var cell = MetaUI.vbox(2)
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		var pt = MetaPortrait.new(str(id), Vector2(60, 60))
		cell.add_child(pt)
		var nm = MetaUI.label(MetaData.hero_short_name(str(id)), 12, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
		nm.custom_minimum_size = Vector2(60, 0)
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
	tw.tween_property(pt, "scale", Vector2(1.12, 1.12), 0.15)
	tw.tween_property(pt, "scale", Vector2.ONE, 0.25)


func on_escape() -> void:
	pass


func _exit_tree() -> void:
	if profile != null and profile.changed.is_connected(refresh):
		profile.changed.disconnect(refresh)
