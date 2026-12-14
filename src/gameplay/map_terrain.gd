class_name MapTerrain
extends RefCounted
## Gameplay side of the map terrain (docs/maps.md): collidable obstacles, grid path finding around them, and bushes (草丛).
##
##  * Obstacles (`map.obstacles()`: circle / box / wall chains) block movement. `push_out()` is called from Arena.clamp_point, so
##    every movement path (walk, dash, knockback, click target) is resolved against them. They do NOT block projectiles or skills.
##  * `steer()` turns a straight walk into waypoints (AStarGrid2D over the inflated obstacle grid, string-pulled) whenever the
##    straight way is blocked, so AI heroes, chasing minions and returning monsters never get stuck behind a wall.
##  * Bushes hide HEROES from the enemy team: a hero standing in a bush can neither be targeted nor seen (`Arena.update_vision`
##    clears `Unit.seen`) unless an enemy hero is in the same bush or within `reveal_range`, or the hero attacked / cast within
##    `reveal_time` seconds (`reveal()`). Towers, neutral monsters and minions are not blinded. Deterministic from the map data,
##    so the online client replica (ClientArena) computes the same hiding from replicated positions.
## No scene access except the optional `decals` materials that MapScenery registers for the bush floor tint.

const CELL_HASH = 8.0

var map: MapData = null
var margin: float = 0.45
var reveal_range: float = 3.5
var reveal_time: float = 1.5
var now: float = 0.0
var bushes: Array = []        # {id, shape, c: Vector2, r: float (bounding), pts: PackedVector2Array, box: Rect2}
var obstacles: Array = []     # {k: 0 circle | 1 capsule | 2 box, a: Vector2, b: Vector2, r: float, h: Vector2, rot: Basis-free (cos, sin), box: Rect2}
var decals: Dictionary = {}   # bush index -> StandardMaterial3D (floor tint, registered by MapScenery)
var local_team: int = 0

var _hash: Dictionary = {}
var _near: Dictionary = {}    # coarse cell -> true when an obstacle is within a few cells
var _bush_of: Dictionary = {}       # unit instance id -> bush index
var _hidden: Dictionary = {}        # unit instance id -> bitmask of teams that cannot see it
var _reveal_until: Dictionary = {}  # unit instance id -> time
var _occupied: Dictionary = {}      # bush index -> bool (local team hero inside), for the floor tint
var _nav: AStarGrid2D = null
var _half: Vector2 = Vector2(66, 40)
var _cell: float = 1.5
var _paths: Dictionary = {}
var plans: int = 0            # statistics (tests)


func _init(p_map: MapData):
	map = p_map
	var tc = map.terrain_cfg()
	margin = float(tc["unit_margin"])
	reveal_range = float(tc["reveal_range"])
	reveal_time = float(tc["reveal_time"])
	_cell = float(tc["nav_cell"])
	var h = map.half()
	_half = Vector2(h[0], h[1])
	_load_bushes()
	_load_obstacles()
	_build_nav()


# ---------------------------------------------------------------- loading

func _v2(p) -> Vector2:
	return Vector2(float(p[0]), float(p[1]))


func _load_bushes() -> void:
	for b in map.bushes():
		var e = {"id": str(b.get("id", "")), "shape": str(b["shape"]), "pts": PackedVector2Array(), "c": Vector2.ZERO, "r": 0.0}
		if e["shape"] == "circle":
			e["c"] = _v2(b["pos"])
			e["r"] = float(b["r"])
			e["box"] = Rect2(e["c"] - Vector2(e["r"], e["r"]), Vector2(e["r"], e["r"]) * 2.0)
		else:
			var pts = PackedVector2Array()
			var c = Vector2.ZERO
			for p in b["points"]:
				pts.append(_v2(p))
				c += _v2(p)
			c /= maxf(pts.size(), 1.0)
			e["pts"] = pts
			e["c"] = c
			var rect = Rect2(pts[0], Vector2.ZERO)
			var rr = 0.0
			for p in pts:
				rect = rect.expand(p)
				rr = maxf(rr, p.distance_to(c))
			e["box"] = rect
			e["r"] = rr
		bushes.append(e)


