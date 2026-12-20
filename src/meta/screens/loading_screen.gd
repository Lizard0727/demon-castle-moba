class_name MetaLoadingScreen
extends MetaScreen
## Loading screen: 10 player cards with portraits and progress bars filling at different speeds,
## rotating tips and the player's hero splash behind. Emits `finished` when every bar is full.

signal finished

var config: Dictionary = {}
var _bars: Array = []        # {bar, pct_label, speed, value}
var _elapsed: float = 0.0
var _min_secs: float = 4.5
var _done: bool = false
var _tip_label: Label
var _tip_idx: int = 0
var _tip_time: float = 0.0
var _title: Label
var _rng := RandomNumberGenerator.new()
var _editing: bool = false   ## build editor open: hold the transition into the match
var _me_hero: String = ""


func _build() -> void:
	_rng.randomize()
	var lc = MetaData.config().get("loading", {})
	_min_secs = float(lc.get("min_secs", 4.5))
	add_background(Color(0.25, 0.08, 0.3), Color(0.05, 0.2, 0.25), 0.4)
	var me: Dictionary = {}
	for p in config["players"]:
		if bool(p["is_player"]):
			me = p
	# player splash
	var splash = TextureRect.new()
	splash.texture = MetaUI.concept(str(me.get("hero", "")))
	splash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	splash.stretch_mode = TextureRect.STRETCH_SCALE
	splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash.offset_left = 440
	splash.offset_right = 440 + 420
	splash.offset_top = 40
	splash.offset_bottom = 40 + 560
	splash.modulate = Color(1, 1, 1, 0.0)
	var m = ShaderMaterial.new()
	m.shader = load("res://assets/shaders/ui_feather.gdshader")
	splash.material = m
	add_child(splash)
	create_tween().tween_property(splash, "modulate:a", 0.38, 1.2)
	# title
	_title = MetaUI.label("正在进入魔王城", 30, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_title.anchor_right = 1.0
	_title.offset_top = 14
	_title.offset_bottom = 54
	add_child(_title)
	var sub = MetaUI.label("你的英雄：%s  ·  %s" % [MetaData.hero_name(str(me.get("hero", ""))), str(MetaData.hero(str(me.get("hero", ""))).get("cls", ""))], 16, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	sub.anchor_right = 1.0
	sub.offset_top = 52
	sub.offset_bottom = 78
	add_child(sub)
	# rows
	var rows = MetaUI.vbox(10)
	rows.anchor_right = 1.0
	rows.offset_left = 50
	rows.offset_right = -50
	rows.offset_top = 92
	add_child(rows)
	for team in [0, 1]:
		var tl = MetaUI.label("我方 · 守军" if team == 0 else "敌方 · 入侵者", 15, MetaUI.TEAM_COLORS[team])
		rows.add_child(tl)
		var row = MetaUI.hbox(12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		rows.add_child(row)
		for p in _team_in_seat_order(team):
			row.add_child(_make_card(p))
	# tips
	var tipbox = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.85), MetaUI.GOLD_DIM, 1, 4, 10)
	tipbox.anchor_left = 0.5
	tipbox.anchor_right = 0.5
	tipbox.anchor_top = 1.0
	tipbox.anchor_bottom = 1.0
	tipbox.offset_left = -360
	tipbox.offset_right = 360
	tipbox.offset_top = -62
	tipbox.offset_bottom = -14
	add_child(tipbox)
	_tip_label = MetaUI.label("", 17, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tipbox.add_child(_tip_label)
	_me_hero = str(me.get("hero", ""))
	if _me_hero != "":
		var bb = MetaButton.new("出装顺序", MetaButton.Kind.NORMAL, Vector2(190, 48))
		bb.name = "LoadingBuild"
		bb.anchor_left = 1.0
		bb.anchor_right = 1.0
		bb.anchor_top = 1.0
		bb.anchor_bottom = 1.0
		bb.offset_left = -240
		bb.offset_right = -50
		bb.offset_top = -62
		bb.offset_bottom = -14
		bb.pressed.connect(open_build_editor)
		add_child(bb)
	var tips = MetaData.config().get("tips", [])
	if not tips.is_empty():
		_tip_idx = _rng.randi() % tips.size()
		_tip_label.text = "提示：" + MetaData.tip(_tip_idx)


## The team's players in the seat order of champion select (config.seat_order), else by slot.
func _team_in_seat_order(team: int) -> Array:
	var by_slot = {}
	var out = []
	for p in config["players"]:
		if int(p["team"]) == team:
			by_slot[int(p["slot"])] = p
			out.append(p)
	var order = config.get("seat_order", [])
	if order is Array and order.size() == 2 and (order[team] as Array).size() == out.size():
		var seated = []
		for sl in order[team]:
			if by_slot.has(int(sl)):
				seated.append(by_slot[int(sl)])
		if seated.size() == out.size():
			return seated
	return out


## Two chips with each summoner spell's icon and name (both teams: the enemy's spells are first shown here).
static func spell_row(spells: Array, font_size: int = 13) -> Control:
	var row = MetaUI.hbox(4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.name = "Spells"
	for sp in spells:
		var def = MetaData.spell(str(sp))
		var col = MetaData.spell_color(str(sp))
		var chip = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.95), col.darkened(0.2), 1, 3, 2)
		var l = MetaUI.label("%s %s" % [def.get("icon", "?"), def.get("name", sp)], font_size, col)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip.add_child(l)
		chip.tooltip_text = "%s\n%s" % [def.get("name", sp), def.get("desc", "")]
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(chip)
	return row


func _make_card(p: Dictionary) -> Control:
	var is_you = bool(p.get("is_player", false))
	var team_col: Color = MetaUI.TEAM_COLORS[int(p["team"])]
	var card = MetaUI.panel(Color(0.06, 0.045, 0.1, 0.92), MetaUI.GOLD_HI if is_you else team_col.darkened(0.35), 3 if is_you else 2, 4, 6)
	card.custom_minimum_size = Vector2(216, 0)
	var v = MetaUI.vbox(3)
	card.add_child(v)
	var pt = MetaPortrait.new(str(p["hero"]), Vector2(204, 132))
	pt.border = team_col
	pt.custom_minimum_size = Vector2(204, 132)
	v.add_child(pt)
	v.add_child(MetaUI.label(MetaData.hero_short_name(str(p["hero"])), 17, MetaUI.GOLD_HI if is_you else MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER))
	var nm = MetaUI.label(str(p["name"]), 14, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	nm.clip_text = true
	v.add_child(nm)
	var lvl_txt = "玩家（你）" if is_you else (MetaData.bot_tag() if str(p.get("ai_level", "")) != "" else "玩家")   # online: humans are 玩家
	var lvl_col = MetaUI.GOLD_HI if is_you else MetaUI.DIM
	v.add_child(MetaUI.label(lvl_txt, 13, lvl_col, HORIZONTAL_ALIGNMENT_CENTER))
	var sr = MetaUI.hbox(6)   # summoner spells + 铭文徽记 badge (hover / hold: the three gems)
	sr.name = "SpellsRow"
	sr.alignment = BoxContainer.ALIGNMENT_CENTER
	sr.add_child(spell_row(p.get("spells", [])))
	var badge = MetaRuneBadge.from_player(p, "", 24)
	badge.name = "RuneBadge"
	sr.add_child(badge)
	v.add_child(sr)
	var bar = MetaUI.bar(team_col, 10)
	v.add_child(bar)
	_bars.append({"bar": bar, "speed": _rng.randf_range(float(MetaData.config().get("loading", {}).get("speed_min", 0.18)), float(MetaData.config().get("loading", {}).get("speed_max", 0.45))), "value": 0.0})
	return card


func on_escape() -> void:
	pass


## Opens the 出装顺序 editor for the player's hero; the match start waits until it is closed.
func open_build_editor() -> MetaBuildEditor:
	_editing = true
	var e = MetaBuildEditor.open(self, _me_hero, profile if profile != null else ProfileStore.shared())
	e.closed.connect(func(): _editing = false)
	return e


func _process(delta: float) -> void:
	if _bars.is_empty() or _done or _editing:
		return
	_elapsed += delta
	var all_full = true
	for b in _bars:
		b["value"] = minf(1.0, float(b["value"]) + float(b["speed"]) * delta * (0.7 + 0.6 * _rng.randf()))
		(b["bar"] as ProgressBar).value = float(b["value"])
		if float(b["value"]) < 1.0:
			all_full = false
	_tip_time += delta
	if _tip_time > 3.0:
		_tip_time = 0.0
		var tips = MetaData.config().get("tips", [])
		if not tips.is_empty():
			_tip_idx = (_tip_idx + 1) % tips.size()
			_tip_label.text = "提示：" + MetaData.tip(_tip_idx)
	if all_full and _elapsed >= _min_secs:
		_done = true
		_title.text = "准备就绪"
		var tw = create_tween()
		tw.tween_interval(0.4)
		tw.tween_callback(func(): finished.emit())
