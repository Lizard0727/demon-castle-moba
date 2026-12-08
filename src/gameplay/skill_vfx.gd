class_name SkillVfx
extends RefCounted
## Skill visual effects built from meshes and CPU particles. Style names come from the "vfx"
## key of each skill in hero_roster.json: nova, dome, trail, pillar, vortex, slash, beam, aura, heal.
## Purely cosmetic; never reads or changes combat state.
##
## Example: SkillVfx.play(arena, "nova", Color.RED, {"center": pos, "radius": 3.0})


## p keys: origin (caster pos), dir (unit Vector3), center, radius, from, to, width.
static func play(arena, style, color, p):
	if arena.net_tap.is_valid():   # host: mirror this effect to online clients
		arena.net_tap.call("svfx", style, color, p)
	match style:
		"nova":
			_nova(arena, color, p["center"], p["radius"])
		"dome":
			_dome(arena, color, p["center"], p["radius"])
		"trail":
			_trail(arena, color, p["from"], p["to"])
		"pillar":
			_pillar(arena, color, p["center"], p["radius"])
		"vortex":
			_vortex(arena, color, p["center"], p["radius"])
		"slash":
			_slash(arena, color, p["origin"], p["dir"], p["center"], p["radius"])
		"beam":
			_beam(arena, color, p["from"], p["to"], p.get("width", 1.0))
		"aura":
			_aura(arena, color, p["origin"])
		"heal":
			_heal(arena, color, p["center"], p["radius"])
		_:
			_nova(arena, color, p["center"], p["radius"])


## Small spark burst on a unit that was hit by a skill.
static func hit_spark(arena, color, pos):
	_burst(arena, pos + Vector3(0, 1.0, 0), color, 10, 4.0, 0.35, 0.09, Vector3(0, -6, 0))


