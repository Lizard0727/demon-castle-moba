class_name SkillZone
extends Node3D
## A lingering skill area: damage/slow/heal ticks, traps, channels, lantern fields, black holes...
## Spec (skill["zone"]): radius, duration, tick (secs between applications), fx (enemy), ally_fx, follow (stick to caster),
## trap (invisible, triggers once when an enemy enters), channel (ends if caster is stunned), pull (continuous suction),
## pfx (PixelFx key replayed each second), color override via skill vfx_color.
## v3: barrier "in" (enemies inside at spawn cannot walk out: a cell) | "out" (enemies cannot enter: a sanctuary);
## `anchor` (set by Skills for summon zones) makes the zone follow that unit and end with it.

var arena = null
var caster = null
var z = {}
var radius = 3.0
var duration = 3.0
var tick = 0.5
var power = 1.0
var age = 0.0
var _tick_left = 0.0
var _pfx_left = 0.0
var _kit_key = ""      # FxKit recipe replayed while the zone lives ("<hero>.<key>.tick"), "" = none
var _kit_every = 0.5
var _kit_left = 0.0
var _color = Color.WHITE
var _mat = null
var _ring_mat = null
var _gmat = null       # ShaderMaterial of the ground layer (SkillVfx.zone_layer); `age` drives pulse / rune spin / fade-out
var _fx = {}
var _afx = {}
var _trap = false
var _sk = {}
var anchor = null      # unit the zone follows (summon aura); the zone ends when it dies
var _jailed = {}       # barrier "in": instance ids of the enemies caught at spawn
var _ext = false       # E primitives (gravity / collapse / domain / ink_sea): SkillExtE.zone_tick each frame
var _xf = false        # F primitives (eject / puddle): SkillExtF.zone_tick each frame
var _xg = false        # G primitives (gravity matrix, quantum dome, data field): SkillExtG.zone_tick each frame


static func spawn(p_arena, p_caster, center, p_z, p_sk, p_power):
	var zone = SkillZone.new()
	zone.arena = p_arena
	zone.caster = p_caster
	zone.z = p_z
	zone.radius = p_z.get("radius", 3.0)
	zone.duration = p_z.get("duration", 3.0)
	zone.tick = p_z.get("tick", 0.5)
	zone.power = p_power
	zone._sk = p_sk
	zone._fx = p_z.get("fx", {})
	zone._afx = p_z.get("ally_fx", {})
	zone._trap = p_z.get("trap", false)
	zone._color = Color.html(p_z.get("color", p_sk.get("vfx_color", "#ffffff")))
	zone._ext = p_z.has("gravity") or p_z.has("collapse") or p_z.has("domain") or p_z.has("ink_sea")
	zone._xf = p_z.has("eject") or p_z.has("puddle")
	zone._xg = p_z.has("g_grav") or p_z.has("g_dome") or p_z.has("g_field")
	var kk = Skills.fx_key(p_caster, p_sk) + ".tick"
	var kr = FxKit.recipe(kk)
	if kr != null:
		zone._kit_key = kk
		zone._kit_every = float(kr.get("every", 0.5)) if kr is Dictionary else 0.5
	p_arena.add_child(zone)
	if p_z.get("channel", false):
		zone.add_to_group("channel_zone")
	zone.global_position = Vector3(center.x, 0.0, center.z)
	zone._build()
	if p_z.get("barrier", "") == "in":
		for u in Skills.units_in_circle(p_arena, zone.global_position, zone.radius):
			if u.team != p_caster.team and u.team >= 0:
				zone._jailed[u.get_instance_id()] = true
	return zone


## Ends a channel early (Unit.cancel_cast). Returns true when this zone was a live channel of its caster.
func cancel_channel() -> bool:
	if not z.get("channel", false) or is_queued_for_deletion():
		return false
	if is_instance_valid(caster):
		caster.status.erase("channel_root")
	queue_free()
	return true


