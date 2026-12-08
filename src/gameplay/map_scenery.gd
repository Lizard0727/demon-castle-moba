class_name MapScenery
extends RefCounted
## Procedural scenery for maps that define a river / scenery block (the canyon): diagonal river strips, bridges at the
## lane crossings, objective pits, and irregular jungle walls built from the existing prop sprites (batched into
## MultiMeshes per 28-unit cell so the Compatibility renderer still lights them from nearby torches).
## Pure presentation; reads positions from MapData and MapGeo only. Seeded, so every client builds the same map.

const CELL = 28.0
const PROP_SIZES = {
	"prop_tree_dead": Vector2(3.0, 5.0),
	"prop_rock_cluster": Vector2(1.6, 2.8),
	"prop_ruin_pillar": Vector2(3.0, 4.6),
	"prop_gravestone": Vector2(1.2, 1.9),
	"prop_coral_spire": Vector2(2.4, 4.0),
	"prop_bones": Vector2(0.9, 1.4),
	"prop_brazier": Vector2(1.6, 2.0),
	"prop_lantern_well": Vector2(1.8, 2.4),
	"prop_bush": Vector2(2.6, 2.5),   # tall quad: the fixed camera looks down steeply, so it is foreshortened to about half
}

var _parent: Node3D = null
var _map: MapData = null
var _geo: MapGeo = null
var _stone_mat = null
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _cells: Dictionary = {}      # "cx,cz,name" -> Array[Transform3D]
var _box_cells: Dictionary = {}  # "cx,cz" -> Array[Transform3D]
var _stone_cells: Dictionary = {}  # same, lighter ruin stone for obstacle bases / walls
var _tex_cache: Dictionary = {}
var prop_count: int = 0
var box_count: int = 0


## Builds everything on `parent`. Returns the number of sprite props placed.
static func build(parent: Node3D, map: MapData, geo: MapGeo, stone_mat, lane_mat, river_mat) -> int:
	var s = MapScenery.new()
	s._parent = parent
	s._map = map
	s._geo = geo
	s._stone_mat = stone_mat
	s._run(lane_mat, river_mat)
	return s.prop_count


func _run(lane_mat, river_mat) -> void:
	var sc = _map.scenery()
	_rng.seed = int(sc.get("seed", 1))
	_noise.seed = int(sc.get("seed", 1))
	_noise.frequency = float(sc.get("gap_noise_freq", 0.045))
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_build_river(river_mat)
	_build_bridges(lane_mat)
	_build_pits()
	_build_camp_rings()
	_scatter(sc)
	_flush()


# ---------------------------------------------------------------- river, bridges, pits

func _plane(pos: Vector3, size: Vector2, mat, yaw: float = 0.0) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var pm = PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(mi)
	return mi


func _build_river(river_mat) -> void:
	var pts = _map.river_points()
	var w = float(_map.river().get("width", 10.0))
	for i in range(pts.size() - 1):
		var a = pts[i]
		var b = pts[i + 1]
		var l = a.distance_to(b)
		var mid = (a + b) * 0.5
		var yaw = -atan2(b.y - a.y, b.x - a.x)
		_plane(Vector3(mid.x, 0.0, mid.y), Vector2(l + w * 0.35, w), river_mat, yaw)


## Lane / river crossings: pale shallows around the lane strip plus four stone posts marking the bridge.
func _build_bridges(lane_mat) -> void:
	var rp = _map.river_points()
	var lane_w = float(_map.cfg["lane_width"])
	var rw = float(_map.river().get("width", 10.0))
	var shallow = StandardMaterial3D.new()
	shallow.albedo_color = Color(0.3, 0.5, 0.6, 0.2)
	shallow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shallow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for lane in _map.river().get("bridge_lanes", []):
		var pts = _geo.lanes[int(lane)]
		for i in range(pts.size() - 1):
			for j in range(rp.size() - 1):
				var hit = Geometry2D.segment_intersects_segment(Vector2(pts[i].x, pts[i].z), Vector2(pts[i + 1].x, pts[i + 1].z), rp[j], rp[j + 1])
				if hit == null:
					continue
				var dl = Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).normalized()
				var dr = (rp[j + 1] - rp[j]).normalized()
				var p3 = Vector3(hit.x, 0.0, hit.y)
				var cross_k = maxf(absf(dl.cross(dr)), 0.45)   # lane footprint along the river grows when they cross at a shallow angle
				_plane(p3 + Vector3(0, 0.012, 0), Vector2(lane_w * 2.0 / cross_k, rw * 1.25), shallow, -atan2(dr.y, dr.x))
				for sx in [-1.0, 1.0]:
					for sz in [-1.0, 1.0]:
						var off = dl * (rw * 0.5 + 0.9) * sx + Vector2(-dl.y, dl.x) * (lane_w * 0.5 + 0.5) * sz
						_post(Vector3(hit.x + off.x, 0.0, hit.y + off.y))


