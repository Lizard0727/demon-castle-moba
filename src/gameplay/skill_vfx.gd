class_name SkillVfx
extends RefCounted
## Skill visual effects. Style names come from the "vfx" key of each skill in the hero rosters:
## nova, dome, trail, pillar, vortex, slash, beam, aura, heal, prism, veil  (+ engine styles: tele, cc, level, death).
## Ground layers (discs, shockwaves, telegraphs) are shader quads (assets/shaders/fx_ground.gdshader), shields / columns / ribbons use
## fx_shell.gdshader, particles are shared soft billboards. Look is data driven: colours come from the skill's vfx_color, the hero's
## accent / rune count from assets/data/vfx_style.json (VfxStyle). Purely cosmetic; never reads or changes combat state.
## Low effect quality (Settings.vfx_quality() == 0): plain alpha blending instead of additive, no rune layers, no lights, fewer particles.
##
## Example: SkillVfx.play(arena, "nova", Color.RED, {"center": pos, "radius": 3.0, "accent": Color.WHITE})

const MAX_LIGHTS := 5

static var _gshader: Shader = null
static var _sshader: Shader = null
static var _plane: PlaneMesh = null
static var _hemi: SphereMesh = null
static var _column: CylinderMesh = null
static var _glow_tex: GradientTexture2D = null
static var _ramp: Gradient = null
static var _shrink: Curve = null
static var _pq_add: QuadMesh = null
static var _pq_mix: QuadMesh = null
static var _arc_wide: ArrayMesh = null
static var _arc_core: ArrayMesh = null
static var live_lights := 0
static var _ghost_mesh: CapsuleMesh = null


## p keys: origin (caster pos), dir (unit Vector3), center, radius, from, to, width, accent (Color), runes (int), dur / shape / half / length (tele),
## kind (cc), amount (death/level scale).
static func play(arena, style, color, p):
	if arena.net_tap.is_valid():   # host: mirror this effect to online clients
		arena.net_tap.call("svfx", style, color, p)
	if p.get("minor", false) and Settings.vfx_quality() == 0:
		return
	if arena.has_method("fx_hidden"):
		var fp = p.get("center", p.get("origin", p.get("from", null)))
		if fp != null and arena.fx_hidden(fp) and not (p.has("to") and not arena.fx_hidden(p["to"])):
			return
	var acc: Color = p["accent"] if p.has("accent") and p["accent"] is Color else color.lightened(0.35)
	if p.has("fxk") and FxKit.play(arena, str(p["fxk"]), color, acc, p):   # this skill has its own hand-made recipe (src/gameplay/fx_kit.gd)
		Juice.on_vfx(arena, str(style), color, p)
		if not FxKit.is_overlay(str(p["fxk"])):   # "overlay" recipes add to a hero's own special style instead of replacing it
			return
	match style:
		"nova":
			_nova(arena, color, acc, p["center"], p["radius"], int(p.get("runes", 6)))
		"dome":
			_dome(arena, color, acc, p["center"], p["radius"], int(p.get("runes", 6)))
		"trail":
			_trail(arena, color, acc, p["from"], p["to"])
		"pillar":
			_pillar(arena, color, acc, p["center"], p["radius"], int(p.get("runes", 6)))
		"vortex":
			_vortex(arena, color, acc, p["center"], p["radius"], int(p.get("runes", 8)))
		"slash":
			_slash(arena, color, acc, p["origin"], p["dir"], p["center"], p["radius"])
		"beam":
			_beam(arena, color, acc, p["from"], p["to"], p.get("width", 1.0))
		"aura":
			_aura(arena, color, acc, p["origin"])
		"heal":
			_heal(arena, color, acc, p["center"], p["radius"])
		"prism":
			_prism(arena, color, acc, p["center"], p["radius"], int(p.get("runes", 3)))
		"veil":
			_veil(arena, color, acc, p["center"], p["radius"])
		"tele":
			_tele(arena, color, acc, p)
		"spark":
			_spark(arena, color, p["center"], p.get("core", Color.WHITE), float(p.get("amount", 1.0)))
		"cc":
			_cc(arena, color, p["center"], str(p.get("kind", "stun")))
		"level":
			_level(arena, color, acc, p["center"], float(p.get("amount", 1.0)))
		"death":
			_death(arena, color, acc, p["center"], float(p.get("amount", 1.0)))
		"form_burst", "lightning", "crescent", "bell", "slam", "wave", "altar", "skyfall":   # v5 styles (SkillForm.vfx)
			SkillForm.vfx(arena, style, color, acc, p)
		_:
			if not VfxExtE.play(arena, str(style), color, acc, p) and not VfxExtG.play(arena, str(style), color, acc, p):   # batch-E (star / ink), NEXUS g_* styles
				_nova(arena, color, acc, p["center"], p["radius"], 6)
	Juice.on_vfx(arena, str(style), color, p)   # extra impact layers (sweep arcs, slams, impact sounds), src/gameplay/juice.gd


## Small spark burst on a unit that was hit by a skill. `edge` / `core` override the tint (damage type colours, see VfxStyle.impact).
static func hit_spark(arena, color, pos, core = null):
	var c: Color = color if core == null else core
	_particles(arena, pos + Vector3(0, 1.0, 0), c, 9, 0.35, {"speed": 4.2, "size": 0.2, "gravity": Vector3(0, -7, 0), "spread": 180.0, "glow": 0.4})


# ------------------------------------------------------------------------------ shared resources

static func acc_of(c: Color) -> Color:
	return c.lightened(0.3)


