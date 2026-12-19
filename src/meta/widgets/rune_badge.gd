class_name MetaRuneBadge
extends Control
## 铭文徽记 badge (src/meta/runes.gd): the effect gem a player brings, drawn in its own shape (runes.json effect
## `shape`, unique per gem) and the rune's lane colour. Hover (mouse) or press and hold (touch) shows the rune name,
## level and all three gems. Used next to summoner spells (loading screen, Tab scoreboard) and on the rune screen.
##   MetaRuneBadge.new(entry, lane, size)    entry = {level, effect, stats}  (MatchConfig player runes[lane])
##   MetaRuneBadge.from_unit(unit, size)     in a match: unit.rune_info (the lane the hero was assigned)
## An empty entry draws a dim empty socket and shows no popup.

const HOLD_SECS := 0.3

var lane := ""
var entry: Dictionary = {}
var _popup_layer: CanvasLayer = null
var _popup: Control = null
var _hold_left := -1.0


func _init(p_entry: Dictionary = {}, p_lane: String = "", sz: float = 30.0) -> void:
	entry = p_entry if p_entry != null else {}
	lane = p_lane
	custom_minimum_size = Vector2(sz, sz)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_show_popup)
	mouse_exited.connect(_hide_popup)
	tree_exiting.connect(_hide_popup)


static func from_unit(u, sz: float = 30.0) -> MetaRuneBadge:
	var info: Dictionary = u.rune_info if u != null and "rune_info" in u else {}
	return MetaRuneBadge.new(info, str(info.get("lane", "")), sz)


## Badge for a MatchConfig player: the lane's entry of its loadout (`lane` defaults to the hero's roster lane).
static func from_player(p: Dictionary, p_lane: String = "", sz: float = 30.0) -> MetaRuneBadge:
	var l := p_lane if p_lane != "" else str(MetaData.hero(str(p.get("hero", ""))).get("lane", ""))
	var lo = p.get("runes", {})
	var e: Dictionary = (lo.get(l, {}) if lo is Dictionary else {}) as Dictionary
	return MetaRuneBadge.new(e, l, sz)


## Replaces what the badge shows.
func set_entry(p_entry: Dictionary, p_lane: String) -> void:
	entry = p_entry if p_entry != null else {}
	lane = p_lane
	_hide_popup()
	queue_redraw()


## {rune, effect gem, stat gems, level} after Runes.fix_choice ({} when there is nothing to show).
func resolved() -> Dictionary:
	var r := Runes.for_lane(lane)
	if r.is_empty() or entry.is_empty():
		return {}
	var lvl := clampi(int(entry.get("level", 1)), 1, Runes.level_cap())
	var f := Runes.fix_choice(lane, lvl, str(entry.get("effect", "")), entry.get("stats", []) if entry.get("stats", []) is Array else [])
	var stats: Array = []
	for sid in f["stats"]:
		stats.append(Runes.stat_gem(r, str(sid)))
	return {"rune": r, "level": lvl, "effect": Runes.effect_gem(r, str(f["effect"])), "stats": stats}


func _draw() -> void:
	var res := resolved()
	var c := size * 0.5
	var rad := minf(size.x, size.y) * 0.46
	if res.is_empty():
		draw_circle(c, rad, Color(0.12, 0.1, 0.14))
		draw_arc(c, rad, 0, TAU, 24, Color(0.4, 0.35, 0.3, 0.6), 1.0)
		return
	var col := Color(str(res["rune"].get("color", "#c8a060")))
	draw_circle(c, rad, col.darkened(0.78))
	draw_arc(c, rad, 0, TAU, 32, col.darkened(0.2), 1.5)
	draw_gem(self, c, rad * 0.78, col, res["effect"].get("shape", ["poly", 6, "none"]), false)


