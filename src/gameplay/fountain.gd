class_name Fountain
extends Node3D
## 泉水 (fountain): a healing pool behind each team's throne. Own heroes standing in it regain a large share of their
## health and sanity per second; enemy heroes that enter are shot every `hit_interval` seconds for `hit_pct` of their
## max health (at least `hit_min`) — two hits kill. Numbers: assets/data/match_balance.json -> "fountain", map.fountain_*.
## Position comes from Arena.fountain_point(team).

var arena = null
var team = 0
var radius = 4.2
var _cfg = {}
var _hit_t = 0.0
var _fx_t = 0.0
var _time = 0.0
var _ring_mat = null
var _warned = false


func setup(p_arena, p_team):
	arena = p_arena
	team = p_team
	_cfg = arena.balance["fountain"]
	radius = arena.fountain_radius()
	position = arena.fountain_point(team)
	position.y = 0.0
	var col = Color(0.35, 0.85, 1.0) if team == arena.player_team else Color(0.95, 0.35, 0.6)
	# ground ring + soft fill (shared ring shader)
	var m = MeshInstance3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	q.orientation = PlaneMesh.FACE_Y
	m.mesh = q
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = load("res://assets/shaders/fx_range_ring.gdshader")
	_ring_mat.set_shader_parameter("col", col)
	_ring_mat.set_shader_parameter("width", 0.05)
	_ring_mat.set_shader_parameter("fill", 0.28)
	_ring_mat.set_shader_parameter("intensity", 0.85)
	m.material_override = _ring_mat
	m.position.y = 0.07
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	# light pillar
	var pillar = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = radius * 0.35
	cyl.bottom_radius = radius * 0.5
	cyl.height = 5.0
	pillar.mesh = cyl
	var pm = StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.albedo_color = Color(col.r, col.g, col.b, 0.16)
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	pillar.material_override = pm
	pillar.position.y = 2.5
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pillar)
	var light = OmniLight3D.new()
	light.light_color = col
	light.light_energy = 1.4
	light.omni_range = radius * 2.2
	light.position.y = 2.0
	add_child(light)


func _process(delta):
	if arena == null or not arena.running:
		return
	_time += delta
	_ring_mat.set_shader_parameter("t", _time)
	if arena.is_client:
		return   # online replica: heals and shots are host-side, mirrored by snapshots / events
	_hit_t -= delta
	_fx_t -= delta
	var heal_pct = float(_cfg["heal_pct_per_sec"])
	var hit_range = radius + float(_cfg["enemy_range_extra"])
	var someone_healed = false
	for h in arena.heroes:
		if h.dead:
			continue
		var d = Vector2(h.global_position.x - global_position.x, h.global_position.z - global_position.z).length()
		if h.team == team:
			if d <= radius + h.radius:
				h.hp = minf(h.max_hp, h.hp + h.max_hp * heal_pct * delta)
				h.stats["healing"] += h.max_hp * heal_pct * delta * 0.0
				h.sanity = minf(h.sanity_cap(), h.sanity + float(_cfg["sanity_per_sec"]) * delta)
				if bool(_cfg.get("cleanse", true)):
					h.status.erase("slow")
					h.status.erase("bleed")
				someone_healed = true
		elif h.is_targetable():
			if d <= hit_range:
				if _hit_t <= 0.0:
					_shoot(h)
			elif h == arena.player and d <= hit_range + float(_cfg["warn_range"]) and not _warned:
				_warned = true
				arena.notice.emit("⚠ 敌方泉水：进入范围会被两击秒杀！")
			if h == arena.player and d > hit_range + float(_cfg["warn_range"]) + 4.0:
				_warned = false
	if _hit_t <= 0.0:
		_hit_t = 0.12   # re-check often; shots are throttled by `_shot_cd`
	if someone_healed and _fx_t <= 0.0:
		_fx_t = 0.7
		PixelFx.play(arena, "bloom_viola", global_position, {"scale": 0.9, "minor": true})


var _shot_cd = 0.0


func _shoot(target):
	if arena.elapsed < _shot_cd:
		return
	_shot_cd = arena.elapsed + float(_cfg["hit_interval"])
	var dmg = maxf(target.max_hp * float(_cfg["hit_pct"]), float(_cfg["hit_min"]))
	var src = arena.thrones[team] if is_instance_valid(arena.thrones[team]) else null
	arena.spawn_beam(global_position + Vector3(0, 2.2, 0), target.global_position, Color(1.0, 0.25, 0.35))
	PixelFx.play(arena, "dark_explosion", target.global_position, {"scale": 0.7, "minor": true})
	arena.spawn_popup(target.global_position + Vector3(0, 3.0, 0), "泉水 %d" % int(dmg), Color(1.0, 0.3, 0.3))
	target.take_damage(dmg, src, true)
