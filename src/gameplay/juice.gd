class_name Juice
extends RefCounted
## Hit feel and impact visuals layered on top of CombatFx / SkillVfx (purely cosmetic, never touches combat state).
## Ideas from Juicee (MIT, github.com/Kelpekk/Juicee) and the usual "trauma" camera shake: directional camera kick, hit stop
## scaled by hit size, cosmetic knockback of the struck sprite, velocity-stretched sparks, impact frame, screen-space shockwave,
## debris and glowing ground cracks.
## Online: hits are called from Unit.take_damage on the host and from ClientArena when a puppet's hp drops; skill extras run
## inside SkillVfx.play, which the host already mirrors, so every machine draws them itself (no extra net traffic).
## Camera kick / shake / impact frame only follow what concerns the local player; hit stop is visual only (CombatFx.hit_stop:
## holds the player's and the target's sprite poses and the camera kick, never slows the game).
## Off on low effect quality (Settings.vfx_quality() == 0). Camera parts follow the screen-shake setting.

static var _spark_mat: StandardMaterial3D = null
static var _spark_mesh: QuadMesh = null
static var _debris_mesh: BoxMesh = null
static var _debris_mat: StandardMaterial3D = null
static var _dust_mat: StandardMaterial3D = null
static var _flash_mesh: QuadMesh = null
static var _flash_mat_base: ShaderMaterial = null
static var _wave_shader: Shader = null
static var _crack_shader: Shader = null
static var _arc_shader: Shader = null
static var _frame_layer: CanvasLayer = null
static var _frame_rect: ColorRect = null


static func _res() -> void:
	if _spark_mat != null:
		return
	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_spark_mat.vertex_color_use_as_albedo = true
	_spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_spark_mat.billboard_keep_scale = true
	var g = GradientTexture2D.new()
	var gr = Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	g.gradient = gr
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	g.width = 32
	g.height = 32
	_spark_mat.albedo_texture = g
	_spark_mesh = QuadMesh.new()
	_spark_mesh.size = Vector2(0.06, 0.55)   # long thin streak, stretched along velocity
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.16, 0.12, 0.14)
	_debris_mat = StandardMaterial3D.new()
	_debris_mat.albedo_color = Color(0.18, 0.2, 0.24)
	_debris_mat.roughness = 1.0
	_dust_mat = StandardMaterial3D.new()
	_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_mat.vertex_color_use_as_albedo = true
	_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_dust_mat.albedo_texture = g
	_flash_mesh = QuadMesh.new()
	_flash_mesh.size = Vector2(1, 1)
	_wave_shader = Shader.new()
	_wave_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float t = 0.0;      // 0..1 life
uniform float strength = 0.06;
void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float ring = smoothstep(t - 0.18, t, r) * (1.0 - smoothstep(t, t + 0.06, r));
	vec2 off = normalize(c + 1e-5) * ring * strength * (1.0 - t);
	vec3 col = texture(screen_tex, SCREEN_UV - off).rgb;
	col += vec3(0.55, 0.75, 0.9) * ring * (1.0 - t) * 0.35;
	ALBEDO = col;
	ALPHA = clamp(ring * 3.0, 0.0, 1.0) * (1.0 - t * 0.6);
}
"""
	_crack_shader = Shader.new()
	_crack_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform float life = 1.0;
uniform float grow = 1.0;
uniform vec4 glow : source_color = vec4(0.35, 0.7, 0.85, 1.0);
vec2 h2(vec2 p) { p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3))); return fract(sin(p) * 43758.5453); }
float edge(vec2 p) {   // distance to voronoi cell border
	vec2 i = floor(p); vec2 f = fract(p);
	float d1 = 8.0; float d2 = 8.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 g = vec2(float(x), float(y));
		vec2 o = h2(i + g);
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	return d2 - d1;
}
void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float a = atan(c.y, c.x);
	vec2 p = vec2(a * 2.2, log(r + 0.05) * 3.0);   // polar: cracks run outward
	float e = edge(p * 1.6);
	float crack = 1.0 - smoothstep(0.0, 0.07, e);
	float mask = (1.0 - smoothstep(grow * 0.75, grow, r)) * smoothstep(0.02, 0.12, r);
	float pit = 1.0 - smoothstep(0.0, 0.32, r);
	ALBEDO = mix(vec3(0.02, 0.03, 0.04), glow.rgb * 1.6, crack * 0.65 * life);
	ALPHA = clamp(crack * mask * 0.8 + pit * 0.5, 0.0, 1.0) * life;
}
"""
	_arc_shader = Shader.new()
	_arc_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;