## Draws a gem of `shape` ([poly|star, points, inner]) centred on `c` with radius `r`. Shared with the rune screen.
static func draw_gem(ci: CanvasItem, c: Vector2, r: float, col: Color, shape: Array, locked: bool) -> void:
	var kind := str(shape[0]) if shape.size() > 0 else "poly"
	var n := clampi(int(shape[1]) if shape.size() > 1 else 6, 3, 12)
	var inner := str(shape[2]) if shape.size() > 2 else "none"
	var base := col if not locked else Color(0.3, 0.28, 0.3)
	var pts := PackedVector2Array()
	var steps := n * 2 if kind == "star" else n
	for i in range(steps):
		var a := TAU * float(i) / float(steps) - PI * 0.5
		var rr := r
		if kind == "star" and i % 2 == 1:
			rr = r * (0.55 if n <= 5 else 0.68)
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, base.darkened(0.25))
	var hi := PackedVector2Array()
	for p in pts:
		hi.append(c + (p - c) * 0.62 + Vector2(0, -r * 0.06))
	ci.draw_colored_polygon(hi, base.lightened(0.18) if not locked else base)
	var mark := Color(1, 0.95, 0.85, 0.9) if not locked else Color(0.6, 0.58, 0.55, 0.5)
	match inner:
		"dot":
			ci.draw_circle(c, r * 0.18, mark)
		"ring":
			ci.draw_arc(c, r * 0.26, 0, TAU, 20, mark, maxf(1.0, r * 0.08))
		"bar":
			ci.draw_line(c - Vector2(r * 0.32, 0), c + Vector2(r * 0.32, 0), mark, maxf(1.5, r * 0.12))
		"slash":
			ci.draw_line(c + Vector2(-r * 0.26, r * 0.26), c + Vector2(r * 0.26, -r * 0.26), mark, maxf(1.5, r * 0.12))
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(1, 0.92, 0.75, 0.9 if not locked else 0.35), maxf(1.0, r * 0.06))


# ----------------------------------------------------------------------------- popup (hover / press and hold)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_hold_left = HOLD_SECS
		else:
			_hold_left = -1.0
			_hide_popup()
		accept_event()


func _process(delta: float) -> void:
	if _hold_left > 0.0:
		_hold_left -= delta
		if _hold_left <= 0.0:
			_show_popup()


func _show_popup() -> void:
	var res := resolved()
	if res.is_empty() or _popup != null or not is_inside_tree():
		return
	_popup_layer = CanvasLayer.new()
	_popup_layer.layer = 120
	add_child(_popup_layer)
	_popup = build_card(res)
	_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup_layer.add_child(_popup)
	_place_popup.call_deferred()


func _place_popup() -> void:
	if _popup == null or not is_instance_valid(_popup):
		return
	var vp := get_viewport_rect().size
	var gr := get_global_rect()
	var ps := _popup.get_combined_minimum_size()
	var pos := Vector2(gr.position.x + gr.size.x + 8, gr.position.y - 4)
	if pos.x + ps.x > vp.x - 4:
		pos.x = gr.position.x - ps.x - 8
	pos.y = clampf(pos.y, 4.0, vp.y - ps.y - 4.0)
	pos.x = clampf(pos.x, 4.0, maxf(4.0, vp.x - ps.x - 4.0))
	_popup.position = pos


func _hide_popup() -> void:
	if _popup_layer != null and is_instance_valid(_popup_layer):
		_popup_layer.queue_free()
	_popup_layer = null
	_popup = null


## The popup card: rune name + level, then the effect gem and both stat gems.
static func build_card(res: Dictionary) -> Control:
	var r: Dictionary = res["rune"]
	var col := Color(str(r.get("color", "#c8a060")))
	var p = MetaUI.panel(Color(0.05, 0.04, 0.08, 1.0), col, 2, 5, 10)
	p.theme = MetaUI.theme()
	var v = MetaUI.vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(MetaUI.label("%s　%d 级" % [str(r["name"]), int(res["level"])], 16, MetaUI.GOLD_HI))
	var eg: Dictionary = res["effect"]
	v.add_child(_gem_line(col, eg.get("shape", ["poly", 6, "none"]), str(eg.get("name", "")), str(eg.get("desc", ""))))
	for sg in res["stats"]:
		v.add_child(_gem_line(col, ["poly", 4, "none"], str(sg.get("name", "")), Runes.bonus_text(sg.get("bonus", {}))))
	return p


static func _gem_line(col: Color, shape: Array, title: String, text: String) -> Control:
	var h = MetaUI.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g = Control.new()
	g.custom_minimum_size = Vector2(26, 26)
	g.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.draw.connect(func(): MetaRuneBadge.draw_gem(g, g.size * 0.5, 11.0, col, shape, false))
	h.add_child(g)
	var tv = MetaUI.vbox(0)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tv)
	tv.add_child(MetaUI.label(title, 14, MetaUI.CREAM))
	var t = MetaUI.label(text, 12, Color(0.78, 0.72, 0.64))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(240, 0)
	tv.add_child(t)
	return h
