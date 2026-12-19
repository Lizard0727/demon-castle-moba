class_name MetaEventScreen
extends MetaScreen
## 活动 hub (docs/events.md): themed banner with countdown, the N-day login calendar with a 领取 button, featured event
## heroes (link to the hero shop) and the event info text. Esc / back closes. `at_override` >= 0 fakes the clock (tests / shots).

signal open_hero(hero_id: String)

var event_id: String = ""
var at_override: int = -1
var claim_btn: MetaButton
var _scroll_box: VBoxContainer
var _cards: Array = []
var _countdown: Label
var _status: Label
var _tabs: HBoxContainer
var _timer: Timer


func _now() -> int:
	return at_override


func _build() -> void:
	add_background(Color(0.16, 0.12, 0.42), Color(0.05, 0.2, 0.35), 0.8)
	add_content(true, "活动")
	var vis = LiveEvents.visible(profile, _now())
	if event_id == "" and not vis.is_empty():
		event_id = str(vis[0]["id"])
	_tabs = MetaUI.hbox(8)
	_header.add_child(_tabs)
	var sc = ScrollContainer.new()
	sc.name = "EventScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content.add_child(sc)
	_scroll_box = MetaUI.vbox(10)
	_scroll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_scroll_box)
	LiveEvents.touch(profile, _now())
	_timer = Timer.new()
	_timer.wait_time = 1.0
	_timer.timeout.connect(_tick)
	add_child(_timer)
	_timer.start()
	refresh()


func refresh() -> void:
	if profile == null or _scroll_box == null:
		return
	for c in _scroll_box.get_children():
		c.queue_free()
		_scroll_box.remove_child(c)
	for c in _tabs.get_children():
		c.queue_free()
	_cards.clear()
	var vis = LiveEvents.visible(profile, _now())
	if vis.size() > 1:
		for e in vis:
			var b = MetaButton.new(str(e.get("title", e["id"])), MetaButton.Kind.TAB, Vector2(150, 40))
			b.button_pressed = str(e["id"]) == event_id
			var eid = str(e["id"])
			b.pressed.connect(func():
				event_id = eid
				refresh())
			_tabs.add_child(b)
	var ev = LiveEvents.find(profile, event_id)
	if ev.is_empty() or not (ev in vis):
		_scroll_box.add_child(MetaUI.label("暂无进行中的活动", 22, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
		return
	var st = LiveEvents.status(profile, ev, _now())
	_build_banner(ev, st)
	_build_calendar(ev, st)
	_build_claim_row(ev, st)
	_build_bottom(ev)
	_tick()


func _build_banner(ev: Dictionary, st: Dictionary) -> void:
	var p = Panel.new()
	p.custom_minimum_size = Vector2(0, 168)
	p.add_theme_stylebox_override("panel", MetaUI.box(Color(0.03, 0.02, 0.06), MetaUI.GOLD, 2, 6))
	p.clip_contents = true
	_scroll_box.add_child(p)
	var tr = TextureRect.new()
	tr.texture = MetaUI.tex(str(ev.get("banner", "")))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	MetaUI.fill(tr)
	tr.offset_left = 2
	tr.offset_top = 2
	tr.offset_right = -2
	tr.offset_bottom = -2
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(tr)
	var col = MetaUI.vbox(2)
	col.offset_left = 26
	col.offset_top = 14
	col.offset_right = 640
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)
	col.add_child(MetaUI.label(str(ev.get("subtitle", "")), 15, MetaUI.ESSENCE))
	var t = MetaUI.label(str(ev.get("title", "")), 46, Color(1.0, 0.88, 0.56))
	t.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.25, 0.95))
	t.add_theme_constant_override("outline_size", 10)
	t.name = "EventTitle"
	col.add_child(t)
	var bt = MetaUI.label(str(ev.get("banner_text", "")), 16, Color(0.92, 0.88, 0.8))
	bt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	bt.add_theme_constant_override("outline_size", 4)
	col.add_child(bt)
	var cd = MetaUI.panel(Color(0.04, 0.03, 0.09, 0.8), MetaUI.GOLD_DIM, 1, 6, 6)
	cd.anchor_left = 1.0
	cd.anchor_right = 1.0
	cd.anchor_top = 1.0
	cd.anchor_bottom = 1.0
	cd.offset_left = -270
	cd.offset_right = -14
	cd.offset_top = -48
	cd.offset_bottom = -12
	p.add_child(cd)
	_countdown = MetaUI.label("", 16, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_countdown.name = "Countdown"
	cd.add_child(_countdown)


func _build_calendar(ev: Dictionary, st: Dictionary) -> void:
	var row = MetaUI.hbox(8)
	row.name = "Calendar"
	_scroll_box.add_child(row)
	var n = int(st["days"])
	for d in range(1, n + 1):
		var card = EventDayCard.new(d, LiveEvents.reward_of(ev, d), d == n)
		card.name = "Day%d" % d
		card.set_state(str(st["day_states"][d - 1]))
		row.add_child(card)
		_cards.append(card)


func _build_claim_row(ev: Dictionary, st: Dictionary) -> void:
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_scroll_box.add_child(row)
	claim_btn = MetaButton.new("领取", MetaButton.Kind.PRIMARY, Vector2(220, 52))
	claim_btn.name = "ClaimButton"
	claim_btn.disabled = not bool(st["can_claim"])
	claim_btn.pressed.connect(_on_claim)
	row.add_child(claim_btn)
	_status = MetaUI.label("", 16, MetaUI.DIM)
	_status.name = "StatusLabel"
	row.add_child(_status)


func _build_bottom(ev: Dictionary) -> void:
	var row = MetaUI.hbox(12)
	row.name = "Bottom"
	_scroll_box.add_child(row)
	var left = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.88), MetaUI.GOLD_DIM, 2, 6, 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 2.6   # three hero cards; the info text wraps in the narrower right panel
	row.add_child(left)
	var lv = MetaUI.vbox(6)
	left.add_child(lv)
	lv.add_child(MetaUI.label("联动英雄", 18, MetaUI.GOLD_HI))
	var strip = HBoxContainer.new()
	strip.name = "FeaturedStrip"
	strip.add_theme_constant_override("separation", 8)
	lv.add_child(strip)
	for f in LiveEvents.featured(profile, ev):
		var hc = EventHeroCard.new(f)
		hc.view_hero.connect(func(id): open_hero.emit(id))
		strip.add_child(hc)
	var right = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.88), MetaUI.GOLD_DIM, 2, 6, 10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var rv = MetaUI.vbox(4)
	right.add_child(rv)
	rv.add_child(MetaUI.label("活动说明", 18, MetaUI.GOLD_HI))
	var info = MetaUI.label(str(ev.get("info", "")), 14, Color(0.88, 0.82, 0.72))
	info.name = "InfoText"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(230, 0)   # 300 + the cards pushed the row past the screen's right edge
	rv.add_child(info)