static func _glow() -> float:
	return 1.0 if Settings.vfx_quality() >= 1 else 0.0


static func _lowq() -> float:
	return 1.0 if Settings.vfx_quality() == 0 else 0.0


static func _res() -> void:
	if _gshader != null:
		return
	_gshader = load("res://assets/shaders/fx_ground.gdshader")
	_sshader = load("res://assets/shaders/fx_shell.gdshader")
	_plane = PlaneMesh.new()
	_plane.size = Vector2(2, 2)
	_hemi = SphereMesh.new()
	_hemi.radius = 1.0
	_hemi.height = 1.0
	_hemi.is_hemisphere = true
	_hemi.radial_segments = 24
	_hemi.rings = 10
	_column = CylinderMesh.new()
	_column.top_radius = 0.7
	_column.bottom_radius = 1.0
	_column.height = 1.0
	_column.radial_segments = 14
	_column.rings = 1
	_glow_tex = GradientTexture2D.new()
	var g = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.55))
	_glow_tex.gradient = g
	_glow_tex.fill = GradientTexture2D.FILL_RADIAL
	_glow_tex.fill_from = Vector2(0.5, 0.5)
	_glow_tex.fill_to = Vector2(1.0, 0.5)
	_glow_tex.width = 64
	_glow_tex.height = 64
	_ramp = Gradient.new()
	_ramp.set_color(0, Color(1, 1, 1, 1))
	_ramp.set_color(1, Color(1, 1, 1, 0))
	_ramp.add_point(0.5, Color(1, 1, 1, 0.8))
	_shrink = Curve.new()
	_shrink.add_point(Vector2(0, 1.0))
	_shrink.add_point(Vector2(1, 0.15))
	for add in [true, false]:
		var q = QuadMesh.new()
		q.size = Vector2(1, 1)
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _glow_tex
		m.disable_receive_shadows = true
		m.no_depth_test = false
		q.material = m
		if add:
			_pq_add = q
		else:
			_pq_mix = q


## 0 for radius <= 3, 1 for radius >= 6: large zones lose their fill and keep a bright rim, so they never hide the units standing in them.
static func _big_k(radius: float) -> float:
	return clampf((radius - 3.0) / 3.0, 0.0, 1.0)


## Disc fill multiplier (shader `body`): telegraph fills keep full strength, big zones drop to ~30 %.
static func big_body(radius: float, telegraph: bool) -> float:
	return 1.0 if telegraph else 1.0 - 0.78 * _big_k(radius)


static func _dec_ground(_n = null) -> void:
	VfxStyle.live_ground = maxi(0, VfxStyle.live_ground - 1)


static func _dec_light(_n = null) -> void:
	live_lights = maxi(0, live_lights - 1)


## Ground shader quad. o: mode (0 disc, 1 shockwave, 2 cone, 3 line), life, alpha, soft, rim, runes, spin, pulse, fill_time (telegraph fill-up
## seconds; omit for a plain disc), y, yaw, sx / sz (scale, default radius), half_angle, r0, prio.
static func _ground(arena, center: Vector3, radius: float, color: Color, accent: Color, o: Dictionary):
	if VfxStyle.live_ground >= int(VfxStyle.cap("max_live_ground", 28)):
		return null
	if o.get("deco", false) and (Settings.vfx_quality() == 0 or radius > 5.0):
		return null   # decorative fill layers: skipped on low effects and on big zones (the zone layer already draws the rim)   # low effects: decorative rune discs are skipped, only the shockwave ring / essential layers draw
	_res()
	var m = MeshInstance3D.new()
	m.mesh = _plane
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat = ShaderMaterial.new()
	mat.shader = _gshader
	mat.render_priority = int(o.get("prio", -3))
	var life = float(o.get("life", 0.6))
	var low = _lowq()
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("mode", int(o.get("mode", 0)))
	mat.set_shader_parameter("life", life)
	mat.set_shader_parameter("fade", float(o.get("fade", minf(0.35, life * 0.6))))
	mat.set_shader_parameter("alpha", float(o.get("alpha", 0.6)) * (1.0 + 0.25 * low))
	mat.set_shader_parameter("glow", _glow())
	mat.set_shader_parameter("body", big_body(radius, float(o.get("fill_time", 0.0)) > 0.0))
	mat.set_shader_parameter("runek", 1.0 - 0.45 * _big_k(radius))
	mat.set_shader_parameter("soft", float(o.get("soft", 0.18)))
	mat.set_shader_parameter("rim", float(o.get("rim", 0.07)))
	mat.set_shader_parameter("runes", float(o.get("runes", 6)))
	mat.set_shader_parameter("spin", float(o.get("spin", 0.35)))
	mat.set_shader_parameter("pulse", float(o.get("pulse", 3.0)))
	mat.set_shader_parameter("half_angle", float(o.get("half_angle", 0.8)))
	mat.set_shader_parameter("r0", float(o.get("r0", 0.15)))
	mat.set_shader_parameter("lowq", low)
	mat.set_shader_parameter("age", 0.0)
	var ft = float(o.get("fill_time", 0.0))
	mat.set_shader_parameter("fill", 0.0 if ft > 0.0 else 1.0)
	m.material_override = mat
	m.position = Vector3(center.x, float(o.get("y", 0.1)), center.z)
	m.scale = Vector3(float(o.get("sx", radius)), 1.0, float(o.get("sz", radius)))
	m.rotation.y = float(o.get("yaw", 0.0))
	arena.add_child(m)
	VfxStyle.live_ground += 1
	m.tree_exited.connect(_dec_ground)
	var tw = arena.create_tween()
	tw.tween_property(mat, "shader_parameter/age", life, life)
	if ft > 0.0:
		tw.parallel().tween_property(mat, "shader_parameter/fill", 1.0, ft)
	tw.tween_callback(m.queue_free)
	return m


