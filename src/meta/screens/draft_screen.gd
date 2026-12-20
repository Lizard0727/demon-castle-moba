class_name MetaDraftScreen
extends MetaScreen
## Champion select: two team lists, hero grid, pick timer ring, hover preview, summoner spells,
## staggered bot picks and a chat strip. Emits `finished(config)` with the final MatchConfig.

signal finished(config: Dictionary)

var lobby: Dictionary = {}
var _cfg: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _slot_cards: Array = []
var _bot_lock_time: Dictionary = {}     # slot -> seconds
var _elapsed: float = 0.0
var _pick_secs: float = 30.0
var _player_slot: int = 0
var _selected: String = ""
var _hover: String = ""
var _locked_heroes: Array = [{}, {}]    # per team: hero_id -> slot
var _player_locked: bool = false
var _finished: bool = false
var _finish_timer: float = -1.0
var _spell_phase: bool = false        # 匹配: everyone locked -> last seconds to change summoner spells
var _spell_left: float = 0.0
var _spell_secs: float = 15.0
var _ring: MetaRing
var _phase_label: Label
var _hint_label: Label
var _status_label: Label
var _lock_btn: MetaButton
var _build_btn: MetaButton
var _grid: GridContainer
var _cards: Dictionary = {}
var _filter: String = "all"
var _search: String = ""
var _tab_buttons: Dictionary = {}
var _preview_box: PanelContainer
var _preview_id: String = ""
var _spell_buttons: Dictionary = {}
var _spells: Array = []
var _chat_box: VBoxContainer
var _chat_next: float = 5.0
var _cycle_t: float = 0.0
var _seats: Array = [[], []]           # per team: players in display (seat) order, see _seat_order()


