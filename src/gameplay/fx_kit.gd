class_name FxKit
extends RefCounted
## Hand-made-looking skill effects, data driven (assets/data/fx_kit.json). Purely cosmetic.
##
## Every hero skill can have its own recipe, keyed "<hero_id>.<skill key>" (e.g. "selena.Q"). A recipe is a list of
## layers; each layer is one textured particle burst, ground decal, slash arc, beam, lightning bolt or flash light.
## Textures are baked by tools/fx-kit/make_textures.py into assets/vfx/kit/ (our own art, no third-party files).
##
## Hook: SkillVfx.play() calls FxKit.play() when the args carry "fxk" (set by Skills._vfx). SkillVfx.play mirrors
## itself to online clients before drawing, so clients draw the same recipe without any extra network traffic.
## A recipe replaces the old generic style of that skill; Juice.on_vfx still adds the impact sound / shake.
##
## Layer keys (all optional except "type"):
##   type   burst | decal | arc | beam | bolt | light
##   at     center | origin | from | to | mid | front   (anchor point, ground level)   y: height above it
##   delay  seconds before this layer starts          hq: true = skipped on low effect quality
##   colors list of colour tokens: "$c" skill colour, "$a" hero accent, "$d" dark skill colour, "$l" light, "$w" white,
##          "$k" near black, or "#rrggbb" / "#rrggbbaa"
##   tex    texture name in assets/vfx/kit (smoke, flame, wisp, orb, glint, spark, shard, droplet, ink, feather, cards,
##          gear, bone, bubble, cross, needle, ring, crack, ripple, circle, clock, slash, beam, chainrow, noise,
##          ribbon, paper, star, fly, mask, grain (2x2 sheets), web, thread, cage, tentacle, zigzag)
##   blend  add | mix
## burst:  amount, life, size [min,max], speed [min,max], dir [x,y,z], spread, gravity [x,y,z], damping, radial, orbit,
##         tangent, emit point|sphere|ring|box|line, emit_r (m) / emit_rk (x skill radius), box [x,y,z], explosiveness,
##         align billboard|velocity|ground, stretch, erode, soft, spin [min,max] deg/s, scale grow|shrink|pop|const,
##         fade [in,out] (fractions of life), dur (stream for that many seconds instead of one shot), frames (atlas cells)
## decal:  size (m) / size_rk, life, grow [from,to,secs], spin (rad/s), erode, alpha, fade_in
## arc:    r_in / r_out (x radius or m with "_m"), arc (deg), sweep (secs), life, flip, tilt (deg), yaw_ofs (deg), y
## beam:   width, life, tile, scroll, erode, upright (true = vertical ribbon), sky (true = from high above `at` down)
## bolt:   width, life, jag, segs, flicker (how many re-strikes), sky (height of the top end, 0 = from->to)
## light:  energy, life

const KIT := "res://assets/vfx/kit/"
const ATLAS := ["smoke", "wisp", "flame", "orb", "shard", "droplet", "ink", "feather", "cards", "gear", "bone", "ribbon", "paper", "star", "fly", "mask", "grain"]   # 2x2 sheets

static var _d: Dictionary = {}
static var _tex: Dictionary = {}
static var _pmats: Dictionary = {}
static var _quad: QuadMesh = null
static var _plane: PlaneMesh = null
static var _sh: Dictionary = {}


static func _data() -> Dictionary:
	if _d.is_empty():
		_d = GameData.load_json("res://assets/data/fx_kit.json")
		if _d.is_empty():
			_d = {"skills": {}}
	return _d


static func recipe(key: String):
	return _data().get("skills", {}).get(key, null)


static func has_recipe(key: String) -> bool:
	return recipe(key) != null


## True when the recipe asks to keep the old pixel sprite of the skill (Skills._vfx) — default false.
static func keeps_pfx(key: String) -> bool:
	var r = recipe(key)
	return r is Dictionary and bool(r.get("keep_pfx", false))


## True when the recipe is drawn on top of the skill's existing special style (keeps e.g. 墨渊's ink styles).
static func is_overlay(key: String) -> bool:
	var r = recipe(key)
	return r is Dictionary and bool(r.get("overlay", false))