## Shell shader mesh (dome / column / ribbon). o: mode, life, alpha, y, sx/sy/sz, yaw, head.
static func _shell(arena, mesh: Mesh, pos: Vector3, scale: Vector3, color: Color, accent: Color, o: Dictionary):
	if VfxStyle.live_ground >= int(VfxStyle.cap("max_live_ground", 28)):
		return null
	_res()
	var m = MeshInstance3D.new()
	m.mesh = mesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat = ShaderMaterial.new()
	mat.shader = _sshader
	mat.render_priority = int(o.get("prio", -2))
	var life = float(o.get("life", 0.6))
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("mode", int(o.get("mode", 0)))
	mat.set_shader_parameter("life", life)
	mat.set_shader_parameter("fade", float(o.get("fade", minf(0.4, life * 0.6))))
	mat.set_shader_parameter("alpha", float(o.get("alpha", 0.6)) * (1.0 + 0.2 * _lowq()))
	mat.set_shader_parameter("glow", _glow())
	mat.set_shader_parameter("lowq", _lowq())
	mat.set_shader_parameter("head", float(o.get("head", 1.0)))
	mat.set_shader_parameter("age", 0.0)
	m.material_override = mat
	m.position = pos
	m.scale = scale
	m.rotation.y = float(o.get("yaw", 0.0))
	arena.add_child(m)
	VfxStyle.live_ground += 1
	m.tree_exited.connect(_dec_ground)
	var tw = arena.create_tween()
	tw.tween_property(mat, "shader_parameter/age", life, life)
	tw.tween_callback(m.queue_free)
	return m


## Soft billboard particle burst / stream. o: speed, size, spread, gravity, radial (accel), orbit, emit_radius (sphere), dir, one_shot spread,
## explosiveness, glow (0..1 how additive-heavy: 1 = additive quads), box (Vector3 extents).
static func _particles(arena, pos: Vector3, color: Color, amount: int, life: float, o: Dictionary):
	var scale_q = Settings.vfx_scale()
	var n = maxi(3, int(amount * scale_q * (0.6 if Settings.vfx_quality() == 0 else 1.0)))
	n = mini(n, int(VfxStyle.cap("burst_amount_max", 48)))
	if VfxStyle.live_particles + n > int(VfxStyle.cap("max_live_particles", 420)):
		return null
	_res()
	var ps = CPUParticles3D.new()
	ps.one_shot = true
	ps.emitting = true
	ps.amount = n
	ps.lifetime = life
	ps.explosiveness = float(o.get("explosiveness", 0.95))
	ps.direction = o.get("dir", Vector3(0, 1, 0))
	ps.spread = float(o.get("spread", 180.0))
	var sp = float(o.get("speed", 3.0))
	ps.initial_velocity_min = sp * 0.35
	ps.initial_velocity_max = sp
	ps.gravity = o.get("gravity", Vector3.ZERO)
	if o.has("radial"):
		ps.radial_accel_min = float(o["radial"]) * 0.8
		ps.radial_accel_max = float(o["radial"]) * 1.2
	if o.has("orbit"):
		ps.orbit_velocity_min = float(o["orbit"]) * 0.8
		ps.orbit_velocity_max = float(o["orbit"]) * 1.2
	if o.has("emit_radius"):
		ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		ps.emission_sphere_radius = float(o["emit_radius"])
	elif o.has("box"):
		ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		ps.emission_box_extents = o["box"]
	var size = float(o.get("size", 0.2))
	ps.scale_amount_min = size * 0.6
	ps.scale_amount_max = size * 1.3
	ps.scale_amount_curve = _shrink
	ps.color = Color(color.r, color.g, color.b, 0.75)
	ps.color_ramp = _ramp
	ps.mesh = _pq_add if Settings.vfx_quality() >= 1 else _pq_mix
	ps.position = pos
	arena.add_child(ps)
	VfxStyle.live_particles += n
	ps.tree_exited.connect(VfxStyle.release_particles.bind(n))
	arena.get_tree().create_timer(life + 0.25).timeout.connect(ps.queue_free)
	return ps


static func _flash_light(arena, color, pos, energy, dur):
	if Settings.vfx_quality() == 0 or live_lights >= MAX_LIGHTS:
		return   # low effects: no dynamic flash lights (each OmniLight3D costs a lighting pass on mobile GPUs)
	var l = OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy * 0.4   # strong flashes wash the lit floor out into white blobs
	l.omni_range = 6.5
	l.position = pos + Vector3(0, 1.5, 0)
	arena.add_child(l)
	live_lights += 1
	l.tree_exited.connect(_dec_light)
	var tw = arena.create_tween()
	tw.tween_property(l, "light_energy", 0.0, dur)
	tw.tween_callback(l.queue_free)


## Small tinted billboard glow (muzzle / impact flare): scales in from 40 %, fades out quickly. Cheap one-quad effect, own material for the tint.
static func _flare(arena, pos: Vector3, color: Color, size: float, dur: float):
	_res()
	var mi = MeshInstance3D.new()
	mi.mesh = _pq_add if Settings.vfx_quality() >= 1 else _pq_mix
	var mat = glow_material(color.lerp(Color.WHITE, 0.25), 0.55)   # a hint of white in the core only, the rest keeps the damage / hero tint
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * size * 0.4
	arena.add_child(mi)
	var tw = arena.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * size, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, dur).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	return mi


