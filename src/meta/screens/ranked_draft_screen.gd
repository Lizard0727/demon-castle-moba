class_name MetaRankedDraftScreen
extends MetaDraftScreen
## Ranked (排位赛) champion select: a ban phase followed by a snake pick (1-2-2-2-2-1). Extends the normal draft screen
## (hero grid, preview, summoner spells, team columns, chat) with turns: one player acts at a time with a timer.
## Banned heroes are shown beside the timer and are unselectable. The human picks only owned heroes; AI bots ban by
## meta / the human's strengths / counters and pick for open lanes (Ranked.ai_ban / ai_pick). Set `lobby` (with
## lobby["ranked"] = {tier, ...}) before adding to the tree; emits `finished(config)` like the base class, the MatchConfig
## carrying `bans` ([[team0 ids], [team1 ids]]) and `ranked`.

## Debug / test: >1 makes the turns tick faster.
var time_scale: float = 1.0

var _tier: int = 0
var _turns: Array = []
var _cur: int = -1
var _turn_t: float = 0.0
var _turn_len: float = 30.0
var _act_at: float = 1e9
var _bot_choice: String = ""
var _bot_preview: bool = false
var _banned: Array = []
var _bans_by_team: Array = [[], []]
var _ban_slots: Array = [[], []]
var _owned: Array = []
var _mastery: Dictionary = {}
var _popularity: Dictionary = {}
var _likely: Array = []
var _pick_order: Dictionary = {}     # slot -> pick number (1-based)
var _done: bool = false
var _rc: Dictionary = {}
var _first_team: int = 0             # team that makes the first pick (shown in the top bar)
var _first_label: Label
var _ban_warned: bool = false        # last seconds of my own ban turn: the 「要按禁用才算数」 hint is showing
const BAN_WARN_SECS := 5.0
const BAN_WARN_TEXT := "倒数结束前要按「禁用」才算数"


func _build() -> void:
	_rc = lobby.get("ranked", {})
	_tier = int(_rc.get("tier", 0))
	_player_slot = int(lobby.get("player_slot", 0))
	_rc = _rc.duplicate()
	var dc = Ranked.cfg().get("draft", {})
	_owned = profile.owned_ids() if profile != null else MetaData.hero_ids()
	if profile != null:
		for id in MetaData.hero_ids():
			var m = int((profile.data["mastery"] as Dictionary).get(id, 0))
			if m > 0:
				_mastery[id] = m
		_popularity = Ranked.popularity_from_history(profile.history())
	var ranked_owned = _owned.duplicate()
	ranked_owned.sort_custom(func(a, b): return int(_mastery.get(a, 0)) > int(_mastery.get(b, 0)))
	_likely = ranked_owned.slice(0, 2)
	var plan: Dictionary = lobby.get("draft_plan", {})
	if plan.is_empty():
		plan = Ranked.draft_plan(_tier, int(lobby.get("seed", 1)), lobby["players"], _player_slot)
	_turns = plan["turns"]
	_first_team = int(plan.get("first_team", 0))
	var n = 0
	for t in _turns:
		if t["kind"] == "pick":
			n += 1
			_pick_order[int(t["slot"])] = n
	super._build()
	_pick_secs = float(dc.get("pick_secs", 30.0))
	_hint_label.clip_text = true       # keep the top bar narrow (hint text varies per turn)
	_hint_label.custom_minimum_size = Vector2(300, 0)
	_phase_label.clip_text = true
	_phase_label.custom_minimum_size = Vector2(300, 0)
	for c in _chat_box.get_children():   # drop the base "请在 30 秒内锁定英雄" line
		c.free()
	_chat_add("系统", "排位赛开始：%s。" % ("先进行禁用阶段，每队禁用 %d 个英雄" % Ranked.ban_count(_tier) if Ranked.ban_count(_tier) > 0 else "本段位没有禁用阶段，直接选人"), MetaUI.GOLD_HI)
	_chat_add("系统", "本局%s先选英雄，选人顺序 1-2-2-2-2-1。" % _first_text(), MetaUI.TEAM_COLORS[_first_team].lerp(Color.WHITE, 0.3))
	_start_turn()


