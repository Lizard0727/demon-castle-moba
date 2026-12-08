class_name MetaRankProfilePanel
extends PanelContainer
## Rank panel of the profile screen: big badge, rank title, stars / ladder points, season name and days left, streaks,
## season record, shields, and a strip of all tiers (reached ones lit).

var profile: ProfileStore


func _init(p_profile: ProfileStore = null) -> void:
	profile = p_profile
	var st: Dictionary = profile.ranked_state() if profile != null else Ranked.default_state(1)
	var t = int(st["tier"])
	add_theme_stylebox_override("panel", MetaUI.box(Color(0.05, 0.04, 0.08, 0.92), Ranked.tier_color(t).darkened(0.25), 2, 5, 14))
	var v = MetaUI.vbox(8)
	add_child(v)
	var head = MetaUI.hbox(16)
	v.add_child(head)
	var badge = MetaRankBadge.new(t, int(st["div"]), 104.0)
	head.add_child(badge)
	var col = MetaUI.vbox(3)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(col)
	col.add_child(MetaUI.label("排位赛", 14, MetaUI.DIM))
	col.add_child(MetaUI.label(Ranked.rank_title(st), 28, Ranked.tier_color(t).lightened(0.25)))
	var sr = MetaUI.hbox(10)
	col.add_child(sr)
	var stars = MetaRankStars.new(t, int(st["stars"]), 12.0)
	stars.points = int(st["points"])
	sr.add_child(stars)
	if Ranked.is_ladder(t):
		sr.add_child(MetaUI.label("深渊榜 第 %d 名" % Ranked.ladder_rank(int(st["points"])), 15, MetaUI.GOLD_HI))
	var season = Ranked.season_at()
	col.add_child(MetaUI.label("%s  ·  剩余 %d 天" % [season["name"], int(season["days_left"])], 14, MetaUI.DIM))
	var games = int(st["games"])
	var wr = int(round(100.0 * float(st["wins"]) / float(games))) if games > 0 else 0
	var streak_text = "%d 连胜" % int(st["win_streak"]) if int(st["win_streak"]) >= 2 else ("%d 连败" % int(st["loss_streak"]) if int(st["loss_streak"]) >= 2 else "无连胜")
	col.add_child(MetaUI.label("本赛季 %d 场  %d 胜  胜率 %d%%  ·  %s" % [games, int(st["wins"]), wr, streak_text], 14, MetaUI.CREAM))
	var info = MetaUI.vbox(3)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(info)
	info.add_child(MetaUI.label("赛季最高  %s" % Ranked.tier_name(int(st["best_tier"])), 14, MetaUI.GOLD_HI))
	info.add_child(MetaUI.label("历史最高  %s" % Ranked.tier_name(int(st["best_ever"])), 14, MetaUI.DIM))
	info.add_child(MetaUI.label("保星卡  ×%d" % int(st["shields"]), 14, MetaUI.ESSENCE))
	var bans = Ranked.ban_count(t)
	info.add_child(MetaUI.label("禁用阶段  %s" % ("每队 %d 个" % bans if bans > 0 else "未开启"), 14, MetaUI.CREAM if bans > 0 else MetaUI.DIM))
	info.add_child(MetaUI.label("奖励加成  ×%.2f" % Ranked.reward_mult(t), 14, MetaUI.GOLD_HI if Ranked.reward_mult(t) > 1.0 else MetaUI.DIM))
	var strip = MetaUI.hbox(6)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(strip)
	for i in range(Ranked.tier_count()):
		var cell = MetaRankBadge.new(i, 0, 42.0)
		cell.show_numeral = false
		cell.animate = false
		var reached = Ranked.tier_id(i) in (st["reached"] as Array) or i <= int(st["best_ever"])
		cell.modulate = Color(1, 1, 1, 1.0 if reached else 0.28)
		if i == t:
			cell.scale = Vector2(1.18, 1.18)
			cell.pivot_offset = Vector2(21, 21)
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		var fr: Dictionary = Ranked.cfg().get("first_reach", [])[i] if i < (Ranked.cfg().get("first_reach", []) as Array).size() else {}
		cell.tooltip_text = "%s\n%s" % [Ranked.tier_name(i), ("首次到达奖励：旧印 %d  精粹 %d" % [int(fr.get("gold", 0)), int(fr.get("essence", 0))]) if i > 0 else "初始段位"]
		strip.add_child(cell)
