class_name SkillProjectile
extends Node3D
## A travelling skill projectile (skillshot, boomerang, homing bolt, hook...). Spawned by Skills.
## Spec comes from skill["proj"]: speed, range, width, pierce, explode, boomerang, homing, hook (stops at first hit),
## end_zone (a zone dict created where it ends). Purely data driven. v4 (SkillExt): prism (bounces in prism zones), on_hit
## (basic-attack on-hit item effects).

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
var _accent = Color.WHITE
var _hits_done = 0
var _fxk = ""   # FxKit recipe key of this skill ("" for non-heroes): ".proj" flight look, ".hit" impact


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
	p._accent = VfxStyle.accent_of(p_caster, p._color)
	if p.pr.get("homing", false):
		p.homing_target = ctx.get("target", null)
	SkillExtG.proj_spawn(p, ctx)   # G: ECHO vector seek, area to the aim point, RIFT rift flag
	p_arena.add_child(p)
	p.add_to_group("skill_proj")
	p.global_position = p_origin + Vector3(0, 1.0, 0) + p_dir * 0.8
	p._build()
	return p


func _kit_hit(pos: Vector3, r: float) -> bool:
	## "<hero>.<key>.hit" recipe for the impact / explosion (mirrored to clients through SkillVfx.play); false = none
	if _fxk == "" or not FxKit.has_recipe(_fxk + ".hit"):
		return false
	var c = Vector3(pos.x, 0, pos.z)
	SkillVfx.play(arena, "kit", _color, VfxStyle.decorate({"fxk": _fxk + ".hit", "center": c, "origin": c, "radius": maxf(0.8, r), "dir": dir,
		"from": c - dir * 1.5, "to": c}, caster, _color))
	return true


func _build():
	_fxk = Skills.fx_key(caster, sk)
	if pr.get("ghost", false):   # E: no mesh, the look is a mirrored VfxExtE style travelling the whole path (e.g. 夔牛 charge)
		SkillVfx.play(arena, str(pr.get("ghost_vfx", "kui_charge")), _color, {"from": origin, "to": origin + dir * max_range, "secs": max_range / maxf(speed, 1.0),
			"width": width, "center": origin, "radius": 1.0, "dir": dir})
		return
	var r = clampf(width * 0.22, 0.12, 0.5)
	var q = Settings.vfx_quality()
	if _fxk != "" and FxKit.attach(self, _fxk + ".proj", _color, _accent, width):   # the hero's own flight look
		if q >= 2 and SkillVfx.live_lights < SkillVfx.MAX_LIGHTS:
			var gl = OmniLight3D.new()
			gl.light_color = _color
			gl.light_energy = 0.5
			gl.omni_range = 3.5
			add_child(gl)
			SkillVfx.live_lights += 1
			gl.tree_exited.connect(SkillVfx._dec_light)
		look_at(global_position + dir, Vector3.UP)
		return
	var core = MeshInstance3D.new()   # small hot core (not a flat pill: short, thin, tinted) inside a soft glow halo
	var cap = CapsuleMesh.new()
	cap.radius = r * 0.5
	cap.height = r * 2.2
	cap.radial_segments = 8
	cap.rings = 2
	core.mesh = cap
	core.rotation.x = PI * 0.5
	var mat = StandardMaterial3D.new()
	mat.albedo_color = _color.lerp(Color.WHITE, 0.55)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.material_override = mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	var head = MeshInstance3D.new()   # soft glow halo around the core
	var hq = QuadMesh.new()
	hq.size = Vector2(r * 6.0, r * 6.0)
	head.mesh = hq
	head.material_override = SkillVfx.glow_material(_color, 0.7)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(head)
	scale = Vector3.ONE * 0.3   # scale-in over the first moments of flight
	create_tween().tween_property(self, "scale", Vector3.ONE, 0.09).set_ease(Tween.EASE_OUT)
	if q >= 2 and SkillVfx.live_lights < SkillVfx.MAX_LIGHTS:
		var glow = OmniLight3D.new()
		glow.light_color = _color
		glow.light_energy = 0.6
		glow.omni_range = 4.0
		add_child(glow)
		SkillVfx.live_lights += 1
		glow.tree_exited.connect(SkillVfx._dec_light)
	if q >= 1:   # low effects: no particle trail
		var ps = SkillVfx.trail_emitter(_color.lerp(_accent, 0.35), r * 1.1, 22, 0.4)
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
	var prev2 = Vector3(global_position.x, 0, global_position.z)   # start of this frame's path (swept hit check below)
	global_position += dir * step
	look_at(global_position + dir, Vector3.UP)
	travelled += step
	if SkillExtG.proj_blocked(self):   # G: AEGIS pulse barrier front / quantum dome from outside
		return
	if pr.get("shove", false):
		SkillExtE.shove_tick(self, step)   # E: carried enemies move with it, walls stun them
	if pr.get("prism", false):
		SkillExt.prism_check(self)   # v4: bolts refract in their caster's prism zone
	var pos2 = Vector3(global_position.x, 0, global_position.z)
	# Swept check: test the whole segment travelled this frame, not only the end point, so a big step (low frame rate or
	# a hitch) cannot jump over a target. Candidates are taken in path order so a non-piercing shot stops at the first.
	var cands = []
	for u in arena.units:
		if u.dead or hit_ids.has(u.get_instance_id()) or not u.is_targetable():
			continue
		var t = _seg_t(prev2, pos2, Vector3(u.global_position.x, 0, u.global_position.z))
		var d = prev2.lerp(pos2, t).distance_to(Vector3(u.global_position.x, 0, u.global_position.z))
		if d > width * 0.5 + u.radius:
			continue
		cands.append([t, u])
	if cands.size() > 1:
		cands.sort_custom(func(x, y): return x[0] < y[0])
	for c in cands:
		var u = c[1]
		if not is_instance_valid(u) or u.dead or hit_ids.has(u.get_instance_id()):   # an earlier hit this frame (explosion) may have changed it
			continue
		if u.team != caster.team:
			if not u.visible_to(caster) and not sk.get("fx", {}).get("reveal", false):   # sonar-style shots find hidden units
				continue
			hit_ids[u.get_instance_id()] = true
			if SkillExtE.proj_blocked(self, u):   # E: star barrier stops it in front of the target
				return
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


