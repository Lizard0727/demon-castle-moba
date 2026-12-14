class_name Minimap
extends Control
## Map widget used both as the corner minimap and the large command map (big = true).
## Draws lanes, structures, objectives, visible units and pings. Clicking emits `clicked(world_pos, button)`.

signal clicked(world_pos, button)
## Desktop camera peek: left press / drag on the map (held = true) and its release (held seconds).
signal peek(world_pos)
signal peek_ended(held_secs)

var desktop_peek := false   ## true on desktop (set by Hud): left button peeks instead of emitting `clicked`
var _peeking := false
var _peek_secs := 0.0

var arena = null
var big = false
var _half = [66.0, 40.0]
var _font = null


func setup(p_arena, p_big = false):
	arena = p_arena
	big = p_big
	_half = arena._half()
	_font = load(GameData.FONT_PATH)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if not big:
		custom_minimum_size = Vector2(250, 152)
		if _half[1] / _half[0] > 0.8:
			# (near-)square maps (canyon): a square panel growing up and to the left from the corner anchor
			custom_minimum_size = Vector2(210, 210)
			grow_horizontal = Control.GROW_DIRECTION_BEGIN
			grow_vertical = Control.GROW_DIRECTION_BEGIN
		size = custom_minimum_size


var _portraits = {}


func _portrait(hero_id):
	if not _portraits.has(hero_id):
		var path = "res://assets/art/portrait_%s.png" % hero_id
		_portraits[hero_id] = load(path) if ResourceLoader.exists(path) else null
	return _portraits[hero_id]


func _process(_delta):
	if _peeking:
		_peek_secs += _delta
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):   # release happened outside the control
			_peeking = false
			peek_ended.emit(_peek_secs)
	if visible:
		queue_redraw()


## The part of the control the map is drawn in: the world rectangle fitted into `size`, anchored bottom-right.
func _rect() -> Rect2:
	var aspect = _half[0] / _half[1]
	var w = size.x
	var h = size.y
	if w / maxf(h, 1.0) > aspect:
		w = h * aspect
	else:
		h = w / aspect
	return Rect2(Vector2(size.x - w, size.y - h), Vector2(w, h))


func to_map(p):
	var r = _rect()
	return r.position + Vector2((p.x / _half[0] * 0.5 + 0.5) * r.size.x, (p.z / _half[1] * 0.5 + 0.5) * r.size.y)


func to_world(m):
	var r = _rect()
	return Vector3(((m.x - r.position.x) / r.size.x - 0.5) * 2.0 * _half[0], 0.0, ((m.y - r.position.y) / r.size.y - 0.5) * 2.0 * _half[1])


func _gui_input(event):
	# Only the drawn map rectangle acts; the margin around it (and the whole control) still swallows the click.
	var inside = _rect().has_point(event.position) if "position" in event else false
	if event is InputEventMouseButton:
		if desktop_peek and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and inside:
				_peeking = true
				_peek_secs = 0.0
				peek.emit(to_world(event.position))
			elif not event.pressed and _peeking:
				_peeking = false
				peek_ended.emit(_peek_secs)
			accept_event()
			return
		if event.pressed and inside:
			clicked.emit(to_world(event.position), event.button_index)
		accept_event()
	elif event is InputEventMouseMotion and _peeking:
		peek.emit(to_world(event.position.clamp(_rect().position, _rect().end)))
		accept_event()


## Bushes (草丛) as subtle green patches.
func _draw_bushes():
	if arena.terrain == null:
		return
	var col = Color(0.16, 0.5, 0.3, 0.38 if big else 0.3)
	for b in arena.terrain.bushes:
		if b["shape"] == "circle":
			var c = b["c"]
			draw_circle(to_map(Vector3(c.x, 0, c.y)), maxf(float(b["r"]) / (_half[0] * 2.0) * _rect().size.x, 1.5), col)
		else:
			var pts = PackedVector2Array()
			for p in b["pts"]:
				pts.append(to_map(Vector3(p.x, 0, p.y)))
			if pts.size() > 2 and not Geometry2D.triangulate_polygon(pts).is_empty():
				draw_colored_polygon(pts, col)