func _add_obstacle(o: Dictionary) -> void:
	var rect = Rect2(o["a"], Vector2.ZERO).expand(o["b"]).grow(float(o["r"]) + float(o.get("hmax", 0.0)) + margin + 0.5)
	o["box"] = rect
	obstacles.append(o)
	var idx = obstacles.size() - 1
	var x0 = int(floor(rect.position.x / CELL_HASH))
	var x1 = int(floor(rect.end.x / CELL_HASH))
	var z0 = int(floor(rect.position.y / CELL_HASH))
	var z1 = int(floor(rect.end.y / CELL_HASH))
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			var key = Vector2i(cx, cz)
			if not _hash.has(key):
				_hash[key] = []
			_hash[key].append(idx)
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					_near[Vector2i(cx + dx, cz + dz)] = true


## Temporary solid obstacle (skill walls, e.g. 墨渊 墨山碑; docs/skill-schema.md "v5"): a circle at `pos` that blocks movement
## like map obstacles (push_out / steer / nav grid) until `remove_dynamic(id)`. Returns its id (index into `obstacles`).
func add_dynamic(pos: Vector3, r: float) -> int:
	var c = Vector2(pos.x, pos.z)
	_add_obstacle({"k": 0, "a": c, "b": c, "r": r, "dyn": true})
	var idx = obstacles.size() - 1
	var solid = []
	if _nav != null:
		var infl = margin + _cell * 0.5
		var c0 = _cell_of(c - Vector2(r + infl, r + infl))
		var c1 = _cell_of(c + Vector2(r + infl, r + infl))
		for x in range(c0.x, c1.x + 1):
			for z in range(c0.y, c1.y + 1):
				var cc = Vector2i(x, z)
				if not _nav.is_point_solid(cc) and _center_of(cc).distance_to(c) < r + infl:
					_nav.set_point_solid(cc, true)
					solid.append(cc)
	obstacles[idx]["solid"] = solid
	_paths.clear()
	return idx


## Removes a temporary obstacle added by add_dynamic (its slot stays, switched off).
func remove_dynamic(idx: int) -> void:
	if idx < 0 or idx >= obstacles.size() or not obstacles[idx].get("dyn", false) or obstacles[idx].get("off", false):
		return
	var o = obstacles[idx]
	o["off"] = true
	for key in _hash.keys():
		_hash[key].erase(idx)
	if _nav != null:
		for cc in o.get("solid", []):
			_nav.set_point_solid(cc, false)
	_paths.clear()


func _load_obstacles() -> void:
	for o in map.obstacles():
		match str(o["shape"]):
			"circle":
				var c = _v2(o["pos"])
				_add_obstacle({"k": 0, "a": c, "b": c, "r": float(o["r"])})
			"box":
				var c = _v2(o["pos"])
				var sz = _v2(o["size"])
				var ang = deg_to_rad(float(o.get("rot", 0.0)))
				_add_obstacle({"k": 2, "a": c, "b": c, "r": 0.0, "h": sz * 0.5, "cs": Vector2(cos(ang), sin(ang)), "hmax": sz.length() * 0.5})
			"wall":
				var pts = o["points"]
				for i in range(pts.size() - 1):
					_add_obstacle({"k": 1, "a": _v2(pts[i]), "b": _v2(pts[i + 1]), "r": float(o["r"])})


# ---------------------------------------------------------------- collision