# ----------------------------------------------------------------------------- layout

func _build_top(root: Control) -> void:
	super._build_top(root)
	var top: Control = root.get_child(root.get_child_count() - 1)
	var n = Ranked.ban_count(_tier)
	# mode text + which side picks first, one under the other
	var ml: Label = top.get_child(1)
	top.remove_child(ml)
	var mode_box = MetaUI.vbox(0)
	mode_box.alignment = BoxContainer.ALIGNMENT_CENTER
	mode_box.add_child(ml)
	_first_label = MetaUI.label(_first_text() + "先选", 16, MetaUI.TEAM_COLORS[_first_team].lerp(Color.WHITE, 0.25))
	_first_label.name = "FirstPick"
	mode_box.add_child(_first_label)
	top.add_child(mode_box)
	top.move_child(mode_box, 1)
	var slot_px = 44.0 if n <= 3 else 36.0     # 5 bans per team (top tiers) still fit 1280 px
	for team in range(2):
		var holder = MetaUI.hbox(5)
		holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var tag = MetaUI.label("禁", 15, MetaUI.TEAM_COLORS[team])
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if n > 0:
			holder.add_child(tag)
		for _i in range(n):
			var s = BanSlot.new(team, slot_px)
			holder.add_child(s)
			(_ban_slots[team] as Array).append(s)
		if team == 0:
			top.add_child(holder)
			top.move_child(holder, 2)      # after leave button + mode text
		else:
			var pad_idx = top.get_child_count() - 1
			top.add_child(holder)
			top.move_child(holder, pad_idx)
	if n == 0:
		var note = MetaUI.label("本段位无禁用阶段", 13, MetaUI.DIM)
		top.add_child(note)
		top.move_child(note, 2)
	# rank chip on the right instead of the empty pad
	var pad = top.get_child(top.get_child_count() - 1)
	pad.custom_minimum_size = Vector2(0, 0)
	var chip = MetaRankChip.new(46.0, 14)
	chip.set_state({"tier": _tier, "div": int(_rc.get("div", 0)), "stars": int(_rc.get("stars", 0)), "points": int(_rc.get("points", 0)), "wins": 0, "games": 0})
	chip.sub.visible = false
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(chip)


func _first_text() -> String:
	var my_team = int(_player_dict(_player_slot)["team"]) if lobby.has("players") else 0
	return DraftRules.first_pick_text(_first_team, my_team).trim_suffix("先选")


## Ranked: summoner spells are locked together with the hero.
func _late_spells() -> bool:
	return false


## Ranked shows the enemy's picks (it is a draft); only their summoner spells wait for the loading screen.
func _conceals_enemy() -> bool:
	return false


## Seats follow the pick order of this game (first pick at the top), which the draft plan shuffles every game.
func _seat_order(team: int) -> Array:
	var out = []
	for p in lobby["players"]:
		if int(p["team"]) == team:
			out.append(p)
	out.sort_custom(func(a, b): return int(_pick_order.get(int(a["slot"]), 99)) < int(_pick_order.get(int(b["slot"]), 99)))
	return out


func _init_slots() -> void:
	for card in _slot_cards:
		card.set_state("waiting")
		_note_waiting(card)


func _note_waiting(card: MetaDraftSlot) -> void:
	if card.state == "locked":
		return
	var no = int(_pick_order.get(int(card.player["slot"]), 0))
	card.set_note("等待 · 第%d手" % no if no > 0 else "等待中")


# ----------------------------------------------------------------------------- grid

func _is_banned(id: String) -> bool:
	return _banned.has(id)


## Heroes the other side has locked (only when the hero pool is shared; [] keeps mirror picks legal).
func _enemy_taken() -> Array:
	if not Ranked.shared_pool():
		return []
	var my_team = int(_player_dict(_player_slot)["team"])
	return _team_picked(1 - my_team)


## Owned list used for the human's pick checks. Fallback: when bans / enemy picks left no owned hero, any free hero is allowed.
func _owned_for_pick() -> Array:
	var my_team = int(_player_dict(_player_slot)["team"])
	if Ranked.player_pool(_owned, _banned, _team_picked(my_team), _enemy_taken()).is_empty():
		return []
	return _owned