## Per-target hit flash of a skill that has a recipe: "<key>.hit" when written, else the shared "_hit" streaks.
## Local only (like the old hit spark). Returns false when the skill has no recipe at all.
static func hit(arena, key: String, color: Color, acc: Color, pos: Vector3, from: Vector3) -> bool:
	if key == "" or not has_recipe(key):
		return false
	var k = key + ".hit" if has_recipe(key + ".hit") else "_hit"
	if not has_recipe(k):
		return false
	var c = Vector3(pos.x, 0, pos.z)
	var d = c - Vector3(from.x, 0, from.z)
	play(arena, k, color, acc, {"center": c, "origin": c, "from": c - (d.normalized() if d.length() > 0.1 else Vector3.FORWARD), "to": c,
		"dir": d.normalized() if d.length() > 0.1 else Vector3.FORWARD, "radius": 1.0})
	return true


## Projectile flight look ("<hero>.<key>.proj"): every burst layer becomes an emitter carried by `node`.
## Returns false when there is no such recipe (the projectile then builds its old look). Local only, like the old mesh.
static func attach(node: Node3D, key: String, color: Color, acc: Color, radius: float = 1.0) -> bool:
	var r = recipe(key)
	if r == null:
		return false
	var layers = r if r is Array else r.get("layers", [])
	var q = Settings.vfx_quality()
	var p = {"center": Vector3.ZERO, "origin": Vector3.ZERO, "from": Vector3.ZERO, "to": Vector3(0, 0, -1), "dir": Vector3(0, 0, -1), "radius": radius}
	var trails = []
	for L in layers:
		if not (L is Dictionary) or (q == 0 and L.get("hq", false)):
			continue
		if str(L.get("type", "burst")) == "light":
			continue
		var ps = _burst(node, L, color, acc, p, true)
		if ps != null and not L.get("local", false):
			trails.append(ps)
	node.set_meta("fxk_trails", trails)
	return true


## Lets the trails of an attached projectile fade out where it ended instead of vanishing with it.
static func detach(node: Node3D, arena) -> void:
	if not node.has_meta("fxk_trails"):
		return
	for ps in node.get_meta("fxk_trails"):
		if not is_instance_valid(ps):
			continue
		var gt = ps.global_transform
		ps.emitting = false
		node.remove_child(ps)
		arena.add_child(ps)
		ps.global_transform = gt
		var t = ps.lifetime * (1.0 + ps.lifetime_randomness) + 0.2
		arena.get_tree().create_timer(t).timeout.connect(func():
			if is_instance_valid(ps):
				ps.queue_free())
	node.remove_meta("fxk_trails")


## Plays the recipe of `key` (e.g. "lila.R"). Returns false when the skill has no recipe.
static func play(arena, key: String, color: Color, acc: Color, p: Dictionary) -> bool:
	var r = recipe(key)
	if r == null:
		return false
	var layers = r if r is Array else r.get("layers", [])
	var q = Settings.vfx_quality()
	var seed = randf() * 10.0
	for layer in layers:
		if not (layer is Dictionary):
			continue
		if q == 0 and layer.get("hq", false):
			continue
		var d = float(layer.get("delay", 0.0))
		if d > 0.0:
			var L = layer
			arena.get_tree().create_timer(d).timeout.connect(func():
				if is_instance_valid(arena) and arena.is_inside_tree():
					_layer(arena, L, color, acc, p, seed))
		else:
			_layer(arena, layer, color, acc, p, seed)
	return true


static func _layer(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, seed: float) -> void:
	match str(L.get("type", "burst")):
		"burst":
			_burst(arena, L, color, acc, p)
		"decal":
			_decal(arena, L, color, acc, p, seed)
		"arc":
			_arc(arena, L, color, acc, p, seed)
		"beam":
			_beam(arena, L, color, acc, p, seed)
		"bolt":
			_bolt(arena, L, color, acc, p, seed)
		"light":
			var c = _col(str(L.get("colors", ["$c"])[0]), color, acc)
			SkillVfx._flash_light(arena, c, _pt(p, str(L.get("at", "center"))), float(L.get("energy", 2.0)), float(L.get("life", 0.3)))


# ------------------------------------------------------------------ helpers

static func _tx(name: String) -> Texture2D:
	if not _tex.has(name):
		var path = KIT + name + ".png"
		_tex[name] = load(path) if ResourceLoader.exists(path) else null
	return _tex[name]


static func _shader(name: String) -> Shader:
	if not _sh.has(name):
		_sh[name] = load("res://assets/shaders/" + name + ".gdshader")
	return _sh[name]


