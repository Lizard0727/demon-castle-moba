class_name MetaHistoryScreen
extends MetaScreen
## 战绩: lifetime summary and the last 30 matches. Clicking a row opens the stored scoreboard.

signal open_match(entry: Dictionary)


func _build() -> void:
	add_background(Color(0.25, 0.1, 0.35), Color(0.08, 0.22, 0.3), 0.3)
	add_content(true, "战绩")
	var v = MetaUI.vbox(10)
	_content.add_child(v)
	v.add_child(_summary())
	var hist = profile.history() if profile != null else []
	if hist.is_empty():
		var c = CenterContainer.new()
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(c)
		c.add_child(MetaUI.label("尚无战绩，去打一局吧", 22, MetaUI.DIM))
		return
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list = MetaUI.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for e in hist:
		list.add_child(_row(e))


func _stat_cell(title: String, value: String, color: Color = MetaUI.CREAM) -> Control:
	var v = MetaUI.vbox(0)
	v.custom_minimum_size = Vector2(120, 0)
	v.add_child(MetaUI.label(title, 13, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.label(value, 24, color, HORIZONTAL_ALIGNMENT_CENTER))
	return v


func _summary() -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.GOLD_DIM, 2, 5, 10)
	var row = MetaUI.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(row)
	if profile == null:
		return p
	var st = profile.stats()
	var m = int(st["matches"])
	var d = maxi(int(st["deaths"]), 1)
	row.add_child(_stat_cell("总场次", str(m)))
	row.add_child(_stat_cell("胜场", str(int(st["wins"])), MetaUI.GREEN))
	row.add_child(_stat_cell("胜率", "%d%%" % int(round(profile.win_rate() * 100.0)), MetaUI.GOLD_HI))
	row.add_child(_stat_cell("KDA", "%.2f" % ((float(st["kills"]) + float(st["assists"])) / float(d))))
	row.add_child(_stat_cell("MVP", str(int(st["mvps"])), MetaUI.GOLD_HI))
	row.add_child(_stat_cell("总时长", "%d 分钟" % int(float(st["seconds"]) / 60.0)))
	return p


func _fmt_date(t: int) -> String:
	var bias = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var dt = Time.get_datetime_dict_from_unix_time(t + bias)
	return "%02d-%02d %02d:%02d" % [dt["month"], dt["day"], dt["hour"], dt["minute"]]


func _row(e: Dictionary) -> Control:
	var win = bool(e.get("win", false))
	var res: Dictionary = e.get("result", {})
	var me = ProfileStore.player_entry(res)
	var col = MetaUI.GREEN if win else MetaUI.RED
	var row = PanelContainer.new()
	var normal = MetaUI.box(Color(0.07, 0.05, 0.11, 0.92), col.darkened(0.45), 2, 4, 8)
	var hover = MetaUI.box(Color(0.13, 0.1, 0.19, 0.97), col, 2, 4, 8)
	row.add_theme_stylebox_override("panel", normal)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.mouse_entered.connect(func(): row.add_theme_stylebox_override("panel", hover))
	row.mouse_exited.connect(func(): row.add_theme_stylebox_override("panel", normal))
	row.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			MetaUI.sfx("click")
			open_match.emit(e))
	var h = MetaUI.hbox(14)
	row.add_child(h)
	var r = MetaUI.label("胜利" if win else "失败", 22, col)
	r.custom_minimum_size = Vector2(70, 0)
	r.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(r)
	var pt = MetaPortrait.new(str(e.get("hero", "")), Vector2(48, 48))
	pt.border = col
	h.add_child(pt)
	var nv = MetaUI.vbox(0)
	nv.custom_minimum_size = Vector2(200, 0)
	nv.alignment = BoxContainer.ALIGNMENT_CENTER
	nv.add_child(MetaUI.label(MetaData.hero_name(str(e.get("hero", ""))), 17, MetaUI.CREAM))
	nv.add_child(MetaUI.label({"practice": "练习模式", "ranked": "排位赛"}.get(str(e.get("mode", "5v5")), "5v5 对战"), 13, MetaUI.DIM))
	h.add_child(nv)
	var kda = MetaUI.label("%d / %d / %d" % [int(me.get("kills", 0)), int(me.get("deaths", 0)), int(me.get("assists", 0))], 20, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	kda.custom_minimum_size = Vector2(130, 0)
	kda.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(kda)
	var score = float(me.get("score", 0.0))
	var grade = MetaData.grade_for(score)
	var gl = MetaUI.label("%s  %.1f" % [grade, score], 18, MetaData.grade_color(grade), HORIZONTAL_ALIGNMENT_CENTER)
	gl.custom_minimum_size = Vector2(100, 0)
	gl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(gl)
	var rw: Dictionary = e.get("rewards", {})
	var rl = MetaUI.label("+%d 经验   +%d 旧印" % [int(rw.get("xp", 0)), int(rw.get("gold", 0))], 14, MetaUI.GOLD_DIM)
	rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(rl)
	var rk: Dictionary = e.get("rank", {})
	if not rk.is_empty():
		h.add_child(_rank_chip(rk))
	h.add_child(MetaUI.spacer())
	var dl = MetaUI.label("%s   %s" % [MetaData.fmt_time(float(res.get("duration", 0.0))), _fmt_date(int(e.get("time", 0)))], 15, MetaUI.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(dl)
	return row


## Rank change of a ranked match: "深潜祭司 II  +1 星" / "晋升 古印持有者 IV" / "降级" / protected note.
func _rank_chip(rk: Dictionary) -> Control:
	var to: Dictionary = rk.get("to", {})
	var t = int(to.get("tier", 0))
	var h = MetaUI.hbox(6)
	h.add_child(MetaRankBadge.new(t, int(to.get("div", 0)), 38.0))
	var text = ""
	var col = MetaUI.GREEN
	if Ranked.is_ladder(t):
		var pd = int(rk.get("points_delta", 0))
		text = "%+d 点" % pd if pd != 0 else "积分不变"
		col = MetaUI.GREEN if pd > 0 else (MetaUI.RED if pd < 0 else MetaUI.DIM)
	else:
		var sd = int(rk.get("stars_delta", 0))
		text = ("%+d 星" % sd) if sd != 0 else "星数不变"
		col = MetaUI.GREEN if sd > 0 else (MetaUI.RED if sd < 0 else MetaUI.DIM)
	if bool(rk.get("tier_up", false)):
		text = "晋升 " + Ranked.tier_name(t)
		col = MetaUI.GOLD_HI
	elif bool(rk.get("promoted", false)):
		text = "晋级 " + Ranked.rank_title(to)
		col = MetaUI.GOLD_HI
	elif bool(rk.get("demoted", false)):
		text = "降级 " + Ranked.rank_title(to)
		col = MetaUI.RED
	var l = MetaUI.label(text, 14, col)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	return h