func _pick_err(id: String) -> String:
	var my_team = int(_player_dict(_player_slot)["team"])
	return Ranked.pick_error(id, _banned, _team_picked(my_team), _owned_for_pick(), _enemy_taken())


func _refresh_grid() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_cards.clear()
	var taken = _taken_in_my_team()
	var enemy_taken = _enemy_taken()
	var fallback = _owned_for_pick().is_empty()
	var ban_phase = _current_kind() == "ban"
	for h in MetaData.heroes():
		var id = str(h["id"])
		if _filter != "all" and MetaData.role_category(h) != _filter:
			continue
		if _search != "":
			var hay = ("%s %s %s" % [h.get("name", ""), h.get("cls", ""), id]).to_lower()
			if hay.find(_search) == -1:
				continue
		var card = MetaHeroCard.new(id, true)
		var banned = _is_banned(id)
		card.locked = (not ban_phase) and profile != null and not profile.owns(id) and not fallback
		card.disabled = banned or taken.has(id) or enemy_taken.has(id) or _player_locked
		card.selected = id == _selected
		card.pressed.connect(_on_pick_hero)
		card.hovered.connect(func(hid: String): _set_preview(hid))
		card.blocked.connect(func(hid: String):
			if _player_locked:
				return
			MetaUI.toast(self, "该英雄已被禁用" if _is_banned(hid) else ("该英雄已被敌方选择" if _enemy_taken().has(hid) else "该英雄已被我方选择"), MetaUI.RED))
		card.mouse_exited.connect(func(): _set_preview(_selected if _selected != "" else id))
		_grid.add_child(card)
		card.refresh()
		if banned:
			_grid_mark_banned(card)
		elif taken.has(id) or enemy_taken.has(id):
			_grid_mark_taken(card, "已被我方选择" if taken.has(id) else "已被敌方选择", taken.has(id))
		_cards[id] = card


func _grid_mark_taken(card: Control, text: String, ally: bool) -> void:
	var m = Control.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(m)
	m.draw.connect(func():
		var r = Rect2(Vector2(5, 5), card.size - Vector2(10, card.size.y - card.size.x + 2))
		var col = Color(0.35, 0.8, 0.95) if ally else Color(0.95, 0.35, 0.3)
		m.draw_rect(r, Color(0, 0, 0, 0.5))
		var bar = Rect2(Vector2(r.position.x, r.get_center().y - 11), Vector2(r.size.x, 22))
		m.draw_rect(bar, Color(col.r * 0.3, col.g * 0.3, col.b * 0.3, 0.92))
		var f = ThemeDB.fallback_font
		m.draw_string(f, bar.position + Vector2(0, 16), text, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 13, col.lightened(0.3)))
	card.add_child(m)


func _grid_mark_banned(card: Control) -> void:
	var m = Control.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(m)
	m.draw.connect(func():
		var r = Rect2(Vector2(5, 5), card.size - Vector2(10, card.size.y - card.size.x + 2))
		m.draw_rect(r, Color(0.35, 0.02, 0.04, 0.45))
		m.draw_line(r.position, r.end, Color(0.95, 0.2, 0.25), 4.0, true)
		m.draw_line(Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), Color(0.95, 0.2, 0.25), 4.0, true))
	card.add_child(m)


# ----------------------------------------------------------------------------- turn flow

func _current_kind() -> String:
	if _cur < 0 or _cur >= _turns.size():
		return "done" if _done else "ban"
	return str(_turns[_cur]["kind"])


func _turn() -> Dictionary:
	return _turns[_cur] if _cur >= 0 and _cur < _turns.size() else {}


func _is_my_turn() -> bool:
	return not _done and not _turn().is_empty() and bool(_turn().get("player", false))


func _name_of(slot: int) -> String:
	return str(_player_dict(slot)["name"]) if slot >= 0 else "队友"


func _team_picked(team: int) -> Array:
	return (_locked_heroes[team] as Dictionary).keys().duplicate()