static func _col(tok: String, color: Color, acc: Color) -> Color:
	match tok:
		"$c":
			return color
		"$a":
			return acc
		"$d":
			return color.darkened(0.55)
		"$l":
			return color.lerp(Color.WHITE, 0.55)
		"$w":
			return Color(1, 1, 1)
		"$k":
			return Color(0.06, 0.05, 0.07)
	if tok.begins_with("$c:"):   # "$c:0.4" = skill colour mixed 40 % toward the accent
		return color.lerp(acc, float(tok.substr(3)))
	return Color.from_string(tok, color)


static func _cols(L: Dictionary, color: Color, acc: Color) -> Array:
	var out = []
	for t in L.get("colors", ["$l", "$c"]):
		out.append(_col(str(t), color, acc))
	return out


static func _v3(a, fallback: Vector3) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _rng(a, fallback: Vector2) -> Vector2:
	if a is Array and a.size() >= 2:
		return Vector2(float(a[0]), float(a[1]))
	if a is float or a is int:
		return Vector2(float(a), float(a))
	return fallback


static func _flat(v) -> Vector3:
	if v is Vector3:
		return Vector3(v.x, 0.0, v.z)
	return Vector3.ZERO


static func _pt(p: Dictionary, at: String) -> Vector3:
	var o = _flat(p.get("origin", p.get("center", p.get("from", Vector3.ZERO))))
	var c = _flat(p.get("center", o))
	var f = _flat(p.get("from", o))
	var t = _flat(p.get("to", c))
	match at:
		"origin":
			return o
		"from":
			return f
		"to":
			return t
		"mid":
			return (f + t) * 0.5
		"front":
			return o + _dir(p) * _rad(p) * 0.6
	return c


static func _dir(p: Dictionary) -> Vector3:
	var d = p.get("dir", null)
	if d is Vector3 and Vector2(d.x, d.z).length() > 0.01:
		return Vector3(d.x, 0, d.z).normalized()
	if p.has("from") and p.has("to"):
		var v = _flat(p["to"]) - _flat(p["from"])
		if v.length() > 0.01:
			return v.normalized()
	return Vector3(0, 0, -1)


static func _rad(p: Dictionary) -> float:
	return maxf(0.5, float(p.get("radius", 1.5)))


static func _yaw(d: Vector3) -> float:
	return atan2(d.x, d.z)


static func _ramp(cols: Array, fade: Vector2, alpha: float) -> Gradient:
	var n = cols.size()
	var times = [0.0, 1.0, clampf(fade.x, 0.0, 1.0), clampf(1.0 - fade.y, 0.0, 1.0)]
	for i in n:
		times.append(0.0 if n == 1 else float(i) / float(n - 1))
	times.sort()
	var offs = PackedFloat32Array()
	var cs = PackedColorArray()
	var last = -1.0
	for t in times:
		if t - last < 0.002:
			continue
		last = t
		var c: Color = cols[0]
		if n > 1:
			var f = t * float(n - 1)
			var i0 = mini(int(floor(f)), n - 2)
			c = (cols[i0] as Color).lerp(cols[i0 + 1], f - float(i0))
		var env = 1.0
		if fade.x > 0.0 and t < fade.x:
			env = t / fade.x
		elif fade.y > 0.0 and t > 1.0 - fade.y:
			env = (1.0 - t) / fade.y
		offs.append(t)
		cs.append(Color(c.r, c.g, c.b, c.a * alpha * clampf(env, 0.0, 1.0)))
	var g = Gradient.new()
	g.offsets = offs
	g.colors = cs
	return g


static func _curve(kind: String) -> Curve:
	var c = Curve.new()
	match kind:
		"grow":
			c.add_point(Vector2(0, 0.35))
			c.add_point(Vector2(1, 1.0))
		"shrink":
			c.add_point(Vector2(0, 1.0))
			c.add_point(Vector2(1, 0.1))
		"pop":
			c.add_point(Vector2(0, 0.15))
			c.add_point(Vector2(0.18, 1.0))
			c.add_point(Vector2(1, 0.7))
		_:
			c.add_point(Vector2(0, 1.0))
			c.add_point(Vector2(1, 1.0))
	return c