func _build() -> void:
	_cfg = MetaData.config().get("draft", {})
	_rng.randomize()
	_pick_secs = float(_cfg.get("pick_secs", 30.0))
	_player_slot = int(lobby.get("player_slot", 0))
	for team in range(2):
		_seats[team] = _seat_order(team)
	lobby["seat_order"] = [[], []]
	for team in range(2):
		for p in _seats[team]:
			(lobby["seat_order"][team] as Array).append(int(p["slot"]))
	add_background(Color(0.25, 0.1, 0.35), Color(0.08, 0.22, 0.3), 0.3)
	var margin = MarginContainer.new()
	MetaUI.fill(margin)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var root = MetaUI.vbox(6)
	margin.add_child(root)
	_build_top(root)
	var body = MetaUI.hbox(12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	body.add_child(_build_team_col(0))
	body.add_child(_build_center())
	body.add_child(_build_team_col(1))
	_build_bottom(root)
	_init_slots()
	_chat_add("系统", "英雄选择开始，请在 %d 秒内锁定英雄。" % int(_pick_secs), MetaUI.DIM)
	if _conceals_enemy():
		_chat_add("系统", "大家同时选，先锁定先得；只看得到队友的选择，敌方英雄在加载界面公开。", MetaUI.DIM)
	_refresh_grid()
	_set_preview(_selected if _selected != "" else (MetaData.hero_ids()[0] if not MetaData.hero_ids().is_empty() else ""))


# ----------------------------------------------------------------------------- layout

func _build_top(root: Control) -> void:
	var top = MetaUI.hbox(12)
	top.custom_minimum_size = Vector2(0, 64)
	root.add_child(top)
	var leave = MetaButton.new("◀ 离开", MetaButton.Kind.NORMAL, Vector2(100, 38))
	leave.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	leave.pressed.connect(_on_leave)
	top.add_child(leave)
	var mode_txt = {"practice": "练习模式", "ranked": "排位赛"}.get(str(lobby.get("mode", "5v5")), "5v5 匹配对战")
	var ml = MetaUI.label(mode_txt, 16, MetaUI.DIM)
	ml.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(ml)
	top.add_child(MetaUI.spacer())
	var mid = MetaUI.vbox(0)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	_phase_label = MetaUI.label("选择你的英雄", 26, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	mid.add_child(_phase_label)
	_hint_label = MetaUI.label("点选英雄，设置召唤师技能，然后锁定", 14, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	mid.add_child(_hint_label)
	top.add_child(mid)
	_ring = MetaRing.new(60)
	_ring.font_size = 24
	_ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_ring)
	top.add_child(MetaUI.spacer())
	var pad = Control.new()
	pad.custom_minimum_size = Vector2(160, 0)
	top.add_child(pad)


func _build_team_col(team: int) -> Control:
	var col = MetaUI.vbox(6)
	col.custom_minimum_size = Vector2(250, 0)
	var enemy = team != int(_player_dict(_player_slot)["team"])
	var head = "我方 · 守军" if team == 0 else "敌方 · 入侵者"
	if enemy and _conceals_enemy():
		head += " · 加载时公开"
	var hl = MetaUI.label(head, 15, MetaUI.TEAM_COLORS[team], HORIZONTAL_ALIGNMENT_CENTER)
	hl.name = "TeamHead%d" % team
	col.add_child(hl)
	for p in _seats[team]:
		var card = MetaDraftSlot.new(p)
		if enemy:
			card.conceal = _conceals_enemy()
			card.show_spells = false     # the enemy's summoner spells are shown on the loading screen
		col.add_child(card)
		_slot_cards.append(card)
	return col


## 匹配 (5v5): only teammates' picks are visible; the enemy's heroes appear on the loading screen. Ranked overrides (draft).
func _conceals_enemy() -> bool:
	return not DraftRules.hero_visible(str(lobby.get("mode", "5v5")), 0, 1)


## The team's players in seat order (top to bottom). A new random order every game, so the player's own seat moves too.
func _seat_order(team: int) -> Array:
	var by_slot = {}
	for p in lobby["players"]:
		by_slot[int(p["slot"])] = p
	var out = []
	for sl in DraftRules.seat_order(lobby["players"], team, int(lobby.get("seed", 0))):
		out.append(by_slot[sl])
	return out


func _build_center() -> Control:
	var v = MetaUI.vbox(8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# filters
	var row = MetaUI.hbox(6)
	v.add_child(row)
	var all_btn = MetaButton.new("全部", MetaButton.Kind.TAB, Vector2(60, 32))
	all_btn.button_pressed = true
	all_btn.pressed.connect(_set_filter.bind("all"))
	row.add_child(all_btn)
	_tab_buttons["all"] = all_btn
	for t in MetaData.role_tabs_in_use():
		var b = MetaButton.new(str(t["name"]), MetaButton.Kind.TAB, Vector2(60, 32))
		b.pressed.connect(_set_filter.bind(str(t["id"])))
		row.add_child(b)
		_tab_buttons[str(t["id"])] = b
	row.add_child(MetaUI.spacer())
	var search = LineEdit.new()
	search.placeholder_text = "搜索…"
	search.custom_minimum_size = Vector2(130, 32)
	search.clear_button_enabled = true
	search.text_changed.connect(func(t: String):
		_search = t.strip_edges().to_lower()
		_refresh_grid())
	row.add_child(search)
	# grid
	var gp = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.85), MetaUI.GOLD_DIM, 1, 4, 6)
	gp.custom_minimum_size = Vector2(0, 252)
	v.add_child(gp)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gp.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 7
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	# preview
	_preview_box = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), MetaUI.GOLD_DIM, 2, 5, 8)
	(_preview_box.get_theme_stylebox("panel") as StyleBoxFlat).content_margin_right = 14   # text ends clear of the border
	_preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_preview_box)
	return v


