class_name VfxExtG
extends RefCounted
## Skill VFX of the NEXUS sci-fi crossover heroes (活动 NEXUS):
##   AEGIS - cyan / blue hexagon energy (shield arc, pulse wave, gravity matrix, thrusters, quantum dome, core overcharge),
##   RIFT  - red / orange-red on black (standing spatial tears, crackling rift lines, crescents, phase steps, collapse),
##   ECHO  - purple / white geometric data and glitches (data chips, data field, error-code ghosts, anomaly space, rule glyphs).
## Reached through SkillVfx.play's default branch after VfxExtE, so every style is mirrored to online clients by the existing
## "svfx" net tap. Purely cosmetic: never reads or changes combat state. Layers are shader quads / shells using
## assets/shaders/fx_nexus.gdshader (one shared shader, one small material per node so `age` can tween), counted against the same
## live caps as SkillVfx's ground / shell layers (VfxStyle max_live_ground) and particles (max_live_particles). The animation
## sheets already carry the character-attached accents (AEGIS bash ring, RIFT slash arcs, ECHO data bolt), so these are world effects.
##
## Example: SkillVfx.play(arena, "g_dome", Color.WHITE, {"center": pos, "radius": 5.0, "dur": 4.0})

const AEGIS := Color(0.22, 0.78, 1.0)        # #38c8ff
const AEGIS_DEEP := Color(0.08, 0.32, 0.85)
const SILVER := Color(0.86, 0.92, 0.98)
const RIFT := Color(1.0, 0.19, 0.19)         # #ff3030
const RIFT_O := Color(1.0, 0.48, 0.16)       # #ff7a2a
const VOID := Color(0.05, 0.0, 0.01)
const ECHO := Color(0.63, 0.31, 1.0)         # #a050ff
const ECHO_W := Color(0.93, 0.9, 1.0)

static var _shader: Shader = null
static var _quad: QuadMesh = null      # 2x2 vertical quad (XY plane), for billboards and upright pieces
static var _arc: ArrayMesh = null      # curved shield strip, radius 1, height 1, centred on +z
static var _sq := {}                   # square particle quads (data chips, shards, pixels): add / mix, small / big
static var _ghost: CapsuleMesh = null
static var _core: SphereMesh = null


## Dispatch from SkillVfx.play. Returns false for unknown styles (SkillVfx then falls back to its nova).
static func play(arena, style: String, _color: Color, _acc: Color, p: Dictionary) -> bool:
	if not style.begins_with("g_"):
		return false
	var c = p.get("center", p.get("origin", p.get("from", Vector3.ZERO)))
	var r = float(p.get("radius", 1.6))
	var dur = float(p.get("dur", 1.0))
	var dir: Vector3 = p.get("dir", Vector3.FORWARD)
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	var a: Vector3 = p.get("from", c)
	var b: Vector3 = p.get("to", a + dir * 6.0)
	var w = float(p.get("width", 2.0))
	match style:
		"g_hex_shield":
			_hex_shield(arena, c, dir, float(p.get("radius", 1.6)), dur)
		"g_hex_ripple":
			_hex_ripple(arena, c, dir)
		"g_pulse_wave":
			_pulse_wave(arena, a, b, w)
		"g_gravity_grid":
			_gravity_grid(arena, c, float(p.get("radius", 4.0)), dur, float(p.get("collapse_at", -1.0)))
		"g_gravity_pulse":
			_gravity_pulse(arena, c, float(p.get("radius", 4.0)))
		"g_thruster":
			_thruster(arena, a, b)
		"g_shock_ring":
			_shock_ring(arena, c, float(p.get("radius", 2.5)))
		"g_dome":
			_dome(arena, c, float(p.get("radius", 5.0)), dur)
		"g_dome_push":
			_dome_push(arena, c, float(p.get("radius", 5.0)))
		"g_core_flash":
			_core_flash(arena, c)
		"g_rift":
			_rift(arena, c, dir, dur)
		"g_rift_line":
			_rift_line(arena, a, b, float(p.get("dur", 0.25)))
		"g_rift_close":
			_rift_close(arena, c)
		"g_crescent":
			_crescent(arena, a, b, w)
		"g_phase":
			_phase(arena, a, b)
		"g_lightband":
			_lightband(arena, a, b, w)
		"g_line_burst":
			_line_burst(arena, c, float(p.get("radius", 2.0)))
		"g_collapse":
			_collapse(arena, c, float(p.get("radius", 4.0)))
		"g_chips":
			_chips(arena, c)
		"g_data_hit":
			_data_hit(arena, c)
		"g_data_field":
			_data_field(arena, c, float(p.get("radius", 3.0)), dur)
		"g_glitch_ghost":
			_glitch_ghost(arena, c, dur)
		"g_glitch":
			_glitch(arena, c, float(p.get("radius", 2.0)))
		"g_override":
			_override(arena, c, float(p.get("radius", 6.0)), dur)
		"g_rule":
			_rule(arena, c, str(p.get("mode", "vector")), float(p.get("dur", 1.0)))
		_:
			return false
	return true


# ------------------------------------------------------------------ helpers