func _draw():
	if arena == null:
		return
	var gold = Color(0.8, 0.62, 0.3)
	var box = _rect()
	draw_rect(box, Color(0.025, 0.03, 0.05, 0.92 if big else 0.82))
	# river
	var river_pts = arena.map.river_points() if arena.map != null else []
	if river_pts.size() > 1:
		var rpoly = PackedVector2Array()
		for rp in river_pts:
			rpoly.append(to_map(Vector3(rp.x, 0, rp.y)))
		var rwid = float(arena.map.river().get("width", 10.0)) / (_half[0] * 2.0) * box.size.x
		draw_polyline(rpoly, Color(0.1, 0.2, 0.3, 0.55), maxf(rwid, 3.0))
	else:
		var rx0 = to_map(Vector3(-4, 0, 0)).x
		var rx1 = to_map(Vector3(4, 0, 0)).x
		draw_rect(Rect2(rx0, box.position.y, rx1 - rx0, box.size.y), Color(0.1, 0.2, 0.3, 0.55))
	# jungle tint
	draw_rect(box, Color(0.05, 0.1, 0.08, 0.25))
	_draw_bushes()
	# lanes
	var lw = float(arena.balance["map"]["lane_width"]) / (_half[1] * 2.0) * box.size.y
	for lane in arena.geo.lanes.size():
		var pts = PackedVector2Array()
		for p in arena.geo.lanes[lane]:
			pts.append(to_map(p))
		draw_polyline(pts, Color(0.32, 0.3, 0.38, 0.9), maxf(lw, 3.0))
	var dt = arena.dark_tide_left > 0.0
	if dt:
		draw_rect(box, Color(0.35, 0.1, 0.5, 0.18 + 0.06 * sin(Time.get_ticks_msec() * 0.006)))
	# neutral objectives
	for s in arena.slots:
		var alive = s["unit"] != null and is_instance_valid(s["unit"])
		var mp = to_map(s["pos"])
		match s["kind"]:
			"camp":
				if alive:
					draw_circle(mp, 3.0 if big else 2.0, Color(0.7, 0.45, 0.85) if s["type"] == "small" else Color(1.0, 0.8, 0.3))
			"beast":
				_objective(mp, alive, Color(0.3, 0.9, 0.9), "兽", s["timer"] if not alive else 0.0)
			"boss":
				_objective(mp, alive, Color(0.9, 0.3, 0.85), "魔", s["timer"] if not alive else 0.0)
	# units
	for u in arena.units:
		if not is_instance_valid(u) or u.dead or u.kind == "camp" or u.kind in ["boss", "beast"] or u.kind == "summon":
			continue
		if not u.seen and u.team != arena.player_team:
			continue
		var col = Color(0.35, 0.65, 1.0) if u.team == arena.player_team else Color(1.0, 0.3, 0.3)
		var pt = to_map(u.global_position)
		var k = 1.5 if big else 1.0
		match u.kind:
			"hero":
				# portrait icon: you can tell WHICH hero is exposed on the map (enemies only appear while seen)
				var look = SkillExt.look_hero(u)   # a disguised enemy shows the impersonated hero (ally frame)
				var tex = _portrait(u.hero_data["id"] if look == null else look.hero_data["id"])
				var half_px = 9.0 * k
				var rect = Rect2(pt - Vector2(half_px, half_px), Vector2(half_px, half_px) * 2.0)
				if tex != null:
					draw_texture_rect(tex, rect, false)
				else:
					draw_circle(pt, 6.0 * k, col)
				var enemy = u.team != arena.player_team and look == null
				if enemy:
					var pulse = 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.008)
					draw_rect(rect.grow(2.0), Color(1.0, 0.25, 0.2, pulse), false, 2.5)
				else:
					draw_rect(rect.grow(1.0), col, false, 2.0)
				if u.is_player:
					draw_rect(rect.grow(4.0), Color(1, 1, 1), false, 2.0)
				# level badge
				if _font != null:
					draw_string(_font, rect.position + Vector2(rect.size.x - 8.0 * k, rect.size.y + 1.0), str(u.level), HORIZONTAL_ALIGNMENT_LEFT, -1, int(11 * k), Color(1, 1, 0.7))
				if enemy and big and _font != null:
					draw_string(_font, pt + Vector2(-half_px, -half_px - 3.0), u.hero_data["name"].split("·")[0].substr(0, 4), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.7, 0.6))
			"tower":
				draw_rect(Rect2(pt - Vector2(3, 3) * k, Vector2(6, 6) * k), col)
			"seal":
				draw_colored_polygon(PackedVector2Array([pt + Vector2(0, -4) * k, pt + Vector2(4, 0) * k, pt + Vector2(0, 4) * k, pt + Vector2(-4, 0) * k]), col)
			"throne":
				draw_circle(pt, 8.0 * k, col)
				draw_arc(pt, 8.0 * k, 0.0, TAU, 20, gold, 2.0)
			"super_minion":
				if u.has_meta("shadow_lord"):
					draw_circle(pt, 5.0 * k, Color(0.75, 0.3, 0.9))
					draw_arc(pt, 5.0 * k, 0.0, TAU, 20, Color(1, 1, 1, 0.9), 1.5)
					if _font != null:
						draw_string(_font, pt + Vector2(-4, 4) * k, "影", HORIZONTAL_ALIGNMENT_LEFT, -1, int(10 * k), Color(0, 0, 0))
				else:
					draw_circle(pt, 1.6 * k, col)
			_:
				draw_circle(pt, 1.6 * k, col)
	# pings
	for p in arena.ping_list:
		var age = arena.elapsed - p["time"]
		if age > 6.0:
			continue
		var pp = to_map(p["pos"])
		var col2 = Color(0.4, 0.8, 1.0) if p["team"] == arena.player_team else Color(1.0, 0.45, 0.4)
		var r = 5.0 + fmod(age * 14.0, 16.0)
		draw_arc(pp, r, 0.0, TAU, 20, Color(col2.r, col2.g, col2.b, 1.0 - age / 6.0), 2.0)
		if big and _font != null:
			draw_string(_font, pp + Vector2(8, -6), _ping_name(p["type"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col2)
	# camera box
	if arena.camera != null and not big:
		var c = arena.camera_target()
		if c != null:
			var cp = to_map(arena.cam_focus if arena.cam_focus != Vector3.ZERO else c.global_position)
			var bw = 40.0 / (_half[0] * 2.0) * box.size.x
			var bh = 24.0 / (_half[1] * 2.0) * box.size.y
			draw_rect(Rect2(cp - Vector2(bw, bh) * 0.5, Vector2(bw, bh)), Color(1, 1, 1, 0.5), false, 1.0)
	draw_rect(box, gold, false, 2.5)


func _objective(mp, alive, col, letter, timer):
	var r = 8.0 if big else 6.0
	if alive:
		draw_circle(mp, r, col)
		draw_arc(mp, r, 0.0, TAU, 20, Color(0, 0, 0, 0.8), 2.0)
	else:
		draw_arc(mp, r, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.45), 2.0)
	if _font != null and (big or alive):
		var txt = letter
		if not alive and timer > 0.0:
			txt = "%d:%02d" % [int(timer) / 60, int(timer) % 60]
		draw_string(_font, mp + Vector2(-r * 0.6, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11 if not big else 14, Color(0, 0, 0) if alive else col)


func _ping_name(t):
	match t:
		"attack":
			return "进攻"
		"retreat":
			return "撤退"
		"gather":
			return "集合"
		"defend":
			return "防守"
		"danger":
			return "小心"
		"objective":
			return "目标"
		"push":
			return "推进"
	return "信号"