func _start_turn() -> void:
	_cur += 1
	if _cur >= _turns.size():
		_begin_finish()
		return
	var dc = Ranked.cfg().get("draft", {})
	var tn = _turns[_cur]
	var slot = int(tn["slot"])
	var kind = str(tn["kind"])
	var human = bool(tn["player"])
	_turn_t = 0.0
	_set_ban_warning(false)
	_bot_choice = ""
	_bot_preview = false
	_turn_len = float(dc.get("ban_secs", 15.0)) if kind == "ban" else float(dc.get("pick_secs", 30.0))
	_act_at = 1e9
	if not human:
		var lvl = str(_player_dict(slot).get("ai_level", "normal")) if slot >= 0 else "normal"
		_act_at = Ranked.bot_ban_think_secs(_rng) if kind == "ban" else Ranked.bot_think_secs(lvl, _rng)
		if _act_at > _turn_len:
			_turn_len = minf(_turn_len, float(dc.get("afk_turn_secs", 8.0)))
	# highlight the actor
	for card in _slot_cards:
		if card.state != "locked":
			card.set_state("waiting")
			_note_waiting(card)
	var actor = _card_for(slot)
	if actor != null and actor.state != "locked":
		actor.set_state("picking")
		actor.set_note("禁用中…" if kind == "ban" else "选择中…", MetaUI.GOLD_HI)
	var team_col: Color = MetaUI.TEAM_COLORS[int(tn["team"])]
	var verb = "禁用" if kind == "ban" else "选择"
	if human:
		_phase_label.text = "轮到你%s英雄" % verb
		_hint_label.text = "点选一位英雄，再点「禁用」" if kind == "ban" else "点选并锁定已拥有的英雄"
		MetaUI.sfx("horn")
	else:
		_phase_label.text = "%s 正在%s…" % [_name_of(slot), verb]
		_hint_label.text = "可先浏览英雄，轮到你时再操作"
	_phase_label.add_theme_color_override("font_color", MetaUI.GOLD_HI if human else team_col.lerp(Color.WHITE, 0.35))
	_invalidate_selection()
	_refresh_grid()
	_refresh_controls()


## Last seconds of my own ban turn: the hint under the phase title says that only a pressed 「禁用」 counts (v0.12.1 rule:
## when the timer runs out, a selected but not banned hero is not banned). Turned off again at the next turn.
func _set_ban_warning(on: bool) -> void:
	if _hint_label == null or on == _ban_warned:
		return
	_ban_warned = on
	if on:
		_hint_label.text = BAN_WARN_TEXT
		_hint_label.add_theme_color_override("font_color", MetaUI.RED.lightened(0.2))
	else:
		_hint_label.add_theme_color_override("font_color", MetaUI.DIM)


## Drops a tentative selection that has been banned / taken by a teammate in the meantime.
func _invalidate_selection() -> void:
	if _selected == "" or _player_locked:
		return
	var my_team = int(_player_dict(_player_slot)["team"])
	if _is_banned(_selected) or (_locked_heroes[my_team] as Dictionary).has(_selected) or _enemy_taken().has(_selected):
		_selected = ""
		var me = _card_for(_player_slot)
		if me != null and me.state != "locked":
			me.set_hero("", false)


func _refresh_controls() -> void:
	if _lock_btn == null:
		return
	if _player_locked:
		_lock_btn.disabled = true
		_lock_btn.text = "已锁定"
		return
	var kind = _current_kind()
	var mine = _is_my_turn()
	var short = MetaData.hero_short_name(_selected) if _selected != "" else ""
	if kind == "ban":
		_lock_btn.text = ("禁用 %s" % short) if (mine and _selected != "") else ("禁用英雄" if mine else "等待禁用阶段…")
	else:
		_lock_btn.text = "锁定英雄" if mine else "等待轮到你…"
	_lock_btn.disabled = not (mine and _selected != "")