uniform vec4 col : source_color = vec4(0.5, 0.8, 1.0, 1.0);
uniform float t = 0.0;       // 0..1 sweep progress
uniform float span = 1.9;    // radians
uniform float flip = 1.0;
vec2 h2(vec2 p) { return fract(sin(vec2(dot(p, vec2(12.9898, 78.233)), dot(p, vec2(39.3468, 11.135)))) * 43758.5453); }
void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float a = atan(c.x, -c.y) * flip;             // 0 = forward
	float head = mix(-span * 0.5, span * 0.5, t);
	float behind = head - a;                      // >0: already swept
	float trail = smoothstep(0.0, 0.05, behind) * (1.0 - smoothstep(0.0, span * 0.55, behind));
	float band = smoothstep(0.55, 0.78, r) * (1.0 - smoothstep(0.92, 1.0, r));
	float edge = (1.0 - smoothstep(0.0, 0.05, abs(r - 0.9))) * 1.5;
	float n = h2(floor(vec2(a * 18.0, r * 6.0 - TIME * 8.0))).x;
	float v = trail * (band * (0.55 + 0.45 * n) + edge) * (1.0 - t * 0.5);
	ALBEDO = mix(col.rgb, vec3(1.0), clamp(edge * trail, 0.0, 1.0) * 0.7) * v * 2.0;
	ALPHA = clamp(v, 0.0, 1.0);
}
"""


static func _ok(arena) -> bool:
	return arena != null and is_instance_valid(arena) and arena.is_inside_tree() and Settings.vfx_quality() >= 1


# ------------------------------------------------------------------ hit feel

## One hit landed. `source` may be null (online clients do not know the attacker).
static func hit(arena, target, source, amount: float) -> void:
	if not _ok(arena) or target == null or not is_instance_valid(target) or target.dead:
		return
	if arena.has_method("fx_hidden") and arena.fx_hidden(target.global_position):
		return
	var src = source if source != null and is_instance_valid(source) else null
	var src_pos = target.global_position + Vector3(-1, 0, 0)
	if src != null:
		src_pos = src.global_position
	elif arena.player != null and is_instance_valid(arena.player) and arena.player != target and arena.player.global_position.distance_to(target.global_position) < 8.0:
		src_pos = arena.player.global_position
	var dir = target.global_position - src_pos
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3(1, 0, 0)
	var big = amount >= 100.0 or amount >= target.max_hp * 0.08
	var by_player = src != null and src == arena.player
	var heroish = target.kind == "hero" or (src != null and src.kind == "hero") or target.kind in ["camp", "boss", "beast"]
	var building = target.kind in ["tower", "throne", "seal"]
	# hit stop (visual only) for the player's own hits on non-minions: the knockback also pauses at its peak
	var stop = 0.0
	if by_player and target.kind != "minion" and target.kind != "ranged_minion" and bool(Settings.get_value("hit_stop")):
		stop = 0.085 if big else 0.045
	# 1. cosmetic knockback of the painted sprite (snaps out, eases back); buildings do not move
	if not building:
		_knock(target, dir, (0.42 if big else 0.2) * (1.0 if heroish else 0.6), stop)
	# 2. sparks flying away from the attacker + 3. a short bright flash on the contact point (skipped for minion-only scuffles)
	if heroish or building or by_player:
		_sparks(arena, target.global_position + Vector3(0, 1.0, 0), dir, 22 if big else 10, Color(1.0, 0.85, 0.55))
		_flash(arena, target.global_position + Vector3(0, 1.1, 0) - dir * 0.3, 1.9 if big else 1.1)
	if by_player:
		# 4. the camera kicks along the hit direction (springs back), trauma shake on big hits
		arena.kick(dir * (0.32 if big else 0.14))
		if big:
			arena.shake(0.18)
		# 5. hit stop, longer for bigger hits (visual only, see CombatFx.hit_stop)
		if stop > 0.0:
			CombatFx.hit_stop(arena, stop, target)


## Called at the end of SkillVfx.play (host, offline and online clients alike): extra layers for some skill styles.
static func on_vfx(arena, style: String, color: Color, p: Dictionary) -> void:
	if not _ok(arena) or p.get("minor", false):
		return
	var own = false
	var near = false
	var pl = arena.player
	var c = p.get("center", p.get("origin", null))
	if c == null or not (c is Vector3):
		return
	if pl != null and is_instance_valid(pl) and not pl.dead:
		var o = p.get("origin", null)
		own = o is Vector3 and Vector2(o.x - pl.global_position.x, o.z - pl.global_position.z).length() < 1.2
		near = pl.global_position.distance_to(c) < float(p.get("radius", 3.0)) + 4.0
	var kit = p.has("fxk")   # the skill has its own FxKit recipe: keep sound and camera kick, skip the generic visuals
	match style:
		"slash":
			if p.get("origin", null) is Vector3 and p.get("dir", null) is Vector3:
				if not kit:
					sweep(arena, p["origin"], p["dir"], float(p.get("radius", 3.0)), color, 1.0, 110.0)
				_sfx(arena, "slash_hit", c)
				if own:
					arena.kick(p["dir"] * 0.18)
		"pillar", "slam":
			slam(arena, c, float(p.get("radius", 3.0)), color, own, near, kit)
		"nova", "vortex", "dome", "form_burst", "wave", "skyfall":
			_sfx(arena, "burst", c)
			if own or near:
				arena.shake(0.12 if own else 0.06)


static func _sfx(arena, cue: String, pos: Vector3) -> void:
	if arena.audio != null:
		arena.audio.play(cue, pos, false)   # every machine runs on_vfx itself, so no mirroring


static func _knock(u, dir: Vector3, dist: float, hold := 0.0) -> void:
	var s = u._sprite if "_sprite" in u else null
	if s == null or not is_instance_valid(s):
		return
	if s.has_meta("jz_base"):
		s.position = s.get_meta("jz_base")
	else:
		s.set_meta("jz_base", s.position)
	var base: Vector3 = s.get_meta("jz_base")
	var tw = s.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(s, "position", base + dir * dist, 0.04).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if hold > 0.0:
		tw.tween_interval(hold)   # hit stop: the struck sprite stays at the peak of the knock
	tw.tween_property(s, "position", base, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _sparks(arena, pos: Vector3, dir: Vector3, n: int, col: Color) -> void:
	_res()
	var p = CPUParticles3D.new()
	p.mesh = _spark_mesh
	p.material_override = _spark_mat
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = n
	p.lifetime = 0.32
	p.local_coords = false
	p.particle_flag_align_y = true          # streak follows its velocity
	p.direction = dir + Vector3(0, 0.35, 0)
	p.spread = 55.0
	p.initial_velocity_min = 7.0
	p.initial_velocity_max = 15.0
	p.gravity = Vector3(0, -14, 0)
	p.damping_min = 6.0
	p.damping_max = 10.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var ramp = Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.add_point(0.25, col)
	ramp.set_color(ramp.get_point_count() - 1, Color(col.r, col.g * 0.4, col.b * 0.2, 0.0))
	p.color_ramp = ramp
	arena.add_child(p)
	p.global_position = pos
	p.emitting = true
	arena.get_tree().create_timer(1.0).timeout.connect(p.queue_free)


static func _flash(arena, pos: Vector3, size: float) -> void:
	_res()
	var m = MeshInstance3D.new()
	m.mesh = _flash_mesh
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.no_depth_test = true
	var star = FxKit._tx("glint")   # a four-point glint reads as a struck blow; a plain glow disc read as a white ball
	mat.albedo_texture = star if star != null else _spark_mat.albedo_texture
	mat.albedo_color = Color(1, 0.95, 0.85, 0.9)
	m.material_override = mat
	arena.add_child(m)
	m.global_position = pos
	size *= 0.8
	m.scale = Vector3.ONE * size * 0.4
	var tw = m.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(m, "scale", Vector3.ONE * size, 0.05)
	tw.parallel().tween_property(mat, "albedo_color", Color(1, 0.9, 0.7, 0.0), 0.12).set_delay(0.03)
	tw.tween_callback(m.queue_free)


# ------------------------------------------------------------------ skill extras

## Big sweeping arc for a melee cone skill: a bright crescent that sweeps across the cone instead of a static ring.
static func sweep(arena, origin: Vector3, dir: Vector3, radius: float, col: Color, flip := 1.0, span_deg := 110.0) -> void:
	if not _ok(arena):
		return
	_res()
	var m = MeshInstance3D.new()
	var q = PlaneMesh.new()
	q.size = Vector2(radius * 2.2, radius * 2.2)
	m.mesh = q
	var mat = ShaderMaterial.new()
	mat.shader = _arc_shader
	mat.set_shader_parameter("col", col.lightened(0.25))
	mat.set_shader_parameter("span", deg_to_rad(span_deg))
	mat.set_shader_parameter("flip", flip)
	mat.render_priority = 9
	m.material_override = mat
	arena.add_child(m)
	m.global_position = origin + Vector3(0, 0.9, 0)
	m.rotation.y = atan2(dir.x, dir.z) + PI
	var tw = m.create_tween()
	tw.tween_method(func(v): mat.set_shader_parameter("t", v), 0.0, 1.0, 0.2 if span_deg < 300.0 else 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(m.queue_free)
	_dust_ring(arena, origin, radius * 0.6, 14)


## Heavy ground slam (pillar / slam skills): shockwave distortion, debris, dust, glowing ground cracks; the impact frame,
## camera punch and hit stop only when it is the local player's own skill (`own`), a lighter shake when the player is `near`.
static func slam(arena, center: Vector3, radius: float, col: Color, own := false, near := false, sound_only := false) -> void:
	if not _ok(arena):
		return
	_res()
	var heavy = radius >= 2.8
	_sfx(arena, "slam" if heavy else "impact_big", center)
	if own:
		if heavy:
			impact_frame(arena)
		arena.kick(Vector3(0, -0.9 if heavy else -0.5, 0))
		arena.shake(0.45 if heavy else 0.25)
		CombatFx.hit_stop(arena, 0.12 if heavy else 0.07)   # visual only (player pose + camera kick)
	elif near:
		arena.shake(0.2 if heavy else 0.1)
	if sound_only:
		return
	# shockwave (screen-space refraction ring)
	var w = MeshInstance3D.new()
	var pm = PlaneMesh.new()
	pm.size = Vector2(minf(radius, 4.0) * 3.2, minf(radius, 4.0) * 3.2)
	w.mesh = pm
	var wm = ShaderMaterial.new()
	wm.shader = _wave_shader
	wm.render_priority = 10
	w.material_override = wm
	arena.add_child(w)
	w.global_position = center + Vector3(0, 0.15, 0)
	var tw = w.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_method(func(v): wm.set_shader_parameter("t", v), 0.0, 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(w.queue_free)
	# ground cracks that glow and fade
	var c = MeshInstance3D.new()
	var cp = PlaneMesh.new()
	var cr = minf(radius, 3.0)   # wide ultimates: keep the crack around the impact point, not across the screen
	cp.size = Vector2(cr * 2.4, cr * 2.4)
	c.mesh = cp
	var cm = ShaderMaterial.new()
	cm.shader = _crack_shader
	cm.set_shader_parameter("glow", col.lightened(0.3))
	cm.render_priority = 2
	c.material_override = cm
	arena.add_child(c)
	c.global_position = center + Vector3(0, 0.04, 0)
	c.rotation.y = randf() * TAU
	var tc = c.create_tween()
	tc.tween_method(func(v): cm.set_shader_parameter("grow", v), 0.2, 1.0, 0.12)
	tc.tween_interval(1.4)
	tc.tween_method(func(v): cm.set_shader_parameter("life", v), 1.0, 0.0, 1.2)
	tc.tween_callback(c.queue_free)
	# debris chunks thrown up
	var d = CPUParticles3D.new()
	d.mesh = _debris_mesh
	d.material_override = _debris_mat
	d.one_shot = true
	d.explosiveness = 0.95
	d.amount = 26 if heavy else 12
	d.lifetime = 1.1
	d.local_coords = false
	d.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	d.emission_sphere_radius = minf(radius, 3.0) * 0.35
	d.direction = Vector3(0, 1, 0)
	d.spread = 50.0
	d.initial_velocity_min = 6.0
	d.initial_velocity_max = 11.0
	d.gravity = Vector3(0, -26, 0)
	d.angular_velocity_min = -720.0
	d.angular_velocity_max = 720.0
	d.particle_flag_rotate_y = true
	d.scale_amount_min = 0.6
	d.scale_amount_max = 1.8
	arena.add_child(d)
	d.global_position = center + Vector3(0, 0.2, 0)
	d.emitting = true
	arena.get_tree().create_timer(2.0).timeout.connect(d.queue_free)
	_dust_ring(arena, center, radius, 34 if heavy else 18)
	_sparks(arena, center + Vector3(0, 0.4, 0), Vector3.UP, 40 if heavy else 20, col.lightened(0.4))


static func _dust_ring(arena, center: Vector3, radius: float, n: int) -> void:
	var p = CPUParticles3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	p.mesh = q
	p.material_override = _dust_mat
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = n
	p.lifetime = 0.9
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius * 0.4
	p.emission_ring_inner_radius = radius * 0.2
	p.emission_ring_height = 0.1
	p.direction = Vector3(1, 0.15, 0)
	p.spread = 180.0
	p.flatness = 0.85
	p.initial_velocity_min = radius * 2.0
	p.initial_velocity_max = radius * 3.2
	p.damping_min = radius * 2.5
	p.damping_max = radius * 3.5
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.6
	var ramp = Gradient.new()
	ramp.set_color(0, Color(0.55, 0.6, 0.68, 0.55))
	ramp.set_color(1, Color(0.4, 0.45, 0.5, 0.0))
	p.color_ramp = ramp
	var sc = Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = sc
	arena.add_child(p)
	p.global_position = center + Vector3(0, 0.3, 0)
	p.emitting = true
	arena.get_tree().create_timer(1.6).timeout.connect(p.queue_free)


## Two-frame "impact frame": inverted high-contrast flash, then a white flash that fades (anime-style).
static func impact_frame(arena) -> void:
	if _frame_layer == null or not is_instance_valid(_frame_layer):
		_frame_layer = CanvasLayer.new()
		_frame_layer.layer = 50
		_frame_rect = ColorRect.new()
		_frame_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_frame_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sm = ShaderMaterial.new()
		var sh = Shader.new()
		sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float mode = 0.0;   // 1 = invert, 0..1 white fade otherwise
uniform float white = 0.0;
void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	vec3 inv = vec3(step(0.32, l)) * vec3(0.9, 0.97, 1.0);
	vec3 o = mix(c, vec3(1.0) - inv, mode);
	o = mix(o, vec3(1.0), white);
	COLOR = vec4(o, 1.0);
}
"""
		sm.shader = sh
		_frame_rect.material = sm
		_frame_layer.add_child(_frame_rect)
		arena.add_child(_frame_layer)
	_frame_rect.visible = true
	var m: ShaderMaterial = _frame_rect.material
	m.set_shader_parameter("mode", 1.0)
	m.set_shader_parameter("white", 0.0)
	var tw = _frame_rect.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_interval(0.05)
	tw.tween_callback(func(): m.set_shader_parameter("mode", 0.0); m.set_shader_parameter("white", 0.55))
	tw.tween_method(func(v): m.set_shader_parameter("white", v), 0.55, 0.0, 0.14)
	tw.tween_callback(func(): _frame_rect.visible = false)
