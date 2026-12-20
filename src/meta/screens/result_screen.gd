class_name MetaResultScreen
extends MetaScreen
## Post-match screen built from a MatchResult dictionary (see design/roadmap-v2.md): victory / defeat banner,
## MVP highlight, two scoreboards, team stats, reward panel (animated xp bar) and navigation buttons.
## Set `result` (normalised via MatchBuilder.normalize_result) and `rewards` (ProfileStore.add_rewards output,
## empty = review mode) before adding to the tree.

signal again
signal to_lobby

var result: Dictionary = {}
var rewards: Dictionary = {}
var review: bool = false
## Review mode (match history): the rank change stored with the match (entry["rank"]).
var rank_change: Dictionary = {}

const COL_PORTRAIT := 38
const COL_NAME := 140
const COL_LV := 30
const COL_KDA := 82
const COL_CS := 40
const COL_GOLD := 58
const COL_DEALT := 58
const COL_TAKEN := 58
const COL_HEAL := 50
const COL_TOWER := 30
const COL_ITEMS := 154
const COL_SCORE := 74

var _win: bool = false
var _banner: Control
var _banner_label: Label
var _banner_fx: float = 0.0
var _rows: Array = []
var _xp_bar: ProgressBar
var _lvl_label: Label
var _level_up_label: Label


func _build() -> void:
	var team = int(result.get("player_team", 0))
	_win = int(result.get("winner", 0)) == team
	if _win:
		add_background(Color(0.55, 0.38, 0.1), Color(0.3, 0.14, 0.4), 0.8)
	else:
		add_background(Color(0.5, 0.08, 0.1), Color(0.15, 0.08, 0.3), 0.4)
	var margin = MarginContainer.new()
	MetaUI.fill(margin)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)
	var split = MetaUI.hbox(14)
	margin.add_child(split)
	var left = MetaUI.vbox(6)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	_build_banner(left)
	_build_team_stats(left)
	var mvp = int(result.get("mvp_slot", -1))
	var you = int(result.get("player_slot", 0))
	for t in [team, 1 - team]:
		left.add_child(_build_table(t, mvp, you))
	split.add_child(_build_side(you))
	_play_intro()
	if not review and rewards.has("ranked"):
		get_tree().create_timer(2.7).timeout.connect(_open_rank_card)   # after the reward bars finished


# ----------------------------------------------------------------------------- banner

func _build_banner(parent: Control) -> void:
	_banner = Control.new()
	_banner.custom_minimum_size = Vector2(0, 92)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.draw.connect(_draw_banner)
	parent.add_child(_banner)
	var col = Color(1.0, 0.82, 0.38) if _win else Color(0.95, 0.3, 0.32)
	_banner_label = MetaUI.label("胜 利" if _win else "失 败", 76, col, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_label.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0.02, 0.95) if _win else Color(0.2, 0.0, 0.03, 0.95))
	_banner_label.add_theme_constant_override("outline_size", 10)
	_banner_label.anchor_right = 1.0
	_banner_label.anchor_bottom = 1.0
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner.add_child(_banner_label)
	var info = MetaUI.label("%s  ·  用时 %s" % [{"practice": "练习模式", "ranked": "排位赛"}.get(str(result.get("mode", "5v5")), "5v5 对战"), MetaData.fmt_time(float(result.get("duration", 0.0)))], 15, MetaUI.DIM)
	info.position = Vector2(8, 14)   # under the banner's top gold line (cy - 36), not through it
	_banner.add_child(info)
	_banner.resized.connect(func(): _banner_label.pivot_offset = _banner.size * 0.5)


func _draw_banner() -> void:
	var s = _banner.size
	var col = Color(1.0, 0.8, 0.35) if _win else Color(0.9, 0.2, 0.25)
	var cy = s.y * 0.5
	var half = s.x * 0.5 * _banner_fx
	for i in range(8):
		var a = 0.05 * (1.0 - float(i) / 8.0) * _banner_fx
		_banner.draw_rect(Rect2(s.x * 0.5 - half, cy - 4.0 - i * 5.0, half * 2.0, 8.0 + i * 10.0), Color(col.r, col.g, col.b, a))
	_banner.draw_line(Vector2(s.x * 0.5 - half, cy + 36.0), Vector2(s.x * 0.5 + half, cy + 36.0), col, 2.0)
	_banner.draw_line(Vector2(s.x * 0.5 - half, cy - 36.0), Vector2(s.x * 0.5 + half, cy - 36.0), col, 2.0)