func _build_bottom(root: Control) -> void:
	var bottom = MetaUI.hbox(12)
	bottom.custom_minimum_size = Vector2(0, 100)
	root.add_child(bottom)
	# chat
	var chat = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.9), MetaUI.GOLD_DIM, 1, 4, 6)
	chat.custom_minimum_size = Vector2(230, 100)
	chat.clip_contents = true
	bottom.add_child(chat)
	_chat_box = MetaUI.vbox(1)
	_chat_box.size_flags_vertical = Control.SIZE_SHRINK_END
	chat.add_child(_chat_box)
	# spells + lock
	var mid = MetaUI.hbox(14)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(mid)
	var sp_col = MetaUI.vbox(4)
	sp_col.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(sp_col)
	sp_col.add_child(MetaUI.label("召唤师技能（选择 2 个）", 14, MetaUI.DIM))
	var sp_row = MetaUI.hbox(4)   # 10 spells: keep the bottom row inside 1280 px
	sp_col.add_child(sp_row)
	var player_spells: Array = (lobby["players"][_player_slot]["spells"] as Array).duplicate()
	_spells = _valid_spells(player_spells)
	lobby["players"][_player_slot]["spells"] = _spells.duplicate()
	for s in MetaData.spells():
		var id = str(s["id"])
		var b = MetaButton.new(str(s["icon"]), MetaButton.Kind.TAB, Vector2(42, 46))
		b.add_theme_font_size_override("font_size", 22)
		var c = Color.from_string(str(s["color"]), MetaUI.CREAM)
		b.add_theme_color_override("font_color", c)
		b.add_theme_color_override("font_pressed_color", c)
		b.add_theme_color_override("font_hover_color", c)
		b.add_theme_color_override("font_hover_pressed_color", c)
		b.tooltip_text = "%s\n%s" % [s["name"], s["desc"]]
		b.pressed.connect(_on_spell.bind(id))
		sp_row.add_child(b)
		_spell_buttons[id] = b
	_sync_spells()
	var lock_col = MetaUI.vbox(4)
	lock_col.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(lock_col)
	_lock_btn = MetaButton.new("锁定英雄", MetaButton.Kind.PRIMARY, Vector2(190, 54))
	_lock_btn.disabled = true
	_lock_btn.pressed.connect(_on_lock)
	lock_col.add_child(_lock_btn)
	_build_btn = MetaButton.new("出装顺序", MetaButton.Kind.NORMAL, Vector2(190, 42))
	_build_btn.name = "DraftBuild"
	_build_btn.disabled = true
	_build_btn.pressed.connect(open_build_editor)
	lock_col.add_child(_build_btn)
	# status
	var st = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.9), MetaUI.GOLD_DIM, 1, 4, 10)
	st.custom_minimum_size = Vector2(230, 100)
	bottom.add_child(st)
	var sv = MetaUI.vbox(4)
	sv.alignment = BoxContainer.ALIGNMENT_CENTER
	st.add_child(sv)
	_status_label = MetaUI.label("", 16, MetaUI.ESSENCE, HORIZONTAL_ALIGNMENT_CENTER)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(_status_label)


# ----------------------------------------------------------------------------- setup of slots / bots

func _init_slots() -> void:
	for card in _slot_cards:
		var p: Dictionary = card.player
		var slot = int(p["slot"])
		if bool(p.get("is_player", false)):
			card.set_state("picking")
			continue
		card.set_state("picking")
		var preset = str(p.get("preset_hero", ""))
		var t = 0.0
		if preset != "":
			t = _rng.randf_range(0.5, float(_cfg.get("preset_pick_max", 2.0)))
		else:
			var lo = float(_cfg.get("bot_pick_min", 3.0))
			var hi = minf(float(_cfg.get("bot_pick_max", 20.0)), _pick_secs - 4.0)
			t = _rng.randf_range(lo, maxf(lo + 0.5, hi))
		_bot_lock_time[slot] = t


func _player_dict(slot: int) -> Dictionary:
	return lobby["players"][slot]


func _card_for(slot: int) -> MetaDraftSlot:
	for c in _slot_cards:
		if int(c.player["slot"]) == slot:
			return c
	return null