static func _pmat(L: Dictionary) -> ShaderMaterial:
	var tex = str(L.get("tex", "smoke"))
	var blend = str(L.get("blend", "add"))
	var align = str(L.get("align", "billboard"))
	var mode = 1 if align == "velocity" else (2 if align == "ground" else 0)
	var frames = int(L.get("frames", 2 if tex in ATLAS else 1))
	var key = "%s|%s|%d|%d|%.2f|%.2f|%.2f|%.2f|%d" % [tex, blend, mode, frames, float(L.get("erode", 0.6)), float(L.get("soft", 0.18)),
		float(L.get("intensity", 1.0)), float(L.get("stretch", 1.0)), int(L.get("prio", 0))]
	if _pmats.has(key):
		return _pmats[key]
	var m = ShaderMaterial.new()
	m.shader = _shader("fxk_particle_add" if blend == "add" else "fxk_particle_mix")
	m.set_shader_parameter("tex", _tx(tex))
	m.set_shader_parameter("noise_tex", _tx("noise"))
	m.set_shader_parameter("hframes", frames)
	m.set_shader_parameter("vframes", frames)
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("erode", float(L.get("erode", 0.6)))
	m.set_shader_parameter("soft", float(L.get("soft", 0.18)))
	m.set_shader_parameter("intensity", float(L.get("intensity", 1.0)))
	m.set_shader_parameter("stretch", float(L.get("stretch", 1.0)))
	m.render_priority = int(L.get("prio", 0))
	_pmats[key] = m
	return m


static func _smat(L: Dictionary, kind: int, cols: Array, seed: float) -> ShaderMaterial:
	var m = ShaderMaterial.new()
	m.shader = _shader("fxk_surface_add" if str(L.get("blend", "add")) == "add" else "fxk_surface_mix")
	m.set_shader_parameter("tex", _tx(str(L.get("tex", "ring"))))
	m.set_shader_parameter("noise_tex", _tx("noise"))
	m.set_shader_parameter("kind", kind)
	var c1: Color = cols[0]
	var c2: Color = cols[1] if cols.size() > 1 else cols[0]
	m.set_shader_parameter("color", c1)
	m.set_shader_parameter("color2", c2)
	m.set_shader_parameter("life", float(L.get("life", 0.6)))
	m.set_shader_parameter("alpha", float(L.get("alpha", 1.0)))
	m.set_shader_parameter("erode", float(L.get("erode", 0.8)))
	m.set_shader_parameter("spin", float(L.get("spin", 0.0)))
	m.set_shader_parameter("fade_in", float(L.get("fade_in", 0.06)))
	m.set_shader_parameter("sweep", float(L.get("sweep", 0.14)))
	m.set_shader_parameter("tile", float(L.get("tile", 1.0)))
	m.set_shader_parameter("scroll", float(L.get("scroll", 2.0)))
	m.set_shader_parameter("intensity", float(L.get("intensity", 1.0)))
	m.set_shader_parameter("seed", seed + randf())
	var tn = str(L.get("tex", "ring"))
	var cells = int(L.get("frames", 2 if tn in ATLAS else 1))
	m.set_shader_parameter("cells", cells)
	m.set_shader_parameter("cell", Vector2(randi() % cells, randi() % cells) if cells > 1 else Vector2.ZERO)
	m.set_shader_parameter("age", 0.0)
	m.render_priority = int(L.get("prio", -1 if kind != 0 else -3))
	return m


static func _ground_ok() -> bool:
	return VfxStyle.live_ground < int(VfxStyle.cap("max_live_ground", 28)) + 12


static func _track(arena, node: Node3D) -> void:
	arena.add_child(node)
	VfxStyle.live_ground += 1
	node.tree_exited.connect(SkillVfx._dec_ground)


static func _age(arena, node: Node3D, mat: ShaderMaterial, life: float) -> void:
	var tw = arena.create_tween()
	tw.tween_property(mat, "shader_parameter/age", life, life)
	tw.tween_callback(node.queue_free)


# ------------------------------------------------------------------ layers

