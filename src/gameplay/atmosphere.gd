class_name Atmosphere
extends Node3D
## Dark-gothic scenery for the arena: sky, textured ground, drifting fog layers, torches,
## swaying tentacles, glowing ruins, plus blood/ichor particle bursts and capped blood pools.
## Pure presentation: reads map numbers from the balance dictionary, never touches gameplay state.

const MAX_POOLS = 40

var _fog_layers = []
var _torches = []
var _tentacles = []
var _pools = []
var _time = 0.0
var _balance = null
var _stone_mat = null
var _geo = null
var _env = null
var _sun = null
var _dark = 0.0
var _rubble = []
var _map = null   # MapData (null = classic layout)
var _lane_mat = null
var props_placed = 0   # sprite props placed by MapScenery (canyon)
var _river_mat = null
var bush_mats: Dictionary = {}   # bush index -> floor tint material (MapScenery.build_terrain), tinted by MapTerrain


## Builds all scenery. half = [x, z] half-extents of the playfield; map = MapData (optional, classic when omitted).
func build(balance, half, geo, map = null):
	_balance = balance
	_geo = geo
	_map = map
	_build_environment()
	_build_ground(half)
	_build_fog(half)
	_build_torches(half)
	_build_props(half)
	if _map != null:
		bush_mats = MapScenery.build_terrain(self, _map, _stone_mat)   # bushes + collidable obstacles of the map JSON


## Dark Tide event: 0 = normal, 1 = darkest. Smoothly applied in _process.
func set_darkness(v):
	_dark = v


func _build_environment():
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.03, 0.02, 0.07)
	sky_mat.sky_horizon_color = Color(0.16, 0.1, 0.2)
	sky_mat.ground_horizon_color = Color(0.1, 0.07, 0.14)
	sky_mat.ground_bottom_color = Color(0.02, 0.02, 0.04)
	var sky = Sky.new()
	sky.sky_material = sky_mat
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.33, 0.45)
	env.ambient_light_energy = 1.4
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.09, 0.17)
	env.fog_density = 0.014
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = Settings.vfx_quality() >= 1   # post effects: bloom is off in low quality (default on phones)
	env.glow_intensity = 0.8
	env.glow_bloom = 0.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1
	env.adjustment_saturation = 0.9
	var we = WorldEnvironment.new()
	we.environment = env
	_env = env
	add_child(we)
	var sun = DirectionalLight3D.new()
	sun.light_color = Color(0.5, 0.6, 0.95)
	sun.light_energy = 0.75
	sun.rotation_degrees = Vector3(-60, -30, 0)
	_sun = sun
	add_child(sun)


## Builds a seamless colour texture from noise: dark -> light colours.
func _noise_texture(seed_value, freq, dark, light, size):
	var n = FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = freq
	n.fractal_octaves = 4
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var img = n.get_seamless_image(size, size)
	for y in range(size):
		for x in range(size):
			var v = img.get_pixel(x, y).r
			img.set_pixel(x, y, dark.lerp(light, v))
	return ImageTexture.create_from_image(img)


func _world_mat(tex, scale_v):
	var m = StandardMaterial3D.new()
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale_v, scale_v, scale_v)
	m.roughness = 1.0
	return m