# ----------------------------------------------------------------------------- grid / preview

func _set_filter(id: String) -> void:
	_filter = id
	for k in _tab_buttons.keys():
		(_tab_buttons[k] as Button).button_pressed = (k == id)
	_refresh_grid()


func _taken_in_my_team(exclude_slot: int = -1) -> Array:
	var out = []
	var my_team = int(_player_dict(_player_slot)["team"])
	for hid in (_locked_heroes[my_team] as Dictionary).keys():
		if int(_locked_heroes[my_team][hid]) != exclude_slot:
			out.append(hid)
	return out


func _refresh_grid() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_cards.clear()
	var taken = _taken_in_my_team()
	for h in MetaData.heroes():
		var id = str(h["id"])
		if _filter != "all" and MetaData.role_category(h) != _filter:
			continue
		if _search != "":
			var hay = ("%s %s %s" % [h.get("name", ""), h.get("cls", ""), id]).to_lower()
			if hay.find(_search) == -1:
				continue
		var card = MetaHeroCard.new(id, true)
		card.locked = profile != null and not profile.owns(id)
		card.disabled = taken.has(id) or _player_locked
		card.selected = id == _selected
		card.pressed.connect(_on_pick_hero)
		card.hovered.connect(func(hid: String): _set_preview(hid))
		card.blocked.connect(func(hid: String):
			if _player_locked:
				return
			MetaUI.toast(self, "该英雄已被队友选择", MetaUI.RED))
		card.mouse_exited.connect(func(): _set_preview(_selected if _selected != "" else id))
		_grid.add_child(card)
		card.refresh()
		_cards[id] = card


func _on_pick_hero(id: String) -> void:
	if _player_locked:
		return
	if profile != null and not profile.owns(id):
		MetaUI.toast(self, "尚未拥有该英雄，可在「英雄」页解锁", MetaUI.RED)
		return
	_selected = id
	for k in _cards.keys():
		(_cards[k] as MetaHeroCard).selected = (k == id)
	_set_preview(id)
	var me = _card_for(_player_slot)
	if me != null:
		me.set_hero(id, false)
	_lock_btn.disabled = false
	_build_btn.disabled = false
	_normalize_spells()


func _set_preview(id: String) -> void:
	if id == "" or id == _preview_id:
		return
	_preview_id = id
	for c in _preview_box.get_children():
		c.queue_free()
	var h = MetaData.hero(id)
	if h.is_empty():
		return
	var row = MetaUI.hbox(14)
	_preview_box.add_child(row)
	var art = MetaPortrait.new(id, Vector2(150, 200))
	art.use_concept = true
	art.border = MetaUI.GOLD
	art.custom_minimum_size = Vector2(150, 200)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(art)
	var col = MetaUI.vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var head = MetaUI.hbox(10)
	col.add_child(head)
	head.add_child(MetaUI.label(str(h["name"]), 24, MetaUI.GOLD_HI))
	# long class names (奈亚, 达贡) end in "…" instead of widening the centre column and pushing the enemy team off screen
	var cls = MetaUI.label("%s · %s" % [h.get("cls", ""), h.get("role", "")], 15, MetaUI.DIM)
	cls.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cls.tooltip_text = cls.text
	cls.mouse_filter = Control.MOUSE_FILTER_PASS
	head.add_child(cls)
	# stats on their own line; the price of a hero you do not own sits at its right end, inside the panel (in the head
	# row it was pushed against the panel's edge by long names on narrow 4:3 screens)
	var stats = MetaUI.hbox(10)
	col.add_child(stats)
	var st = MetaUI.label("生命 %d   攻击 %d   射程 %.1f   移速 %s" % [int(h["hp"]), int(h["atk"]), float(h["range"]), String.num(float(h["speed"]), 2)], 14, MetaUI.CREAM)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stats.add_child(st)
	var diff = MetaUI.label("难度 " + NewPlayer.difficulty_stars(h), 14, NewPlayer.difficulty_color(h))
	diff.name = "Difficulty"
	diff.tooltip_text = "上手难度：" + NewPlayer.difficulty_word(h)
	diff.mouse_filter = Control.MOUSE_FILTER_PASS
	stats.add_child(diff)
	if profile != null and not profile.owns(id):
		var price = MetaUI.label("未拥有 · %d 旧印" % MetaData.hero_price(id), 14, MetaUI.RED)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		stats.add_child(price)
	col.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	for sk in h.get("skills", []):
		var r = MetaUI.hbox(8)
		r.add_child(MetaSkillIcon.new(id, str(sk.get("key", "Q")), 34))
		var tv = MetaUI.vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(MetaUI.label(str(sk.get("name", "")), 14, MetaUI.CREAM))
		var d = MetaUI.label(MetaData.skill_desc(sk), 12, MetaUI.DIM)
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # one line; "…" shows there is more (tooltip)
		d.tooltip_text = d.text
		d.mouse_filter = Control.MOUSE_FILTER_PASS
		tv.add_child(d)
		r.add_child(tv)
		col.add_child(r)