static func _add_mat(color, alpha):
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _fade_free(arena, node, mat, dur, grow_to = null):
	var tw = arena.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, dur)
	if grow_to != null:
		tw.tween_property(node, "scale", grow_to, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.chain().tween_callback(node.queue_free)


static func _burst(arena, pos, color, amount, speed, life, size, gravity):
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = maxi(3, int(amount * Settings.vfx_scale()))
	ps.lifetime = life
	ps.explosiveness = 1.0
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 180.0
	ps.initial_velocity_min = speed * 0.4
	ps.initial_velocity_max = speed
	ps.gravity = gravity
	var s = SphereMesh.new()
	s.radius = size
	s.height = size * 2.0
	s.radial_segments = 6
	s.rings = 3
	ps.mesh = s
	ps.material_override = _add_mat(color, 0.9)
	ps.position = pos
	arena.add_child(ps)
	arena.get_tree().create_timer(life + 0.3).timeout.connect(ps.queue_free)
	return ps


static func _ring(arena, color, center, r0, r1, dur, thick):
	var m = MeshInstance3D.new()
	var t = TorusMesh.new()
	t.inner_radius = max(0.05, 1.0 - thick)
	t.outer_radius = 1.0
	t.rings = 24
	t.ring_segments = 6
	m.mesh = t
	var mat = _add_mat(color, 0.9)
	m.material_override = mat
	m.position = Vector3(center.x, 0.12, center.z)
	m.scale = Vector3(r0, 1.0, r0)
	arena.add_child(m)
	_fade_free(arena, m, mat, dur, Vector3(r1, 1.0, r1))


static func _disc(arena, color, center, radius, dur, alpha = 0.35):
	var m = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0
	c.height = 0.04
	c.radial_segments = 32
	m.mesh = c
	var mat = _add_mat(color, alpha)
	m.material_override = mat
	m.position = Vector3(center.x, 0.1, center.z)
	m.scale = Vector3(radius, 1.0, radius)
	arena.add_child(m)
	_fade_free(arena, m, mat, dur)


static func _flash_light(arena, color, pos, energy, dur):
	if Settings.vfx_quality() == 0:
		return   # low effects: no dynamic flash lights (each OmniLight3D costs a lighting pass on mobile GPUs)
	var l = OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = 9.0
	l.position = pos + Vector3(0, 1.5, 0)
	arena.add_child(l)
	var tw = arena.create_tween()
	tw.tween_property(l, "light_energy", 0.0, dur)
	tw.tween_callback(l.queue_free)


static func _nova(arena, color, center, radius):
	_ring(arena, color, center, radius * 0.15, radius, 0.45, 0.14)
	_ring(arena, color.lightened(0.4), center, radius * 0.1, radius * 0.8, 0.35, 0.08)
	_disc(arena, color, center, radius, 0.4, 0.3)
	var ps = _burst(arena, center + Vector3(0, 0.4, 0), color, 40, 0.0, 0.5, 0.1, Vector3.ZERO)
	ps.radial_accel_min = radius * 3.0
	ps.radial_accel_max = radius * 5.0
	ps.spread = 90.0
	_flash_light(arena, color, center, 2.0, 0.35)


static func _dome(arena, color, center, radius):
	var m = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 20
	s.rings = 10
	m.mesh = s
	var mat = _add_mat(color, 0.14)
	m.material_override = mat
	m.position = Vector3(center.x, 0.0, center.z)
	m.scale = Vector3.ONE * radius * 0.3
	arena.add_child(m)
	var tw = arena.create_tween()
	tw.set_parallel(true)
	tw.tween_property(m, "scale", Vector3.ONE * radius, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.chain().tween_property(mat, "albedo_color:a", 0.0, 0.6)
	tw.chain().tween_callback(m.queue_free)
	_ring(arena, color, center, radius * 0.3, radius, 0.5, 0.1)
	_flash_light(arena, color, center, 1.5, 0.5)


static func _trail(arena, color, a, b):
	var len = a.distance_to(b)
	if len < 0.1:
		return
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = maxi(4, int((len * 7.0 + 10.0) * Settings.vfx_scale()))
	ps.lifetime = 0.55
	ps.explosiveness = 0.9
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ps.emission_box_extents = Vector3(0.1, 0.8, len * 0.5)
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 25.0
	ps.initial_velocity_min = 0.3
	ps.initial_velocity_max = 1.6
	ps.gravity = Vector3.ZERO
	var s = SphereMesh.new()
	s.radius = 0.2
	s.height = 0.4
	s.radial_segments = 6
	s.rings = 3
	ps.mesh = s
	ps.scale_amount_min = 0.4
	ps.scale_amount_max = 1.2
	ps.material_override = _add_mat(color, 0.6)
	var mid = (a + b) * 0.5
	arena.add_child(ps)
	ps.look_at_from_position(Vector3(mid.x, 1.0, mid.z), Vector3(b.x, 1.0, b.z), Vector3.UP)
	arena.get_tree().create_timer(1.0).timeout.connect(ps.queue_free)
	_ring(arena, color, b, 0.3, 1.8, 0.35, 0.2)


static func _pillar(arena, color, center, radius):
	var m = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = 0.8
	c.bottom_radius = 1.0
	c.height = 12.0
	c.radial_segments = 16
	m.mesh = c
	var mat = _add_mat(color, 0.55)
	m.material_override = mat
	m.position = Vector3(center.x, 6.0, center.z)
	arena.add_child(m)
	_fade_free(arena, m, mat, 0.9, Vector3(0.2, 1.0, 0.2))
	_nova(arena, color, center, radius)
	_flash_light(arena, color, center, 3.0, 0.9)


static func _vortex(arena, color, center, radius):
	_disc(arena, color.darkened(0.3), center, radius, 0.8, 0.45)
	_ring(arena, color, center, radius, radius * 0.2, 0.7, 0.12)
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = maxi(6, int(60 * Settings.vfx_scale()))
	ps.lifetime = 0.7
	ps.explosiveness = 0.2
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = radius * 0.9
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 20.0
	ps.initial_velocity_min = 0.5
	ps.initial_velocity_max = 2.5
	ps.orbit_velocity_min = 1.2
	ps.orbit_velocity_max = 1.8
	ps.radial_accel_min = -radius * 2.0
	ps.radial_accel_max = -radius * 3.0
	ps.gravity = Vector3.ZERO
	var s = SphereMesh.new()
	s.radius = 0.12
	s.height = 0.24
	s.radial_segments = 6
	s.rings = 3
	ps.mesh = s
	ps.material_override = _add_mat(color, 0.85)
	ps.position = Vector3(center.x, 0.3, center.z)
	arena.add_child(ps)
	arena.get_tree().create_timer(1.2).timeout.connect(ps.queue_free)
	_flash_light(arena, color, center, 1.8, 0.7)


static func _slash(arena, color, origin, dir, center, radius):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var steps = 14
	var a0 = -1.1
	var a1 = 1.1
	var r_out = max(radius, 1.6)
	for i in range(steps + 1):
		var k = float(i) / steps
		var ang = lerp(a0, a1, k)
		var taper = sin(PI * k)
		var inner = r_out * (1.0 - 0.45 * taper)
		var c = Color(color.r, color.g, color.b, 0.15 + 0.85 * taper)
		st.set_color(Color(color.r, color.g, color.b, 0.0))
		st.add_vertex(Vector3(sin(ang) * inner, 0, cos(ang) * inner))
		st.set_color(c)
		st.add_vertex(Vector3(sin(ang) * r_out, 0, cos(ang) * r_out))
	var m = MeshInstance3D.new()
	m.mesh = st.commit()
	var mat = _add_mat(Color.WHITE, 1.0)
	mat.vertex_color_use_as_albedo = true
	m.material_override = mat
	var yaw = atan2(dir.x, dir.z)
	var base = origin + dir * (r_out * 0.35)
	if center.distance_to(origin) > 0.5:
		base = center - dir * (r_out * 0.6)
	m.position = Vector3(base.x, 1.0, base.z)
	m.rotation.y = yaw
	m.scale = Vector3(0.6, 1.0, 0.6)
	arena.add_child(m)
	var tw = arena.create_tween()
	tw.set_parallel(true)
	tw.tween_property(m, "scale", Vector3(1.1, 1.0, 1.1), 0.22).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "rotation:y", yaw - 0.7, 0.22)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.28)
	tw.chain().tween_callback(m.queue_free)
	_burst(arena, Vector3(center.x, 0.8, center.z), color, 14, 5.0, 0.35, 0.08, Vector3(0, -8, 0))