func _build_ground(half):
	var lane_w = float(_balance["map"]["lane_width"])
	var jungle_tex = "res://assets/art/tex_jungle.png" if ResourceLoader.exists("res://assets/art/tex_jungle.png") else "res://assets/art/tex_ground.png"
	var ground_mat = _world_mat(load(jungle_tex), 0.1)
	var lane_mat = _world_mat(load("res://assets/art/tex_lane.png"), 0.17)
	_stone_mat = _world_mat(load("res://assets/art/tex_lane.png"), 0.3)
	# Tiles keep each mesh near few lights (Compatibility renderer allows 8 lights per mesh).
	var tile = 10.0
	var x = -half[0] - 4.0
	while x < half[0] + 4.0:
		var z = -half[1] - 4.0
		while z < half[1] + 4.0:
			_plane(Vector3(x + tile * 0.5, -0.02, z + tile * 0.5), Vector2(tile, tile), ground_mat)
			z += tile
		x += tile
	_lane_mat = lane_mat
	# river across the middle (x ~ 0); maps with an explicit river (canyon) build it in MapScenery
	if ResourceLoader.exists("res://assets/art/tex_river.png"):
		var river_mat = _world_mat(load("res://assets/art/tex_river.png"), 0.1)
		_river_mat = river_mat
		var rz = -half[1] - 4.0
		if _is_canyon():
			rz = 1e9
		while rz < half[1] + 4.0:
			_plane(Vector3(0, 0.0, rz + tile * 0.5), Vector2(8.0, tile), river_mat)
			rz += tile
	# lanes as stone strips along their polylines (long maps cut them into short pieces so torches light them locally)
	var piece = 10.0 if _is_canyon() else 1e9
	for lane in _geo.lanes.size():
		var pts = _geo.lanes[lane]
		for i in range(pts.size() - 1):
			var n_pieces = maxi(1, int(ceil(pts[i].distance_to(pts[i + 1]) / piece)))
			for k in range(n_pieces):
				var a = pts[i].lerp(pts[i + 1], float(k) / n_pieces)
				var b = pts[i].lerp(pts[i + 1], float(k + 1) / n_pieces)
				var len_ab = a.distance_to(b)
				var mi = MeshInstance3D.new()
				var pm = PlaneMesh.new()
				pm.size = Vector2(len_ab + lane_w * 0.4, lane_w)
				mi.mesh = pm
				mi.material_override = lane_mat
				mi.position = (a + b) * 0.5 + Vector3(0, 0.03 + lane * 0.002, 0)
				mi.rotation.y = -atan2(b.z - a.z, b.x - a.x)
				add_child(mi)
	# base courtyards
	if _is_canyon():
		for team in [0, 1]:
			var t = _map.throne_pos(team)
			var inward = Vector3(1, 0, -1).normalized() * (1.0 if team == 0 else -1.0)
			# diamond courtyard covering the throne, nexus towers and the fountain pad behind it
			_plane(t - inward * 1.5 + Vector3(0, 0.035, 0), Vector2(27.0, 27.0), lane_mat).rotation.y = PI * 0.25
	else:
		for side in [-1.0, 1.0]:
			var bx = side * float(_balance["map"]["throne_x"] - 2.0)
			_plane(Vector3(bx, 0.035, 0), Vector2(18.0, 24.0), lane_mat)


func _is_canyon():
	return _map != null and not _map.river().is_empty()


func _plane(pos, size, mat):
	var mi = MeshInstance3D.new()
	var p = PlaneMesh.new()
	p.size = size
	mi.mesh = p
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _build_fog(half):
	var img = Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var n = FastNoiseLite.new()
	n.seed = 77
	n.frequency = 0.03
	n.fractal_octaves = 3
	var src = n.get_seamless_image(128, 128)
	for y in range(128):
		for x in range(128):
			var v = clamp(src.get_pixel(x, y).r * 1.4 - 0.25, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.55, 0.55, 0.75, v * v * 0.2))
	var tex = ImageTexture.create_from_image(img)
	for i in range(3):
		var mi = MeshInstance3D.new()
		var q = PlaneMesh.new()
		q.size = Vector2(half[0] * 2.0 + 10.0, half[1] * 2.0 + 10.0)
		mi.mesh = q
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = tex
		m.uv1_scale = Vector3(3.0 + i, 2.0 + i, 1.0)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
		mi.position = Vector3(0, 0.12 + i * 0.3, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_fog_layers.append({"mat": m, "speed": Vector2(0.004 + i * 0.003, 0.002 * (i + 1) * (1 if i % 2 == 0 else -1))})


func _build_torches(half):
	var lane_w = float(_balance["map"]["lane_width"])
	for lane in _geo.lanes.size():
		var n_torch = 10
		if _map != null and float(_balance["map"].get("torch_spacing", 0.0)) > 0.0:
			n_torch = maxi(10, int(_geo.lane_len[lane] / float(_balance["map"]["torch_spacing"])) + 1)
		for k in range(1, n_torch):
			var f = float(k) / n_torch
			var c = _geo.sample(lane, f)
			var c2 = _geo.sample(lane, minf(f + 0.02, 1.0))
			var dirv = (c2 - c)
			dirv.y = 0.0
			var normal = Vector3(-dirv.z, 0, dirv.x).normalized()
			if normal == Vector3.ZERO:
				normal = Vector3(0, 0, 1)
			var pos = c + normal * (lane_w * 0.5 + 0.6) * (1.0 if k % 2 == 0 else -1.0)
			_torch_at(pos, lane_w)


func _torch_at(pos, lane_w):
	var pole = MeshInstance3D.new()
	var b = CylinderMesh.new()
	b.top_radius = 0.08
	b.bottom_radius = 0.12
	b.height = 1.8
	pole.mesh = b
	var pm = StandardMaterial3D.new()
	pm.albedo_color = Color(0.2, 0.15, 0.12)
	pole.material_override = pm
	pole.position = pos + Vector3(0, 0.9, 0)
	add_child(pole)
	var flame = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.2
	s.height = 0.5
	flame.mesh = s
	var fm = StandardMaterial3D.new()
	fm.albedo_color = Color(1.0, 0.6, 0.2)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.5, 0.15)
	fm.emission_energy_multiplier = 3.0
	flame.material_override = fm
	flame.position = pos + Vector3(0, 2.0, 0)
	add_child(flame)
	var l = OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.3)
	l.light_energy = 1.3
	l.omni_range = 9.0
	l.position = pos + Vector3(0, 2.2, 0)
	add_child(l)
	_torches.append({"light": l, "flame": flame, "phase": randf() * TAU})