static func _res() -> void:
	SkillVfx._res()
	if _shader != null:
		return
	_shader = load("res://assets/shaders/fx_nexus.gdshader")
	_quad = QuadMesh.new()
	_quad.size = Vector2(2, 2)
	_arc = _arc_mesh(1.08, 16)
	for add in [true, false]:
		for big in [false, true]:
			var q = QuadMesh.new()
			q.size = Vector2.ONE * (0.26 if big else 0.14)   # billboard particles ignore the per-particle scale: the quad is the size
			var m = StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
			m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			m.vertex_color_use_as_albedo = true
			m.disable_receive_shadows = true
			q.material = m
			_sq["%s%s" % ["add" if add else "mix", "_big" if big else ""]] = q
	_ghost = CapsuleMesh.new()
	_ghost.radius = 0.42
	_ghost.height = 1.9
	_ghost.radial_segments = 8
	_ghost.rings = 3
	_core = SphereMesh.new()
	_core.radius = 0.5
	_core.height = 1.0
	_core.radial_segments = 12
	_core.rings = 6


## Curved strip (cylinder segment of `half` radians each side of +z), radius 1 at the base leaning in to 0.86 at the top, y 0..1.
static func _arc_mesh(half: float, n: int) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var u0 = float(i) / n
		var u1 = float(i + 1) / n
		var q = []
		for u in [u0, u1]:
			var ang = lerpf(-half, half, u)
			var nrm = Vector3(sin(ang), 0.25, cos(ang)).normalized()
			q.append([u, Vector3(sin(ang), 0.0, cos(ang)), Vector3(sin(ang) * 0.86, 1.0, cos(ang) * 0.86), nrm])
		for tri in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
			var e = q[tri[0]]
			st.set_normal(e[3])
			st.set_uv(Vector2(e[0], float(tri[1])))
			st.add_vertex(e[1] if tri[1] == 0 else e[2])
	return st.commit()


## One fx_nexus layer. o: mode, life, alpha, fade, grow, collapse, cell, flow, rmode, hexm, r0, glyph, rv, bb, yaw, rot (Vector3), prio, seed.
static func _fx(arena, mesh: Mesh, pos: Vector3, scale: Vector3, color: Color, accent: Color, o: Dictionary):
	if VfxStyle.live_ground >= int(VfxStyle.cap("max_live_ground", 28)):
		return null
	_res()
	var m = MeshInstance3D.new()
	m.mesh = mesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat = ShaderMaterial.new()
	mat.shader = _shader
	mat.render_priority = int(o.get("prio", -2))
	var life = float(o.get("life", 0.6))
	var lowq = SkillVfx._lowq()
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("mode", int(o.get("mode", 0)))
	mat.set_shader_parameter("bb", int(o.get("bb", 0)))
	mat.set_shader_parameter("life", life)
	mat.set_shader_parameter("fade", float(o.get("fade", minf(0.3, life * 0.5))))
	mat.set_shader_parameter("alpha", float(o.get("alpha", 0.8)) * (1.0 + 0.2 * lowq))
	mat.set_shader_parameter("glow", SkillVfx._glow())
	mat.set_shader_parameter("lowq", lowq)
	mat.set_shader_parameter("grow", float(o.get("grow", 0.0)))
	mat.set_shader_parameter("collapse", float(o.get("collapse", -1.0)))
	mat.set_shader_parameter("cell", float(o.get("cell", 6.0)))
	mat.set_shader_parameter("flow", float(o.get("flow", 1.0)))
	mat.set_shader_parameter("rmode", int(o.get("rmode", 0)))
	mat.set_shader_parameter("hexm", float(o.get("hexm", 0.0)))
	mat.set_shader_parameter("r0", float(o.get("r0", 0.25)))
	mat.set_shader_parameter("glyph", int(o.get("glyph", 0)))
	mat.set_shader_parameter("rv", float(o.get("rv", 0.0)))
	mat.set_shader_parameter("seed", float(o.get("seed", randf() * 10.0)))
	mat.set_shader_parameter("age", 0.0)
	m.material_override = mat
	m.position = pos
	m.scale = scale
	if o.has("rot"):
		m.rotation = o["rot"]
	else:
		m.rotation.y = float(o.get("yaw", 0.0))
	arena.add_child(m)
	VfxStyle.live_ground += 1
	m.tree_exited.connect(SkillVfx._dec_ground)
	var tw = arena.create_tween()
	tw.tween_property(mat, "shader_parameter/age", life, life)
	tw.tween_callback(m.queue_free)
	return m


## Flat ground layer (PlaneMesh 2x2 scaled to the radius).
static func _flat(arena, c: Vector3, r: float, color: Color, accent: Color, o: Dictionary):
	SkillVfx._res()
	return _fx(arena, SkillVfx._plane, Vector3(c.x, float(o.get("y", 0.1)), c.z), Vector3(float(o.get("sx", r)), 1.0, float(o.get("sz", r))), color, accent, o)


## Square particles (chips / shards / pixels): SkillVfx's burst with the soft glow quad swapped for a hard square.
static func _squares(arena, pos: Vector3, color: Color, amount: int, life: float, o: Dictionary, dark := false):
	var ps = SkillVfx._particles(arena, pos, color, amount, life, o)
	if ps != null:
		_res()
		var key = ("mix" if dark or Settings.vfx_quality() == 0 else "add") + ("_big" if float(o.get("size", 0.1)) >= 0.14 else "")
		ps.mesh = _sq[key]
		ps.color = Color(color.r, color.g, color.b, 0.95 if dark else 0.7)
	return ps


static func _later(arena, secs: float, f: Callable) -> void:
	var tw = arena.create_tween()
	tw.tween_interval(secs)
	tw.tween_callback(f)


static func _yaw(a: Vector3, b: Vector3) -> float:
	return atan2(b.x - a.x, b.z - a.z)


static func _hq() -> bool:
	return Settings.vfx_quality() >= 1