static func _burst(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, attached := false) -> CPUParticles3D:
	var q = Settings.vfx_quality()
	var amount = float(L.get("amount", 16))
	var n = maxi(2, int(amount * Settings.vfx_scale() * (0.55 if q == 0 else 1.0)))
	n = mini(n, int(VfxStyle.cap("burst_amount_max", 48)) + 16)
	if not attached and VfxStyle.live_particles + n > int(VfxStyle.cap("max_live_particles", 420)) + 120:
		return null
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(1, 1)
	var r = _rad(p)
	var life = float(L.get("life", 0.6))
	var ps = CPUParticles3D.new()
	ps.mesh = _quad
	ps.material_override = _pmat(L)
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.amount = n
	ps.lifetime = life
	ps.lifetime_randomness = float(L.get("life_rand", 0.35))
	var dur = float(L.get("dur", 0.0))
	if attached:
		dur = 0.0
		ps.local_coords = bool(L.get("local", false))   # local: stays with the projectile (its head); else a trail left behind
	ps.one_shot = dur <= 0.0 and not attached
	ps.explosiveness = float(L.get("explosiveness", 0.0 if attached else (0.9 if dur <= 0.0 else 0.0)))
	ps.randomness = 0.5
	ps.direction = _v3(L.get("dir", null), Vector3(0, 1, 0))
	ps.spread = float(L.get("spread", 180.0))
	var sp = _rng(L.get("speed", null), Vector2(1.0, 3.0)) * (r if L.get("speed_rk", false) else 1.0)
	ps.initial_velocity_min = sp.x
	ps.initial_velocity_max = sp.y
	ps.gravity = _v3(L.get("gravity", null), Vector3.ZERO)
	var damp = _rng(L.get("damping", null), Vector2.ZERO)
	ps.damping_min = damp.x
	ps.damping_max = damp.y
	if L.has("radial"):
		var ra = _rng(L["radial"], Vector2.ZERO) * (r if L.get("speed_rk", false) else 1.0)
		ps.radial_accel_min = ra.x
		ps.radial_accel_max = ra.y
	if L.has("tangent"):
		var ta = _rng(L["tangent"], Vector2.ZERO)
		ps.tangential_accel_min = ta.x
		ps.tangential_accel_max = ta.y
	if L.has("orbit"):
		var ov = _rng(L["orbit"], Vector2.ZERO)
		ps.orbit_velocity_min = ov.x
		ps.orbit_velocity_max = ov.y
	var sz = _rng(L.get("size", null), Vector2(0.4, 0.8)) * (r if L.get("size_rk", false) else 1.0)
	ps.scale_amount_min = sz.x
	ps.scale_amount_max = sz.y
	ps.scale_amount_curve = _curve(str(L.get("scale", "grow")))
	var spin = _rng(L.get("spin", null), Vector2(-40, 40))
	ps.angular_velocity_min = spin.x
	ps.angular_velocity_max = spin.y
	if L.get("rot", true):
		ps.angle_min = 0.0
		ps.angle_max = 360.0
	ps.anim_offset_min = 0.0
	ps.anim_offset_max = 1.0
	ps.particle_flag_align_y = str(L.get("align", "")) == "velocity"
	var cols = _cols(L, color, acc)
	ps.color = Color.WHITE
	ps.color_ramp = _ramp(cols, _rng(L.get("fade", null), Vector2(0.08, 0.3)), float(L.get("alpha", 1.0)))
	var at = str(L.get("at", "center"))
	var pos = _pt(p, at)
	var yaw = _yaw(_dir(p))
	match str(L.get("emit", "point")):
		"sphere":
			ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			ps.emission_sphere_radius = _er(L, r)
		"ring":
			ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
			ps.emission_ring_axis = Vector3.UP
			ps.emission_ring_radius = _er(L, r)
			ps.emission_ring_inner_radius = _er(L, r) * float(L.get("inner", 0.85))
			ps.emission_ring_height = float(L.get("ring_h", 0.1))
		"box":
			ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			ps.emission_box_extents = _v3(L.get("box", null), Vector3(r, 0.2, r))
		"line":
			var f = _pt(p, "from")
			var t = _pt(p, "to")
			var len = maxf(0.5, f.distance_to(t))
			pos = (f + t) * 0.5
			if (t - f).length() > 0.01:
				yaw = _yaw((t - f).normalized())
			ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			ps.emission_box_extents = Vector3(float(L.get("line_w", 0.35)), 0.15, len * 0.5)
	ps.position = pos + Vector3(0, float(L.get("y", 0.0 if attached else 0.6)), 0)
	if L.get("face", true):
		ps.rotation.y = yaw
	ps.emitting = true
	arena.add_child(ps)
	if attached:   # owned by the projectile (not counted against the effect budget; a handful per shot)
		return ps
	VfxStyle.live_particles += n
	ps.tree_exited.connect(VfxStyle.release_particles.bind(n))
	if dur > 0.0:
		arena.get_tree().create_timer(dur).timeout.connect(func():
			if is_instance_valid(ps):
				ps.emitting = false)
	arena.get_tree().create_timer(dur + life * (1.0 + ps.lifetime_randomness) + 0.3).timeout.connect(func():
		if is_instance_valid(ps):
			ps.queue_free())
	return ps