func _disc(r, alpha, y):
	var mi = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = 0.02
	cyl.radial_segments = 40
	mi.mesh = cyl
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(_color.r, _color.g, _color.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.render_priority = -4
	mi.material_override = m
	mi.position = Vector3(0, y, 0)
	add_child(mi)
	return m


func _build():
	var hid = str(caster.hero_data.get("id", "")) if caster != null and is_instance_valid(caster) and caster.kind == "hero" else ""
	if z.get("bare", false):
		return   # E: the look comes from a mirrored VfxExtE style (ink pools, domain, ink sea)
	_gmat = SkillVfx.zone_layer(self, radius, _color, VfxStyle.accent_of(caster, _color), duration, _trap, VfxStyle.runes(hid))
	if _kit_key != "" and _gmat != null:   # the recipe carries the look; keep only a faint edge so the area stays readable
		_gmat.set_shader_parameter("alpha", float(FxKit.recipe(_kit_key).get("ground_alpha", 0.2)) if FxKit.recipe(_kit_key) is Dictionary else 0.2)
		_gmat.set_shader_parameter("runes", 0.0)
		_gmat.set_shader_parameter("body", 0.3)
	if not _trap and _kit_key == "":   # zones with an FxKit recipe draw their own particles each tick
		var ps = CPUParticles3D.new()
		ps.amount = maxi(4, int(clampf(radius * 6.0, 10, 60) * Settings.vfx_scale()))
		ps.lifetime = 1.4
		ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		ps.emission_sphere_radius = radius * 0.8
		ps.gravity = Vector3(0, 1.2, 0)
		ps.initial_velocity_min = 0.1
		ps.initial_velocity_max = 0.5
		var qm = QuadMesh.new()
		qm.size = Vector2(0.16, 0.16)
		var qmat = StandardMaterial3D.new()
		qmat.albedo_color = Color(_color.r, _color.g, _color.b, 0.7)
		qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		qm.material = qmat
		ps.mesh = qm
		ps.position = Vector3(0, 0.2, 0)
		add_child(ps)
		if Settings.vfx_quality() > 0:
			var l = OmniLight3D.new()
			l.light_color = _color
			l.light_energy = 0.9
			l.omni_range = radius + 3.0
			l.position = Vector3(0, 1.5, 0)
			add_child(l)


func _process(delta):
	if not arena.running:
		return
	age += delta
	if _ext:
		SkillExtE.zone_tick(self, delta)   # E: gravity pull, domain lock, ink sea, collapse at expiry
	if _xf:
		SkillExtF.zone_tick(self, delta)   # F: vortex eject at expiry, slime puddle absorb
	if _xg:
		SkillExtG.zone_tick(self, delta)   # G: gravity collapse, dome registry / tenacity / push, data field root
	if z.get("follow", false) and Unit.valid(caster):
		global_position = Vector3(caster.global_position.x, 0, caster.global_position.z)
	if anchor != null:
		if not Unit.valid(anchor):
			queue_free()
			return
		global_position = Vector3(anchor.global_position.x, 0, anchor.global_position.z)
	if z.get("barrier", "") != "" and Unit.valid(caster):
		_barrier(str(z["barrier"]))
	if age >= duration or (z.get("channel", false) and (not Unit.valid(caster) or caster.stun_left > 0.0 or caster.has_status("silence"))):
		if z.get("channel", false) and is_instance_valid(caster):
			caster.status.erase("channel_root")
		queue_free()
		return
	if _gmat != null:
		_gmat.set_shader_parameter("age", age)
	if _kit_key != "":
		_kit_left -= delta
		if _kit_left <= 0.0:
			_kit_left = _kit_every
			var pos = global_position
			SkillVfx.play(arena, "kit", _color, VfxStyle.decorate({"fxk": _kit_key, "center": pos, "origin": pos, "radius": radius,
				"dir": Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU), "minor": true}, caster, _color))
	elif z.has("pfx"):
		_pfx_left -= delta
		if _pfx_left <= 0.0:
			_pfx_left = z.get("pfx_every", 1.0)
			PixelFx.play(arena, z["pfx"], global_position, {"scale": z.get("pfx_scale", 1.0), "minor": true})
	if _trap:
		for u in Skills.units_in_circle(arena, global_position, radius):
			if u.team != caster.team and u.visible_to(caster) and u.kind in ["hero", "minion", "ranged_minion", "super_minion", "camp", "summon"]:
				_trigger()
				return
		return
	if float(z.get("pull", 0.0)) > 0.0:
		for u in Skills.units_in_circle(arena, global_position, radius):
			if u.team != caster.team and u.kind in ["hero", "minion", "ranged_minion", "super_minion", "summon"]:
				var to_c = global_position - u.global_position
				to_c.y = 0.0
				if to_c.length() > 0.5:
					u.global_position = arena.clamp_point(u.global_position + to_c.normalized() * float(z["pull"]) * delta)
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = tick
		_apply()