## Opens the 出装顺序 editor for the selected hero (before or after locking).
func open_build_editor() -> MetaBuildEditor:
	if _selected == "":
		return null
	return MetaBuildEditor.open(self, _selected, profile if profile != null else ProfileStore.shared())


# ----------------------------------------------------------------------------- spells

## True when the spell may be taken with the currently selected hero (猎杀 is for jungle heroes and 刺客: `only_lanes` / `only_roles` in
## summoner_spells.json). With no hero selected, lane-restricted spells stay off.
func _spell_allowed(id: String) -> bool:
	var sp = SummonerSpells.get_spell(id)
	if sp.is_empty() or not SummonerSpells.restricted(sp):
		return true
	var h = MetaData.hero(_selected)
	return not h.is_empty() and SummonerSpells.allowed(sp, h)


## Makes the player's two spells legal for the selected hero (drops 猎杀 for non-jungle heroes, forces it for jungle).
func _normalize_spells() -> void:
	var h = MetaData.hero(_selected)
	if not h.is_empty():
		_spells = SummonerSpells.fix_choice(_spells, h, _rng)
		_player_dict(_player_slot)["spells"] = _spells.duplicate()
		var me = _card_for(_player_slot)
		if me != null:
			me.player["spells"] = _spells.duplicate()
	_sync_spells()


func _on_spell(id: String) -> void:
	if _spells_frozen():
		_sync_spells()
		return
	if _spells.has(id):
		_sync_spells()
		return
	if not _spell_allowed(id):
		MetaUI.toast(self, "「%s」只有拾荒者（打野）和刺客英雄可以携带" % str(MetaData.spell(id).get("name", "")), MetaUI.RED)
		_sync_spells()
		return
	_spells.pop_front()
	_spells.append(id)
	_player_dict(_player_slot)["spells"] = _spells.duplicate()
	var me = _card_for(_player_slot)
	if me != null:
		me.player["spells"] = _spells.duplicate()
	_sync_spells()


## Drops spell ids the spell list does not know (an old default showed as "?") and fills up to two with unrestricted spells.
func _valid_spells(raw: Array) -> Array:
	var out = []
	for sp in raw:
		if not MetaData.spell(str(sp)).is_empty() and not out.has(str(sp)):
			out.append(str(sp))
	for s in MetaData.spells():
		if out.size() >= 2:
			break
		var id = str(s["id"])
		if not out.has(id) and not SummonerSpells.restricted(SummonerSpells.get_spell(id)):
			out.append(id)
	return out.slice(0, 2)


func _sync_spells() -> void:
	for id in _spell_buttons.keys():
		var b: Button = _spell_buttons[id]
		b.button_pressed = _spells.has(id)
		b.disabled = _spells_frozen() or not _spell_allowed(id)