static func _seg_t(a: Vector3, b: Vector3, p: Vector3) -> float:
	## 0..1 position along a-b of the point closest to p
	var ab = b - a
	var len2 = ab.length_squared()
	if len2 < 0.0001:
		return 0.0
	return clampf((p - a).dot(ab) / len2, 0.0, 1.0)


func _hit_enemy(u):
	var col = _color
	var own = _kit_hit(u.global_position, float(pr.get("explode", 0.0)))
	var kit = own
	if not kit:
		kit = FxKit.hit(arena, _fxk, col, _accent, u.global_position, global_position - dir)
	if not kit:
		SkillVfx.hit_spark(arena, col, u.global_position)
	if sk.has("pfx_hit") and not kit:
		PixelFx.play(arena, sk["pfx_hit"], u.global_position, {"height": 1.0, "scale": sk.get("pfx_hit_scale", 0.7)})
	var fx = sk.get("fx", {})
	var o = origin if not returning else global_position
	Skills.apply_enemy_fx(caster, fx, u, SkillExtG.proj_power(self, power), {"origin": o if pr.get("pull_to_caster", false) == false else caster.global_position})   # G: ECHO return x1.5
	SkillExtG.proj_hit(self, u)   # G: return pull / turn back, RIFT rift behind the first hero
	if pr.get("shove", false):
		SkillExtE.shove_catch(self, u)
	_hits_done += 1
	if pr.get("prism", false) or pr.get("on_hit", false):
		SkillExt.prism_hit(self, u)
		SkillExt.proj_on_hit(self, u)
	if pr.get("explode", 0.0) > 0.0:
		var r = pr["explode"]
		for e in Skills.units_in_circle(arena, u.global_position, r):
			if e != u and e.team != caster.team:
				Skills.apply_enemy_fx(caster, pr.get("explode_fx", fx), e, power, {"origin": u.global_position})
		if not own:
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
			if not _kit_hit(p, r):
				SkillVfx.play(arena, "nova", _color, {"center": p, "radius": r, "origin": p, "dir": dir})
			if sk.has("pfx_hit") and not FxKit.has_recipe(_fxk + ".hit"):
				PixelFx.play(arena, sk["pfx_hit"], p, {"scale": sk.get("pfx_hit_scale", 1.0)})
	SkillExtG.proj_end(self, p)   # G: RIFT end rift, ECHO area-then-return
	if pr.has("end_zone") and (at_end or pr.get("zone_on_hit", true)):
		SkillZone.spawn(arena, caster, p, pr["end_zone"], sk, power)
	elif at_end and pr.get("explode_end", 0.0) <= 0.0 and not pr.get("boomerang", false) and _fxk != "" and FxKit.has_recipe(_fxk + ".end"):
		SkillVfx.play(arena, "kit", _color, VfxStyle.decorate({"fxk": _fxk + ".end", "center": p, "origin": p, "radius": 1.0, "dir": dir}, caster, _color))
	FxKit.detach(self, arena)
	queue_free()
