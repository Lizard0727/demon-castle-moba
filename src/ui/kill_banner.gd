class_name KillBanner
extends Control
## 击杀播报: prominent kill / death banners under the top-centre timers. Fed by the arena "kill" game event, which is team-global
## (never fog-filtered, also on net clients). Big gold ribbon when YOU kill, big red ribbon when YOU die, small stacked rows
## (max 3 visible, queued, bursts collapsed) for teammate kills / teammate deaths / enemy-vs-enemy-side kills.
## Killers may be non-heroes (小兵, 野怪, 魔王, 防御塔 ...) and the victim may die to the environment ("你阵亡了").

const MAX_SMALL := 3
const MAX_QUEUE := 6
const BIG_TIME := 1.6
const SMALL_TIME := 2.4
const STALE_SECS := 8.0       ## a queued banner older than this is dropped (the kill feed still lists it)
const MAX_BOTTOM := 0.22      ## the column's bottom never comes lower than this fraction of the HUD frame height
const MAX_BOTTOM_DEAD := 0.28 ## ... while the player is dead (their own hero is not on screen; the spectated one is lower)
const BIG_W := 520.0
const SMALL_W := 420.0
const BIG_H := 48.0           ## laid-out heights (unscaled) of the two banner kinds, incl. border / margins
const SMALL_H := 24.0
const SEP := 3.0
const SMALL_PIC := 20.0      ## hero portraits on a small row (16 px in v0.12.0 read as missing); SMALL_H = 20 + 2 margin + 2 border
const GOLD := Color(1.0, 0.8, 0.3)
const TEAL := Color(0.35, 0.9, 0.85)
const RED := Color(1.0, 0.3, 0.3)

var arena = null
var _box = null
var _queue = []
var _active = []          ## [{node, left}]
var _big = null           ## currently showing big ribbon: {node, left}
var shown_log = []        ## every presented model (for tests)
var push := 0.0           ## px the column is moved down (HudEvents keeps it under the notice line / death panel)
var death_to_panel := false   ## HudEvents' death panel shows the local player's death instead of a big red ribbon
var last_death = {}       ## model of the latest "you_die" event (for the death panel)


func setup(p_arena) -> void:
	arena = p_arena
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = VBoxContainer.new()
	_box.set_anchors_preset(Control.PRESET_CENTER_TOP, true)
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.offset_left = -BIG_W * 0.5
	_box.offset_right = BIG_W * 0.5
	_box.grow_vertical = Control.GROW_DIRECTION_END
	_apply_pos()
	_box.add_theme_constant_override("separation", int(SEP))
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	arena.game_event.connect(_on_game_event)


## Vertical anchor as a fraction of the viewport height (setting kill_banner_pos: 0.07 更上, 0.09 上); stays out of the 30-70% centre band.
## The 击杀播报大小 setting scales the whole column (so rows never overlap each other) around its top centre.
func _apply_pos() -> void:
	var f = clampf(float(Settings.get_value("kill_banner_pos")), 0.05, 0.14)
	_box.anchor_top = f
	_box.anchor_bottom = f
	_box.offset_top = push
	_box.offset_bottom = push
	var sc = _scale()
	_box.pivot_offset = Vector2(BIG_W * 0.5, 0.0)
	_box.scale = Vector2(sc, sc)


func _scale() -> float:
	return clampf(float(Settings.get_value("kill_banner_size")), 0.8, 1.25)


## Top of the banner column in this control's coordinates (before `push`).
func base_top() -> float:
	return _box.anchor_top * size.y if _box != null else 0.0


## Lowest allowed bottom of the column in this control's coordinates: MAX_BOTTOM of the height, and never lower than
## just above the overhead stack (bar, meter, name tag) of the hero the camera follows (on tall 4:3 screens that hero
## sits higher in the HUD frame).
func limit_bottom() -> float:
	var dead = arena != null and arena.player != null and arena.player.dead
	var lim = (MAX_BOTTOM_DEAD if dead else MAX_BOTTOM) * size.y
	return minf(lim, hero_top() - 8.0)