static func _er(L: Dictionary, r: float) -> float:
	if L.has("emit_rk"):
		return float(L["emit_rk"]) * r
	return float(L.get("emit_r", 0.4))


static func _decal(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, seed: float) -> void:
	if not _ground_ok():
		return
	if _plane == null:
		_plane = PlaneMesh.new()
		_plane.size = Vector2(2, 2)
	var r = _rad(p)
	var size = float(L["size_rk"]) * r if L.has("size_rk") else float(L.get("size", 2.0))
	var life = float(L.get("life", 0.8))
	var m = MeshInstance3D.new()
	m.mesh = _plane
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat = _smat(L, 0, _cols(L, color, acc), seed)
	m.material_override = mat
	m.position = _pt(p, str(L.get("at", "center"))) + Vector3(0, float(L.get("y", 0.07)), 0)
	m.rotation.y = randf() * TAU if L.get("rand_rot", true) else _yaw(_dir(p))
	var g = L.get("grow", [1.0, 1.0, 0.0])
	m.scale = Vector3.ONE * size * float(g[0])
	_track(arena, m)
	if float(g[2]) > 0.0:
		var tw = arena.create_tween()
		tw.tween_property(m, "scale", Vector3.ONE * size * float(g[1]), float(g[2])).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_age(arena, m, mat, life)