static func _beam(arena, color, a, b, width):
	var from = Vector3(a.x, 1.2, a.z)
	var to = Vector3(b.x, 1.2, b.z)
	var length = from.distance_to(to)
	if length < 0.05:
		return
	var m = MeshInstance3D.new()
	var box = BoxMesh.new()
	var th = clamp(width * 0.3, 0.15, 1.2)
	box.size = Vector3(th, th, length)
	m.mesh = box
	var mat = _add_mat(color, 0.9)
	m.material_override = mat
	arena.add_child(m)
	m.look_at_from_position((from + to) * 0.5, to, Vector3.UP)
	var core = MeshInstance3D.new()
	var cb = BoxMesh.new()
	cb.size = Vector3(th * 0.4, th * 0.4, length)
	core.mesh = cb
	core.material_override = _add_mat(Color.WHITE, 0.95)
	m.add_child(core)
	var tw = arena.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.3)
	tw.tween_property(m, "scale", Vector3(0.2, 0.2, 1.0), 0.3)
	tw.chain().tween_callback(m.queue_free)
	_burst(arena, from, color, 14, 4.0, 0.3, 0.1, Vector3.ZERO)
	_burst(arena, to, color, 16, 5.0, 0.35, 0.1, Vector3(0, -4, 0))
	_flash_light(arena, color, to, 1.5, 0.3)


static func _aura(arena, color, origin):
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = maxi(4, int(32 * Settings.vfx_scale()))
	ps.lifetime = 0.9
	ps.explosiveness = 0.3
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = 0.9
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 15.0
	ps.initial_velocity_min = 1.5
	ps.initial_velocity_max = 3.0
	ps.gravity = Vector3.ZERO
	var s = SphereMesh.new()
	s.radius = 0.09
	s.height = 0.18
	s.radial_segments = 6
	s.rings = 3
	ps.mesh = s
	ps.material_override = _add_mat(color, 0.85)
	ps.position = Vector3(origin.x, 0.2, origin.z)
	arena.add_child(ps)
	arena.get_tree().create_timer(1.4).timeout.connect(ps.queue_free)
	_ring(arena, color, origin, 0.4, 1.8, 0.5, 0.15)
	_flash_light(arena, color, origin, 1.2, 0.5)


static func _heal(arena, color, center, radius):
	_ring(arena, color, center, radius * 0.4, radius, 0.6, 0.1)
	_disc(arena, color, center, radius, 0.6, 0.25)
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = maxi(4, int(36 * Settings.vfx_scale()))
	ps.lifetime = 1.0
	ps.explosiveness = 0.2
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = max(radius * 0.8, 0.5)
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 10.0
	ps.initial_velocity_min = 1.0
	ps.initial_velocity_max = 2.6
	ps.gravity = Vector3(0, 0.5, 0)
	var s = BoxMesh.new()
	s.size = Vector3(0.12, 0.12, 0.12)
	ps.mesh = s
	ps.material_override = _add_mat(color.lightened(0.3), 0.9)
	ps.position = Vector3(center.x, 0.1, center.z)
	arena.add_child(ps)
	arena.get_tree().create_timer(1.5).timeout.connect(ps.queue_free)
	_flash_light(arena, color, center, 1.3, 0.6)