func _build_props(half):
	if _is_canyon():
		props_placed = MapScenery.build(self, _map, _geo, _stone_mat, _lane_mat, _river_mat)
		_build_canyon_tentacles(half)
		return
	var rng = RandomNumberGenerator.new()
	rng.seed = 1234
	var clear = float(_balance["map"]["lane_width"]) * 0.5 + 2.5
	for i in range(int(_balance["map"]["pillar_count"])):
		var x = rng.randf_range(-half[0], half[0])
		var z = rng.randf_range(-half[1], half[1])
		var p = Vector3(x, 0, z)
		if _geo.dist_to_lanes(p) < clear + 1.0 or abs(x) > half[0] - 8.0:
			continue
		var h = rng.randf_range(2.0, 7.0)
		var w = rng.randf_range(0.8, 1.8)
		var mi = MeshInstance3D.new()
		var b = BoxMesh.new()
		b.size = Vector3(w, h, w)
		mi.mesh = b
		mi.material_override = _stone_mat
		mi.position = Vector3(x, h * 0.5, z)
		mi.rotation.y = rng.randf() * 0.4
		add_child(mi)
		var rune = MeshInstance3D.new()
		var rb = BoxMesh.new()
		rb.size = Vector3(w * 0.3, h * 0.25, 0.04)
		rune.mesh = rb
		var rm = StandardMaterial3D.new()
		rm.albedo_color = Color(0.3, 0.9, 0.8)
		rm.emission_enabled = true
		rm.emission = Color(0.2, 0.8, 0.7)
		rm.emission_energy_multiplier = 2.0
		rune.material_override = rm
		rune.position = Vector3(0, h * 0.15, w * 0.5 + 0.02)
		mi.add_child(rune)
	# billboard prop sprites (trees, bones, ruins...) in the jungle
	var props = ["prop_tree_dead", "prop_rock_cluster", "prop_bones", "prop_ruin_pillar", "prop_coral_spire", "prop_gravestone", "prop_brazier"]
	for i in range(70):
		var p = Vector3(rng.randf_range(-half[0] + 6.0, half[0] - 6.0), 0, rng.randf_range(-half[1] + 2.0, half[1] - 2.0))
		if _geo.dist_to_lanes(p) < clear or abs(p.x) < 5.0:
			continue
		var name = props[rng.randi() % props.size()]
		var path = "res://assets/art/%s.png" % name
		if not ResourceLoader.exists(path):
			continue
		_prop_sprite(path, p, rng.randf_range(1.6, 3.6) if name != "prop_brazier" else 1.8)
	for i in range(24):
		var p = Vector3(rng.randf_range(-half[0] + 6.0, half[0] - 6.0), 0, rng.randf_range(-half[1] + 2.0, half[1] - 2.0))
		if _geo.dist_to_lanes(p) < clear + 1.5 or abs(p.x) < 6.0:
			continue
		_build_tentacle(p, rng)


## A few swaying tentacles in the river and jungle of maps built by MapScenery.
func _build_canyon_tentacles(half):
	var rng = RandomNumberGenerator.new()
	rng.seed = 99
	var clear = float(_balance["map"]["lane_width"]) * 0.5 + 6.0
	var placed = 0
	var tries = 0
	while placed < 30 and tries < 400:
		tries += 1
		var p = Vector3(rng.randf_range(-half[0] + 8.0, half[0] - 8.0), 0, rng.randf_range(-half[1] + 8.0, half[1] - 8.0))
		if _geo.dist_to_lanes(p) < clear:
			continue
		var near_base = false
		for team in [0, 1]:
			if p.distance_to(_map.throne_pos(team)) < 24.0:
				near_base = true
		if near_base:
			continue
		var blocked = false
		for c in _map.camps():
			if p.distance_to(c["pos"]) < 8.0:
				blocked = true
		if p.distance_to(_map.boss_pos()) < 11.0 or p.distance_to(_map.beast_pos()) < 11.0:
			blocked = true
		if blocked:
			continue
		_build_tentacle(p, rng)
		placed += 1