# ------------------------------------------------------------------ AEGIS

static func _hex_shield(arena, c: Vector3, dir: Vector3, r: float, dur: float) -> void:
	_res()
	var yaw = atan2(dir.x, dir.z)
	_fx(arena, _arc, Vector3(c.x, 0.05, c.z), Vector3(r, 2.0, r), AEGIS, SILVER, {"mode": 1, "rv": 1.0, "grow": 0.18, "cell": 9.0, "life": dur, "alpha": 0.95, "yaw": yaw, "fade": minf(0.3, dur * 0.3)})
	# footprint arc on the ground so the shield reads from straight above
	_flat(arena, c + dir * r * 0.55, r * 0.75, AEGIS, SILVER, {"mode": 9, "cell": 6.0, "life": dur, "alpha": 0.9, "yaw": yaw, "sz": r * 0.5, "y": 0.09, "fade": minf(0.3, dur * 0.3)})
	_squares(arena, c + dir * r + Vector3(0, 1.0, 0), SILVER, 8, 0.5, {"box": Vector3(r * 0.6, 0.7, 0.1), "speed": 0.8, "size": 0.1, "explosiveness": 0.7})


static func _hex_ripple(arena, c: Vector3, _dir: Vector3) -> void:
	_res()
	_fx(arena, _quad, Vector3(c.x, 1.1, c.z), Vector3.ONE * 1.0, AEGIS, Color.WHITE, {"mode": 10, "bb": 2, "life": 0.35, "alpha": 1.0, "fade": 0.15})
	SkillVfx._flare(arena, Vector3(c.x, 1.1, c.z), AEGIS.lerp(Color.WHITE, 0.4), 0.9, 0.2)
	_squares(arena, Vector3(c.x, 1.1, c.z), SILVER, 6, 0.35, {"speed": 2.5, "size": 0.08})


static func _pulse_wave(arena, a: Vector3, b: Vector3, w: float) -> void:
	_res()
	var yaw = _yaw(a, b)
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var nd = d.normalized() if d.length() > 0.05 else Vector3.FORWARD
	for k in [[0.0, 1.0], [0.06, 0.45]]:
		var delay = float(k[0])
		var al = float(k[1])
		_later(arena, delay, func():
			var m = _flat(arena, a + nd * 0.6, 1.0, AEGIS, SILVER, {"mode": 9, "cell": 5.0, "life": 0.36, "alpha": al, "yaw": yaw, "sx": w * 0.25, "sz": 0.9, "y": 0.35, "fade": 0.12})
			if m != null:
				var tw = arena.create_tween().set_parallel(true)
				tw.tween_property(m, "position", Vector3(b.x, 0.35, b.z), 0.3).set_ease(Tween.EASE_OUT)
				tw.tween_property(m, "scale", Vector3(w * 0.6, 1.0, 1.3), 0.3).set_ease(Tween.EASE_OUT))
	SkillVfx._ground(arena, a + nd * 0.6, 1.4, AEGIS, SILVER, {"mode": 1, "life": 0.3, "alpha": 0.8, "r0": 0.3, "y": 0.14})
	var mid = (a + b) * 0.5
	_squares(arena, Vector3(mid.x, 0.7, mid.z), AEGIS.lerp(SILVER, 0.3), int(d.length() * 2.5 + 6), 0.45, {"box": Vector3(w * 0.3, 0.4, d.length() * 0.4), "dir": nd, "spread": 20.0, "speed": 6.0, "size": 0.1, "explosiveness": 0.8})
	SkillVfx._flash_light(arena, AEGIS, a, 1.6, 0.3)


static func _gravity_grid(arena, c: Vector3, r: float, dur: float, collapse_at: float) -> void:
	var ca = collapse_at if collapse_at > 0.0 and collapse_at < dur + 0.5 else -1.0
	var life = ca + 0.42 if ca > 0.0 else dur
	_flat(arena, c, r, AEGIS_DEEP, AEGIS, {"mode": 0, "grow": 0.35, "collapse": ca, "cell": clampf(r * 1.3, 4.0, 9.0), "life": life, "alpha": 0.85, "y": 0.08, "fade": 0.15 if ca > 0.0 else 0.35, "prio": -3})
	SkillVfx._ground(arena, c, r, AEGIS, SILVER, {"mode": 1, "life": 0.45, "alpha": 0.7, "r0": 0.1, "y": 0.14})
	# floating debris: small silver-blue shards rising slowly, re-issued while the grid stands
	var until = ca if ca > 0.0 else dur - 0.3
	var t = 0.1
	while t < until:
		_later(arena, t, func(): _squares(arena, Vector3(c.x, 0.15, c.z), SILVER.lerp(AEGIS, 0.4), 14 if _hq() else 6, 1.4, {"emit_radius": r * 0.8, "dir": Vector3(0, 1, 0), "spread": 15.0, "speed": 0.9, "size": 0.12, "explosiveness": 0.3}))
		t += 1.2
	if ca > 0.0:
		_later(arena, ca, func(): _squares(arena, Vector3(c.x, 0.7, c.z), SILVER, 18, 0.35, {"emit_radius": r * 0.9, "radial": -r * 7.0, "speed": 0.2, "size": 0.12, "explosiveness": 1.0}))