## Countdown + status line, every second.
func _tick() -> void:
	if profile == null or _countdown == null or not is_instance_valid(_countdown):
		return
	var ev = LiveEvents.find(profile, event_id)
	if ev.is_empty():
		return
	var st = LiveEvents.status(profile, ev, _now() if _now() >= 0 else -1)
	if st["phase"] == "ended":
		_countdown.text = "活动已结束"
	else:
		_countdown.text = "活动剩余 %s" % LiveEvents.fmt_countdown(int(st["seconds_left"]))
	var msg = ""
	match str(st["reason"]):
		"":
			msg = "今日可领取第 %d 天奖励" % int(st["next_day"])
		"wait_next_day":
			msg = "今日已领取，%s 后可领第 %d 天" % [LiveEvents.fmt_countdown(int(st["next_in"])), int(st["next_day"])]
		"all_claimed":
			msg = "七日奖励已全部领取"
		"ended":
			msg = "活动已结束，奖励已锁定"
		"upcoming":
			msg = "活动尚未开始"
	_status.text = msg
	if claim_btn != null:
		claim_btn.disabled = not bool(st["can_claim"])
		claim_btn.text = "领取第 %d 天" % int(st["next_day"]) if bool(st["can_claim"]) else "领取"


func _on_claim() -> void:
	var r = LiveEvents.claim(profile, event_id, _now())
	if not bool(r["ok"]):
		MetaUI.toast(self, "无法领取：%s" % str(r["error"]), MetaUI.RED)
		refresh()
		return
	MetaUI.sfx("buy")
	var day = int(r["day"])
	var ev = LiveEvents.find(profile, event_id)
	if day - 1 < _cards.size():
		(_cards[day - 1] as EventDayCard).play_claim_fx()
	MetaUI.toast(self, "第 %d 天：%s" % [day, LiveEvents.reward_text(LiveEvents.reward_of(ev, day))], MetaUI.GOLD_HI)
	var tw = create_tween()
	tw.tween_interval(0.55)
	tw.tween_callback(refresh)


func _exit_tree() -> void:
	if _timer != null:
		_timer.stop()