## 匹配 / 练习: summoner spells stay editable after locking the hero, until the loading screen. Ranked keeps them with the lock.
func _late_spells() -> bool:
	return true


func _spells_frozen() -> bool:
	return _finished or (_player_locked and not _late_spells())


# ----------------------------------------------------------------------------- locking

func _on_lock() -> void:
	if _player_locked or _selected == "":
		return
	var my_team = int(_player_dict(_player_slot)["team"])
	if (_locked_heroes[my_team] as Dictionary).has(_selected):
		MetaUI.toast(self, "该英雄已被队友选择", MetaUI.RED)
		_selected = ""
		_lock_btn.disabled = true
		_refresh_grid()
		return
	_lock_player(_selected)


func _lock_player(id: String) -> void:
	_selected = id
	_normalize_spells()
	_player_locked = true
	var p = _player_dict(_player_slot)
	p["hero"] = id
	(_locked_heroes[int(p["team"])] as Dictionary)[id] = _player_slot
	var me = _card_for(_player_slot)
	if me != null:
		me.set_hero(id, true)
	_lock_btn.disabled = true
	_lock_btn.text = "已锁定"
	_phase_label.text = "已锁定：%s" % MetaData.hero_short_name(id)
	_hint_label.text = "等待其他玩家锁定…"
	MetaUI.sfx("buy")
	if _late_spells():
		_hint_label.text = "等待其他玩家锁定…（召唤师技能仍可更换）"
	_sync_spells()
	_refresh_grid()


func _lock_bot(slot: int) -> void:
	var p = _player_dict(slot)
	var team = int(p["team"])
	var pick = str(p.get("preset_hero", ""))
	var taken = (_locked_heroes[team] as Dictionary).keys().duplicate()
	if pick == "" or taken.has(pick):
		# avoid duplicates inside the team, including heroes reserved by other bots' presets
		var reserved = taken.duplicate()
		for q in lobby["players"]:
			if int(q["team"]) == team and int(q["slot"]) != slot and str(q.get("preset_hero", "")) != "":
				reserved.append(str(q["preset_hero"]))
		pick = MatchBuilder.pick_bot_hero(_rng, reserved)
		if pick == "":
			pick = MatchBuilder.pick_bot_hero(_rng, taken)
	p["hero"] = pick
	p["spells"] = SummonerSpells.fix_choice(p.get("spells", []), MetaData.hero(pick), _rng, true)   # 猎杀 only for jungle heroes / assassins; assassin bots prefer 斩杀
	(_locked_heroes[team] as Dictionary)[pick] = slot
	var card = _card_for(slot)
	if card != null:
		card.set_hero(pick, true)
	if team == int(_player_dict(_player_slot)["team"]):
		var was_selected = _selected == pick and not _player_locked
		_refresh_grid()
		if was_selected:
			_selected = ""
			_lock_btn.disabled = true
			var me = _card_for(_player_slot)
			if me != null:
				me.set_hero("", false)
				me.set_state("picking")
			MetaUI.toast(self, "队友选择了「%s」，请重新选择" % MetaData.hero_short_name(pick), MetaUI.GOLD_HI)


## Everyone (both teams) has locked: `draft.spell_secs` more seconds to change summoner spells, then the loading screen.
func _start_spell_phase() -> void:
	_spell_phase = true
	_spell_secs = maxf(float(_cfg.get("spell_secs", 15.0)), 0.1)
	_spell_left = _spell_secs
	_ring.progress = 1.0
	_ring.text = str(int(ceil(_spell_secs)))
	_phase_label.text = "全员已锁定 · 调整召唤师技能"
	_hint_label.text = "锁定后仍可更换召唤师技能，倒计时结束进入加载界面"
	_status_label.text = "全员就绪"
	_chat_add("系统", "全员已锁定，%d 秒内可以更换召唤师技能。" % int(_spell_secs), MetaUI.GOLD_HI)
	MetaUI.sfx("horn")
	_sync_spells()