## Screen top (this control's coordinates) of the followed hero's overhead stack, or a large number when unknown.
func hero_top() -> float:
	if arena == null or arena.camera == null or not arena.has_method("camera_target") or not arena.has_method("overhead_top"):
		return 1.0e6
	var t = arena.camera_target()
	if t == null or not is_instance_valid(t) or t.dead:
		return 1.0e6
	var cam: Camera3D = arena.camera
	var up = cam.global_transform.basis.orthonormalized().y
	var p = t.global_position + up * float(arena.overhead_top(t))
	if cam.is_position_behind(p):
		return 1.0e6
	return cam.unproject_position(p).y - get_global_rect().position.y


## Bottom of the shown banners in this control's coordinates, or -1 when none is showing.
func shown_bottom() -> float:
	if _box == null or _box.get_child_count() == 0:
		return -1.0
	return _box.position.y + _box.get_combined_minimum_size().y * _scale()


func _on_game_event(type, d) -> void:
	if type != "kill":
		return
	var m = describe(arena, d)
	if m.is_empty():
		return
	if m["kind"] == "you_die":
		last_death = m
		if death_to_panel:
			return   # the death panel (HudEvents) says who killed you; no second "阵亡" ribbon on top of it
	if not bool(Settings.get_value("kill_banner")):
		return
	_enqueue(m)


## Pure model of a kill event from the local player's point of view: {kind: you_kill|you_die|ally_kill|ally_die|enemy_kill,
## big, killer, victim, title, tags, assists, color}. {} when nothing should be shown.
static func describe(arena, d: Dictionary) -> Dictionary:
	var ps = arena.player.slot if arena.player != null else -99
	var pt = arena.player_team
	var vic = int(d.get("victim_slot", -1))
	var kr = int(d.get("killer_slot", -1))
	var killer = str(d.get("killer_name", ""))
	if kr >= 0 and arena.hero_by_slot.has(kr):
		killer = _hname(arena.hero_by_slot[kr])
	var victim = _hname(arena.hero_by_slot[vic]) if arena.hero_by_slot.has(vic) else "?"
	var vteam = int(d.get("victim_team", -1))
	var kteam = int(d.get("killer_team", -2))
	var m = {"killer": killer, "victim": victim, "killer_slot": kr, "victim_slot": vic, "killer_kind": str(d.get("killer_kind", "")), "big": false}
	if vic == ps:
		m["kind"] = "you_die"
		m["big"] = true
		m["color"] = RED
		m["title"] = "阵亡"
	elif kr == ps and kr >= 0:
		m["kind"] = "you_kill"
		m["big"] = true
		m["color"] = GOLD
		m["title"] = "击杀"
	elif vteam == pt:
		m["kind"] = "ally_die"
		m["color"] = RED
		m["title"] = "队友阵亡"
	elif kteam == pt:
		m["kind"] = "ally_kill"
		m["color"] = TEAL
		m["title"] = "队友击杀"
	else:
		m["kind"] = "enemy_kill"
		m["color"] = Color(0.8, 0.8, 0.85)
		m["title"] = "击杀"
	m["text"] = line_text(m)
	var tags = []
	if d.get("first_blood", false):
		tags.append("第一滴血")
	if d.get("shutdown", false):
		tags.append("终结")
	var mk = int(d.get("multikill", 0))
	if mk >= 2:
		tags.append(["", "", "双杀", "三杀", "四杀", "五杀"][mini(mk, 5)])
	if int(d.get("streak", 0)) >= 3:
		tags.append("%d连杀" % int(d["streak"]))
	if d.get("ace", false):
		tags.append("团灭")
	m["tags"] = tags
	var assists = []
	for a in d.get("assists", []):
		if arena.hero_by_slot.has(int(a)):
			assists.append(_hname(arena.hero_by_slot[int(a)]))
	m["assists"] = assists
	return m


static func line_text(m: Dictionary) -> String:
	var k = str(m["killer"])
	match m["kind"]:
		"you_die":
			return "你被 %s 击杀" % k if k != "" else "你阵亡了"
		"you_kill":
			return "你击杀了 %s" % m["victim"]
		"ally_die":
			return "队友 %s 被 %s 击杀" % [m["victim"], k] if k != "" else "队友 %s 阵亡了" % m["victim"]
		"ally_kill":
			return "%s 击杀了 %s" % [k, m["victim"]]
	return "%s 被 %s 击杀" % [m["victim"], k] if k != "" else "%s 阵亡了" % m["victim"]