static func _gravity_pulse(arena, c: Vector3, r: float) -> void:
	_flat(arena, c, r * 1.1, AEGIS, SILVER, {"mode": 6, "rmode": 2, "hexm": 1.0, "life": 0.38, "alpha": 1.0, "y": 0.16})
	_flat(arena, c, r * 0.8, AEGIS_DEEP, AEGIS, {"mode": 6, "rmode": 2, "life": 0.3, "alpha": 0.8, "y": 0.18})
	_later(arena, 0.3, func():
		SkillVfx._flare(arena, Vector3(c.x, 0.9, c.z), AEGIS.lerp(Color.WHITE, 0.3), 2.6, 0.3)
		SkillVfx._ground(arena, c, r * 0.5, AEGIS, Color.WHITE, {"mode": 1, "life": 0.3, "alpha": 0.9, "r0": 0.1, "y": 0.15}))
	SkillVfx._particles(arena, Vector3(c.x, 0.6, c.z), AEGIS.lerp(SILVER, 0.3), 26, 0.36, {"emit_radius": r, "radial": -r * 9.0, "speed": 0.1, "size": 0.16, "explosiveness": 1.0})
	SkillVfx._flash_light(arena, AEGIS, c, 2.4, 0.45)


static func _thruster(arena, a: Vector3, b: Vector3) -> void:
	SkillVfx._res()
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var len = d.length()
	if len < 0.1:
		return
	var yaw = atan2(d.x, d.z)
	var mid = (a + b) * 0.5
	SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.55, mid.z), Vector3(0.7, 1.0, len * 0.5), AEGIS_DEEP, AEGIS, {"mode": 2, "life": 0.5, "alpha": 0.9, "yaw": yaw, "head": 1.0, "fade": 0.4})
	SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.6, mid.z), Vector3(0.22, 1.0, len * 0.5), AEGIS, Color.WHITE, {"mode": 2, "life": 0.35, "alpha": 1.0, "yaw": yaw, "head": 1.0, "fade": 0.3})
	# twin exhaust streams: small fast sparks blown backwards along the path
	SkillVfx._particles(arena, Vector3(mid.x, 0.6, mid.z), AEGIS.lerp(Color.WHITE, 0.3), int(len * 4.0 + 6), 0.4, {"box": Vector3(0.2, 0.2, len * 0.5), "dir": -d.normalized(), "spread": 12.0, "speed": 4.0, "size": 0.12, "explosiveness": 0.6})
	SkillVfx._flare(arena, Vector3(a.x, 0.6, a.z), AEGIS, 1.4, 0.25)


static func _shock_ring(arena, c: Vector3, r: float) -> void:
	SkillVfx._ground(arena, c, r, AEGIS, Color.WHITE, {"mode": 1, "life": 0.4, "alpha": 0.9, "r0": 0.15, "y": 0.15})
	_flat(arena, c, r * 0.85, AEGIS, SILVER, {"mode": 6, "rmode": 1, "hexm": 1.0, "r0": 0.2, "life": 0.45, "alpha": 0.9, "y": 0.13})
	_squares(arena, Vector3(c.x, 0.2, c.z), SILVER.lerp(AEGIS, 0.3), 16, 0.45, {"emit_radius": 0.4, "dir": Vector3(0, 0.3, 0), "spread": 90.0, "speed": r * 3.0, "size": 0.12, "gravity": Vector3(0, -4, 0)})
	SkillVfx._flash_light(arena, AEGIS, c, 1.6, 0.3)


static func _dome(arena, c: Vector3, r: float, dur: float) -> void:
	SkillVfx._res()
	_fx(arena, SkillVfx._hemi, Vector3(c.x, 0.0, c.z), Vector3(r, r * 0.62, r), AEGIS, SILVER, {"mode": 1, "rv": 0.0, "grow": 0.4, "cell": 6.0, "life": dur, "alpha": 0.55, "fade": 0.4})
	var rim = _flat(arena, c, r * 1.02, AEGIS, SILVER, {"mode": 6, "cell": 24.0, "life": dur, "alpha": 0.8, "y": 0.1, "fade": 0.4})
	if rim != null:
		arena.create_tween().tween_property(rim, "rotation:y", dur * 0.35, dur)
	SkillVfx._ground(arena, c, r, AEGIS, SILVER, {"mode": 1, "life": 0.45, "alpha": 0.8, "r0": 0.05, "y": 0.15})
	SkillVfx._ground(arena, c, r, AEGIS_DEEP, AEGIS, {"mode": 0, "life": dur, "alpha": 0.25, "runes": 0, "soft": 0.2, "y": 0.07, "fade": 0.4, "prio": -4})
	# four field modules at the rim, glinting
	if _hq():
		for i in 4:
			var ang = TAU * float(i) / 4.0 + PI * 0.25
			var mp = c + Vector3(cos(ang), 0, sin(ang)) * r
			_later(arena, 0.3 + 0.05 * i, func(): VfxExtE._sprite(arena, "star", Vector3(mp.x, 0.5, mp.z), 0.9, maxf(dur - 0.35, 0.3), Color(0.7, 0.95, 1.0, 0.95)))
	SkillVfx._flash_light(arena, AEGIS, c, 2.4, 0.6)


static func _dome_push(arena, c: Vector3, r: float) -> void:
	_flat(arena, c, r * 1.45, AEGIS, Color.WHITE, {"mode": 6, "rmode": 1, "hexm": 1.0, "r0": 0.66, "life": 0.45, "alpha": 1.0, "y": 0.16})
	SkillVfx._ground(arena, c, r * 1.35, AEGIS, SILVER, {"mode": 1, "life": 0.4, "alpha": 0.8, "r0": 0.72, "y": 0.15})
	SkillVfx._particles(arena, Vector3(c.x, 0.5, c.z), AEGIS.lerp(SILVER, 0.4), 30, 0.45, {"emit_radius": r, "radial": r * 4.0, "speed": 0.5, "size": 0.14, "explosiveness": 1.0})