## Signed distance from p to obstacle `o` and the outward normal: Vector3(sd, nx, nz).
func _sd(o: Dictionary, p: Vector2) -> Vector3:
	match int(o["k"]):
		0:
			var d = p - (o["a"] as Vector2)
			var l = d.length()
			if l < 0.0001:
				return Vector3(-float(o["r"]), 1, 0)
			return Vector3(l - float(o["r"]), d.x / l, d.y / l)
		1:
			var a: Vector2 = o["a"]
			var ab: Vector2 = (o["b"] as Vector2) - a
			var t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var d = p - (a + ab * t)
			var l = d.length()
			if l < 0.0001:
				var n = Vector2(-ab.y, ab.x).normalized()
				return Vector3(-float(o["r"]), n.x, n.y)
			return Vector3(l - float(o["r"]), d.x / l, d.y / l)
		_:
			var cs: Vector2 = o["cs"]
			var rel = p - (o["a"] as Vector2)
			var q = Vector2(rel.x * cs.x + rel.y * cs.y, -rel.x * cs.y + rel.y * cs.x)   # world -> box frame
			var h: Vector2 = o["h"]
			var dq = Vector2(absf(q.x), absf(q.y)) - h
			var n_local = Vector2.ZERO
			var sd = 0.0
			if dq.x > 0.0 or dq.y > 0.0:
				var out = Vector2(maxf(dq.x, 0.0), maxf(dq.y, 0.0))
				sd = out.length()
				n_local = Vector2(signf(q.x) * out.x, signf(q.y) * out.y) / maxf(sd, 0.0001)
			elif dq.x > dq.y:
				sd = dq.x
				n_local = Vector2(signf(q.x) if q.x != 0.0 else 1.0, 0.0)
			else:
				sd = dq.y
				n_local = Vector2(0.0, signf(q.y) if q.y != 0.0 else 1.0)
			var nw = Vector2(n_local.x * cs.x - n_local.y * cs.y, n_local.x * cs.y + n_local.y * cs.x)
			return Vector3(sd, nw.x, nw.y)


func _cands(p: Vector2) -> Array:
	return _hash.get(Vector2i(int(floor(p.x / CELL_HASH)), int(floor(p.y / CELL_HASH))), [])


## Smallest signed distance from p to any obstacle (1e9 when there is none nearby).
func clearance(p: Vector3) -> float:
	var v = Vector2(p.x, p.z)
	var best = 1e9
	for i in _cands(v):
		best = minf(best, _sd(obstacles[i], v).x)
	return best


## Moves a point out of every obstacle (keeping `margin` from the surface). Cheap when nothing is near.
func push_out(p: Vector3) -> Vector3:
	var v = Vector2(p.x, p.z)
	var list = _cands(v)
	if list.is_empty():
		return p
	for _pass in 3:
		var moved = false
		for i in list:
			var s = _sd(obstacles[i], v)
			if s.x < margin:
				v += Vector2(s.y, s.z) * (margin - s.x)
				moved = true
		if not moved:
			break
	return Vector3(v.x, p.y, v.y)


func is_blocked(p: Vector3, extra: float = 0.0) -> bool:
	return clearance(p) < margin - 0.02 + extra


func near_obstacle(p: Vector3) -> bool:
	return _near.has(Vector2i(int(floor(p.x / CELL_HASH)), int(floor(p.z / CELL_HASH))))


## True when the straight segment a -> b (first `max_len` units only when > 0) keeps `margin + extra` from every obstacle.
func segment_clear(a: Vector3, b: Vector3, max_len: float = 0.0, extra: float = 0.0) -> bool:
	var d = b - a
	d.y = 0.0
	var l = d.length()
	if l < 0.01:
		return true
	if max_len > 0.0:
		l = minf(l, max_len)
	var dir = d.normalized()
	var steps = int(ceil(l / 0.8))
	for k in range(1, steps + 1):
		var p = a + dir * minf(l, k * 0.8)
		if clearance(p) < margin - 0.02 + extra:
			return false
	return true


# ---------------------------------------------------------------- navigation