static func _hname(h) -> String:
	return h.display_name if h.display_name != "" else h.unit_name


func _enqueue(m) -> void:
	m["queued_at"] = _now()
	if _queue.size() >= MAX_QUEUE:
		# collapse a burst: keep the newest, remember how many were folded
		var old = _queue.pop_front()
		m["folded"] = int(old.get("folded", 0)) + 1 + int(m.get("folded", 0))
	_queue.append(m)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _process(delta) -> void:
	if _box == null:
		return
	_apply_pos()
	for a in _active.duplicate():
		a["left"] -= delta
		if a["left"] <= 0.0:
			_retire(a)
	# the room can shrink while rows show (a notice or the death panel pushes the column down, a bigger 击杀播报大小):
	# rows that would now reach past the limit leave at once, oldest small row first
	while _box.get_child_count() > 0 and shown_bottom() > limit_bottom() + 0.5:
		var drop = null
		for a in _active:
			if not a["big"]:
				drop = a
				break
		if drop == null and not _active.is_empty():
			drop = _active[0]
		if drop != null:
			_retire(drop, true)
		else:
			# only fading rows are left in the column: take them out of the layout too
			var n = _box.get_child(_box.get_child_count() - 1)
			_retire({"node": n, "big": false}, true)
	# stale queue entries (a long notice or the death panel kept them waiting) are folded into the next one
	var now = _now()
	var i = 0
	while i < _queue.size():
		if now - float(_queue[i].get("queued_at", now)) > STALE_SECS and _queue.size() > 1:
			var old = _queue[i]
			_queue.remove_at(i)
			_queue[mini(i, _queue.size() - 1)]["folded"] = int(_queue[mini(i, _queue.size() - 1)].get("folded", 0)) + 1 + int(old.get("folded", 0))
		elif now - float(_queue[i].get("queued_at", now)) > STALE_SECS * 2.0:
			_queue.remove_at(i)
		else:
			i += 1
	# big events go first and take the single big slot; small ones fill up to MAX_SMALL, all while the column fits
	i = 0
	while i < _queue.size():
		var m = _queue[i]
		var small_n = 0
		for a in _active:
			if not a["big"]:
				small_n += 1
		if m["big"] and _big == null:
			if not _fits(m) and small_n > 0:
				# the big ribbon has priority: the oldest small row makes room for it
				for a in _active:
					if not a["big"]:
						_retire(a, true)
						break
			if _fits(m):
				_queue.remove_at(i)
				_present(m)
			else:
				i += 1
		elif not m["big"] and small_n < (MAX_SMALL - 1 if _big != null else MAX_SMALL) and _fits(m):
			_queue.remove_at(i)
			_present(m)
		else:
			i += 1


## Height (scaled) that `m` adds to the column.
func _height_of(m) -> float:
	return (BIG_H if m["big"] else SMALL_H) * _scale()


## True when showing `m` keeps the column's bottom above limit_bottom().
func _fits(m) -> bool:
	var top = _box.position.y
	var used = _box.get_combined_minimum_size().y * _scale() if _box.get_child_count() > 0 else 0.0
	var add = _height_of(m) + (SEP * _scale() if used > 0.0 else 0.0)
	return top + used + add <= limit_bottom() + 0.5


func _retire(a, now := false) -> void:
	_active.erase(a)
	if a == _big:
		_big = null
	var node = a["node"]
	if now:
		# leaves the column at once (its space is needed), fades out where it was
		var gp = node.global_position
		_box.remove_child(node)
		add_child(node)
		node.global_position = gp
		node.scale = _box.scale
	_fade_out(node)


func visible_count() -> int:
	return _active.size()


func queued_count() -> int:
	return _queue.size()


func _present(m) -> void:
	shown_log.append(m)
	var node = _make_big(m) if m["big"] else _make_small(m)
	node.modulate.a = 0.0
	_box.add_child(node)
	if m["big"]:
		_box.move_child(node, 0)
	var w = BIG_W if m["big"] else SMALL_W
	node.pivot_offset = Vector2(w * 0.5, 0)
	node.scale = Vector2(1.12, 1.0)   # horizontal pop only: a row never grows into its neighbours
	var tw = create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "scale", Vector2.ONE, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(node, "modulate:a", 1.0, 0.1)
	var rec = {"node": node, "left": BIG_TIME if m["big"] else SMALL_TIME, "big": m["big"]}
	if m["big"]:
		_big = rec
	_active.append(rec)