func _on_pick_hero(id: String) -> void:
	if _player_locked or _done:
		return
	var kind = _current_kind()
	var my_team = int(_player_dict(_player_slot)["team"])
	if kind == "ban":
		if _is_banned(id):
			MetaUI.toast(self, "该英雄已被禁用", MetaUI.RED)
			return
		if _is_my_turn():
			var err = Ranked.ban_error(id, _banned, _owned)
			if err != "":
				MetaUI.toast(self, err, MetaUI.RED)
				return
			_selected = id
		else:
			_set_preview(id)
			return
	else:
		var err2 = _pick_err(id)
		if err2 != "":
			MetaUI.toast(self, err2 + ("，可在「英雄」页解锁" if err2.begins_with("尚未") else ""), MetaUI.RED)
			return
		_selected = id
		var me = _card_for(_player_slot)
		if me != null:
			me.set_hero(id, false)
		_normalize_spells()
	for k in _cards.keys():
		(_cards[k] as MetaHeroCard).selected = (k == id)
	_set_preview(id)
	_refresh_controls()


func _on_lock() -> void:
	if _player_locked or _selected == "" or not _is_my_turn():
		return
	var tn = _turn()
	if str(tn["kind"]) == "ban":
		_do_ban(int(tn["team"]), int(tn["slot"]), _selected, "mine")
	else:
		var my_team = int(_player_dict(_player_slot)["team"])
		if _pick_err(_selected) != "":
			return
		_do_pick(_player_slot, _selected)


func _do_ban(team: int, slot: int, id: String, why: String) -> void:
	if id == "" or _is_banned(id):
		_skip_ban(team, slot)   # nothing valid to ban: the turn counts as no ban, never stall the draft
		return
	_banned.append(id)
	(_bans_by_team[team] as Array).append(id)
	var idx = (_bans_by_team[team] as Array).size() - 1
	if idx < (_ban_slots[team] as Array).size():
		(_ban_slots[team][idx] as BanSlot).set_ban(id, "%s 禁用 · %s" % [_name_of(slot), Ranked.ban_why_text(why)])
	_chat_add("", "%s 禁用了「%s」" % [_name_of(slot), MetaData.hero_short_name(id)], MetaUI.TEAM_COLORS[team].lerp(Color.WHITE, 0.3))
	MetaUI.sfx("click")
	if _selected == id:
		_selected = ""
	_start_turn()


## A ban turn that ends without a ban (timer ran out, or nothing left to ban): announce it and move to the next actor.
func _skip_ban(team: int, slot: int) -> void:
	_chat_add("", "%s 没有禁用英雄" % _name_of(slot), MetaUI.TEAM_COLORS[team].lerp(Color.WHITE, 0.3))
	_selected = ""
	_start_turn()


func _do_pick(slot: int, id: String) -> void:
	var p = _player_dict(slot)
	var team = int(p["team"])
	if slot == _player_slot:
		_lock_player(id)
		_phase_label.text = "已锁定：%s" % MetaData.hero_short_name(id)
	else:
		p["hero"] = id
		p["spells"] = SummonerSpells.fix_choice(p.get("spells", []), MetaData.hero(id), _rng, true)
		(_locked_heroes[team] as Dictionary)[id] = slot
		var card = _card_for(slot)
		if card != null:
			card.set_hero(id, true)
		_chat_add("", "%s 选择了「%s」" % [_name_of(slot), MetaData.hero_short_name(id)], MetaUI.TEAM_COLORS[team].lerp(Color.WHITE, 0.3))
		MetaUI.sfx("click")
	_invalidate_selection()
	_start_turn()


# ----------------------------------------------------------------------------- bots

func _bot_ctx_ban(team: int) -> Dictionary:
	var my_team = int(_player_dict(_player_slot)["team"])
	return {"banned": _banned, "tier": _tier, "side": "ally" if team == my_team else "enemy", "owned": _owned,
		"mastery": _mastery, "popularity": _popularity, "likely": _likely, "rng": _rng}