## Persistent ground layer for a lingering SkillZone: added to `parent`, returns its ShaderMaterial; the zone writes `age` each frame
## (shader fades the last 0.5 s of `life`). Traps are fainter and rune-less.
static func zone_layer(parent: Node3D, radius: float, color: Color, accent: Color, life: float, trap: bool, runes: int) -> ShaderMaterial:
	_res()
	var m = MeshInstance3D.new()
	m.mesh = _plane
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat = ShaderMaterial.new()
	mat.shader = _gshader
	mat.render_priority = -4
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("mode", 0)
	mat.set_shader_parameter("life", life)
	mat.set_shader_parameter("fade", 0.5)
	mat.set_shader_parameter("alpha", (0.3 if trap else 0.5) * (1.0 + 0.25 * _lowq()))
	mat.set_shader_parameter("glow", _glow())
	mat.set_shader_parameter("body", big_body(radius, false))
	mat.set_shader_parameter("runek", 1.0 - 0.5 * _big_k(radius))
	mat.set_shader_parameter("soft", 0.22)
	mat.set_shader_parameter("rim", 0.06)
	mat.set_shader_parameter("runes", 0.0 if trap else float(runes))
	mat.set_shader_parameter("spin", 0.3)
	mat.set_shader_parameter("pulse", 1.5)
	mat.set_shader_parameter("lowq", _lowq())
	mat.set_shader_parameter("age", 0.0)
	m.material_override = mat
	m.scale = Vector3(radius, 1.0, radius)
	m.position = Vector3(0, 0.07, 0)
	parent.add_child(m)
	return mat


## Billboard glow head material (own instance so it can be tinted): used by projectiles.
static func glow_material(color: Color, alpha: float = 1.0) -> StandardMaterial3D:
	_res()
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if Settings.vfx_quality() >= 1 else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = _glow_tex
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	return m


## Continuous world-space soft trail emitter (add it to a moving node). Capped amount, shrinking + fading particles.
static func trail_emitter(color: Color, size: float, amount: int, life: float) -> CPUParticles3D:
	_res()
	var ps = CPUParticles3D.new()
	ps.amount = maxi(4, int(amount * Settings.vfx_scale()))
	ps.lifetime = life
	ps.local_coords = false
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = size * 0.5
	ps.gravity = Vector3.ZERO
	ps.initial_velocity_min = 0.1
	ps.initial_velocity_max = 0.6
	ps.scale_amount_min = size * 0.9
	ps.scale_amount_max = size * 1.6
	ps.scale_amount_curve = _shrink
	ps.color = color
	ps.color_ramp = _ramp
	ps.mesh = _pq_add if Settings.vfx_quality() >= 1 else _pq_mix
	return ps


## Basic-attack impact sparks on a hero (damage-type tint, see CombatFx.impact).
static func _spark(arena, edge, center, core, amount):
	var c0 = Vector3(center.x, 0, center.z)   # hand-made streaks + a four-point glint (FxKit "_impact"); round glow dots bloomed into a white ball
	if FxKit.play(arena, "_impact_big" if amount > 1.2 else "_impact", edge, core, {"center": c0, "origin": c0, "radius": 1.0, "dir": Vector3.FORWARD, "from": c0, "to": c0}):
		return
	var pos = Vector3(center.x, 1.1, center.z)
	_particles(arena, pos, edge, int(9 * amount), 0.3, {"speed": 4.5 * amount, "size": 0.2, "gravity": Vector3(0, -8, 0)})
	_particles(arena, pos, core, int(4 * amount), 0.2, {"speed": 2.0, "size": 0.26})


## Melee swing arc used by CombatFx (one arc + core line, plus a lagging afterimage on medium/high).
static func swipe(arena, pos: Vector3, yaw: float, r: float, color: Color, acc: Color, flip: float) -> void:
	_res()
	var sweep = 1.5 * flip
	_arc_swipe(arena, pos, yaw, r, color, false, 0.0, -sweep * 0.5, sweep, 0.16, 0.8)
	_arc_swipe(arena, pos, yaw, r * 1.03, acc.lerp(Color.WHITE, 0.5), true, 0.0, -sweep * 0.5, sweep, 0.15, 0.9)
	if Settings.vfx_quality() >= 1:
		_arc_swipe(arena, pos, yaw, r * 0.95, color, false, 0.035, -sweep * 0.5, sweep, 0.16, 0.4)


## Thin tracer for ranged basic attacks: fast ribbon + muzzle flare + impact flare (colour = hero / tower colour).
static func tracer(arena, from: Vector3, to: Vector3, color: Color) -> void:
	_res()
	var mid = (from + to) * 0.5
	var yaw = atan2(to.x - from.x, to.z - from.z)
	var len = from.distance_to(to)
	_shell(arena, _plane, mid, Vector3(0.22, 1.0, len * 0.5), color, color.lightened(0.4), {"mode": 2, "life": 0.14, "alpha": 1.0, "yaw": yaw, "head": 1.0, "fade": 0.1, "prio": 2})
	_flare(arena, from, color, 0.55, 0.09)
	if Settings.vfx_quality() >= 1:
		_flare(arena, to, color.lerp(acc_of(color), 0.4), 0.45, 0.09)


# ------------------------------------------------------------------------------ styles