func _fade_out(node) -> void:
	var tw = create_tween()
	tw.tween_property(node, "modulate:a", 0.0, 0.3)
	tw.tween_callback(node.queue_free)


func _portrait(slot: int, sz: float):
	var h = arena.hero_by_slot.get(slot, null)
	var pic = TextureRect.new()
	pic.custom_minimum_size = Vector2(sz, sz)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if h != null and h.hero_data.has("id"):
		var path = "res://assets/art/portrait_%s.png" % h.hero_data["id"]
		if ResourceLoader.exists(path):
			pic.texture = load(path)
	return pic


func _killer_icon(m, sz: float):
	if int(m["killer_slot"]) >= 0:
		return _portrait(int(m["killer_slot"]), sz)
	var l = Label.new()
	l.text = "☠"
	l.custom_minimum_size = Vector2(sz, sz)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", int(sz * 0.7))
	l.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	return l


func _lbl(text, size, col, outline = 6):
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("line_spacing", 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## One-line label that never wraps: what does not fit ends in "…" (long names / many assists).
func _line(text, size, col, outline = 5):
	var l = _lbl(text, size, col, outline)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _panel(col: Color, big: bool):
	var pc = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(col.r * 0.18, col.g * 0.14, col.b * 0.14, 0.88)
	sb.border_color = col
	sb.set_border_width_all(2)
	if not big:
		sb.border_width_top = 1   # small rows: 1 px top / bottom so the 20 px portraits fit SMALL_H
		sb.border_width_bottom = 1
	sb.set_corner_radius_all(6 if big else 4)
	sb.shadow_color = Color(col.r, col.g, col.b, 0.4)
	sb.shadow_size = 8 if big else 4
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2 if big else 1
	sb.content_margin_bottom = 2 if big else 1
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.clip_contents = true
	var h = BIG_H if big else SMALL_H
	pc.custom_minimum_size = Vector2(BIG_W if big else SMALL_W, h)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return pc


func _assist_text(m) -> String:
	var s = ""
	if not m["assists"].is_empty():
		s = "助攻：" + "、".join(m["assists"])
	if int(m.get("folded", 0)) > 0:
		s += ("    " if s != "" else "") + "另有 %d 次击杀" % int(m["folded"])
	return s


## Big ribbon (YOU killed someone), one fixed height: [killer] 击杀 + tags / "你击杀了 X · 助攻" [victim].
func _make_big(m):
	var col = m["color"]
	var pc = _panel(col, true)
	var hb = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 10)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)
	hb.add_child(_killer_icon(m, 40))
	var mid = VBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_theme_constant_override("separation", 0)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(mid)
	var top = HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(top)
	top.add_child(_lbl(m["title"], 22, col, 6))
	if not m["tags"].is_empty():
		top.add_child(_lbl("  ".join(m["tags"]), 16, Color(1.0, 0.9, 0.5), 5))
	var sub = str(m["text"])
	var extra = _assist_text(m)
	mid.add_child(_line(sub + ("    " + extra if extra != "" else ""), 15, Color.WHITE, 4))
	hb.add_child(_portrait(int(m["victim_slot"]), 40))
	return pc


## Small row (teammates / others), one line: [killer] [tags] text  助攻 … [victim].
func _make_small(m):
	var col = m["color"]
	var pc = _panel(col, false)
	var hb = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)
	hb.add_child(_killer_icon(m, SMALL_PIC))
	var txt = str(m["text"])
	if not m["tags"].is_empty():
		txt = "【%s】%s" % ["·".join(m["tags"]), txt]
	var extra = _assist_text(m)
	if extra != "":
		txt += "  " + extra
	hb.add_child(_line(txt, 15, col.lerp(Color.WHITE, 0.55), 4))
	hb.add_child(_portrait(int(m["victim_slot"]), SMALL_PIC))
	return pc
