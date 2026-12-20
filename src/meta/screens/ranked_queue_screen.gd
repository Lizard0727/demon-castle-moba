class_name MetaRankedQueueScreen
extends MetaQueueScreen
## Ranked (排位赛) queue: the normal matchmaking loader plus a rank card (badge, stars, season, ban phase info, AI strength,
## reward bonus) and the 保星 shield toggle. When the hero ownership gate fails it shows the requirement instead.

signal open_heroes

var _shield_btn: MetaButton


func _build() -> void:
	var gate: Dictionary = profile.ranked_gate() if profile != null else {"ok": true}
	if not bool(gate["ok"]):
		_build_gate(gate)
		return
	super._build()
	var st = profile.ranked_state() if profile != null else Ranked.default_state(1)
	var t = int(st["tier"])
	if _bg != null:
		var col = Ranked.tier_color(t)
		_bg.set_tint(col.darkened(0.55), Color(0.08, 0.2, 0.32))
	add_child(_build_card(st))


func _build_card(st: Dictionary) -> Control:
	var t = int(st["tier"])
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.9), Ranked.tier_color(t).darkened(0.2), 2, 5, 12)
	p.offset_left = 24
	p.offset_top = 22
	p.offset_right = 356
	var v = MetaUI.vbox(6)
	p.add_child(v)
	v.add_child(MetaUI.label("排位赛", 22, MetaUI.GOLD_HI))
	var chip = MetaRankChip.new(76.0, 20)
	chip.set_state(st)
	v.add_child(chip)
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var season = Ranked.season_at()
	v.add_child(MetaUI.label("%s  ·  剩余 %d 天" % [season["name"], int(season["days_left"])], 14, MetaUI.DIM))
	var bans = Ranked.ban_count(t)
	v.add_child(MetaUI.label("禁用阶段：每队禁用 %d 个英雄" % bans if bans > 0 else "禁用阶段：本段位暂无（%s起开启）" % _first_ban_tier_name(), 14, MetaUI.CREAM if bans > 0 else MetaUI.DIM))
	v.add_child(MetaUI.label("选人顺序：蛇形 1-2-2-2-2-1，限时选择", 14, MetaUI.CREAM))
	if Ranked.shared_pool():
		v.add_child(MetaUI.label("共享英雄池：已被任一方选择或禁用的英雄，双方都不能再选", 14, MetaUI.CREAM))
		var n_owned = profile.owned_ids().size() if profile != null else 0
		if n_owned < 4 + 2 * bans:
			v.add_child(MetaUI.label("提示：你拥有的英雄较少，可能被敌方抢先选走；若全部不可用，将允许你选择任意空闲英雄。", 13, MetaUI.RED))
	var mult = Ranked.reward_mult(t)
	v.add_child(MetaUI.label("奖励加成：旧印 / 经验 ×%.2f" % mult, 14, MetaUI.GOLD_HI if mult > 1.0 else MetaUI.DIM))
	v.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	var def = Ranked.tier_def(t)
	var shields = int(st.get("shields", 0))
	_shield_btn = MetaButton.new("", MetaButton.Kind.TAB, Vector2(0, 40))
	if bool(def.get("protect", false)):
		_shield_btn.text = "保星卡 ×%d（本段位输了不掉星）" % shields
		_shield_btn.disabled = true
	elif Ranked.is_ladder(t):
		_shield_btn.text = "使用保星卡（输了不扣分）  ×%d" % shields
	else:
		_shield_btn.text = "使用保星卡（输了不掉星）  ×%d" % shields
	if shields <= 0:
		_shield_btn.disabled = true
	_shield_btn.button_pressed = bool(st.get("shield_armed", false)) and not _shield_btn.disabled
	_shield_btn.tooltip_text = "保星卡：本局失败时不扣星（胜利不消耗）。通过段位首次到达与赛季奖励获得。"
	_shield_btn.toggled.connect(func(on: bool):
		if profile != null:
			profile.ranked_set_shield(on))
	v.add_child(_shield_btn)
	return p


func _build_gate(gate: Dictionary) -> void:
	add_background(Color(0.3, 0.1, 0.25), Color(0.08, 0.2, 0.3), 0.3)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	add_child(center)
	var p = MetaUI.panel(Color(0.06, 0.045, 0.09, 0.96), MetaUI.RED, 2, 6, 26)
	p.custom_minimum_size = Vector2(560, 0)
	center.add_child(p)
	var v = MetaUI.vbox(12)
	p.add_child(v)
	v.add_child(MetaUI.label("暂时无法进入排位赛", 28, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(MetaUI.hsep(MetaUI.GOLD))
	v.add_child(MetaUI.label(str(gate["message"]), 22, MetaUI.RED, HORIZONTAL_ALIGNMENT_CENTER))
	var hint = MetaUI.label(str(gate["hint"]), 17, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(500, 0)
	v.add_child(hint)
	var row = MetaUI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	if str(gate.get("kind", "")) != "level":      # level gate: nothing to do on the hero page
		var go = MetaButton.new("前往英雄页", MetaButton.Kind.PRIMARY, Vector2(190, 48))
		go.pressed.connect(func(): open_heroes.emit())
		row.add_child(go)
	var back = MetaButton.new("返回", MetaButton.Kind.NORMAL, Vector2(130, 48))
	back.pressed.connect(func(): cancelled.emit())
	row.add_child(back)


func _process(delta: float) -> void:
	if _timer_label != null:
		super._process(delta)


## Name of the lowest tier that has a ban phase (ranked_config bans.per_team), for the "no bans here" line.
func _first_ban_tier_name() -> String:
	for t in range(Ranked.tier_count()):
		if Ranked.ban_count(t) > 0:
			return str(Ranked.tier_def(t).get("name", ""))
	return "高段位"