func _post(pos: Vector3) -> void:
	var mi = MeshInstance3D.new()
	var b = BoxMesh.new()
	var h = _rng.randf_range(1.0, 1.5)
	b.size = Vector3(0.7, h, 0.7)
	mi.mesh = b
	mi.material_override = _stone_mat
	mi.position = pos + Vector3(0, h * 0.5, 0)
	mi.rotation.y = _rng.randf() * 0.8
	_parent.add_child(mi)


func _build_pits() -> void:
	var r = float(_map.cfg.get("pit_radius", 8.5))
	for spec in [[_map.boss_pos(), Color(0.55, 0.12, 0.6)], [_map.beast_pos(), Color(0.15, 0.6, 0.6)]]:
		var c: Vector3 = spec[0]
		var col: Color = spec[1]
		var mi = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = r
		cyl.bottom_radius = r
		cyl.height = 0.03
		cyl.radial_segments = 28
		mi.mesh = cyl
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(col.r * 0.25, col.g * 0.25, col.b * 0.25, 0.42)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.25
		mi.material_override = m
		mi.position = Vector3(c.x, 0.045, c.z)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_parent.add_child(mi)
		# a broken ring of pillars and spires around the pit (always placed; leaves two gaps toward the river)
		var n = 11
		for k in range(n):
			var a = TAU * k / n + 0.2
			var p = c + Vector3(cos(a), 0, sin(a)) * (r + 1.6)
			var toward_river = absf(sin(a - PI * 0.25)) < 0.2 or absf(sin(a - PI * 1.25)) < 0.2   # river runs along the (1,1) diagonal
			if toward_river:
				continue
			_add_prop("prop_ruin_pillar" if k % 2 == 0 else "prop_coral_spire", p, 1.0 + _rng.randf() * 0.25)


