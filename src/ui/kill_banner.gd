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
const GOLD := Color(1.0, 0.8, 0.3)
const TEAL := Color(0.35, 0.9, 0.85)
const RED := Color(1.0, 0.3, 0.3)

var arena = null
var _box = null
var _queue = []
var _active = []          ## [{node, left}]
var _big = null           ## currently showing big ribbon: {node, left}
var shown_log = []        ## every presented model (for tests)
var push := 0.0           ## px the column is moved down (HudEvents keeps it under a multi-line notice)


func setup(p_arena) -> void:
	arena = p_arena
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = VBoxContainer.new()
	_box.set_anchors_preset(Control.PRESET_CENTER_TOP, true)
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.offset_left = -330
	_box.offset_right = 330
	_box.grow_vertical = Control.GROW_DIRECTION_END
	_apply_pos()
	_box.add_theme_constant_override("separation", 3)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	arena.game_event.connect(_on_game_event)


## Vertical anchor as a fraction of the viewport height (setting kill_banner_pos: 0.07 更上, 0.09 上); stays out of the 30-70% centre band.
func _apply_pos() -> void:
	var f = clampf(float(Settings.get_value("kill_banner_pos")), 0.05, 0.14)
	_box.anchor_top = f
	_box.anchor_bottom = f
	_box.offset_top = push
	_box.offset_bottom = push


## Top of the banner column in this control's coordinates (before `push`).
func base_top() -> float:
	return _box.anchor_top * size.y if _box != null else 0.0


## Bottom of the shown banners in this control's coordinates, or -1 when none is showing.
func shown_bottom() -> float:
	if _box == null or _active.is_empty():
		return -1.0
	return _box.position.y + _box.get_combined_minimum_size().y


func _on_game_event(type, d) -> void:
	if type != "kill" or not bool(Settings.get_value("kill_banner")):
		return
	var m = describe(arena, d)
	if m.is_empty():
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
	if _queue.size() >= MAX_QUEUE:
		# collapse a burst: keep the newest, remember how many were folded
		var old = _queue.pop_front()
		m["folded"] = int(old.get("folded", 0)) + 1 + int(m.get("folded", 0))
	_queue.append(m)


func _process(delta) -> void:
	if _box == null:
		return
	_apply_pos()
	for a in _active.duplicate():
		a["left"] -= delta
		if a["left"] <= 0.0:
			_active.erase(a)
			if a == _big:
				_big = null
			_fade_out(a["node"])
	# big events go first and take the single big slot; small ones fill up to MAX_SMALL
	var i = 0
	while i < _queue.size():
		var m = _queue[i]
		var small_n = 0
		for a in _active:
			if not a["big"]:
				small_n += 1
		if m["big"] and _big == null:
			_queue.remove_at(i)
			_present(m)
		elif not m["big"] and small_n < (MAX_SMALL - 1 if _big != null else MAX_SMALL):
			_queue.remove_at(i)
			_present(m)
		else:
			i += 1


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
	var sc = float(Settings.get_value("kill_banner_size"))
	node.pivot_offset = Vector2(330, 0)
	node.scale = Vector2(sc * 1.25, sc * 1.25)
	var tw = create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "scale", Vector2(sc, sc), 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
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
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel(col: Color, big: bool):
	var pc = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(col.r * 0.18, col.g * 0.14, col.b * 0.14, 0.88)
	sb.border_color = col
	sb.set_border_width_all(3 if big else 2)
	sb.set_corner_radius_all(8 if big else 5)
	sb.shadow_color = Color(col.r, col.g, col.b, 0.45)
	sb.shadow_size = 14 if big else 6
	sb.set_content_margin_all(6 if big else 3)
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.custom_minimum_size = Vector2(620 if big else 420, 0)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return pc


func _make_big(m):
	var col = m["color"]
	var pc = _panel(col, true)
	var v = VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	var hb = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hb)
	hb.add_child(_killer_icon(m, 48))
	var mid = VBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_theme_constant_override("separation", 4)
	hb.add_child(mid)
	var t = _lbl(m["title"], 36, col, 8)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(t)
	var tx = _lbl(m["text"], 18, Color.WHITE)
	tx.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(tx)
	hb.add_child(_portrait(int(m["victim_slot"]), 48))
	_extras(v, m, col)
	return pc


func _extras(v, m, col) -> void:
	if not m["tags"].is_empty():
		var tg = _lbl("  ".join(m["tags"]), 20, Color(1.0, 0.9, 0.5))
		tg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(tg)
	if not m["assists"].is_empty():
		var a = _lbl("助攻：" + "、".join(m["assists"]), 14, col.lerp(Color.WHITE, 0.55), 4)
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(a)
	if int(m.get("folded", 0)) > 0:
		var f = _lbl("另有 %d 次击杀" % int(m["folded"]), 14, Color(0.8, 0.8, 0.85), 4)
		f.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(f)


func _make_small(m):
	var col = m["color"]
	var pc = _panel(col, false)
	var v = VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	pc.add_child(v)
	var hb = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hb)
	hb.add_child(_killer_icon(m, 26))
	hb.add_child(_lbl(m["text"], 17, col.lerp(Color.WHITE, 0.55)))
	hb.add_child(_portrait(int(m["victim_slot"]), 26))
	_extras(v, m, col)
	return pc