static func _core_flash(arena, c: Vector3) -> void:
	SkillVfx._flare(arena, Vector3(c.x, 1.3, c.z), AEGIS.lerp(Color.WHITE, 0.2), 1.8, 0.35)
	_flat(arena, c, 1.9, AEGIS, Color.WHITE, {"mode": 6, "rmode": 1, "hexm": 1.0, "r0": 0.15, "life": 0.5, "alpha": 1.0, "y": 0.15})
	SkillVfx._ground(arena, c, 1.4, AEGIS, SILVER, {"mode": 1, "life": 0.35, "alpha": 0.8, "r0": 0.2, "y": 0.14})
	_squares(arena, Vector3(c.x, 0.4, c.z), AEGIS.lerp(Color.WHITE, 0.4), 18, 0.8, {"emit_radius": 0.5, "dir": Vector3(0, 1, 0), "spread": 15.0, "speed": 4.0, "size": 0.12, "explosiveness": 0.5})
	SkillVfx._flash_light(arena, AEGIS, c, 2.0, 0.4)


# ------------------------------------------------------------------ RIFT

static func _rift(arena, c: Vector3, dir: Vector3, dur: float) -> void:
	_res()
	var side = dir.cross(Vector3.UP)
	_fx(arena, _quad, Vector3(c.x, 1.4, c.z), Vector3(1.0, 1.4, 1.0), RIFT, RIFT_O, {"mode": 3, "bb": 1, "life": dur, "alpha": 1.0, "fade": 0.05, "prio": -1})
	# ground crack across the tear + scorched dark patch, so it reads from above
	_flat(arena, c, 1.0, RIFT, RIFT_O, {"mode": 8, "life": dur, "alpha": 0.9, "yaw": atan2(side.x, side.z), "sx": 0.35, "sz": 1.3, "y": 0.1, "fade": 0.25})
	var pool = SkillVfx._ground(arena, c, 1.1, VOID, RIFT, {"mode": 0, "life": dur, "alpha": 0.7, "runes": 0, "soft": 0.5, "rim": 0.04, "y": 0.07, "fade": 0.25, "prio": -4})
	if pool != null:
		pool.material_override.set_shader_parameter("glow", 0.0)
	SkillVfx._flare(arena, Vector3(c.x, 1.3, c.z), RIFT, 1.8, 0.25)
	_squares(arena, Vector3(c.x, 1.3, c.z), RIFT_O, 10, 0.5, {"box": Vector3(0.1, 1.0, 0.1), "speed": 3.0, "size": 0.07, "gravity": Vector3(0, -5, 0)})
	if dur > 0.8 and _hq():
		SkillVfx._particles(arena, Vector3(c.x, 1.2, c.z), RIFT.lerp(RIFT_O, 0.5), 10, minf(dur - 0.3, 2.5), {"box": Vector3(0.08, 0.9, 0.08), "speed": 0.8, "size": 0.09, "explosiveness": 0.05, "gravity": Vector3(0, 0.5, 0)})
	SkillVfx._flash_light(arena, RIFT, c, 1.4, 0.35)


static func _rift_line(arena, a: Vector3, b: Vector3, dur: float) -> void:
	var len = Vector2(b.x - a.x, b.z - a.z).length()
	if len < 0.2:
		return
	var mid = (a + b) * 0.5
	_flat(arena, mid, 1.0, RIFT, RIFT_O, {"mode": 8, "life": dur, "alpha": 1.0, "yaw": _yaw(a, b), "sx": 0.3, "sz": len * 0.5, "y": 1.0, "fade": 0.04, "prio": -1})
	if _hq() and randf() < 0.3:
		var p = a.lerp(b, randf())
		_squares(arena, Vector3(p.x, 1.0, p.z), RIFT_O, 4, 0.3, {"speed": 2.0, "size": 0.06, "gravity": Vector3(0, -4, 0)})


static func _rift_close(arena, c: Vector3) -> void:
	_flat(arena, c, 1.6, RIFT, RIFT_O, {"mode": 6, "rmode": 2, "life": 0.3, "alpha": 1.0, "y": 0.15})
	SkillVfx._particles(arena, Vector3(c.x, 1.2, c.z), RIFT.lerp(RIFT_O, 0.4), 16, 0.3, {"emit_radius": 1.3, "radial": -14.0, "speed": 0.1, "size": 0.12, "explosiveness": 1.0})
	_later(arena, 0.25, func(): SkillVfx._flare(arena, Vector3(c.x, 1.2, c.z), RIFT, 1.4, 0.2))


static func _crescent(arena, a: Vector3, b: Vector3, w: float) -> void:
	var yaw = _yaw(a, b)
	for k in [[0.0, 1.0], [0.05, 0.45]]:
		var delay = float(k[0])
		var al = float(k[1])
		_later(arena, delay, func():
			var m = _flat(arena, a, 1.0, RIFT, RIFT_O, {"mode": 4, "life": 0.3, "alpha": al, "yaw": yaw, "sx": w * 0.55, "sz": w * 0.42, "y": 0.6, "fade": 0.08, "prio": -1})
			if m != null:
				arena.create_tween().tween_property(m, "position", Vector3(b.x, 0.6, b.z), 0.25))
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var mid = (a + b) * 0.5
	SkillVfx._particles(arena, Vector3(mid.x, 0.6, mid.z), RIFT_O, int(d.length() * 2.5 + 4), 0.4, {"box": Vector3(w * 0.25, 0.2, d.length() * 0.45), "speed": 1.0, "size": 0.1, "explosiveness": 0.4})
	_later(arena, 0.25, func(): SkillVfx._flare(arena, Vector3(b.x, 0.7, b.z), RIFT, 1.6, 0.2))


