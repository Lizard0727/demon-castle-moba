class_name MetaRankResultCard
extends Control
## Overlay shown on the result screen after a ranked match: animated star gain / loss on the rank badge, promotion /
## demotion banner, protection notes (保星卡, first loss, low tier) and first-reach rewards. `change` is the
## Ranked.apply_result change dictionary (rewards["ranked"]). Emits `closed` when the player continues.

signal closed

var change: Dictionary = {}
## Seconds before the star animation starts (the result screen lets its reward bars finish first).
var start_delay: float = 0.4
## Playback speed (tests / screenshots).
var speed: float = 1.0

var _badge: MetaRankBadge
var _title: Label
var _stars: MetaRankStars
var _delta: Label
var _banner: Label
var _note: Label
var _panel: PanelContainer
var _btn: MetaButton
var _tw: Tween = null
var _cur_tier: int = 0
var _done: bool = false


func _init() -> void:
	theme = MetaUI.theme()
	MetaUI.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 90


func _ready() -> void:
	var from: Dictionary = change.get("from", {})
	var to: Dictionary = change.get("to", from)
	_cur_tier = int(from.get("tier", 0))
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	MetaUI.fill(dim)
	add_child(dim)
	var center = CenterContainer.new()
	MetaUI.fill(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var win = bool(change.get("win", false))
	_panel = MetaUI.panel(Color(0.06, 0.045, 0.1, 0.98), MetaUI.GOLD if win else MetaUI.RED.darkened(0.2), 3, 8, 22)
	_panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(_panel)
	var v = MetaUI.vbox(8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(v)
	v.add_child(MetaUI.label("排位赛 · 段位变化", 20, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_banner = MetaUI.label(" ", 34, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_banner.add_theme_constant_override("outline_size", 8)
	_banner.add_theme_color_override("font_outline_color", Color(0.1, 0.03, 0.02, 0.95))
	v.add_child(_banner)
	var bw = CenterContainer.new()
	_badge = MetaRankBadge.new(int(from.get("tier", 0)), int(from.get("div", 0)), 150.0)
	bw.add_child(_badge)
	v.add_child(bw)
	_title = MetaUI.label(Ranked.rank_title(from), 26, Ranked.tier_color(_cur_tier).lightened(0.25), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_title)
	var sw = CenterContainer.new()
	_stars = MetaRankStars.new(_cur_tier, int(from.get("stars", 0)), 16.0)
	_stars.points = int(from.get("points", 0))
	sw.add_child(_stars)
	v.add_child(sw)
	_delta = MetaUI.label(" ", 24, MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_delta)
	_note = MetaUI.label(" ", 15, MetaUI.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(390, 40)
	v.add_child(_note)
	_btn = MetaButton.new("继续", MetaButton.Kind.PRIMARY, Vector2(0, 48))
	_btn.pressed.connect(_close)
	v.add_child(_btn)
	_panel.pivot_offset = Vector2(220, 200)
	_panel.scale = Vector2(0.9, 0.9)
	modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.2 / speed)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.25 / speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_play(from, to)


func _close() -> void:
	closed.emit()
	queue_free()


## True once the animation has reached its final state.
func is_done() -> bool:
	return _done


# ----------------------------------------------------------------------------- animation

func _step(tw: Tween, delay: float, fn: Callable) -> void:
	tw.tween_interval(delay / speed)
	tw.tween_callback(fn)


func _set_rank(tier: int, div: int, stars: int, points: int = 0) -> void:
	_cur_tier = tier
	_badge.set_rank(tier, div)
	_title.text = Ranked.rank_title({"tier": tier, "div": div})
	_title.add_theme_color_override("font_color", Ranked.tier_color(tier).lightened(0.25))
	_stars.set_value(tier, stars, points)
	_stars.pop_index = -1
	_stars.lost_index = -1
	_stars.lost_fade = 0.0


func _pop_star(index: int) -> void:
	_stars.pop_index = index
	_stars.pop = 1.0
	var tw = create_tween()
	tw.tween_method(func(v: float):
		_stars.pop = v
		_stars.queue_redraw(), 1.0, 0.0, 0.45 / speed)
	MetaUI.sfx("click")
	_badge.pulse = 1.0
	var tw2 = create_tween()
	tw2.tween_property(_badge, "pulse", 0.0, 0.6 / speed)


func _flash_banner(text: String, color: Color) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.pivot_offset = _banner.size * 0.5
	_banner.scale = Vector2(1.8, 1.8)
	_banner.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.15 / speed)
	tw.parallel().tween_property(_banner, "scale", Vector2.ONE, 0.4 / speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _swap_rank(to: Dictionary, stars_from: int) -> void:
	_set_rank(int(to["tier"]), int(to["div"]), stars_from, int(to.get("points", 0)))
	_badge.pivot_offset = _badge.size * 0.5
	_badge.scale = Vector2(1.5, 1.5)
	var tw = create_tween()
	tw.tween_property(_badge, "scale", Vector2.ONE, 0.45 / speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_badge.pulse = 1.0
	var tw2 = create_tween()
	tw2.tween_property(_badge, "pulse", 0.0, 0.9 / speed)
	MetaUI.sfx("level_up")


func _play(from: Dictionary, to: Dictionary) -> void:
	var tw = create_tween()
	_tw = tw
	var win = bool(change.get("win", false))
	var ft = int(from["tier"])
	var tt = int(to["tier"])
	tw.tween_interval((start_delay + 0.35) / speed)
	var delta_text = ""
	var delta_col = MetaUI.GOLD_HI
	var notes: Array = []
	if bool(change.get("streak_bonus", false)):
		notes.append("连胜加成 +1 星" if not Ranked.is_ladder(ft) else "连胜加成")
	if bool(change.get("mvp_bonus", false)):
		notes.append("MVP 加成")
	var prot = str(change.get("protected", ""))
	var shown_protect = {"low_tier": "低段位保护：失败不掉星", "best_loser": "败方最佳表现：保住星星", "first_loss": "新段位保护：首败不掉星",
		"shield": "使用了一张保星卡，星数不变", "tier_floor": "段位保底：不会掉出本大段", "demote_guard": "晋级保护：本次未降段"}
	if prot != "":
		notes.append(str(shown_protect.get(prot, "受到保护")))
	var reward_notes: Array = []
	var rw: Dictionary = change.get("rewards", {})
	if not (change.get("first_reach", []) as Array).is_empty():
		var bits = []
		for k in [["gold", "旧印"], ["essence", "精粹"], ["xp", "经验"], ["shields", "保星卡"]]:
			if int(rw.get(k[0], 0)) > 0:
				bits.append("%s +%d" % [k[1], int(rw[k[0]])])
		reward_notes.append("首次到达「%s」奖励：%s" % [Ranked.tier_name(tt), "  ".join(bits)])
	var mult = float(change.get("reward_mult", 1.0))
	if mult > 1.0:
		reward_notes.append("段位奖励加成 ×%.2f 已计入对局奖励" % mult)
	var all_notes = notes + reward_notes
	if Ranked.is_ladder(ft) and ft == tt:
		var pd = int(change.get("points_delta", 0))
		var p0 = int(from.get("points", 0))
		var p1 = int(to.get("points", 0))
		delta_text = ("%+d 点" % pd) if pd != 0 else "积分不变"
		delta_col = MetaUI.GOLD_HI if pd > 0 else (MetaUI.RED if pd < 0 else MetaUI.DIM)
		tw.tween_method(func(v: float):
			_stars.points = int(v)
			_stars.queue_redraw(), float(p0), float(p1), 0.9 / speed)
		_step(tw, 0.05, func(): _set_delta(delta_text, delta_col))
	elif win:
		var gain = int(change.get("stars_delta", 0))
		delta_text = "+%d 星" % gain
		var cap = Ranked.stars_cap(ft)
		var s0 = int(from["stars"])
		var idx = s0
		var left = gain
		_step(tw, 0.05, func(): _set_delta(delta_text, MetaUI.GOLD_HI))
		# stars gained inside the starting division
		while left > 0 and idx < cap:
			var i = idx
			_step(tw, 0.55, func():
				_stars.stars = float(i + 1)
				_pop_star(i))
			idx += 1
			left -= 1
		if bool(change.get("promoted", false)):
			var carried = int(to["stars"]) if not Ranked.is_ladder(tt) else 0
			var tier_up = bool(change.get("tier_up", false))
			_step(tw, 0.7, func():
				_flash_banner("段位晋升！" if tier_up else "晋级！", Ranked.tier_color(tt).lightened(0.4) if tier_up else MetaUI.GOLD_HI)
				_swap_rank(to, 0))
			for k in range(carried):
				var j = k
				_step(tw, 0.55 if k > 0 else 0.7, func():
					_stars.stars = float(j + 1)
					_pop_star(j))
			if tier_up:
				all_notes.insert(0, "新段位：%s" % Ranked.rank_title(to))
	else:
		var lost = int(change.get("stars_delta", 0)) < 0
		if bool(change.get("demoted", false)):
			delta_text = "-1 星"
			delta_col = MetaUI.RED
			_step(tw, 0.05, func(): _set_delta(delta_text, delta_col))
			_step(tw, 0.55, func():
				_stars.lost_index = 0
				_stars.lost_fade = 1.0
				_stars.queue_redraw())
			_step(tw, 0.7, func():
				_flash_banner("段位下降", MetaUI.RED)
				_swap_rank(to, int(to["stars"])))
			if bool(change.get("tier_down", false)):
				all_notes.insert(0, "跌回「%s」" % Ranked.rank_title(to))
		elif lost:
			delta_text = "-1 星"
			delta_col = MetaUI.RED
			var gone = int(to["stars"])
			_step(tw, 0.05, func(): _set_delta(delta_text, delta_col))
			_step(tw, 0.6, func():
				_stars.lost_index = gone
				_stars.lost_fade = 1.0
				_stars.stars = float(gone)
				_stars.queue_redraw()
				MetaUI.sfx("death")
				var f = create_tween()
				f.tween_method(func(x: float):
					_stars.lost_fade = x
					_stars.queue_redraw(), 1.0, 0.0, 0.8 / speed))
		else:
			delta_text = "星数不变"
			delta_col = MetaUI.GREEN if prot != "" else MetaUI.DIM
			_step(tw, 0.1, func(): _set_delta(delta_text, delta_col))
	_step(tw, 0.5, func():
		_note.text = "\n".join(all_notes) if not all_notes.is_empty() else " "
		_done = true)


func _set_delta(text: String, color: Color) -> void:
	_delta.text = text
	_delta.add_theme_color_override("font_color", color)
	_delta.pivot_offset = _delta.size * 0.5
	_delta.scale = Vector2(1.5, 1.5)
	var tw = create_tween()
	tw.tween_property(_delta, "scale", Vector2.ONE, 0.3 / speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