func _prop_sprite(path, pos, height):
	var tex = load(path)
	var aspect = float(tex.get_width()) / float(tex.get_height())
	var mi = MeshInstance3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(height * aspect, height)
	q.center_offset = Vector3(0, height * 0.5, 0)
	mi.mesh = q
	var m = StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_tentacle(pos, rng):
	var root = Node3D.new()
	root.position = pos
	add_child(root)
	var parent = root
	var segs = 5
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.18, 0.3, 0.26)
	var r = rng.randf_range(0.28, 0.4)
	var len_seg = rng.randf_range(0.9, 1.3)
	var chain = []
	for i in range(segs):
		var seg = Node3D.new()
		seg.position = Vector3(0, 0 if i == 0 else len_seg, 0)
		parent.add_child(seg)
		var mi = MeshInstance3D.new()
		var c = CylinderMesh.new()
		c.bottom_radius = r * (1.0 - i * 0.17)
		c.top_radius = r * (1.0 - (i + 1) * 0.17)
		c.height = len_seg
		c.radial_segments = 8
		mi.mesh = c
		mi.material_override = m
		mi.position = Vector3(0, len_seg * 0.5, 0)
		seg.add_child(mi)
		chain.append(seg)
		parent = seg
	_tentacles.append({"chain": chain, "phase": rng.randf() * TAU, "amp": rng.randf_range(0.12, 0.25)})


func _process(delta):
	_time += delta
	if _env != null:
		var target_amb = 1.4 - 0.85 * _dark
		_env.ambient_light_energy = lerpf(_env.ambient_light_energy, target_amb, clampf(delta * 1.5, 0.0, 1.0))
		_env.fog_density = lerpf(_env.fog_density, 0.014 + 0.012 * _dark, clampf(delta * 1.5, 0.0, 1.0))
		if _sun != null:
			_sun.light_energy = lerpf(_sun.light_energy, 0.75 - 0.5 * _dark, clampf(delta * 1.5, 0.0, 1.0))
	for f in _fog_layers:
		f["mat"].uv1_offset += Vector3(f["speed"].x, f["speed"].y, 0) * delta
	for t in _torches:
		var k = 1.0 + 0.25 * sin(_time * 13.0 + t["phase"]) + 0.15 * sin(_time * 31.0 + t["phase"] * 2.0)
		t["light"].light_energy = 1.3 * k
		t["flame"].scale = Vector3(k, 1.0 + (k - 1.0) * 2.0, k)
	for t in _tentacles:
		var i = 0
		for seg in t["chain"]:
			seg.rotation.z = sin(_time * 1.3 + t["phase"] + i * 0.6) * t["amp"]
			seg.rotation.x = cos(_time * 0.9 + t["phase"] + i * 0.5) * t["amp"] * 0.7
			i += 1


## One-shot burst of droplets (blood / ichor) at pos. count scales with how hard the hit was.
func burst(pos, color, count, speed):
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = maxi(2, int(count * Settings.vfx_scale()))
	p.lifetime = 0.7
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -14, 0)
	var s = SphereMesh.new()
	s.radius = 0.07
	s.height = 0.14
	s.radial_segments = 4
	s.rings = 2
	p.mesh = s
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.material_override = m
	p.position = pos
	add_child(p)
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)


## Leaves a flat dark stain on the ground; the oldest ones disappear beyond MAX_POOLS.
func blood_pool(pos, color, radius):
	var mi = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = 0.02
	c.radial_segments = 10
	mi.mesh = c
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.3
	mi.material_override = m
	mi.position = Vector3(pos.x, 0.07, pos.z)
	add_child(mi)
	_pools.append(mi)
	if _pools.size() > MAX_POOLS:
		var old = _pools.pop_front()
		old.queue_free()


## Scatters broken stone chunks where a structure collapsed (kept for the rest of the match, capped).
func rubble(pos, spread):
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	for i in range(9):
		var mi = MeshInstance3D.new()
		var b = BoxMesh.new()
		var sz = rng.randf_range(0.25, 0.9)
		b.size = Vector3(sz, sz * rng.randf_range(0.5, 1.0), sz * rng.randf_range(0.6, 1.2))
		mi.mesh = b
		mi.material_override = _stone_mat
		var a = rng.randf() * TAU
		var r = rng.randf_range(0.3, spread)
		mi.position = Vector3(pos.x + cos(a) * r, sz * 0.25, pos.z + sin(a) * r)
		mi.rotation = Vector3(rng.randf() * 0.5, rng.randf() * TAU, rng.randf() * 0.5)
		add_child(mi)
		_rubble.append(mi)
		if _rubble.size() > 120:
			_rubble.pop_front().queue_free()