static func _phase(arena, a: Vector3, b: Vector3) -> void:
	_res()
	var yaw = _yaw(a, b)
	# dissolving red afterimage at the start
	var g = MeshInstance3D.new()
	g.mesh = _ghost
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if _hq() else BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = Color(RIFT.r, RIFT.g, RIFT.b, 0.45)
	g.material_override = mat
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.position = Vector3(a.x, 1.0, a.z)
	g.rotation.y = yaw
	arena.add_child(g)
	var tw = arena.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.parallel().tween_property(g, "scale", Vector3(1.3, 0.4, 1.3), 0.4)
	tw.tween_callback(g.queue_free)
	_squares(arena, Vector3(a.x, 1.0, a.z), RIFT, 14, 0.5, {"emit_radius": 0.5, "dir": Vector3(0, 1, 0), "spread": 40.0, "speed": 1.6, "size": 0.09, "explosiveness": 0.7})
	# a thin crackle over the gap, then the body reassembles from red motes at the end
	if Vector2(b.x - a.x, b.z - a.z).length() > 0.4:
		_flat(arena, (a + b) * 0.5, 1.0, RIFT, RIFT_O, {"mode": 8, "life": 0.22, "alpha": 0.7, "yaw": yaw, "sx": 0.25, "sz": a.distance_to(b) * 0.5, "y": 0.9, "fade": 0.1})
	SkillVfx._particles(arena, Vector3(b.x, 1.0, b.z), RIFT.lerp(RIFT_O, 0.3), 18, 0.35, {"emit_radius": 1.2, "radial": -10.0, "speed": 0.1, "size": 0.12, "explosiveness": 1.0})
	_later(arena, 0.3, func(): SkillVfx._flare(arena, Vector3(b.x, 1.0, b.z), RIFT, 1.5, 0.2))


static func _lightband(arena, a: Vector3, b: Vector3, w: float) -> void:
	SkillVfx._res()
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var len = d.length()
	if len < 0.1:
		return
	var yaw = atan2(d.x, d.z)
	var mid = (a + b) * 0.5
	var dark = SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.3, mid.z), Vector3(w * 0.5, 1.0, len * 0.5), VOID, RIFT, {"mode": 2, "life": 0.55, "alpha": 0.8, "yaw": yaw, "head": 0.0, "fade": 0.4})
	if dark != null:
		dark.material_override.set_shader_parameter("glow", 0.0)
	SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.5, mid.z), Vector3(w * 0.35, 1.0, len * 0.5), RIFT, RIFT_O, {"mode": 2, "life": 0.5, "alpha": 1.0, "yaw": yaw, "head": 1.0, "fade": 0.35})
	SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.55, mid.z), Vector3(w * 0.1, 1.0, len * 0.5), RIFT_O, Color.WHITE, {"mode": 2, "life": 0.3, "alpha": 1.0, "yaw": yaw, "head": 1.0, "fade": 0.25})
	SkillVfx._afterimages(arena, a, b, yaw, RIFT, RIFT_O)
	SkillVfx._particles(arena, Vector3(mid.x, 0.7, mid.z), RIFT_O, int(len * 3.0 + 6), 0.5, {"box": Vector3(w * 0.2, 0.3, len * 0.5), "dir": Vector3(0, 1, 0), "spread": 30.0, "speed": 1.0, "size": 0.12, "explosiveness": 0.7})
	SkillVfx._ground(arena, b, 1.5, RIFT, RIFT_O, {"mode": 1, "life": 0.35, "alpha": 0.8, "r0": 0.2, "y": 0.14})


static func _line_burst(arena, c: Vector3, r: float) -> void:
	var yaw = randf() * PI
	_flat(arena, c, 1.0, RIFT, RIFT_O, {"mode": 8, "life": 0.2, "alpha": 1.0, "yaw": yaw, "sx": 0.4, "sz": r, "y": 0.9, "fade": 0.12})
	SkillVfx._ground(arena, c, r, RIFT, RIFT_O, {"mode": 1, "life": 0.35, "alpha": 0.9, "r0": 0.2, "y": 0.15})
	_squares(arena, Vector3(c.x, 0.9, c.z), RIFT.lerp(RIFT_O, 0.4), 20, 0.5, {"box": Vector3(0.3, 0.1, r * 0.6), "speed": 5.5, "size": 0.12, "gravity": Vector3(0, -8, 0)})
	_squares(arena, Vector3(c.x, 0.9, c.z), VOID, 10, 0.5, {"speed": 3.5, "size": 0.14, "gravity": Vector3(0, -8, 0)}, true)
	SkillVfx._flare(arena, Vector3(c.x, 0.9, c.z), RIFT, 2.0, 0.22)
	SkillVfx._flash_light(arena, RIFT, c, 1.8, 0.3)


