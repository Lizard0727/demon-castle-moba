class_name OverheadLayout
extends Node
## Keeps the overhead bars of heroes readable when several of them stand on one spot (team fights): each frame the
## bars that would cover one another on screen are staggered upward by a row (Unit.bar_lift), and the name tags of the
## heroes in such a pile are hidden (the bars, level numbers and the player's ring still tell them apart).
## Also gives the other overhead markers (passive meter, disguise tag, focus arrow) their place above the bar, on the
## camera's up axis like the billboarded sprites. Created by Hud.setup; only reads units and writes visual fields.
## Order above the player's hero: hp bar, passive meter (when the passive has one), name tag.

const ROW := 0.4          ## world units (along the camera's up axis) between two staggered bars
const MAX_ROWS := 5       ## more bars than this on one spot still overlap (rare, and short-lived)
const BAR_H := 0.34       ## bar height incl. a small gap, world units
const LEVEL_W := 0.55     ## level number left of the bar, world units
const NAME_UP := 0.6      ## name tag centre above the bar centre, world units
const NAME_H := 0.3
const METER_UP := 0.45    ## passive meter (bar) centre above the hp bar centre; its label is drawn 0.3 higher
const METER_TOP := 0.9    ## top of the meter's label above the hp bar centre
const NAME_OVER_METER := 0.75   ## the player's name tag moves up this much while the meter shows

var arena = null
var _hidden := {}         ## Unit -> true while its name tag is hidden by the pile rule
var _name_y := {}         ## Unit -> the name tag's built height (local to the bar root)


## Point `above` world units over the top of `u`'s sprite, measured on the camera's up axis (where a billboarded
## sprite's head is). Includes the stagger of u's bar.
static func head_point(u, above: float) -> Vector3:
	var up = Vector3.UP
	if u.arena != null and u.arena.camera != null:
		up = u.arena.camera.global_transform.basis.orthonormalized().y
	return u.global_position + up * (float(u._sprite_h) * absf(u.scale.y) + float(u.bar_lift) + above)


## Height over the sprite top (head_point) of the passive meter above the player's hp bar.
static func meter_above() -> float:
	return 0.45 + METER_UP


func setup(p_arena) -> void:
	arena = p_arena


static func _meter_on(h) -> bool:
	for c in h.get_children():
		if c is PassiveMeter3D:
			return c.visible
	return false


func _process(delta: float) -> void:
	if arena == null or arena.camera == null:
		return
	var cam: Camera3D = arena.camera
	var up: Vector3 = cam.global_transform.basis.orthonormalized().y
	var items = []
	for h in arena.heroes:
		if not is_instance_valid(h) or h._bar_root == null:
			continue
		var meter: bool = h.is_player and _meter_on(h)
		_place_name(h, meter)
		if h.dead or not h.visible or not h._bar_root.visible or h._visual_skipped:
			h.bar_lift = 0.0
			_show_name(h, true)
			continue
		var base: Vector3 = h.global_position + up * (float(h._sprite_h) * absf(h.scale.y) + 0.45)
		if cam.is_position_behind(base):
			continue
		var sp: Vector2 = cam.unproject_position(base)
		var ppu: float = (cam.unproject_position(base + up) - sp).length()
		if ppu < 1.0:
			continue
		var x1: float = sp.x + float(h._bar_width) * 0.5 * ppu
		var x0: float = x1 - (float(h._bar_width) + LEVEL_W) * ppu   # the level number sticks out on the left
		items.append({"h": h, "p": sp, "ppu": ppu, "x0": x0, "x1": x1, "meter": meter,
			"name_up": NAME_UP + (NAME_OVER_METER if meter else 0.0)})
	# the player's bar keeps its place, then the ones lower on screen (nearer the camera)
	items.sort_custom(func(a, b):
		if a["h"].is_player != b["h"].is_player:
			return a["h"].is_player
		return a["p"].y > b["p"].y)
	var placed = []   ## [[x0, x1, y0, y1], item index] screen rects already taken (bars, the player's passive meter)
	for i in items.size():
		var it = items[i]
		var ppu: float = it["ppu"]
		var row := 0
		while true:
			var cy: float = it["p"].y - row * ROW * ppu
			var r = [it["x0"], it["x1"], cy - BAR_H * ppu * 0.5, cy + BAR_H * ppu * 0.5]
			if row >= MAX_ROWS or not _hits(r, placed, -1, 0.0):
				placed.append([r, i])
				if it["meter"]:
					placed.append([[it["x0"], it["x1"], cy - METER_TOP * ppu, cy - (METER_UP - 0.15) * ppu], i])
				break
			row += 1
		it["row"] = row
	# a name tag hides when it would cover another hero's bar (or the passive meter) or a name already shown: a pile
	var names = []   ## [[rect], item index] of the name tags kept
	for i in items.size():
		var it = items[i]
		var h = it["h"]
		var ppu: float = it["ppu"]
		var ncy: float = it["p"].y - (it["row"] * ROW + it["name_up"]) * ppu
		var nw: float = _name_width(h) * ppu * 0.5
		var cx: float = it["x1"] - float(h._bar_width) * 0.5 * ppu
		var nr = [cx - nw, cx + nw, ncy - NAME_H * ppu * 0.5, ncy + NAME_H * ppu * 0.5]
		# a touch is fine, a real cover hides it; once hidden it needs a little more room to come back (no flicker)
		var margin := 0.1 * ppu if _hidden.has(h) else -0.06 * ppu
		var keep = not _hits(nr, placed, i, margin) and not _hits(nr, names, i, margin)
		if keep:
			names.append([nr, i])
		_show_name(h, keep)
		h.bar_lift = move_toward(float(h.bar_lift), float(it["row"]) * ROW, delta * 3.0)
	_place_giants(cam, up, delta)


