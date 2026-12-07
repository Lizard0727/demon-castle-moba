class_name MetaPracticeScreen
extends MetaScreen
## Practice setup: choose the AI level and (optionally) the hero of each of the 9 bots, then start.
## Emits `start_requested(overrides)` with {"levels": {slot: id}, "heroes": {slot: id}, "names": {slot: name}, "map": "classic" | "canyon"}.

signal start_requested(overrides: Dictionary)

var _level_cyclers: Dictionary = {}
var _hero_cyclers: Dictionary = {}
var _names: Dictionary = {}
var _name_labels: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _map_cycler: MetaCycler = null   # map picker: 经典 / 峡谷


func _build() -> void:
	_rng.randomize()
	add_background(Color(0.3, 0.12, 0.4), Color(0.1, 0.25, 0.3), 0.4)
	add_content(true, "练习模式")
	var v = MetaUI.vbox(10)
	_content.add_child(v)
	var intro = MetaUI.label("自选 AI 队友与对手的水平与英雄。选择「随机」则按匹配权重随机分配。你的英雄在下一步选择。", 15, MetaUI.DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(intro)
	var cols = MetaUI.hbox(14)
	v.add_child(cols)
	_reroll_names()
	for team in [0, 1]:
		cols.add_child(_build_team(team))
	v.add_child(MetaUI.spacer(false))
	# presets
	var pr = MetaUI.hbox(6)
	v.add_child(pr)
	var pl = MetaUI.label("全体 AI 设为：", 15, MetaUI.DIM)
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pr.add_child(pl)
	var rnd = MetaButton.new("随机", MetaButton.Kind.NORMAL, Vector2(76, 34))
	rnd.pressed.connect(_set_all.bind(""))
	pr.add_child(rnd)
	for lv in MetaData.ai_levels():
		var b = MetaButton.new(str(lv["name"]), MetaButton.Kind.NORMAL, Vector2(0, 34))
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_color", MetaData.ai_level_color(str(lv["id"])))
		b.pressed.connect(_set_all.bind(str(lv["id"])))
		pr.add_child(b)
	var foot = MetaUI.hbox(12)
	v.add_child(foot)
	var rn = MetaButton.new("重新生成名字", MetaButton.Kind.NORMAL, Vector2(160, 46))
	rn.pressed.connect(func():
		_reroll_names()
		for s in _name_labels.keys():
			(_name_labels[s] as Label).text = str(_names[s]))
	foot.add_child(rn)
	var rh = MetaButton.new("英雄全部随机", MetaButton.Kind.NORMAL, Vector2(160, 46))
	rh.pressed.connect(func():
		for c in _hero_cyclers.values():
			(c as MetaCycler).select_id("", false))
	foot.add_child(rh)
	foot.add_child(MetaUI.spacer())
	var ml = MetaUI.label("地图：", 15, MetaUI.DIM)
	ml.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(ml)
	_map_cycler = MetaCycler.new(110)
	foot.add_child(_map_cycler)
	var map_opts = []
	for m in MapData.list_maps():
		map_opts.append({"id": str(m["id"]), "text": str(m["name"])})
	_map_cycler.set_options(map_opts, profile.last_map() if profile != null else "classic")
	var go = MetaButton.new("进入英雄选择", MetaButton.Kind.PRIMARY, Vector2(260, 54))
	go.pressed.connect(_on_start)
	foot.add_child(go)


func _reroll_names() -> void:
	var used = []
	for s in range(1, 10):
		var n = MatchBuilder.random_name(_rng, used)
		used.append(n)
		_names[s] = n


func _build_team(team: int) -> Control:
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.TEAM_COLORS[team].darkened(0.3), 2, 5, 12)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v = MetaUI.vbox(14)
	p.add_child(v)
	v.add_child(MetaUI.label("我方 · 守军" if team == 0 else "敌方 · 入侵者", 20, MetaUI.TEAM_COLORS[team]))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var level_opts = [{"id": "", "text": "随机（加权）", "color": MetaUI.DIM}]
	for lv in MetaData.ai_levels():
		level_opts.append({"id": str(lv["id"]), "text": str(lv["name"]), "color": MetaData.ai_level_color(str(lv["id"]))})
	var hero_opts = [{"id": "", "text": "随机英雄", "color": MetaUI.DIM}]
	for h in MetaData.heroes():
		hero_opts.append({"id": str(h["id"]), "text": MetaData.hero_short_name(str(h["id"]))})
	for i in range(5):
		var slot = team * 5 + i
		var row = MetaUI.hbox(8)
		row.custom_minimum_size = Vector2(0, 40)
		v.add_child(row)
		if slot == 0:
			var yl = MetaUI.label("你（玩家）", 17, MetaUI.GOLD_HI)
			yl.custom_minimum_size = Vector2(120, 38)
			yl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(yl)
			var note = MetaUI.label("英雄在下一步选择", 14, MetaUI.DIM)
			note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(note)
			continue
		var nm = MetaUI.label(str(_names[slot]), 16, MetaUI.CREAM)
		nm.custom_minimum_size = Vector2(98, 38)
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nm.clip_text = true
		row.add_child(nm)
		_name_labels[slot] = nm
		var lc = MetaCycler.new(120)
		row.add_child(lc)
		lc.set_options(level_opts, "")
		_level_cyclers[slot] = lc
		var hc = MetaCycler.new(78)
		row.add_child(hc)
		hc.set_options(hero_opts, "")
		_hero_cyclers[slot] = hc
	return p


func _set_all(level_id: String) -> void:
	for c in _level_cyclers.values():
		(c as MetaCycler).select_id(level_id, false)


func _on_start() -> void:
	var levels = {}
	var heroes = {}
	var names = {}
	for s in _level_cyclers.keys():
		var lv = (_level_cyclers[s] as MetaCycler).current_id()
		if lv != "":
			levels[s] = lv
		var h = (_hero_cyclers[s] as MetaCycler).current_id()
		if h != "":
			heroes[s] = h
		names[s] = _names[s]
	# no duplicate preset heroes inside a team
	for team in [0, 1]:
		var seen = {}
		for i in range(5):
			var s = team * 5 + i
			if heroes.has(s):
				if seen.has(heroes[s]):
					MetaUI.toast(self, "同一队伍不能选择相同的英雄：" + MetaData.hero_short_name(heroes[s]), MetaUI.RED)
					return
				seen[heroes[s]] = true
	var map_id = _map_cycler.current_id() if _map_cycler != null else "classic"
	if profile != null:
		profile.set_last_map(map_id)
	start_requested.emit({"levels": levels, "heroes": heroes, "names": names, "map": map_id})