static func _nova(arena, color, acc, center, radius, runes):
	_ground(arena, center, radius, color, acc, {"mode": 1, "life": 0.5, "alpha": 0.6, "r0": 0.12, "y": 0.14})
	_ground(arena, center, radius, color, acc, {"mode": 0, "life": 0.6, "alpha": 0.26, "runes": runes, "spin": 0.5, "soft": 0.3, "y": 0.1, "deco": true})
	_particles(arena, center + Vector3(0, 0.4, 0), color.lerp(acc, 0.35), 26, 0.5, {"speed": 0.2, "radial": radius * 4.0, "spread": 90.0, "size": 0.15})
	_flash_light(arena, color, center, 2.0, 0.35)


static func _dome(arena, color, acc, center, radius, runes):
	_res()
	var shell = _shell(arena, _hemi, Vector3(center.x, 0.0, center.z), Vector3.ONE * radius * 0.3, color, acc, {"mode": 0, "life": 1.0, "alpha": 0.4 - 0.16 * _big_k(radius), "fade": 0.5})
	if shell != null:
		var tw = arena.create_tween()
		tw.tween_property(shell, "scale", Vector3.ONE * radius, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	_ground(arena, center, radius, color, acc, {"mode": 0, "life": 1.0, "alpha": 0.2, "runes": runes, "spin": 0.25, "soft": 0.22, "fade": 0.5, "y": 0.09, "deco": true})
	_ground(arena, center, radius, color, acc, {"mode": 1, "life": 0.5, "alpha": 0.8, "r0": 0.3, "y": 0.13})
	_flash_light(arena, color, center, 1.5, 0.5)


static func _trail(arena, color, acc, a, b):
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var len = d.length()
	if len < 0.1:
		return
	var mid = (a + b) * 0.5
	var yaw = atan2(d.x, d.z)
	_res()
	_shell(arena, _plane, Vector3(mid.x, 0.35, mid.z), Vector3(0.95, 1.0, len * 0.5), color, acc, {"mode": 2, "life": 0.5, "alpha": 0.95, "yaw": yaw, "head": 1.0, "fade": 0.4})
	_shell(arena, _plane, Vector3(mid.x, 0.75, mid.z), Vector3(0.5, 1.0, len * 0.5), color, acc, {"mode": 2, "life": 0.4, "alpha": 0.6, "yaw": yaw, "head": 1.0, "fade": 0.3})
	_particles(arena, Vector3(mid.x, 0.9, mid.z), color.lerp(acc, 0.4), int(len * 3.0 + 8.0), 0.55, {"box": Vector3(0.25, 0.5, len * 0.5), "dir": Vector3(0, 1, 0), "spread": 30.0, "speed": 1.2, "size": 0.3, "explosiveness": 0.7})
	_afterimages(arena, a, b, yaw, color, acc)
	_ground(arena, b, 1.8, color, acc, {"mode": 1, "life": 0.4, "alpha": 0.8, "r0": 0.2, "y": 0.14})
	_ground(arena, a, 1.2, color, acc, {"mode": 1, "life": 0.35, "alpha": 0.5, "r0": 0.3, "y": 0.13})


## Dash / blink afterimages: translucent body silhouettes left along the path that fade one after another (distinct from the ribbon).
static func _afterimages(arena, a: Vector3, b: Vector3, yaw: float, color: Color, acc: Color) -> void:
	_res()
	var n = 4 if Settings.vfx_quality() >= 2 else (2 if Settings.vfx_quality() == 1 else 0)
	if n == 0:
		return
	if _ghost_mesh == null:
		_ghost_mesh = CapsuleMesh.new()
		_ghost_mesh.radius = 0.42
		_ghost_mesh.height = 1.9
		_ghost_mesh.radial_segments = 8
		_ghost_mesh.rings = 3
	var tint = color.lerp(acc, 0.5)
	for i in n:
		var k = (float(i) + 0.5) / n
		var m = MeshInstance3D.new()
		m.mesh = _ghost_mesh
		var mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.0)
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var p = a.lerp(b, k)
		m.position = Vector3(p.x, 1.0, p.z)
		m.rotation.y = yaw
		arena.add_child(m)
		var tw = arena.create_tween()
		tw.tween_interval(0.04 * i)
		tw.tween_property(mat, "albedo_color:a", 0.38 - 0.05 * i, 0.04)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.32)
		tw.parallel().tween_property(m, "scale", Vector3(0.6, 1.0, 1.15), 0.36)
		tw.tween_callback(m.queue_free)


static func _pillar(arena, color, acc, center, radius, runes):
	_res()
	var col = _shell(arena, _column, Vector3(center.x, 6.0, center.z), Vector3(1.0, 12.0, 1.0), color, acc, {"mode": 1, "life": 0.9, "alpha": 0.85, "fade": 0.6, "prio": -1})
	if col != null:
		var tw = arena.create_tween()
		tw.tween_property(col, "scale", Vector3(0.25, 12.0, 0.25), 0.9).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_nova(arena, color, acc, center, radius, runes)
	_particles(arena, center + Vector3(0, 0.2, 0), acc, 22, 0.9, {"emit_radius": maxf(radius * 0.5, 0.6), "dir": Vector3(0, 1, 0), "spread": 8.0, "speed": 5.5, "size": 0.2, "explosiveness": 0.2})
	_flash_light(arena, color, center, 3.0, 0.9)