func _set_fx(v: float) -> void:
	_banner_fx = v
	_banner.queue_redraw()


func _play_intro() -> void:
	_banner_label.scale = Vector2(2.2, 2.2)
	_banner_label.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(_banner_label, "modulate:a", 1.0, 0.2)
	tw.parallel().tween_property(_banner_label, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(_set_fx, 0.0, 1.0, 0.8).set_ease(Tween.EASE_OUT)
	for i in range(_rows.size()):
		var r: Control = _rows[i]
		r.modulate.a = 0.0
		var t2 = create_tween()
		t2.tween_interval(0.35 + 0.06 * i)
		t2.tween_property(r, "modulate:a", 1.0, 0.25)


# ----------------------------------------------------------------------------- team stats

func _build_team_stats(parent: Control) -> void:
	var team = int(result.get("player_team", 0))
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.GOLD_DIM, 1, 4, 6)
	parent.add_child(p)
	var row = MetaUI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(row)
	var metrics = [["击杀", "team_kills"], ["防御塔", "team_towers"], ["深渊巨兽", "dragons"], ["魔王", "bosses"]]
	for m in metrics:
		var arr: Array = result.get(m[1], [0, 0])
		var cell = MetaUI.hbox(8)
		cell.custom_minimum_size = Vector2(205, 0)
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(MetaUI.label(str(int(arr[team])), 22, MetaUI.TEAM_COLORS[0]))
		cell.add_child(MetaUI.label(m[0], 15, MetaUI.DIM))
		cell.add_child(MetaUI.label(str(int(arr[1 - team])), 22, MetaUI.TEAM_COLORS[1]))
		row.add_child(cell)
		if m != metrics[metrics.size() - 1]:
			var sep = ColorRect.new()
			sep.color = Color(MetaUI.GOLD_DIM.r, MetaUI.GOLD_DIM.g, MetaUI.GOLD_DIM.b, 0.5)
			sep.custom_minimum_size = Vector2(1, 22)
			row.add_child(sep)


# ----------------------------------------------------------------------------- scoreboard