func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(floor((p.x + _half.x) / _cell)), 0, _nav.region.size.x - 1), clampi(int(floor((p.y + _half.y) / _cell)), 0, _nav.region.size.y - 1))


func _center_of(c: Vector2i) -> Vector2:
	return Vector2(-_half.x + (c.x + 0.5) * _cell, -_half.y + (c.y + 0.5) * _cell)


func _build_nav() -> void:
	if obstacles.is_empty():
		return
	_nav = AStarGrid2D.new()
	var nx = int(ceil(_half.x * 2.0 / _cell))
	var nz = int(ceil(_half.y * 2.0 / _cell))
	_nav.region = Rect2i(0, 0, nx, nz)
	_nav.cell_size = Vector2(1, 1)
	_nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	_nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	_nav.update()
	var infl = margin + _cell * 0.5
	for x in range(nx):
		for z in range(nz):
			var c = _center_of(Vector2i(x, z))
			for i in _cands(c):
				if _sd(obstacles[i], c).x < infl:
					_nav.set_point_solid(Vector2i(x, z), true)
					break


## True when the nav grid says the cell under p is walkable.
func walkable(p: Vector3) -> bool:
	return _nav == null or not _nav.is_point_solid(_cell_of(Vector2(p.x, p.z)))


func _free_cell(c: Vector2i) -> Vector2i:
	if not _nav.is_point_solid(c):
		return c
	for r in range(1, 6):
		var best = Vector2i(-1, -1)
		var bd = 1e9
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var q = c + Vector2i(dx, dz)
				if not _nav.region.has_point(q) or _nav.is_point_solid(q):
					continue
				var d = float(dx * dx + dz * dz)
				if d < bd:
					bd = d
					best = q
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


## Waypoints (world points, last = goal) from `from` to `to` around obstacles, or [] when no path exists / none is needed.
func find_path(from: Vector3, to: Vector3) -> Array:
	if _nav == null:
		return []
	var s = _free_cell(_cell_of(Vector2(from.x, from.z)))
	var g = _free_cell(_cell_of(Vector2(to.x, to.z)))
	if s.x < 0 or g.x < 0:
		return []
	plans += 1
	var ids = _nav.get_id_path(s, g)
	if ids.is_empty():
		return []
	var pts: Array = []
	for c in ids:
		var w = _center_of(c)
		pts.append(Vector3(w.x, 0.0, w.y))
	pts.append(Vector3(to.x, 0.0, to.z))
	# string pulling: keep the farthest waypoint that is still visible from the anchor
	var out: Array = []
	var anchor = from
	var i = 0
	while i < pts.size():
		var far = i
		for j in range(pts.size() - 1, i - 1, -1):
			if segment_clear(anchor, pts[j], 0.0, 0.25):
				far = j
				break
		out.append(pts[far])
		anchor = pts[far]
		i = far + 1
	return out


## The point a unit at `u` should walk to next in order to reach `goal`: `goal` itself while the way ahead is clear,
## otherwise the next waypoint of a cached detour. Pure function of the map, safe for any unit kind.
func steer(u, goal: Vector3) -> Vector3:
	if _nav == null:
		return goal
	var pos: Vector3 = u.global_position
	if not near_obstacle(pos):
		return goal
	var id = u.get_instance_id()
	var st = _paths.get(id, null)
	if st != null and ((st["goal"] as Vector3).distance_to(goal) > 4.0 or now - float(st["t"]) > 2.5 or now < float(st["t"]) - 0.01):
		_paths.erase(id)
		st = null
	if st == null:
		if segment_clear(pos, goal, 10.0):
			return goal
		var pts = find_path(pos, goal)
		if pts.is_empty():
			return goal
		st = {"goal": goal, "t": now, "pts": pts, "i": 0}
		_paths[id] = st
	var wp: Array = st["pts"]
	var i: int = st["i"]
	while i < wp.size() - 1 and Vector2(pos.x - wp[i].x, pos.z - wp[i].z).length() < 1.1:
		i += 1
	# cut corners when a later waypoint is already visible
	while i < wp.size() - 1 and segment_clear(pos, wp[i + 1], 6.0, 0.15):
		i += 1
	st["i"] = i
	if i >= wp.size() - 1:
		# last leg: the goal itself (it may have moved a little since planning)
		if segment_clear(pos, goal, 10.0):
			_paths.erase(id)
			return goal
		return wp[wp.size() - 1]
	return wp[i]