## Flat ring-sector mesh. UV.x runs from the start of the swing (0) to its end (1); UV.y from the outer edge (0) in (1).
static func _arc_mesh(r_in: float, r_out: float, a0: float, a1: float) -> ArrayMesh:
	var segs = 26
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var t0 = float(i) / segs
		var t1 = float(i + 1) / segs
		var b0 = lerpf(a0, a1, t0)
		var b1 = lerpf(a0, a1, t1)
		var o0 = Vector3(sin(b0), 0, cos(b0)) * r_out
		var o1 = Vector3(sin(b1), 0, cos(b1)) * r_out
		var i0 = Vector3(sin(b0), 0, cos(b0)) * r_in
		var i1 = Vector3(sin(b1), 0, cos(b1)) * r_in
		for v in [[o0, Vector2(t0, 0)], [o1, Vector2(t1, 0)], [i1, Vector2(t1, 1)], [o0, Vector2(t0, 0)], [i1, Vector2(t1, 1)], [i0, Vector2(t0, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()


static func _arc(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, seed: float) -> void:
	if not _ground_ok():
		return
	var r = _rad(p)
	var r_out = float(L["r_out_m"]) if L.has("r_out_m") else float(L.get("r_out", 1.05)) * r
	var r_in = float(L["r_in_m"]) if L.has("r_in_m") else float(L.get("r_in", 0.45)) * r
	var arc = deg_to_rad(float(L.get("arc", 120.0)))
	var flip = -1.0 if L.get("flip", false) else 1.0
	var mi = MeshInstance3D.new()
	mi.mesh = _arc_mesh(r_in, r_out, -arc * 0.5 * flip, arc * 0.5 * flip)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var L2 = L.duplicate()
	if not L2.has("tex"):
		L2["tex"] = "slash"
	var mat = _smat(L2, 1, _cols(L, color, acc), seed)
	mi.material_override = mat
	mi.position = _pt(p, str(L.get("at", "origin"))) + Vector3(0, float(L.get("y", 0.9)), 0)
	mi.rotation = Vector3(deg_to_rad(float(L.get("tilt", 0.0))), _yaw(_dir(p)) + deg_to_rad(float(L.get("yaw_ofs", 0.0))), 0)
	_track(arena, mi)
	_age(arena, mi, mat, float(L.get("life", 0.35)))


static func _beam(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, seed: float) -> void:
	if not _ground_ok():
		return
	var a = _pt(p, str(L.get("from_at", "from")))
	var b = _pt(p, str(L.get("to_at", "to")))
	var w = float(L.get("width", 0.8))
	if L.get("sky", false):
		b = _pt(p, str(L.get("at", "center")))
		a = b + Vector3(0, float(L.get("height", 14.0)), 0)
	var len = maxf(0.3, a.distance_to(b))
	var q = QuadMesh.new()
	q.size = Vector2(len, w)
	var mi = MeshInstance3D.new()
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var L2 = L.duplicate()
	if not L2.has("tex"):
		L2["tex"] = "beam"
	if not L2.has("tile"):
		L2["tile"] = maxf(1.0, len / maxf(w * 2.0, 0.5))
	var mat = _smat(L2, 2, _cols(L, color, acc), seed)
	mi.material_override = mat
	var y = float(L.get("y", 0.9))
	var axis = (b - a).normalized()
	var mid = (a + b) * 0.5 + Vector3(0, y, 0)
	var side: Vector3
	if L.get("sky", false) or L.get("upright", false):
		var cam = arena.get_viewport().get_camera_3d()
		var to_cam = (cam.global_position - mid).normalized() if cam != null else Vector3(0, 1, 1).normalized()
		side = axis.cross(to_cam)
		if side.length() < 0.01:
			side = Vector3.RIGHT
	else:
		side = Vector3.UP.cross(axis)
	side = side.normalized()
	mi.transform = Transform3D(Basis(axis, side, axis.cross(side).normalized()), mid)   # arena sits at the world origin
	_track(arena, mi)
	_age(arena, mi, mat, float(L.get("life", 0.35)))


static func _bolt_mesh(pts: PackedVector3Array, w: float, side: Vector3) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n = pts.size()
	for i in n - 1:
		var t0 = float(i) / float(n - 1)
		var t1 = float(i + 1) / float(n - 1)
		var w0 = w * (1.0 - 0.6 * t0)
		var w1 = w * (1.0 - 0.6 * t1)
		var a0 = pts[i] + side * w0 * 0.5
		var b0 = pts[i] - side * w0 * 0.5
		var a1 = pts[i + 1] + side * w1 * 0.5
		var b1 = pts[i + 1] - side * w1 * 0.5
		for v in [[a0, Vector2(t0, 0)], [a1, Vector2(t1, 0)], [b1, Vector2(t1, 1)], [a0, Vector2(t0, 0)], [b1, Vector2(t1, 1)], [b0, Vector2(t0, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()


static func _bolt(arena, L: Dictionary, color: Color, acc: Color, p: Dictionary, seed: float) -> void:
	if not _ground_ok():
		return
	var b = _pt(p, str(L.get("to_at", "center" if L.get("sky", 0.0) else "to"))) + Vector3(0, float(L.get("y", 0.3)), 0)
	var a = _pt(p, str(L.get("from_at", "from"))) + Vector3(0, float(L.get("y", 0.3)) + 0.6, 0)
	var sky = float(L.get("sky", 0.0))
	if sky > 0.0:
		a = b + Vector3(randf_range(-1.5, 1.5), sky, randf_range(-1.5, 1.5))
	var segs = int(L.get("segs", 10))
	var jag = float(L.get("jag", 0.5))
	var w = float(L.get("width", 0.5))
	var life = float(L.get("life", 0.3))
	var flick = maxi(1, int(L.get("flicker", 3)))
	var cam = arena.get_viewport().get_camera_3d()
	var mid = (a + b) * 0.5
	var to_cam = (cam.global_position - mid).normalized() if cam != null else Vector3(0, 1, 1).normalized()
	var axis = (b - a).normalized()
	var side = axis.cross(to_cam)
	side = Vector3.RIGHT if side.length() < 0.01 else side.normalized()
	var L2 = L.duplicate()
	if not L2.has("tex"):
		L2["tex"] = "beam"
	L2["scroll"] = 0.0
	L2["tile"] = 1.0
	var mat = _smat(L2, 2, _cols(L, color, acc), seed)
	var mi = MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mat
	var make = func():
		var pts = PackedVector3Array()
		for i in segs + 1:
			var t = float(i) / segs
			var off = Vector3.ZERO
			if i > 0 and i < segs:
				off = side * randf_range(-jag, jag) + axis.cross(side) * randf_range(-jag, jag) * 0.4
			pts.append(a.lerp(b, t) + off)
		return _bolt_mesh(pts, w, side)
	mi.mesh = make.call()
	_track(arena, mi)
	for k in range(1, flick):
		arena.get_tree().create_timer(life * float(k) / float(flick)).timeout.connect(func():
			if is_instance_valid(mi):
				mi.mesh = make.call())
	_age(arena, mi, mat, life)