func _cell(text: String, width: int, size: int = 14, color: Color = MetaUI.CREAM, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l = MetaUI.label(text, size, color, align)
	l.custom_minimum_size = Vector2(width, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	return l


func _build_table(team: int, mvp_slot: int, you_slot: int) -> Control:
	var is_mine = team == int(result.get("player_team", 0))
	var won = int(result.get("winner", 0)) == team
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.TEAM_COLORS[0] if is_mine else MetaUI.TEAM_COLORS[1], 2, 4, 6)
	var v = MetaUI.vbox(2)
	p.add_child(v)
	var head = MetaUI.hbox(4)
	v.add_child(head)
	var title = _cell("%s · %s" % ["我方" if is_mine else "敌方", "胜利" if won else "失败"], COL_PORTRAIT + COL_NAME + 4, 15, MetaUI.GOLD_HI if won else MetaUI.RED, HORIZONTAL_ALIGNMENT_LEFT)
	head.add_child(title)
	for h in [["等级", COL_LV], ["K / D / A", COL_KDA], ["补刀", COL_CS], ["金币", COL_GOLD], ["输出", COL_DEALT], ["承伤", COL_TAKEN], ["治疗", COL_HEAL], ["塔", COL_TOWER], ["装备", COL_ITEMS], ["评分", COL_SCORE]]:
		head.add_child(_cell(h[0], h[1], 12, MetaUI.DIM))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	for pl in result["players"]:
		if int(pl["team"]) != team:
			continue
		var r = _make_row(pl, int(pl["slot"]) == mvp_slot, int(pl["slot"]) == you_slot)
		v.add_child(r)
		_rows.append(r)
	return p


func _item_cell(id: String) -> Control:
	var c = PanelContainer.new()
	c.custom_minimum_size = Vector2(24, 24)
	c.add_theme_stylebox_override("panel", MetaUI.box(Color(0.03, 0.02, 0.05), Color(0.3, 0.25, 0.2) if id == "" else MetaUI.GOLD_DIM, 1, 2, 0))
	c.tooltip_text = str(MetaData.item(id).get("name", "")) if id != "" else ""
	if id != "":
		var t = MetaUI.item_icon(id)
		if t != null:
			var tr = TextureRect.new()
			tr.texture = t
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.add_child(tr)
		else:
			var nm = str(MetaData.item(id).get("name", "?"))
			c.add_child(MetaUI.label(nm.substr(0, 1), 14, MetaUI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	return c


func _make_row(pl: Dictionary, is_mvp: bool, is_you: bool) -> Control:
	var bg = Color(0.1, 0.075, 0.14, 0.9)
	var border = Color(0, 0, 0, 0)
	if is_you:
		bg = Color(0.2, 0.15, 0.08, 0.95)
	if is_mvp:
		border = MetaUI.GOLD_HI
	var row = PanelContainer.new()
	row.add_theme_stylebox_override("panel", MetaUI.box(bg, border, 2 if is_mvp else 0, 3, 2))
	var h = MetaUI.hbox(4)
	row.add_child(h)
	var pw = Control.new()
	pw.custom_minimum_size = Vector2(COL_PORTRAIT, 36)
	var pt = MetaPortrait.new(str(pl.get("hero", "")), Vector2(36, 36))
	pt.border = MetaUI.TEAM_COLORS[int(pl["team"])]
	pw.add_child(pt)
	h.add_child(pw)
	var nc = MetaUI.vbox(0)
	nc.custom_minimum_size = Vector2(COL_NAME, 0)
	nc.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_row = MetaUI.hbox(4)
	var nm = MetaUI.label(str(pl.get("name", "")), 14, MetaUI.GOLD_HI if is_you else MetaUI.CREAM)
	nm.clip_text = true
	nm.custom_minimum_size = Vector2(0, 0)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(nm)
	if is_mvp:
		var tag = MetaUI.panel(MetaUI.GOLD_HI, MetaUI.GOLD_HI, 0, 2, 1)
		tag.add_child(MetaUI.label("MVP", 11, Color(0.12, 0.06, 0.02)))
		name_row.add_child(tag)
	nc.add_child(name_row)
	var ai = str(pl.get("ai_level", ""))
	var sub = "玩家（你）" if is_you else (MetaData.bot_tag() if ai != "" else "玩家")
	nc.add_child(MetaUI.label("%s · %s" % [MetaData.hero_short_name(str(pl.get("hero", ""))), sub], 11, MetaUI.DIM if ai != "" and not is_you else MetaUI.GOLD_HI))
	h.add_child(nc)
	h.add_child(_cell(str(int(pl.get("level", 1))), COL_LV))
	h.add_child(_cell("%d / %d / %d" % [int(pl.get("kills", 0)), int(pl.get("deaths", 0)), int(pl.get("assists", 0))], COL_KDA))
	h.add_child(_cell(str(int(pl.get("minions", 0)) + int(pl.get("monsters", 0))), COL_CS))
	h.add_child(_cell(_k(int(pl.get("gold_earned", 0))), COL_GOLD, 13, MetaUI.GOLD_HI))
	h.add_child(_cell(_k(int(pl.get("damage_dealt", 0))), COL_DEALT, 13))
	h.add_child(_cell(_k(int(pl.get("damage_taken", 0))), COL_TAKEN, 13))
	h.add_child(_cell(_k(int(pl.get("healing", 0))), COL_HEAL, 13, MetaUI.GREEN))
	h.add_child(_cell(str(int(pl.get("towers", 0))), COL_TOWER))
	var items = HBoxContainer.new()
	items.add_theme_constant_override("separation", 2)
	items.custom_minimum_size = Vector2(COL_ITEMS, 0)
	items.alignment = BoxContainer.ALIGNMENT_CENTER
	var ids: Array = pl.get("items", [])
	for i in range(6):
		items.add_child(_item_cell(str(ids[i]) if i < ids.size() else ""))
	h.add_child(items)
	var score = float(pl.get("score", 0.0))
	var grade = MetaData.grade_for(score)
	var sc = MetaUI.hbox(4)
	sc.custom_minimum_size = Vector2(COL_SCORE, 0)
	sc.alignment = BoxContainer.ALIGNMENT_CENTER
	sc.add_child(MetaUI.label("%.1f" % score, 13, MetaUI.CREAM))
	var chip = MetaUI.panel(MetaData.grade_color(grade).darkened(0.55), MetaData.grade_color(grade), 1, 3, 2)
	chip.custom_minimum_size = Vector2(28, 0)
	chip.add_child(MetaUI.label(grade, 13, MetaData.grade_color(grade), HORIZONTAL_ALIGNMENT_CENTER))
	sc.add_child(chip)
	h.add_child(sc)
	return row


func _k(v: int) -> String:
	return "%.1fk" % (v / 1000.0) if v >= 1000 else str(v)


# ----------------------------------------------------------------------------- rewards

func _build_side(you_slot: int) -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD, 2, 5, 14)
	p.custom_minimum_size = Vector2(290, 0)
	var v = MetaUI.vbox(8)
	p.add_child(v)
	v.add_child(MetaUI.label("对局回顾" if review else "对局奖励", 24, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	var me = ProfileStore.player_entry(result)
	var hero = str(me.get("hero", ""))
	var head = MetaUI.hbox(10)
	var pt = MetaPortrait.new(hero, Vector2(64, 64))
	pt.border = MetaUI.GOLD
	head.add_child(pt)
	var hv = MetaUI.vbox(2)
	hv.add_child(MetaUI.label(MetaData.hero_name(hero), 16, MetaUI.CREAM))
	var grade = MetaData.grade_for(float(me.get("score", 0.0)))
	var gl = MetaUI.hbox(6)
	gl.add_child(MetaUI.label("评分", 13, MetaUI.DIM))
	gl.add_child(MetaUI.label(grade, 26, MetaData.grade_color(grade)))
	gl.add_child(MetaUI.label("%.1f" % float(me.get("score", 0.0)), 14, MetaUI.CREAM))
	hv.add_child(gl)
	head.add_child(hv)
	v.add_child(head)
	v.add_child(MetaUI.label("%d 杀  %d 死  %d 助攻" % [int(me.get("kills", 0)), int(me.get("deaths", 0)), int(me.get("assists", 0))], 15, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 2)
	v.add_child(grid)
	for st in [["输出伤害", _k(int(me.get("damage_dealt", 0)))], ["承受伤害", _k(int(me.get("damage_taken", 0)))], ["治疗量", _k(int(me.get("healing", 0)))], ["获得金币", _k(int(me.get("gold_earned", 0)))], ["补刀", str(int(me.get("minions", 0)) + int(me.get("monsters", 0)))], ["摧毁防御塔", str(int(me.get("towers", 0)))]]:
		grid.add_child(MetaUI.label(st[0], 13, MetaUI.DIM))
		grid.add_child(MetaUI.label(st[1], 14, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_RIGHT))
	if not review and not rewards.is_empty():
		v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
		var lrow = MetaUI.hbox(8)
		_lvl_label = MetaUI.label("Lv.%d" % int(rewards["xp_before"]["level"]), 22, MetaUI.GOLD_HI)
		lrow.add_child(_lvl_label)
		_level_up_label = MetaUI.label("", 16, MetaUI.GREEN)
		lrow.add_child(_level_up_label)
		v.add_child(lrow)
		_xp_bar = MetaUI.bar(MetaUI.GOLD, 16)
		_xp_bar.value = float(rewards["xp_before"]["frac"])
		v.add_child(_xp_bar)
		var xp_label = MetaUI.label("+0 经验", 15, MetaUI.CREAM)
		v.add_child(xp_label)
		var grow = _reward_row("gold", "旧印")
		var erow = _reward_row("essence", "精粹")
		v.add_child(grow["box"])
		v.add_child(erow["box"])
		var mrow = MetaUI.hbox(6)
		mrow.add_child(MetaUI.label("熟练度", 14, MetaUI.ESSENCE))
		var ml = MetaUI.label("+0", 16, MetaUI.ESSENCE)
		mrow.add_child(ml)
		var mb = rewards.get("mastery_after", {})
		if not mb.is_empty():
			mrow.add_child(MetaUI.label("Lv.%d" % int(mb["level"]), 14, MetaUI.DIM))
		v.add_child(mrow)
		_animate_rewards(xp_label, grow["label"], erow["label"], ml)
	var rc: Dictionary = rewards.get("ranked", {}) if not review else rank_change
	if not rc.is_empty():
		v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
		v.add_child(_rank_row(rc))
	v.add_child(MetaUI.spacer(false))
	if review:
		var back = MetaButton.new("返回", MetaButton.Kind.PRIMARY, Vector2(0, 52))
		back.pressed.connect(func(): to_lobby.emit())
		v.add_child(back)
	else:
		var a = MetaButton.new("再来一局", MetaButton.Kind.PRIMARY, Vector2(0, 52))
		a.pressed.connect(func(): again.emit())
		v.add_child(a)
		var b = MetaButton.new("回到大厅", MetaButton.Kind.NORMAL, Vector2(0, 44))
		b.pressed.connect(func(): to_lobby.emit())
		v.add_child(b)
	return p


## One-line rank summary for the side panel: small badge, new rank, star / point change, promotion / demotion tag.
func _rank_row(rc: Dictionary) -> Control:
	var to: Dictionary = rc.get("to", {})
	var row = MetaUI.hbox(8)
	row.add_child(MetaRankBadge.new(int(to.get("tier", 0)), int(to.get("div", 0)), 44.0))
	var col = MetaUI.vbox(0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	col.add_child(MetaUI.label("排位  " + Ranked.rank_title(to), 15, Ranked.tier_color(int(to.get("tier", 0))).lightened(0.25)))
	var bits = []
	if Ranked.is_ladder(int(to.get("tier", 0))):
		bits.append("%+d 点" % int(rc.get("points_delta", 0)))
	else:
		var sd = int(rc.get("stars_delta", 0))
		bits.append(("%+d 星" % sd) if sd != 0 else "星数不变")
	if bool(rc.get("tier_up", false)):
		bits.append("段位晋升")
	elif bool(rc.get("promoted", false)):
		bits.append("晋级")
	elif bool(rc.get("tier_down", false)):
		bits.append("跌段")
	elif bool(rc.get("demoted", false)):
		bits.append("降级")
	var good = bool(rc.get("win", false))
	col.add_child(MetaUI.label("  ".join(bits), 13, MetaUI.GREEN if good else (MetaUI.DIM if str(rc.get("protected", "")) != "" else MetaUI.RED)))
	return row


## Opens the animated rank card (promotion / demotion banner, stars).
func _open_rank_card() -> void:
	if not is_inside_tree() or review or not rewards.has("ranked"):
		return
	var card = MetaRankResultCard.new()
	card.change = rewards["ranked"]
	add_child(card)


func _reward_row(kind: String, text: String) -> Dictionary:
	var row = MetaUI.hbox(8)
	row.add_child(MetaIcon.new(kind, 22))
	var l = MetaUI.label("+0", 20, MetaUI.GOLD_HI if kind == "gold" else MetaUI.ESSENCE)
	row.add_child(l)
	row.add_child(MetaUI.label(text, 14, MetaUI.DIM))
	return {"box": row, "label": l}


func _animate_rewards(xp_label: Label, gold_label: Label, ess_label: Label, mastery_label: Label) -> void:
	var tw = create_tween()
	tw.tween_interval(0.9)
	tw.tween_method(func(v: float): xp_label.text = "+%d 经验" % int(v), 0.0, float(rewards["xp"]), 1.0)
	tw.parallel().tween_method(func(v: float): gold_label.text = "+%d" % int(v), 0.0, float(rewards["gold"]), 1.0)
	tw.parallel().tween_method(func(v: float): ess_label.text = "+%d" % int(v), 0.0, float(rewards["essence"]), 1.0)
	tw.parallel().tween_method(func(v: float): mastery_label.text = "+%d" % int(v), 0.0, float(rewards["mastery_xp"]), 1.0)
	var b: Dictionary = rewards["xp_before"]
	var a: Dictionary = rewards["xp_after"]
	var lvl_before = int(b["level"])
	var lvl_after = int(a["level"])
	# sequential bar animation (separate tween so level-ups can reset the bar)
	var bar_tw = create_tween()
	bar_tw.tween_interval(0.9)
	for lv in range(lvl_before, lvl_after):
		bar_tw.tween_property(_xp_bar, "value", 1.0, 0.5)
		bar_tw.tween_callback(func():
			_xp_bar.value = 0.0
			_lvl_label.text = "Lv.%d" % (lv + 1)
			_level_up_label.text = "升级！"
			MetaUI.sfx("level_up"))
	bar_tw.tween_property(_xp_bar, "value", float(a["frac"]), 0.6)