func _bot_decide() -> String:
	var tn = _turn()
	var team = int(tn["team"])
	var slot = int(tn["slot"])
	if str(tn["kind"]) == "ban":
		return str(Ranked.ai_ban(_bot_ctx_ban(team))["id"])
	var my_team = int(_player_dict(_player_slot)["team"])
	var mine = _team_picked(team)
	var guard = []
	var shared = Ranked.shared_pool()
	if not _player_locked and (team == my_team or shared):
		# With a shared pool enemy bots can also take the human's heroes, so they leave the last one(s) too.
		guard = Ranked.player_pool(_owned, _banned, _team_picked(my_team), _enemy_taken())
	return Ranked.ai_pick({"banned": _banned, "team_picked": mine, "enemy_picked": _team_picked(1 - team), "shared_pool": shared,
		"ai_level": str(_player_dict(slot).get("ai_level", "normal")) if slot >= 0 else "normal", "rng": _rng, "guard_pool": guard})


func _bot_act(system: bool = false) -> void:
	var tn = _turn()
	if tn.is_empty():
		return
	if str(tn["kind"]) == "ban" and system:
		_skip_ban(int(tn["team"]), int(tn["slot"]))   # timer ran out: no ban
		return
	var id = _bot_choice if _bot_choice != "" and not _is_banned(_bot_choice) else _bot_decide()
	if str(tn["kind"]) == "ban":
		_do_ban(int(tn["team"]), int(tn["slot"]), id, str(Ranked.ai_ban(_bot_ctx_ban(int(tn["team"])))["why"]))
	else:
		var my_team = int(_player_dict(_player_slot)["team"])
		var tt = int(tn["team"])
		if Ranked.pick_error(id, _banned, _team_picked(tt), [], _team_picked(1 - tt) if Ranked.shared_pool() else []) != "":
			id = _bot_decide()
		_do_pick(int(tn["slot"]), id)


## Time ran out for the current actor. Ban turn: no ban, next actor. Pick turn: lock for them (human: keep a valid
## selection, else a sensible default).
func _on_timeout() -> void:
	var tn = _turn()
	if tn.is_empty():
		return
	if not bool(tn["player"]):
		_bot_act(true)
		return
	var my_team = int(_player_dict(_player_slot)["team"])
	if str(tn["kind"]) == "ban":
		_skip_ban(my_team, _player_slot)   # timer ran out before 「禁用」 was pressed: no ban, next actor
		return
	var pick = _selected
	if pick == "" or _pick_err(pick) != "":
		var pool = Ranked.player_pool(_owned, _banned, _team_picked(my_team), _enemy_taken())
		pool.sort_custom(func(a, b): return int(_mastery.get(a, 0)) > int(_mastery.get(b, 0)))
		pick = str(pool[0]) if not pool.is_empty() else ""
	if pick == "":
		for id2 in MetaData.hero_ids():
			if Ranked.pick_error(id2, _banned, _team_picked(my_team), [], _enemy_taken()) == "":
				pick = id2
				break
	_do_pick(_player_slot, pick)


# ----------------------------------------------------------------------------- finish / leave

func _begin_finish() -> void:
	_done = true
	_phase_label.text = "对局即将开始"
	_hint_label.text = "愿你在黑暗中保持清醒"
	_phase_label.add_theme_color_override("font_color", MetaUI.GOLD_HI)
	_finish_timer = float(Ranked.cfg().get("draft", {}).get("finish_delay", 1.6))
	lobby["bans"] = _bans_by_team.duplicate(true)
	lobby["ranked"] = _rc
	_refresh_controls()


func _on_leave() -> void:
	var warn = "确定离开？本局将作废。"
	var dodge = bool(Ranked.cfg().get("draft", {}).get("dodge_penalty", true)) and profile != null
	if dodge:
		warn = "排位赛对局已经开始集结，现在离开会被判负（%s）。确定离开？" % ("低段位不扣星" if bool(Ranked.tier_def(_tier).get("protect", false)) else "扣除 1 星 / 积分")
	var d = MetaDialog.ask(self, "离开英雄选择", warn, "离开", "留下", true)
	d.confirmed.connect(func():
		if dodge:
			profile.ranked_dodge()
		back_requested.emit())


