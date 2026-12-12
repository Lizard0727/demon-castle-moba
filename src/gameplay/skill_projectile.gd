class_name SkillProjectile
extends Node3D
## A travelling skill projectile (skillshot, boomerang, homing bolt, hook...). Spawned by Skills.
## Spec comes from skill["proj"]: speed, range, width, pierce, explode, boomerang, homing, hook (stops at first hit),
## end_zone (a zone dict created where it ends). Purely data driven.

var arena = null
var caster = null
var sk = {}
var pr = {}
var dir = Vector3.FORWARD
var travelled = 0.0
var speed = 20.0
var max_range = 10.0
var width = 1.0
var power = 1.0
var origin = Vector3.ZERO
var returning = false
var hit_ids = {}
var homing_target = null
var _done = false
var _color = Color.WHITE
var _hits_done = 0


static func spawn(p_arena, p_caster, p_origin, p_dir, p_sk, ctx):
	var p = SkillProjectile.new()
	p.arena = p_arena
	p.caster = p_caster
	p.sk = p_sk
	p.pr = p_sk.get("proj", {})
	p.dir = p_dir
	p.origin = p_origin
	p.speed = p.pr.get("speed", 20.0)
	p.max_range = p_sk.get("range", 10.0)
	p.width = p_sk.get("width", 1.0)
	p.power = ctx["power"]
	p._color = Color.html(p_sk.get("vfx_color", "#ffffff"))
	if p.pr.get("homing", false):
		p.homing_target = ctx.get("target", null)
	p_arena.add_child(p)
	p.add_to_group("skill_proj")
	p.global_position = p_origin + Vector3(0, 1.0, 0) + p_dir * 0.8
	p._build()
	return p


func _build():
	var body = MeshInstance3D.new()
	var cap = CapsuleMesh.new()
	var r = clampf(width * 0.22, 0.12, 0.5)
	cap.radius = r
	cap.height = r * 4.5
	body.mesh = cap
	body.rotation.x = PI * 0.5
	var mat = StandardMaterial3D.new()
	mat.albedo_color = _color.lightened(0.35)
	mat.emission_enabled = true
	mat.emission = _color
	mat.emission_energy_multiplier = 2.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	body.material_override = mat
	add_child(body)
	var glow = OmniLight3D.new()
	glow.light_color = _color
	glow.light_energy = 1.2
	glow.omni_range = 4.0
	add_child(glow)
	var ps = CPUParticles3D.new()
	ps.amount = maxi(4, int(24 * Settings.vfx_scale()))
	ps.lifetime = 0.35
	ps.local_coords = false
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = r
	ps.gravity = Vector3.ZERO
	ps.initial_velocity_min = 0.2
	ps.initial_velocity_max = 0.8
	ps.scale_amount_min = 0.5
	ps.scale_amount_max = 1.0
	var pm = QuadMesh.new()
	pm.size = Vector2(0.2, 0.2)
	var pmat = StandardMaterial3D.new()
	pmat.albedo_color = Color(_color.r, _color.g, _color.b, 0.7)
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.material = pmat
	ps.mesh = pm
	add_child(ps)
	look_at(global_position + dir, Vector3.UP)


func _process(delta):
	if _done or not arena.running:
		return
	if homing_target != null:
		if Unit.valid(homing_target):
			var want = homing_target.global_position - global_position
			want.y = 0.0
			if want.length() > 0.1:
				dir = dir.lerp(want.normalized(), clampf(delta * 8.0, 0.0, 1.0)).normalized()
		else:
			homing_target = null
	var step = speed * delta
	global_position += dir * step
	look_at(global_position + dir, Vector3.UP)
	travelled += step
	var pos2 = Vector3(global_position.x, 0, global_position.z)
	for u in arena.units:
		if u.dead or hit_ids.has(u.get_instance_id()) or not u.is_targetable():
			continue
		var d = Vector3(u.global_position.x, 0, u.global_position.z).distance_to(pos2)
		if d > width * 0.5 + u.radius:
			continue
		if u.team != caster.team:
			if not u.visible_to(caster) and not sk.get("fx", {}).get("reveal", false):   # sonar-style shots find hidden units
				continue
			hit_ids[u.get_instance_id()] = true
			_hit_enemy(u)
			if _done:
				return
		elif u != caster and u.kind == "hero" and not sk.get("ally_fx", {}).is_empty() and pr.get("ally_pass", false) == false and sk.get("ally_fx", {}).size() > 0 and pr.get("hit_allies", false):
			hit_ids[u.get_instance_id()] = true
			Skills.apply_self_fx(u, sk["ally_fx"], power, caster)
			if not pr.get("pierce", false):
				_finish()
				return
	if pr.get("boomerang", false) and not returning and travelled >= max_range:
		returning = true
		hit_ids.clear()
		travelled = 0.0
	if returning:
		if Unit.valid(caster):
			var back = caster.global_position - global_position
			back.y = 0.0
			dir = back.normalized() if back.length() > 0.1 else dir
			if back.length() < 1.0:
				_finish()
				return
		else:
			_finish()
			return
	elif travelled >= max_range:
		_finish(true)


func _hit_enemy(u):
	var col = _color
	SkillVfx.hit_spark(arena, col, u.global_position)
	if sk.has("pfx_hit"):
		PixelFx.play(arena, sk["pfx_hit"], u.global_position, {"height": 1.0, "scale": sk.get("pfx_hit_scale", 0.7)})
	var fx = sk.get("fx", {})
	var o = origin if not returning else global_position
	Skills.apply_enemy_fx(caster, fx, u, power, {"origin": o if pr.get("pull_to_caster", false) == false else caster.global_position})
	_hits_done += 1
	if pr.get("explode", 0.0) > 0.0:
		var r = pr["explode"]
		for e in Skills.units_in_circle(arena, u.global_position, r):
			if e != u and e.team != caster.team:
				Skills.apply_enemy_fx(caster, pr.get("explode_fx", fx), e, power, {"origin": u.global_position})
		SkillVfx.play(arena, "nova", col, {"center": u.global_position, "radius": r, "origin": u.global_position, "dir": dir})
	if not pr.get("pierce", false):
		_finish(false, u.global_position)


func _finish(at_end = false, pos = null):
	if _done:
		return
	_done = true
	var p = pos if pos != null else global_position
	p.y = 0.0
	if at_end:
		if pr.get("explode_end", 0.0) > 0.0:
			var r = pr["explode_end"]
			for e in Skills.units_in_circle(arena, p, r):
				if e.team != caster.team:
					Skills.apply_enemy_fx(caster, pr.get("explode_fx", sk.get("fx", {})), e, power, {"origin": p})
			SkillVfx.play(arena, "nova", _color, {"center": p, "radius": r, "origin": p, "dir": dir})
			if sk.has("pfx_hit"):
				PixelFx.play(arena, sk["pfx_hit"], p, {"scale": sk.get("pfx_hit_scale", 1.0)})
	if pr.has("end_zone") and (at_end or pr.get("zone_on_hit", true)):
		SkillZone.spawn(arena, caster, p, pr["end_zone"], sk, power)
	queue_free()