static func _collapse(arena, c: Vector3, r: float) -> void:
	_res()
	# 1) space contracts: red ring and motes rush in, a black core swells at the centre
	_flat(arena, c, r * 1.2, RIFT, RIFT_O, {"mode": 6, "rmode": 2, "life": 0.36, "alpha": 1.0, "y": 0.16})
	SkillVfx._particles(arena, Vector3(c.x, 0.8, c.z), RIFT.lerp(RIFT_O, 0.3), 30, 0.34, {"emit_radius": r, "radial": -r * 10.0, "speed": 0.1, "size": 0.15, "explosiveness": 1.0})
	var core = MeshInstance3D.new()
	core.mesh = _core
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.01, 0.0, 0.0, 0.97)
	core.material_override = mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.position = Vector3(c.x, 1.0, c.z)
	core.scale = Vector3.ONE * 0.2
	arena.add_child(core)
	var tw = arena.create_tween()
	tw.tween_property(core, "scale", Vector3.ONE * 2.2, 0.34).set_ease(Tween.EASE_IN)
	tw.tween_property(core, "scale", Vector3.ONE * 0.05, 0.08)
	tw.tween_callback(core.queue_free)
	# 2) red-black explosion outward
	_later(arena, 0.4, func():
		SkillVfx._ground(arena, c, r * 1.2, RIFT, RIFT_O, {"mode": 1, "life": 0.5, "alpha": 1.0, "r0": 0.05, "y": 0.16})
		var scorch = SkillVfx._ground(arena, c, r, VOID, RIFT, {"mode": 0, "life": 0.9, "alpha": 0.75, "runes": 0, "soft": 0.45, "rim": 0.04, "y": 0.07, "fade": 0.5, "prio": -4})
		if scorch != null:
			scorch.material_override.set_shader_parameter("glow", 0.0)
		_flat(arena, c, r * 0.9, RIFT, RIFT_O, {"mode": 6, "rmode": 1, "hexm": 0.0, "r0": 0.1, "life": 0.45, "alpha": 1.0, "y": 0.17})
		SkillVfx._flare(arena, Vector3(c.x, 1.0, c.z), RIFT_O, 4.0, 0.35)
		SkillVfx._particles(arena, Vector3(c.x, 1.0, c.z), RIFT.lerp(RIFT_O, 0.5), 40, 0.6, {"speed": r * 2.4, "size": 0.2, "gravity": Vector3(0, -4, 0)})
		_squares(arena, Vector3(c.x, 1.0, c.z), VOID, 18, 0.6, {"speed": r * 1.8, "size": 0.2, "gravity": Vector3(0, -5, 0)}, true)
		SkillVfx._flash_light(arena, RIFT, c, 3.0, 0.5))


# ------------------------------------------------------------------ ECHO

static func _chips(arena, c: Vector3) -> void:
	_squares(arena, Vector3(c.x, 1.0, c.z), ECHO.lerp(ECHO_W, 0.3), 14, 0.6, {"emit_radius": 1.3, "orbit": 1.6, "radial": -3.5, "speed": 0.1, "size": 0.14, "explosiveness": 1.0})
	_flat(arena, c, 1.3, ECHO, ECHO_W, {"mode": 6, "rmode": 2, "hexm": 0.0, "life": 0.55, "alpha": 0.6, "y": 0.13})
	_later(arena, 0.5, func(): SkillVfx._flare(arena, Vector3(c.x, 1.0, c.z), ECHO, 1.0, 0.2))


static func _data_hit(arena, c: Vector3) -> void:
	_res()
	_fx(arena, _quad, Vector3(c.x, 1.0, c.z), Vector3.ONE * 0.8, ECHO, ECHO_W, {"mode": 5, "bb": 2, "cell": -1.0, "grow": 0.12, "life": 0.28, "alpha": 1.0, "fade": 0.12, "prio": -1})
	_squares(arena, Vector3(c.x, 1.0, c.z), ECHO.lerp(ECHO_W, 0.25), 12, 0.4, {"speed": 4.5, "size": 0.12, "gravity": Vector3(0, -6, 0)})
	SkillVfx._flare(arena, Vector3(c.x, 1.0, c.z), ECHO, 1.0, 0.18)


static func _data_field(arena, c: Vector3, r: float, dur: float) -> void:
	_flat(arena, c, r, ECHO, ECHO_W, {"mode": 2, "grow": 0.4, "cell": clampf(r * 0.9, 3.0, 7.0), "flow": 1.0, "life": dur, "alpha": 0.75 if r < 5.0 else 0.55, "y": 0.08, "fade": 0.35, "prio": -3})
	SkillVfx._ground(arena, c, r, ECHO, ECHO_W, {"mode": 1, "life": 0.45, "alpha": 0.7, "r0": 0.1, "y": 0.14})
	if _hq():
		var t = 0.2
		while t < dur - 0.4:
			_later(arena, t, func(): _squares(arena, Vector3(c.x, 0.15, c.z), ECHO.lerp(ECHO_W, 0.3), 8, 1.0, {"emit_radius": r * 0.8, "dir": Vector3(0, 1, 0), "spread": 5.0, "speed": 1.2, "size": 0.08, "explosiveness": 0.4}))
			t += 1.0


static func _glitch_ghost(arena, c: Vector3, dur: float) -> void:
	_res()
	_fx(arena, _quad, Vector3(c.x, 1.15, c.z), Vector3(1.25, 1.3, 1.0), ECHO, ECHO_W, {"mode": 5, "bb": 2, "cell": 1.0, "life": dur, "alpha": 1.0, "fade": minf(0.3, dur * 0.3), "prio": -1})
	var pad = SkillVfx._ground(arena, c, 0.8, ECHO, ECHO_W, {"mode": 0, "life": dur, "alpha": 0.35, "runes": 4, "spin": 0.5, "y": 0.08, "fade": 0.3})
	if pad != null:
		pad.material_override.set_shader_parameter("pulse", 9.0)
	_squares(arena, Vector3(c.x, 1.0, c.z), ECHO_W, 8, 0.4, {"emit_radius": 0.5, "speed": 1.2, "size": 0.1})