func _on_leave() -> void:
	var d = MetaDialog.ask(self, "离开英雄选择", "确定离开？本局将作废。", "离开", "留下", true)
	d.confirmed.connect(func(): back_requested.emit())


func on_escape() -> void:
	_on_leave()


# ----------------------------------------------------------------------------- chat

func _chat_add(who: String, text: String, color: Color = MetaUI.CREAM) -> void:
	var l = MetaUI.label("%s: %s" % [who, text] if who != "" else text, 13, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(210, 0)
	_chat_box.add_child(l)
	while _chat_box.get_child_count() > 6:
		_chat_box.get_child(0).free()
	# trim by height: remove oldest while overflowing
	await get_tree().process_frame
	while _chat_box.get_child_count() > 1 and _chat_box.size.y > 88.0:
		_chat_box.get_child(0).free()
		await get_tree().process_frame


func _maybe_chat() -> void:
	var mates = []
	for p in lobby["players"]:
		if int(p["team"]) == int(_player_dict(_player_slot)["team"]) and not bool(p["is_player"]):
			mates.append(p)
	if mates.is_empty():
		return
	var p = mates[_rng.randi() % mates.size()]
	var line = MetaData.bot_chat_line(_rng)
	if line == "":
		return
	_chat_add(str(p["name"]), line, MetaUI.CREAM)


# ----------------------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if _ring == null or _finished:
		return
	if _spell_phase:
		_spell_left = maxf(_spell_left - delta, 0.0)
		_ring.progress = _spell_left / _spell_secs
		_ring.text = str(int(ceil(_spell_left)))
		if _spell_left <= 0.0:
			_finished = true
			_sync_spells()
			finished.emit(MatchBuilder.finalize(lobby))
		return
	_elapsed += delta
	var left = maxf(_pick_secs - _elapsed, 0.0)
	_ring.progress = left / _pick_secs
	_ring.text = str(int(ceil(left)))
	# bots
	for slot in _bot_lock_time.keys():
		var card = _card_for(int(slot))
		if card != null and card.state != "locked" and _elapsed >= float(_bot_lock_time[slot]):
			_lock_bot(int(slot))
	# picking animation: unlocked bots cycle through hero previews
	_cycle_t += delta
	if _cycle_t > 0.5:
		_cycle_t = 0.0
		var ids = MetaData.hero_ids()
		for card in _slot_cards:
			if card.state == "picking" and not card.conceal and not bool(card.player.get("is_player", false)) and not ids.is_empty():
				card.set_hero(ids[_rng.randi() % ids.size()], false)
				card.set_state("picking")
	# chat
	if _elapsed >= _chat_next:
		_chat_next = _elapsed + _rng.randf_range(float(_cfg.get("chat_min", 4.0)), float(_cfg.get("chat_max", 10.0)))
		_maybe_chat()
	# player timeout -> auto lock
	if not _player_locked and left <= 0.0:
		var pick = _selected
		if pick == "" or (_locked_heroes[int(_player_dict(_player_slot)["team"])] as Dictionary).has(pick):
			var pool = []
			var owned_ids = profile.owned_ids() if profile != null else MetaData.hero_ids()
			for id in owned_ids:
				if not _taken_in_my_team().has(id):
					pool.append(id)
			pick = pool[_rng.randi() % pool.size()] if not pool.is_empty() else MetaData.hero_ids()[0]
		_lock_player(pick)
	# status
	var n = 0
	for card in _slot_cards:
		if card.state == "locked":
			n += 1
	_status_label.text = "已锁定 %d / 10" % n if not (n >= 10) else "全员就绪"
	if n >= 10 and not _spell_phase and _finish_timer < 0.0:
		_start_spell_phase()
	if _finish_timer >= 0.0:
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_finished = true
			finished.emit(MatchBuilder.finalize(lobby))