## Keeps enemies on their side of the zone edge (heroes, minions, summons; neutral monsters and structures ignore it).
func _barrier(mode):
	var c = Vector3(global_position.x, 0, global_position.z)
	for u in arena.units:
		if u.dead and _jailed.has(u.get_instance_id()):
			_jailed.erase(u.get_instance_id())   # died in the cage: released, a respawn is never pulled back in
		if u.dead or u.team == caster.team or u.team < 0 or not (u.kind in ["hero", "summon"] + Skills.MINION_KINDS):
			continue
		var rel = Vector3(u.global_position.x - c.x, 0, u.global_position.z - c.z)
		var d = rel.length()
		if mode == "out" and d < radius:
			var dir = rel / d if d > 0.05 else Vector3.RIGHT
			u.global_position = arena.clamp_point(c + dir * (radius + 0.05))
		elif mode == "in" and _jailed.has(u.get_instance_id()) and d > radius - 0.3:
			u.global_position = arena.clamp_point(c + rel / maxf(d, 0.01) * (radius - 0.3))


func _apply():
	if not Unit.valid(caster) and not z.get("persist_dead_caster", false):
		pass
	var col = _color
	for u in Skills.units_in_circle(arena, global_position, radius):
		if u.team != caster.team:
			if not _afx.is_empty() and SkillExt.fooled(u, caster) and SkillExt.absorb(u, _afx, power, caster):
				continue   # v4: disguised enemy soaks the ally effect
			if _fx.is_empty() or (not u.visible_to(caster) and not _fx.get("reveal", false)):   # reveal fields find hidden units
				continue
			if _sk.has("pfx_hit") and u.kind == "hero":
				PixelFx.play(arena, _sk["pfx_hit"], u.global_position, {"height": 1.0, "scale": 0.5, "minor": true})
			Skills.apply_enemy_fx(caster, _fx, u, power, {"origin": global_position})
		elif not _afx.is_empty() and (u.kind == "hero" or z.get("ally_all", false)):
			Skills.apply_self_fx(u, _afx, power, caster)


func _trigger():
	var tp = {"center": global_position, "radius": radius, "origin": global_position, "dir": Vector3.FORWARD}
	var tk = Skills.fx_key(caster, _sk) + ".trigger"
	if FxKit.has_recipe(tk):   # the trap hero's own springing look
		tp["fxk"] = tk
		tp = VfxStyle.decorate(tp, caster, _color)
	SkillVfx.play(arena, z.get("trigger_vfx", "nova"), _color, tp)
	if z.has("trigger_pfx") and not tp.has("fxk"):
		PixelFx.play(arena, z["trigger_pfx"], global_position, {"scale": z.get("pfx_scale", 1.0)})
	arena.audio.play("hit_heavy", global_position)
	_apply()
	queue_free()