static func _glitch(arena, c: Vector3, r: float) -> void:
	_res()
	_fx(arena, _quad, Vector3(c.x, 1.0, c.z), Vector3.ONE * r * 0.7, ECHO, ECHO_W, {"mode": 5, "bb": 2, "cell": -1.0, "grow": 0.15, "life": 0.38, "alpha": 1.0, "fade": 0.15, "prio": -1})
	SkillVfx._ground(arena, c, r, ECHO, ECHO_W, {"mode": 1, "life": 0.35, "alpha": 0.85, "r0": 0.15, "y": 0.15})
	_squares(arena, Vector3(c.x, 1.0, c.z), ECHO, 16, 0.45, {"speed": r * 3.0, "size": 0.14, "gravity": Vector3(0, -3, 0)})
	_squares(arena, Vector3(c.x, 1.0, c.z), ECHO_W, 8, 0.35, {"speed": r * 2.2, "size": 0.1})
	# chromatic flicker: a cyan and a magenta ghost of the flash, a hair apart
	if _hq():
		SkillVfx._flare(arena, Vector3(c.x - 0.18, 1.0, c.z), Color(0.3, 0.9, 1.0), r * 0.9, 0.12)
		SkillVfx._flare(arena, Vector3(c.x + 0.18, 1.0, c.z), Color(1.0, 0.25, 0.8), r * 0.9, 0.12)
	SkillVfx._flash_light(arena, ECHO, c, 1.6, 0.3)


static func _override(arena, c: Vector3, r: float, dur: float) -> void:
	var big = r > 5.0
	_flat(arena, c, r, ECHO, ECHO_W, {"mode": 2, "grow": 0.5, "cell": clampf(r * 0.8, 4.0, 7.0), "flow": 0.8, "life": dur, "alpha": 0.5 if big else 0.7, "y": 0.07, "fade": 0.4, "prio": -4})
	if _hq():
		_flat(arena, c, r * 0.66, ECHO_W, ECHO, {"mode": 2, "grow": 0.4, "cell": 6.0, "flow": -1.4, "life": dur, "alpha": 0.4, "y": 0.09, "fade": 0.4, "prio": -3})
	_flat(arena, c, r * 0.36, ECHO, ECHO_W, {"mode": 2, "grow": 0.3, "cell": 3.0, "flow": 2.0, "life": dur, "alpha": 0.55, "y": 0.11, "fade": 0.4, "prio": -3})
	SkillVfx._ground(arena, c, r, ECHO, ECHO_W, {"mode": 1, "life": 0.6, "alpha": 0.9, "r0": 0.05, "y": 0.15})
	# three big geometric rings turning above the centre (tilted, counter-rotating)
	var rings = [[r * 0.5, 2.6, 0.32, 1.0, 12.0, 0.0], [r * 0.38, 3.3, -0.28, -1.6, 6.0, 1.0], [r * 0.27, 4.0, 0.18, 2.4, 24.0, 0.0]]
	for i in rings.size():
		var g = rings[i]
		var m = _flat(arena, c, float(g[0]), ECHO, ECHO_W, {"mode": 6, "cell": float(g[4]), "hexm": float(g[5]), "life": dur, "alpha": 0.45, "y": float(g[1]), "rot": Vector3(float(g[2]), 0.0, float(g[2]) * 0.5), "fade": 0.4, "prio": -1})
		if m != null:
			m.scale = Vector3.ONE * 0.05 * float(g[0])
			var tw = arena.create_tween()
			tw.tween_interval(0.1 * i)
			tw.tween_property(m, "scale", Vector3(float(g[0]), 1.0, float(g[0])), 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
			arena.create_tween().tween_property(m, "rotation:y", float(g[3]) * dur, dur)
	SkillVfx._particles(arena, Vector3(c.x, 0.3, c.z), ECHO.lerp(ECHO_W, 0.3), 36, minf(dur, 2.0), {"emit_radius": r * 0.85, "dir": Vector3(0, 1, 0), "spread": 8.0, "speed": 1.4, "size": 0.1, "explosiveness": 0.1})
	SkillVfx._flash_light(arena, ECHO, c, 3.0, 0.8)


static func _rule(arena, c: Vector3, mode: String, dur: float) -> void:
	_res()
	var ids = []
	for part in mode.split("+", false):
		var k = {"vector": 0, "area": 1, "return": 2}.get(part.strip_edges(), -1)
		if k >= 0 and not ids.has(k):
			ids.append(k)
	if ids.is_empty():
		ids = [0]
	var n = ids.size()
	for i in n:
		var x = (float(i) - (n - 1) * 0.5) * 1.1
		var m = _fx(arena, _quad, Vector3(c.x + x, 2.9, c.z), Vector3.ONE * 0.5, ECHO, ECHO_W, {"mode": 7, "bb": 2, "glyph": ids[i], "life": dur, "alpha": 1.0, "fade": 0.25, "prio": 1})
		if m != null:
			arena.create_tween().tween_property(m, "position:y", 3.25, dur).set_ease(Tween.EASE_OUT)
	_squares(arena, Vector3(c.x, 2.9, c.z), ECHO_W, 6, 0.4, {"emit_radius": 0.35, "speed": 1.0, "size": 0.07})