## 魔王之影 walking past the crystal or a tower: its bar and name would sit on the structure's. Lift its whole overhead
## stack (Unit.bar_lift) just above the structure's stack while they overlap on screen; back down once clear.
func _place_giants(cam: Camera3D, up: Vector3, delta: float) -> void:
	var fixed = []
	for t in arena.thrones.values():
		fixed.append(t)
	for tm in arena.towers:
		for t in arena.towers[tm]:
			fixed.append(t)
	for u in arena.units:
		if not is_instance_valid(u) or not u.has_meta("shadow_lord") or u._bar_root == null:
			continue
		var want := 0.0
		var g = null if u.dead or not u.visible else _stack_rect(cam, up, u)
		if g != null:
			for t in fixed:
				if not is_instance_valid(t) or t.dead or t._bar_root == null or not t._bar_root.visible:
					continue
				var f = _stack_rect(cam, up, t)
				if f == null or g[0] >= f[1] or f[0] >= g[1] or g[2] >= f[3] or f[2] >= g[3]:
					continue
				want = maxf(want, (g[3] - f[2]) / g[4] + 0.1)   # screen y grows downward: put g's bottom over f's top
		u.bar_lift = move_toward(float(u.bar_lift), minf(want, 3.0), delta * 6.0)


## Screen rect [x0, x1, y0 (top), y1 (bottom), px per world unit] of a unit's bar + name tag without its bar_lift.
static func _stack_rect(cam: Camera3D, up: Vector3, u):
	var bar = null
	for c in u._bar_root.get_children():
		if c is MeshInstance3D and c.mesh is QuadMesh:
			bar = c
			break
	if bar == null:
		return null
	var c3: Vector3 = u._bar_root.to_global(bar.position) - up * float(u.bar_lift)
	if cam.is_position_behind(c3):
		return null
	var sp: Vector2 = cam.unproject_position(c3)
	var ppu: float = (cam.unproject_position(c3 + up) - sp).length()
	if ppu < 1.0:
		return null
	var hw: float = maxf(float(u._bar_width), _name_width(u) if u._name_label != null else 0.0) * 0.5 * u._bar_root.scale.x
	var top: float = (0.85 if u._name_label != null and u._name_label.visible else 0.25) * u._bar_root.scale.y
	return [sp.x - hw * ppu, sp.x + hw * ppu, sp.y - top * ppu, sp.y + 0.15 * u._bar_root.scale.y * ppu, ppu]


## True when rect `r` overlaps a rect in `rects` that does not belong to item `skip`.
static func _hits(r: Array, rects: Array, skip: int, margin: float) -> bool:
	for e in rects:
		if e[1] == skip:
			continue
		var q = e[0]
		if r[0] - margin < q[1] and q[0] < r[1] + margin and r[2] - margin < q[3] and q[2] < r[3] + margin:
			return true
	return false


## Width of the name tag in world units (font 24 px x 0.008 x BAR_BOOST: about 0.23 per CJK character).
static func _name_width(h) -> float:
	var w := 0.0
	for ch in str(h._name_label.text):
		w += 0.23 if ch.unicode_at(0) > 0x2E80 else 0.12
	return w


## The player's name tag moves up over the passive meter while the meter shows.
func _place_name(h, meter: bool) -> void:
	var l = h._name_label
	if l == null:
		return
	if not _name_y.has(h):
		_name_y[h] = l.position.y
	var y = float(_name_y[h]) + (NAME_OVER_METER / Unit.BAR_BOOST if meter else 0.0)
	if not is_equal_approx(l.position.y, y):
		l.position.y = y


func _show_name(h, on: bool) -> void:
	if h._name_label == null:
		return
	if on:
		_hidden.erase(h)
	else:
		_hidden[h] = true
	if h._name_label.visible != on:
		h._name_label.visible = on
