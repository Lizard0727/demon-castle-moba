class_name MetaProfileScreen
extends MetaScreen
## 个人资料: rename the account, level and xp, lifetime totals and favourite heroes (by mastery).

signal profile_changed

var _name_edit: LineEdit


func _build() -> void:
	add_background(Color(0.3, 0.12, 0.4), Color(0.1, 0.25, 0.3), 0.3)
	add_content(true, "个人资料")
	var split = MetaUI.hbox(16)
	_content.add_child(split)
	split.add_child(_build_account())
	var right = MetaUI.vbox(10)   # rank panel above the lifetime stats
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(MetaRankProfilePanel.new(profile))
	var stats = _build_stats()
	stats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stats)
	split.add_child(right)


func _build_account() -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	p.custom_minimum_size = Vector2(430, 0)
	var v = MetaUI.vbox(10)
	p.add_child(v)
	var top = MetaUI.hbox(14)
	v.add_child(top)
	var av = MetaUI.panel(Color(0.2, 0.12, 0.28), MetaUI.GOLD, 3, 6, 0)
	av.custom_minimum_size = Vector2(84, 84)
	top.add_child(av)
	var avl = MetaUI.label("魔", 52, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	avl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	av.add_child(avl)
	var col = MetaUI.vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(col)
	col.add_child(MetaUI.label("账号名称", 14, MetaUI.DIM))
	var nr = MetaUI.hbox(6)
	col.add_child(nr)
	_name_edit = LineEdit.new()
	_name_edit.text = profile.account_name()
	_name_edit.max_length = 12
	_name_edit.custom_minimum_size = Vector2(170, 38)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_name_edit)
	var save = MetaButton.new("保存", MetaButton.Kind.NORMAL, Vector2(70, 38))
	save.pressed.connect(func():
		profile.set_account_name(_name_edit.text)
		_name_edit.text = profile.account_name()
		MetaUI.toast(self, "名称已更新", MetaUI.GREEN)
		profile_changed.emit())
	nr.add_child(save)
	var lp = profile.level_progress(profile.xp_total())
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var lr = MetaUI.hbox(10)
	lr.add_child(MetaUI.label("等级 %d" % int(lp["level"]), 26, MetaUI.GOLD_HI))
	v.add_child(lr)
	var bar = MetaUI.bar(MetaUI.GOLD, 14)
	bar.value = float(lp["frac"])
	v.add_child(bar)
	v.add_child(MetaUI.label(("经验 %d / %d" % [int(lp["into"]), int(lp["need"])]) if int(lp["need"]) > 0 else "已满级", 14, MetaUI.DIM))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var cr = MetaUI.hbox(24)
	v.add_child(cr)
	var g = make_currency("gold", profile.gold())
	var gw = MetaUI.hbox(6)
	gw.add_child(MetaUI.label("旧印", 15, MetaUI.DIM))
	gw.add_child(g["box"])
	cr.add_child(gw)
	var e = make_currency("essence", profile.essence())
	var ew = MetaUI.hbox(6)
	ew.add_child(MetaUI.label("精粹", 15, MetaUI.DIM))
	ew.add_child(e["box"])
	cr.add_child(ew)
	v.add_child(MetaUI.label("已拥有英雄 %d / %d" % [profile.owned_ids().size(), MetaData.heroes().size()], 16, MetaUI.CREAM))
	v.add_child(MetaUI.spacer(false))
	var reset = MetaButton.new("重置存档", MetaButton.Kind.DANGER, Vector2(0, 40))
	reset.pressed.connect(func():
		var d = MetaDialog.ask(self, "重置存档", "将清空等级、货币、已购英雄与战绩，且无法恢复。确定吗？", "重置", "取消", true)
		d.confirmed.connect(func():
			profile.reset()
			profile_changed.emit()
			back_requested.emit()))
	v.add_child(reset)
	return p


func _stat_row(title: String, value: String, color: Color = MetaUI.CREAM) -> Control:
	var row = MetaUI.hbox(8)
	var l = MetaUI.label(title, 16, MetaUI.DIM)
	l.custom_minimum_size = Vector2(140, 0)
	row.add_child(l)
	row.add_child(MetaUI.label(value, 18, color))
	return row


func _build_stats() -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v = MetaUI.vbox(8)
	p.add_child(v)
	v.add_child(MetaUI.label("生涯数据", 22, MetaUI.GOLD_HI))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var st = profile.stats()
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	var d = maxi(int(st["deaths"]), 1)
	var rows = [
		["总场次", str(int(st["matches"])), MetaUI.CREAM], ["胜率", "%d%%" % int(round(profile.win_rate() * 100.0)), MetaUI.GOLD_HI],
		["击杀", str(int(st["kills"])), MetaUI.CREAM], ["死亡", str(int(st["deaths"])), MetaUI.CREAM],
		["助攻", str(int(st["assists"])), MetaUI.CREAM], ["KDA", "%.2f" % ((float(st["kills"]) + float(st["assists"])) / float(d)), MetaUI.GOLD_HI],
		["总补刀", str(int(st["minions"])), MetaUI.CREAM], ["摧毁防御塔", str(int(st["towers"])), MetaUI.CREAM],
		["总输出", str(int(st["damage"])), MetaUI.CREAM], ["总治疗", str(int(st["healing"])), MetaUI.GREEN],
		["MVP 次数", str(int(st["mvps"])), MetaUI.GOLD_HI], ["游戏时长", "%d 分钟" % int(float(st["seconds"]) / 60.0), MetaUI.CREAM],
	]
	for r in rows:
		grid.add_child(_stat_row(r[0], r[1], r[2]))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	v.add_child(MetaUI.label("常用英雄（熟练度）", 20, MetaUI.GOLD_HI))
	var favs = []
	for id in MetaData.hero_ids():
		var m = profile.hero_mastery(id)
		if int(m["xp"]) > 0:
			favs.append({"id": id, "m": m})
	favs.sort_custom(func(a, b): return int(a["m"]["xp"]) > int(b["m"]["xp"]))
	if favs.is_empty():
		v.add_child(MetaUI.label("还没有英雄熟练度，打一局试试", 15, MetaUI.DIM))
	for i in range(mini(4, favs.size())):
		var row = MetaUI.hbox(10)
		row.add_child(MetaPortrait.new(favs[i]["id"], Vector2(40, 40)))
		var nm = MetaUI.label(MetaData.hero_name(favs[i]["id"]), 16, MetaUI.CREAM)
		nm.custom_minimum_size = Vector2(200, 0)
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(nm)
		row.add_child(MetaUI.label("Lv.%d" % int(favs[i]["m"]["level"]), 16, MetaUI.GOLD_HI))
		var b = MetaUI.bar(MetaUI.ESSENCE, 10)
		b.value = float(favs[i]["m"]["frac"])
		b.custom_minimum_size = Vector2(160, 10)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
		v.add_child(row)
	return p