## Forgets cached detours of units that left the match.
func forget(u) -> void:
	var id = u.get_instance_id()
	_paths.erase(id)
	_bush_of.erase(id)
	_hidden.erase(id)
	_reveal_until.erase(id)


# ---------------------------------------------------------------- bushes

## Index of the bush containing p (x, z), or -1.
func bush_at(p: Vector3) -> int:
	var v = Vector2(p.x, p.z)
	for i in bushes.size():
		var b = bushes[i]
		if not (b["box"] as Rect2).has_point(v):
			continue
		if b["shape"] == "circle":
			if v.distance_to(b["c"]) <= float(b["r"]):
				return i
		elif Geometry2D.is_point_in_polygon(v, b["pts"]):
			return i
	return -1


func in_bush(u) -> bool:
	return _bush_of.get(u.get_instance_id(), -1) >= 0


func bush_index(u) -> int:
	return _bush_of.get(u.get_instance_id(), -1)


## True when `u` (a hero in a bush) cannot be seen by `viewer_team` (0 / 1).
func hides(u, viewer_team: int) -> bool:
	if viewer_team < 0 or viewer_team > 1:
		return false
	return ((int(_hidden.get(u.get_instance_id(), 0)) >> viewer_team) & 1) == 1


## A hero attacked / cast: it is visible to everyone for `reveal_time` seconds.
func reveal(u) -> void:
	var id = u.get_instance_id()
	if _bush_of.get(id, -1) < 0:
		return
	_reveal_until[id] = now + reveal_time
	_hidden[id] = 0


## Recomputes bush membership and hiding for the heroes. Call every 0.1 - 0.2 s (Arena.update_vision does).
func tick(arena) -> void:
	now = arena.elapsed
	local_team = arena.player_team
	if bushes.is_empty():
		return
	for h in arena.heroes:
		if not is_instance_valid(h):
			continue
		var id = h.get_instance_id()
		var b = -1 if h.dead else bush_at(h.global_position)
		_bush_of[id] = b
	for h in arena.heroes:
		if not is_instance_valid(h):
			continue
		var id = h.get_instance_id()
		var b = int(_bush_of.get(id, -1))
		var mask = 0
		if b >= 0 and now >= float(_reveal_until.get(id, 0.0)):
			for team in [0, 1]:
				if team != h.team and not _team_reveals(arena, team, h, b):
					mask |= 1 << team
		_hidden[id] = mask
	_tint_decals(arena)


func _team_reveals(arena, team: int, u, b: int) -> bool:
	for h in arena.heroes:
		if h.team != team or h.dead or not is_instance_valid(h):
			continue
		if int(_bush_of.get(h.get_instance_id(), -1)) == b:
			return true
		if h.global_position.distance_to(u.global_position) < reveal_range:
			return true
	return false


func _tint_decals(arena) -> void:
	if decals.is_empty():
		return
	var occ = {}
	for h in arena.heroes:
		if is_instance_valid(h) and h.team == local_team and not h.dead:
			var b = int(_bush_of.get(h.get_instance_id(), -1))
			if b >= 0:
				occ[b] = true
	for i in decals.keys():
		var on = occ.has(i)
		if _occupied.get(i, false) == on:
			continue
		_occupied[i] = on
		var m = decals[i]
		if m != null:
			m.albedo_color = Color(0.35, 0.95, 0.6, 0.55) if on else Color(0.12, 0.42, 0.28, 0.4)