## A dirt decal and a broken ring of small props around every camp so the jungle camps read at a glance.
func _build_camp_rings() -> void:
	var decals = {}
	for c in _map.camps():
		var typ: String = c["type"]
		var pos: Vector3 = c["pos"]
		var is_buff = typ != "small"
		var col = Color(0.3, 0.2, 0.28)
		if typ == "buff_light":
			col = Color(0.25, 0.4, 0.6)
		elif typ == "buff_fury":
			col = Color(0.6, 0.2, 0.18)
		var mi = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		var r = 4.6 if is_buff else 3.6
		cyl.top_radius = r
		cyl.bottom_radius = r
		cyl.height = 0.02
		cyl.radial_segments = 20
		mi.mesh = cyl
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(col.r * 0.45, col.g * 0.45, col.b * 0.45, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = is_buff
		m.emission = col
		m.emission_energy_multiplier = 0.3
		mi.material_override = m
		mi.position = Vector3(pos.x, 0.05, pos.z)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_parent.add_child(mi)
		# which way is the nearest lane? keep a gap there
		var lane = _geo.nearest_lane(pos)
		var q = _geo.sample(lane, _geo.project(lane, pos))
		var to_lane = Vector2(q.x - pos.x, q.z - pos.z).normalized()
		var n = 7
		for k in range(n):
			var a = TAU * k / n + _rng.randf() * 0.4
			var dir2 = Vector2(cos(a), sin(a))
			if dir2.dot(to_lane) > 0.8:
				continue
			var names = ["prop_rock_cluster", "prop_bones", "prop_gravestone", "prop_coral_spire"] if not is_buff else ["prop_ruin_pillar", "prop_brazier", "prop_rock_cluster"]
			_add_prop(names[_rng.randi() % names.size()], pos + Vector3(dir2.x, 0, dir2.y) * (r + 1.2), _rng.randf_range(0.7, 1.0))


# ---------------------------------------------------------------- walls and scatter

func _is_clear(p: Vector3, sc: Dictionary, camps: Array, lane_pts: Array) -> bool:
	var camp_clear = float(sc.get("camp_clear", 8.0))
	for c in camps:
		if Vector2(p.x - c["pos"].x, p.z - c["pos"].z).length() < camp_clear:
			return true
	var pit_clear = float(sc.get("pit_clear", 13.0))
	if Vector2(p.x - _map.boss_pos().x, p.z - _map.boss_pos().z).length() < pit_clear:
		return true
	if Vector2(p.x - _map.beast_pos().x, p.z - _map.beast_pos().z).length() < pit_clear:
		return true
	var base_clear = float(sc.get("base_clear", 20.0))
	for team in [0, 1]:
		var t = _map.throne_pos(team)
		if Vector2(p.x - t.x, p.z - t.z).length() < base_clear:
			return true
		var f = _map.fountain_pos(team)
		if Vector2(p.x - f.x, p.z - f.z).length() < 8.0:
			return true
	var rw = float(_map.river().get("width", 10.0)) * 0.5 + 0.8
	if _map.dist_to_river(p) < rw:
		return true
	# corridors: camp -> nearest lane point stay open so heroes can walk in and out of every camp
	var cw = float(sc.get("corridor_width", 5.0)) * 0.5
	var pv = Vector2(p.x, p.z)
	for seg in lane_pts:
		if MapData._seg_dist(pv, seg[0], seg[1]) < cw:
			return true
	return false


func _scatter(sc: Dictionary) -> void:
	var half = _map.half()
	var lane_w = float(_map.cfg["lane_width"])
	var inner = lane_w * 0.5 + float(sc.get("wall_inner", 2.4))
	var outer = lane_w * 0.5 + float(sc.get("wall_outer", 7.8))
	var step = float(sc.get("wall_spacing", 2.7))
	var thr = float(sc.get("gap_threshold", -0.12))
	var max_props = int(sc.get("max_props", 600))
	var camps = _map.camps()
	# corridor segments from each camp to the closest point of its nearest lane
	var corridors = []
	for c in camps:
		var lane = _geo.nearest_lane(c["pos"])
		var s = _geo.project(lane, c["pos"])
		var q = _geo.sample(lane, s)
		corridors.append([Vector2(c["pos"].x, c["pos"].z), Vector2(q.x, q.z)])
	var wall_pts = []
	var x = -half[0] + 1.0
	while x < half[0] - 0.5:
		var z = -half[1] + 1.0
		while z < half[1] - 0.5:
			var p = Vector3(x + _rng.randf_range(-1.0, 1.0) * step * 0.45, 0.0, z + _rng.randf_range(-1.0, 1.0) * step * 0.45)
			z += step
			if absf(p.x) > half[0] - 0.5 or absf(p.z) > half[1] - 0.5:
				continue
			var dl = _geo.dist_to_lanes(p)
			if dl < inner:
				continue
			var border = maxf(absf(p.x) - (half[0] - 8.0), absf(p.z) - (half[1] - 8.0)) > 0.0
			if not border:
				continue   # the lane walls are collidable obstacles now (map JSON "obstacles"); see build_terrain()
			if _is_clear(p, sc, camps, corridors) or _on_bush(p, 1.5):
				continue
			var n = _noise.get_noise_2d(p.x, p.z)
			if n < thr and not border:
				continue
			if _rng.randf() > (0.85 if border else 0.8):
				continue
			wall_pts.append(p)
		x += step
	wall_pts.shuffle()
	var budget = max_props
	var boxes = 0
	for p in wall_pts:
		if prop_count >= budget:
			break
		_place_wall_prop(p)
		if _rng.randf() < float(sc.get("cliff_chance", 0.0)):
			_add_box(p + Vector3(_rng.randf_range(-0.6, 0.6), 0, _rng.randf_range(-0.6, 0.6)))
			boxes += 1
	# sparse jungle interior and river banks
	var isp = float(sc.get("interior_spacing", 8.5))
	x = -half[0] + 3.0
	while x < half[0] - 3.0:
		var z = -half[1] + 3.0
		while z < half[1] - 3.0:
			var p = Vector3(x + _rng.randf_range(-3.0, 3.0), 0.0, z + _rng.randf_range(-3.0, 3.0))
			z += isp
			if prop_count >= budget or absf(p.x) > half[0] - 2.0 or absf(p.z) > half[1] - 2.0:
				continue
			if _geo.dist_to_lanes(p) < outer + 1.5 or _is_clear(p, sc, camps, corridors) or _on_bush(p, 1.0):
				continue
			if _rng.randf() < 0.65:
				_place_interior_prop(p)
		x += isp
	# river banks: rocks and coral spires just outside the water
	var rp = _map.river_points()
	var rw = float(_map.river().get("width", 10.0)) * 0.5
	for i in range(rp.size() - 1):
		var a = rp[i]
		var b = rp[i + 1]
		var dirv = (b - a).normalized()
		var nrm = Vector2(-dirv.y, dirv.x)
		for k in range(3):
			var base = a.lerp(b, (k + _rng.randf()) / 3.0)
			for side in [-1.0, 1.0]:
				if _rng.randf() < 0.45:
					var q = base + nrm * side * (rw + 1.4 + _rng.randf() * 1.6)
					var p = Vector3(q.x, 0.0, q.y)
					if prop_count >= budget or absf(p.x) > half[0] - 1.0 or absf(p.z) > half[1] - 1.0:
						continue
					if _geo.dist_to_lanes(p) < inner + 1.0 or _is_clear_no_river(p, sc, camps) or _on_bush(p, 1.0):
						continue
					_add_prop("prop_rock_cluster" if _rng.randf() < 0.6 else "prop_coral_spire", p, _rng.randf_range(0.8, 1.2))


## True when p lies on (or right next to) a bush: decor props keep out so the bushes read clearly.
func _on_bush(p: Vector3, pad: float) -> bool:
	for b in _map.bushes():
		var c = Vector2.ZERO
		var r = 0.0
		if str(b["shape"]) == "circle":
			c = Vector2(float(b["pos"][0]), float(b["pos"][1]))
			r = float(b["r"])
		else:
			for q in b["points"]:
				c += Vector2(float(q[0]), float(q[1]))
			c /= float(b["points"].size())
			for q in b["points"]:
				r = maxf(r, c.distance_to(Vector2(float(q[0]), float(q[1]))))
		if Vector2(p.x, p.z).distance_to(c) < r + pad:
			return true
	return false


func _is_clear_no_river(p: Vector3, sc: Dictionary, camps: Array) -> bool:
	for c in camps:
		if Vector2(p.x - c["pos"].x, p.z - c["pos"].z).length() < float(sc.get("camp_clear", 8.0)):
			return true
	for team in [0, 1]:
		var t = _map.throne_pos(team)
		if Vector2(p.x - t.x, p.z - t.z).length() < float(sc.get("base_clear", 20.0)):
			return true
	for pit in [_map.boss_pos(), _map.beast_pos()]:
		if Vector2(p.x - pit.x, p.z - pit.z).length() < float(sc.get("pit_clear", 13.0)):
			return true
	return false


func _place_wall_prop(p: Vector3) -> void:
	var r = _rng.randf()
	var name = "prop_tree_dead"
	if r < 0.40:
		name = "prop_tree_dead"
	elif r < 0.62:
		name = "prop_rock_cluster"
	elif r < 0.74:
		name = "prop_ruin_pillar"
	elif r < 0.84:
		name = "prop_coral_spire"
	elif r < 0.92:
		name = "prop_gravestone"
	else:
		name = "prop_bones"
	_add_prop(name, p, _rng.randf_range(0.8, 1.35))


func _place_interior_prop(p: Vector3) -> void:
	# low decor only: tall trees / pillars would look like obstacles you can walk through
	var names = ["prop_rock_cluster", "prop_bones", "prop_gravestone", "prop_bones", "prop_rock_cluster"]
	_add_prop(names[_rng.randi() % names.size()], p, _rng.randf_range(0.55, 0.85))


## Queues one billboard sprite; `scale_k` multiplies the base size of the prop kind.
func _add_prop(name: String, pos: Vector3, scale_k: float) -> void:
	var sz: Vector2 = PROP_SIZES.get(name, Vector2(1.5, 2.0))
	var h = sz.y * scale_k
	var w = sz.x * scale_k
	var cx = int(floor(pos.x / CELL))
	var cz = int(floor(pos.z / CELL))
	var key = "%d,%d,%s" % [cx, cz, name]
	if not _cells.has(key):
		_cells[key] = []
	_cells[key].append(Transform3D(Basis.from_scale(Vector3(w, h, 1.0)), pos))
	prop_count += 1


func _add_box(pos: Vector3) -> void:
	var h = _rng.randf_range(0.8, 1.8)
	var w = _rng.randf_range(1.4, 2.6)
	var cx = int(floor(pos.x / CELL))
	var cz = int(floor(pos.z / CELL))
	var key = "%d,%d" % [cx, cz]
	if not _box_cells.has(key):
		_box_cells[key] = []
	var basis = Basis.from_euler(Vector3(0, _rng.randf() * PI, 0)).scaled(Vector3(w, h, w * _rng.randf_range(0.7, 1.2)))
	_box_cells[key].append(Transform3D(basis, pos + Vector3(0, h * 0.5 - 0.15, 0)))
	box_count += 1


# ---------------------------------------------------------------- bushes and obstacles (both maps)

var bush_mats: Dictionary = {}   # bush index -> floor tint material (MapTerrain tints it while a local-team hero hides inside)


## Builds the bush floor tints + foliage sprites and the obstacle visuals described by the map JSON.
## Returns {bush index: StandardMaterial3D} so MapTerrain can tint bushes that allies stand in.
static func build_terrain(parent: Node3D, map: MapData, stone_mat) -> Dictionary:
	var s = MapScenery.new()
	s._parent = parent
	s._map = map
	s._geo = map.geo
	s._stone_mat = stone_mat
	s._rng.seed = int(map.scenery().get("seed", 1)) + 77
	s._build_bushes()
	s._build_obstacles()
	s._flush()
	return s.bush_mats


func _poly_area(pts: PackedVector2Array) -> float:
	var a = 0.0
	for i in pts.size():
		var p = pts[i]
		var q = pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return absf(a) * 0.5


func _build_bushes() -> void:
	var list = _map.bushes()
	for i in list.size():
		var b = list[i]
		var pts = PackedVector2Array()
		var area = 0.0
		var c = Vector2.ZERO
		var rect = Rect2()
		if str(b["shape"]) == "circle":
			c = Vector2(float(b["pos"][0]), float(b["pos"][1]))
			var r = float(b["r"])
			for k in 20:
				var a = TAU * k / 20.0
				pts.append(c + Vector2(cos(a), sin(a)) * r)
			area = PI * r * r
			rect = Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0)
		else:
			for p in b["points"]:
				pts.append(Vector2(float(p[0]), float(p[1])))
			area = _poly_area(pts)
			rect = Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				rect = rect.expand(p)
		# floor tint: a translucent dark-green patch (brighter while allies hide inside, see MapTerrain._tint_decals)
		var mi = MeshInstance3D.new()
		var tri = Geometry2D.triangulate_polygon(pts)
		var st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for idx in tri:
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(pts[idx].x, 0.0, pts[idx].y))
		mi.mesh = st.commit()
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.12, 0.42, 0.28, 0.4)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
		mi.position = Vector3(0, 0.06, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_parent.add_child(mi)
		bush_mats[i] = m
		# foliage sprites scattered inside the shape (denser towards the edge so the outline reads)
		var cen = Vector2.ZERO
		for p in pts:
			cen += p
		cen /= pts.size()
		var rmax = 0.1
		for p in pts:
			rmax = maxf(rmax, p.distance_to(cen))
		var n = maxi(4, int(area / 2.6))
		var placed = 0
		var guard = 0
		while placed < n and guard < n * 16:
			guard += 1
			var q = Vector2(rect.position.x + _rng.randf() * rect.size.x, rect.position.y + _rng.randf() * rect.size.y)
			if not Geometry2D.is_point_in_polygon(q, pts):
				continue
			# keep the middle sparse so a hero standing in the bush stays visible through the foliage
			if q.distance_to(cen) < rmax * 0.5 and _rng.randf() > 0.15:
				continue
			_add_prop("prop_bush", Vector3(q.x, 0.0, q.y), _rng.randf_range(0.75, 1.05))
			placed += 1


func _build_obstacles() -> void:
	for o in _map.obstacles():
		var vis = str(o.get("visual", "rock"))
		match str(o["shape"]):
			"circle":
				_circle_obstacle(Vector3(float(o["pos"][0]), 0.0, float(o["pos"][1])), float(o["r"]), vis)
			"box":
				_box_obstacle(Vector3(float(o["pos"][0]), 0.0, float(o["pos"][1])), Vector2(float(o["size"][0]), float(o["size"][1])), float(o.get("rot", 0.0)), vis)
			"wall":
				_wall_obstacle(o["points"], float(o["r"]))


func _circle_obstacle(c: Vector3, r: float, vis: String) -> void:
	match vis:
		"tree":
			for k in maxi(3, int(r * 2.0)):
				var a = TAU * k / maxf(3.0, r * 2.0) + _rng.randf() * 0.5
				_add_prop("prop_tree_dead", c + Vector3(cos(a), 0, sin(a)) * r * _rng.randf_range(0.25, 0.7), _rng.randf_range(0.85, 1.2))
		"pillar":
			_add_box_t(c, Vector3(r * 1.5, 0.45, r * 1.5), _rng.randf() * PI)
			_add_prop("prop_ruin_pillar", c, _rng.randf_range(1.0, 1.25))
			_add_prop("prop_rock_cluster", c + Vector3(r * 0.5, 0, r * 0.4), 0.55)
		"ruin":
			_add_box_t(c, Vector3(r * 1.6, 0.4, r * 1.6), _rng.randf() * PI)
			_add_prop("prop_ruin_pillar", c + Vector3(-r * 0.3, 0, 0), 1.0)
			_add_prop("prop_gravestone", c + Vector3(r * 0.4, 0, r * 0.3), 1.0)
			_add_prop("prop_bones", c + Vector3(0, 0, r * 0.7), 1.0)
		_:
			for k in maxi(2, int(r * 1.3)):
				var a = TAU * k / maxf(2.0, r * 1.3) + _rng.randf() * 0.8
				_add_prop("prop_rock_cluster", c + Vector3(cos(a), 0, sin(a)) * r * _rng.randf_range(0.0, 0.5), _rng.randf_range(1.0, 1.5) * r / 1.8)


func _box_obstacle(c: Vector3, size: Vector2, rot_deg: float, vis: String) -> void:
	var yaw = -deg_to_rad(rot_deg)
	_add_box_t(c, Vector3(size.x, 1.3 if vis == "wall" else 1.0, size.y), yaw)
	# props along the long axis: pillars at the ends, rubble between
	var along = Vector3(cos(deg_to_rad(rot_deg)), 0, sin(deg_to_rad(rot_deg)))
	var half_l = size.x * 0.5
	if size.y > size.x:
		along = Vector3(-sin(deg_to_rad(rot_deg)), 0, cos(deg_to_rad(rot_deg)))
		half_l = size.y * 0.5
	var n = maxi(2, int(half_l * 2.0 / 3.2) + 1)
	for k in n:
		var t = -half_l + half_l * 2.0 * (k + 0.0) / maxf(1.0, n - 1.0)
		var name = "prop_ruin_pillar" if (k == 0 or k == n - 1 or k % 2 == 0) else "prop_rock_cluster"
		_add_prop(name, c + along * t, _rng.randf_range(0.9, 1.15) if name == "prop_ruin_pillar" else _rng.randf_range(0.7, 0.9))


func _wall_obstacle(pts: Array, r: float) -> void:
	var last = null
	for i in range(pts.size() - 1):
		var a = Vector3(float(pts[i][0]), 0.0, float(pts[i][1]))
		var b = Vector3(float(pts[i + 1][0]), 0.0, float(pts[i + 1][1]))
		var l = a.distance_to(b)
		var dir = (b - a) / maxf(l, 0.001)
		var yaw = atan2(-dir.z, dir.x)
		_add_box_t((a + b) * 0.5, Vector3(l + 0.5, 0.9, r * 1.5), yaw)
		var step = 1.6
		var t = 0.0
		while t < l or last == null:
			var p = a + dir * minf(t, l) + Vector3(-dir.z, 0, dir.x) * _rng.randf_range(-0.5, 0.5)
			t += step
			if last != null and last.distance_to(p) < 1.2:
				continue
			last = p
			var rr = _rng.randf()
			var name = "prop_tree_dead"
			if rr > 0.5:
				name = "prop_rock_cluster"
			if rr > 0.78:
				name = "prop_coral_spire"
			if rr > 0.9:
				name = "prop_ruin_pillar"
			_add_prop(name, p, _rng.randf_range(0.95, 1.35))
			if l <= 0.001:
				break


## Queues a stone block (shares the cliff material of _flush); yaw in radians around Y.
func _add_box_t(pos: Vector3, size: Vector3, yaw: float) -> void:
	var cx = int(floor(pos.x / CELL))
	var cz = int(floor(pos.z / CELL))
	var key = "%d,%d" % [cx, cz]
	if not _stone_cells.has(key):
		_stone_cells[key] = []
	var basis = Basis.from_euler(Vector3(0, yaw, 0)) * Basis.from_scale(size)
	_stone_cells[key].append(Transform3D(basis, pos + Vector3(0, size.y * 0.5 - 0.1, 0)))
	box_count += 1


# ---------------------------------------------------------------- batching

func _sprite_material(name: String):
	if _tex_cache.has(name):
		return _tex_cache[name]
	var path = "res://assets/art/%s.png" % name
	if not ResourceLoader.exists(path):
		_tex_cache[name] = null
		return null
	var m = StandardMaterial3D.new()
	m.albedo_texture = load(path)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	_tex_cache[name] = m
	return m


func _flush() -> void:
	var quad = QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.center_offset = Vector3(0, 0.5, 0)
	for key in _cells.keys():
		var name = (key as String).get_slice(",", 2)
		var mat = _sprite_material(name)
		if mat == null:
			continue
		_add_multimesh(quad, mat, _cells[key])
	var box = BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	var cliff = StandardMaterial3D.new()
	cliff.albedo_texture = _stone_mat.albedo_texture
	cliff.albedo_color = Color(0.38, 0.4, 0.5)
	cliff.uv1_triplanar = true
	cliff.uv1_world_triplanar = true
	cliff.uv1_scale = Vector3(0.5, 0.5, 0.5)
	cliff.roughness = 1.0
	for key in _box_cells.keys():
		_add_multimesh(box, cliff, _box_cells[key])
	var ruin = StandardMaterial3D.new()
	ruin.albedo_texture = _stone_mat.albedo_texture
	ruin.albedo_color = Color(0.78, 0.76, 0.9)
	ruin.uv1_triplanar = true
	ruin.uv1_world_triplanar = true
	ruin.uv1_scale = Vector3(0.5, 0.5, 0.5)
	ruin.roughness = 1.0
	ruin.emission_enabled = true   # lit like the lane stone: pale enough to read against the dark jungle floor
	ruin.emission = Color(0.3, 0.29, 0.38)
	ruin.emission_energy_multiplier = 0.3
	for key in _stone_cells.keys():
		_add_multimesh(box, ruin, _stone_cells[key])


func _add_multimesh(mesh: Mesh, mat, xforms: Array) -> void:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi = MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(mi)