# ----------------------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if _ring == null or _finished:
		return
	var dt = delta * time_scale
	_elapsed += dt
	if _done:
		_finish_timer -= dt
		_ring.progress = 0.0
		_ring.text = "✓"
		_status_label.text = "全员就绪"
		if _finish_timer <= 0.0:
			_finished = true
			finished.emit(MatchBuilder.finalize(lobby))
		return
	_turn_t += dt
	var left = maxf(_turn_len - _turn_t, 0.0)
	_ring.progress = left / _turn_len
	_ring.text = str(int(ceil(left)))
	_set_ban_warning(_is_my_turn() and _current_kind() == "ban" and left <= BAN_WARN_SECS)
	var picked = 0
	for card in _slot_cards:
		if card.state == "locked":
			picked += 1
	_status_label.text = "已锁定 %d / 10\n%s" % [picked, "禁用阶段（%d / %d）" % [_banned.size(), Ranked.ban_count(_tier) * 2] if _current_kind() == "ban" else "选人阶段"]
	if not _turn().is_empty() and not bool(_turn()["player"]):
		# bots show their intended hero shortly before locking in
		if not _bot_preview and _turn_t >= _act_at * 0.55 and str(_turn()["kind"]) == "pick":
			_bot_preview = true
			_bot_choice = _bot_decide()
			var card = _card_for(int(_turn()["slot"]))
			if card != null and _bot_choice != "":
				card.set_hero(_bot_choice, false)
				card.set_state("picking")
				card.set_note("犹豫中…", MetaUI.GOLD_HI)
		if _turn_t >= _act_at:
			_bot_act()
			return
	if _turn_t >= _turn_len:
		_on_timeout()
		return
	if _elapsed >= _chat_next:
		_chat_next = _elapsed + _rng.randf_range(float(_cfg.get("chat_min", 4.0)), float(_cfg.get("chat_max", 10.0)))
		_maybe_chat()


# ----------------------------------------------------------------------------- ban slot widget

## One ban slot beside the timer: empty "禁" placeholder, or the banned hero's portrait with a red cross.
class BanSlot extends Control:
	var team: int = 0
	var hero_id: String = ""
	var _portrait: MetaPortrait
	var _cross: Control
	var _flash: float = 0.0

	var px: float = 44.0

	func _init(p_team: int = 0, p_px: float = 44.0) -> void:
		team = p_team
		px = p_px
		custom_minimum_size = Vector2(px, px)
		mouse_filter = Control.MOUSE_FILTER_PASS
		_portrait = MetaPortrait.new("", Vector2(px - 6, px - 6))
		_portrait.position = Vector2(3, 3)
		_portrait.visible = false
		add_child(_portrait)
		_cross = Control.new()
		_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cross.position = Vector2.ZERO
		_cross.size = custom_minimum_size
		_cross.draw.connect(_draw_cross)
		add_child(_cross)

	func set_ban(id: String, tip: String) -> void:
		hero_id = id
		_portrait.set_hero(id)
		_portrait.dim = 0.4
		_portrait.visible = true
		tooltip_text = "%s\n%s" % [MetaData.hero_name(id), tip]
		_flash = 1.0
		queue_redraw()
		_cross.queue_redraw()

	func _process(delta: float) -> void:
		if _flash > 0.0:
			_flash = maxf(0.0, _flash - delta * 1.6)
			queue_redraw()
			_cross.queue_redraw()

	func _draw() -> void:
		var col: Color = MetaUI.TEAM_COLORS[team]
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.03, 0.07, 0.95))
		draw_rect(Rect2(Vector2.ZERO, size), col.darkened(0.15) if hero_id != "" else col.darkened(0.55), false, 2.0)
		if hero_id == "":
			var f = MetaUI.font()
			var fs = int(px * 0.45)
			draw_string(f, Vector2((px - fs) * 0.5, px * 0.5 + fs * 0.4), "禁", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.r, col.g, col.b, 0.35))
		if _flash > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1, 0.3, 0.3, 0.5 * _flash))

	func _draw_cross() -> void:
		if hero_id == "":
			return
		var red = Color(0.95, 0.2, 0.25)
		_cross.draw_line(Vector2(6, 6), Vector2(px - 6, px - 6), red, 3.0, true)
		_cross.draw_line(Vector2(px - 6, 6), Vector2(6, px - 6), red, 3.0, true)