static func _vortex(arena, color, acc, center, radius, runes):
	_ground(arena, center, radius, color.darkened(0.2), acc, {"mode": 0, "life": 0.9, "alpha": 0.5, "runes": runes, "spin": 1.3, "soft": 0.3, "pulse": 5.0, "y": 0.1})
	_ground(arena, center, radius, color, acc, {"mode": 1, "life": 0.7, "alpha": 0.7, "r0": 0.2, "y": 0.13})
	_particles(arena, center + Vector3(0, 0.3, 0), color.lerp(acc, 0.3), 44, 0.8, {"emit_radius": radius * 0.9, "dir": Vector3(0, 1, 0), "spread": 20.0, "speed": 2.5, "orbit": 1.6, "radial": -radius * 2.5, "size": 0.2, "explosiveness": 0.2})
	_flash_light(arena, color, center, 1.8, 0.7)


## Prism (batch D, 廷达罗斯 W): a faceted field - three thin light blades forming a rotating triangle over a soft rune disc.
static func _prism(arena, color, acc, center, radius, runes):
	_res()
	_ground(arena, center, radius, color, acc, {"mode": 0, "life": 0.9, "alpha": 0.32, "runes": maxi(runes, 3), "spin": 0.9, "soft": 0.25, "y": 0.1, "deco": true})
	_ground(arena, center, radius, color, acc, {"mode": 1, "life": 0.5, "alpha": 0.7, "r0": 0.2, "y": 0.14})
	var n = 3 if Settings.vfx_quality() >= 1 else 0
	for i in n:
		var a = TAU * float(i) / 3.0
		var mid = center + Vector3(cos(a), 0, sin(a)) * radius * 0.5
		var blade = _shell(arena, _plane, Vector3(mid.x, 0.9, mid.z), Vector3(0.18, 1.0, radius * 0.87), color.lerp(acc, 0.4), acc,
			{"mode": 2, "life": 0.8, "alpha": 0.85, "yaw": a + PI * 0.5, "head": 0.5, "fade": 0.5})
		if blade != null:
			var tw = arena.create_tween()
			tw.tween_property(blade, "rotation:y", blade.rotation.y + 0.9, 0.8)
	_particles(arena, center + Vector3(0, 0.6, 0), acc, 18, 0.7, {"emit_radius": radius * 0.6, "dir": Vector3(0, 1, 0), "spread": 25.0, "speed": 1.6, "size": 0.14, "explosiveness": 0.6})
	_flash_light(arena, color, center, 1.6, 0.4)


## Veil (batch D, 哈斯塔 disguise / R): a falling theatre curtain - dark column shell collapsing inward + drifting motes.
static func _veil(arena, color, acc, center, radius):
	_res()
	var col = _shell(arena, _column, Vector3(center.x, 1.4, center.z), Vector3(radius, 2.8, radius), color.darkened(0.45), acc, {"mode": 1, "life": 0.7, "alpha": 0.55, "fade": 0.5, "prio": -1})
	if col != null:
		var tw = arena.create_tween()
		tw.tween_property(col, "scale", Vector3(radius * 0.2, 3.2, radius * 0.2), 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_ground(arena, center, radius * 1.4, color, acc, {"mode": 1, "life": 0.5, "alpha": 0.6, "r0": 0.3, "y": 0.13})
	_particles(arena, center + Vector3(0, 2.2, 0), color.lerp(acc, 0.5), 20, 0.8, {"emit_radius": radius, "dir": Vector3(0, -1, 0), "spread": 15.0, "speed": 1.8, "size": 0.18, "explosiveness": 0.4})


static func _arc(core: bool):
	if core and _arc_core != null:
		return _arc_core
	if not core and _arc_wide != null:
		return _arc_wide
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var steps = 20
	for i in range(steps + 1):
		var k = float(i) / steps
		var ang = lerpf(-1.15, 1.15, k)
		var taper = sin(PI * k)
		taper = pow(taper, 0.7)
		var inner = 1.0 - (0.5 if not core else 0.12) * taper
		st.set_color(Color(1, 1, 1, 0.0))
		st.add_vertex(Vector3(sin(ang) * inner, 0, cos(ang) * inner))
		st.set_color(Color(1, 1, 1, 0.2 + 0.8 * taper))
		st.add_vertex(Vector3(sin(ang), 0, cos(ang)))
	var mesh = st.commit()
	if core:
		_arc_core = mesh
	else:
		_arc_wide = mesh
	return mesh


static func _arc_mat(color, alpha):
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if Settings.vfx_quality() >= 1 else BaseMaterial3D.BLEND_MODE_MIX
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	return m


## One sweeping arc mesh with the given tint (shared cached mesh, own material + tween).
static func _arc_swipe(arena, pos: Vector3, yaw: float, r_out: float, color: Color, core: bool, delay: float, a0: float, sweep: float, dur: float, alpha: float):
	var mat = _arc_mat(color, 0.0)
	var m = MeshInstance3D.new()
	m.mesh = _arc(core)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.rotation.y = yaw + a0
	m.scale = Vector3(r_out * 0.62, 1.0, r_out * 0.62)
	arena.add_child(m)
	var tw = arena.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(mat, "albedo_color:a", alpha, 0.03)
	tw.parallel().tween_property(m, "scale", Vector3(r_out, 1.0, r_out), dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(m, "rotation:y", yaw + a0 - sweep, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, dur * 0.8).set_delay(dur * 0.2)
	tw.tween_callback(m.queue_free)


static func _slash(arena, color, acc, origin, dir, center, radius):
	_res()
	var r_out = maxf(radius, 1.6)
	var yaw = atan2(dir.x, dir.z)
	var base = origin + dir * (r_out * 0.35)
	if center.distance_to(origin) > 0.5:
		base = center - dir * (r_out * 0.6)
	var pos = Vector3(base.x, 1.0, base.z)
	# main arc, a hot core line and two lagging afterimages (the "trail")
	_arc_swipe(arena, pos, yaw, r_out, color, false, 0.0, 0.0, 0.9, 0.24, 0.85)
	_arc_swipe(arena, pos, yaw, r_out * 1.02, acc.lerp(Color.WHITE, 0.5), true, 0.0, 0.0, 0.9, 0.22, 0.95)
	if Settings.vfx_quality() >= 1:
		_arc_swipe(arena, pos, yaw, r_out * 0.96, color, false, 0.045, 0.0, 0.9, 0.24, 0.5)
		_arc_swipe(arena, pos, yaw, r_out * 0.92, color, false, 0.09, 0.0, 0.9, 0.24, 0.28)
	_particles(arena, Vector3(center.x, 0.8, center.z), acc, 14, 0.35, {"speed": 5.0, "gravity": Vector3(0, -8, 0), "size": 0.18})
	_ground(arena, Vector3(center.x, 0, center.z), maxf(radius * 0.7, 1.0), color, acc, {"mode": 1, "life": 0.3, "alpha": 0.5, "r0": 0.3, "y": 0.12})


static func _beam(arena, color, acc, a, b, width):
	var from = Vector3(a.x, 1.2, a.z)
	var to = Vector3(b.x, 1.2, b.z)
	var length = from.distance_to(to)
	if length < 0.05:
		return
	var th = clampf(width * 0.3, 0.15, 1.2)
	var mid = (from + to) * 0.5
	var yaw = atan2(to.x - from.x, to.z - from.z)
	_res()
	var rb = _shell(arena, _plane, mid, Vector3(th * 1.5, 1.0, length * 0.5), color, acc, {"mode": 2, "life": 0.32, "alpha": 1.0, "yaw": yaw, "head": 0.0, "fade": 0.28, "prio": 2})
	if rb != null:
		var tw = arena.create_tween()
		tw.tween_property(rb, "scale", Vector3(th * 0.3, 1.0, length * 0.5), 0.32).set_ease(Tween.EASE_IN)
	_particles(arena, from, color.lerp(acc, 0.4), 8, 0.25, {"speed": 3.0, "size": 0.13})
	_particles(arena, to, color.lerp(acc, 0.4), 10, 0.3, {"speed": 4.0, "gravity": Vector3(0, -4, 0), "size": 0.14})
	_ground(arena, to, 1.4, color, acc, {"mode": 1, "life": 0.3, "alpha": 0.7, "r0": 0.2, "y": 0.14})
	_flash_light(arena, color, to, 1.5, 0.3)


static func _aura(arena, color, acc, origin):
	_particles(arena, Vector3(origin.x, 0.2, origin.z), color.lerp(acc, 0.5), 26, 0.9, {"emit_radius": 0.9, "dir": Vector3(0, 1, 0), "spread": 12.0, "speed": 3.0, "size": 0.2, "explosiveness": 0.3})
	_ground(arena, origin, 1.9, color, acc, {"mode": 1, "life": 0.55, "alpha": 0.85, "r0": 0.25, "y": 0.13})
	_ground(arena, origin, 1.5, color, acc, {"mode": 0, "life": 0.7, "alpha": 0.35, "runes": 6, "spin": 0.8, "soft": 0.35, "y": 0.1, "deco": true})
	_flash_light(arena, color, origin, 1.2, 0.5)


static func _heal(arena, color, acc, center, radius):
	var soft_col = color.lerp(Color(0.8, 1.0, 0.85), 0.35)
	_ground(arena, center, radius, soft_col, acc, {"mode": 0, "life": 0.9, "alpha": 0.4, "runes": 0, "soft": 0.5, "rim": 0.04, "pulse": 2.0, "y": 0.09})
	_ground(arena, center, radius, soft_col, acc, {"mode": 1, "life": 0.7, "alpha": 0.6, "r0": 0.3, "y": 0.12})
	_particles(arena, Vector3(center.x, 0.1, center.z), soft_col.lightened(0.3), 30, 1.1, {"emit_radius": maxf(radius * 0.8, 0.5), "dir": Vector3(0, 1, 0), "spread": 8.0, "speed": 2.2, "gravity": Vector3(0, 0.6, 0), "size": 0.16, "explosiveness": 0.15})
	_flash_light(arena, color, center, 1.3, 0.6)


## Cast-time telegraph that fills up over `dur` (p.shape circle | cone | line). Fades right after the fill completes.
static func _tele(arena, color, acc, p):
	var dur = maxf(float(p.get("dur", 0.6)), 0.1)
	var shape = str(p.get("shape", "circle"))
	var c: Vector3 = p["center"]
	var radius = float(p.get("radius", 2.0))
	var col = color.lerp(Color(1.0, 0.35, 0.3), 0.45)   # warning tint
	match shape:
		"cone":
			var dir: Vector3 = p.get("dir", Vector3.FORWARD)
			var origin: Vector3 = p.get("origin", c)
			_ground(arena, origin, radius, col, acc, {"mode": 2, "life": dur + 0.12, "fill_time": dur, "alpha": 0.9, "half_angle": deg_to_rad(float(p.get("half", 45.0))), "yaw": atan2(dir.x, dir.z), "y": 0.08, "fade": 0.1, "prio": -4})
		"line":
			var from: Vector3 = p["from"]
			var to: Vector3 = p["to"]
			var d = to - from
			d.y = 0.0
			var len = d.length()
			if len > 0.1:
				var mid = (from + to) * 0.5
				_ground(arena, mid, 1.0, col, acc, {"mode": 3, "life": dur + 0.12, "fill_time": dur, "alpha": 0.9, "sx": float(p.get("width", 1.0)) * 0.5, "sz": len * 0.5, "yaw": atan2(d.x, d.z), "y": 0.08, "fade": 0.1, "prio": -4})
		_:
			_ground(arena, c, radius, col, acc, {"mode": 0, "life": dur + 0.12, "fill_time": dur, "alpha": 0.9, "runes": 8, "spin": 0.6, "soft": 0.12, "y": 0.08, "fade": 0.1, "prio": -4})


## Crowd-control / mark application cue under a unit: root = green thorn ring, slow = frost, stun = gold, silence = violet, fear = dark, mark = red reticle.
static func _cc(arena, color, center, kind):
	var col = color
	var acc = Color.WHITE
	var runes = 8
	var r = 1.1
	match kind:
		"root":
			col = Color(0.35, 0.85, 0.3)
			acc = Color(0.8, 1.0, 0.6)
			runes = 14
			_particles(arena, Vector3(center.x, 0.1, center.z), col, 10, 0.45, {"emit_radius": 0.7, "dir": Vector3(0, 1, 0), "spread": 20.0, "speed": 3.0, "size": 0.16, "explosiveness": 0.9})
		"slow":
			col = Color(0.55, 0.85, 1.0)
			acc = Color(0.9, 1.0, 1.0)
			runes = 6
			_particles(arena, Vector3(center.x, 1.4, center.z), col, 12, 0.8, {"emit_radius": 0.7, "dir": Vector3(0, -1, 0), "spread": 25.0, "speed": 0.8, "gravity": Vector3(0, -1.4, 0), "size": 0.13, "explosiveness": 0.4})
		"silence":
			col = Color(0.7, 0.45, 1.0)
			acc = Color(1.0, 0.8, 1.0)
			runes = 4
		"fear":
			col = Color(0.5, 0.25, 0.7)
			acc = Color(0.9, 0.6, 1.0)
			runes = 5
		"mark":
			col = Color(1.0, 0.3, 0.3)
			acc = Color(1.0, 0.85, 0.7)
			runes = 4
			r = 1.3
		_:
			col = Color(1.0, 0.85, 0.3)
			acc = Color(1.0, 1.0, 0.7)
			runes = 5
	_ground(arena, center, r, col, acc, {"mode": 0, "life": 0.7, "alpha": 0.55, "runes": runes, "spin": 1.0, "soft": 0.2, "rim": 0.1, "y": 0.11})
	_ground(arena, center, r * 1.3, col, acc, {"mode": 1, "life": 0.4, "alpha": 0.7, "r0": 0.3, "y": 0.13})


static func _level(arena, color, acc, center, amount):
	var gold = Color(1.0, 0.85, 0.35)
	_ground(arena, center, 2.4 * amount, gold, acc, {"mode": 1, "life": 0.7, "alpha": 0.9, "r0": 0.2, "y": 0.14})
	_ground(arena, center, 1.6 * amount, gold, color, {"mode": 0, "life": 0.9, "alpha": 0.4, "runes": 6, "spin": 0.9, "soft": 0.3, "y": 0.1, "deco": true})
	_particles(arena, Vector3(center.x, 0.1, center.z), gold.lightened(0.3), 26, 1.0, {"emit_radius": 0.9, "dir": Vector3(0, 1, 0), "spread": 10.0, "speed": 4.0, "size": 0.16, "explosiveness": 0.3})


static func _death(arena, color, acc, center, amount):
	_particles(arena, Vector3(center.x, 0.9, center.z), color.lerp(acc, 0.4), 36, 0.7, {"speed": 6.0 * amount, "gravity": Vector3(0, -6, 0), "size": 0.3, "spread": 180.0})
	_particles(arena, Vector3(center.x, 0.9, center.z), Color(0.95, 0.9, 0.9), 14, 0.5, {"speed": 3.5, "gravity": Vector3(0, -2, 0), "size": 0.18})
	_ground(arena, center, 2.6 * amount, color, acc, {"mode": 1, "life": 0.55, "alpha": 0.9, "r0": 0.15, "y": 0.14})
	_flash_light(arena, color, center, 2.0, 0.4)


## Execute / cull cue: a tight blood-red reticle (4 ticks, fast spin) + a narrow red spike column + a few red sparks, short and sharp.
static func _execute(arena, center, amount):
	var red = Color(0.95, 0.12, 0.18)
	var hot = Color(1.0, 0.8, 0.7)
	_ground(arena, center, 1.2 * amount, red, hot, {"mode": 0, "life": 0.7, "alpha": 0.7, "runes": 4, "spin": 2.2, "soft": 0.1, "rim": 0.14, "pulse": 8.0, "y": 0.12, "deco": true})
	_ground(arena, center, 1.8 * amount, red, hot, {"mode": 1, "life": 0.3, "alpha": 0.9, "r0": 0.1, "y": 0.14})
	_res()
	var col = _shell(arena, _column, Vector3(center.x, 3.0, center.z), Vector3(0.5, 6.0, 0.5), red, hot, {"mode": 1, "life": 0.45, "alpha": 0.9, "fade": 0.35, "prio": -1})
	if col != null:
		var tw = arena.create_tween()
		tw.tween_property(col, "scale", Vector3(0.1, 6.0, 0.1), 0.45).set_ease(Tween.EASE_IN)
	_particles(arena, Vector3(center.x, 0.9, center.z), red, 14, 0.4, {"speed": 4.0, "gravity": Vector3(0, -5, 0), "size": 0.16})
