class_name SkillPreview
extends Node3D
## Desktop skill / attack-range indicators (LoL style). One pooled node owned by the Arena: every mesh is created once
## and only re-parameterised each frame. `describe()` turns a skill dict into a plain shape description (data driven:
## at / range / radius / width / cone / dash / zone / proj fields, see docs/skill-schema.md) so tests and the preview share it.
##   kinds: "self" (disc around the hero), "circle" (disc at the cursor, clamped to cast range), "line" (rectangle from
##   the hero), "cone" (sector from the hero), "target" (small marker at the cursor for unit-targeted skills), "none".
## Colour = damage type (phys amber-steel, magic violet, true white, heal / shield green, utility pale gold); out of range =
## desaturated red-grey + dashed outline. Look = "UI guide": faint fill, thin crisp outline, dashed double ring for the cast range
## (assets/data/ui_style.json + assets/shaders/ui_guide.gdshader), never additive / glowing like skill VFX.

static var COL_PHYS: Color = UiStyle.color("phys", Color(0.9, 0.7, 0.42))
static var COL_MAGIC: Color = UiStyle.color("magic", Color(0.62, 0.55, 0.95))
static var COL_TRUE: Color = UiStyle.color("true", Color(0.96, 0.96, 0.97))
static var COL_HEAL: Color = UiStyle.color("heal", Color(0.44, 0.89, 0.6))
static var COL_UTIL: Color = UiStyle.color("util", Color(0.91, 0.84, 0.63))
static var COL_OUT: Color = UiStyle.color("out", Color(0.63, 0.47, 0.47))
const PAD := 0.5

var _range_ring: MeshInstance3D
var _atk_ring: MeshInstance3D
var _area: MeshInstance3D
var _land: MeshInstance3D
var _label: Label3D
var _shader: Shader
var _flash := 0.0
var last_spec: Dictionary = {}   ## the spec drawn last frame (tests)


func _init() -> void:
	visible = false
	_shader = load("res://assets/shaders/ui_guide.gdshader")
	_atk_ring = _guide(2)
	_range_ring = _guide(3)
	_area = _guide(1)
	_land = _guide(1)
	_label = Label3D.new()
	_label.text = "超出范围"
	_label.font_size = 48
	_label.pixel_size = 0.012
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.modulate = Color(0.92, 0.62, 0.58, 0.85)
	_label.outline_size = 12
	_label.visible = false
	if ResourceLoader.exists(GameData.FONT_PATH):
		_label.font = load(GameData.FONT_PATH)
	add_child(_label)


func _guide(prio: int) -> MeshInstance3D:
	var q = QuadMesh.new()
	q.size = Vector2(2, 2)
	q.orientation = PlaneMesh.FACE_Y
	var mi = MeshInstance3D.new()
	mi.mesh = q
	var m = ShaderMaterial.new()
	m.shader = _shader
	m.render_priority = prio
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


## Configures one guide quad. shape 0 disc / 1 rect / 2 cone / 3 ring only; style 0 solid / 1 dashed / 2 cast-range double ring.
func _put(mi: MeshInstance3D, shape: int, pos: Vector3, yaw: float, size: Vector2, c: Color, fill: float, line: float, style := 0, half_angle := 0.0) -> void:
	var ext = size + Vector2(PAD, PAD)
	mi.global_position = Vector3(pos.x, UiStyle.g("y", 0.115), pos.z)
	mi.global_rotation = Vector3(0, yaw, 0)
	mi.scale = Vector3(ext.x, 1.0, ext.y)
	mi.visible = true
	var m = mi.material_override as ShaderMaterial
	m.set_shader_parameter("shape", shape)
	m.set_shader_parameter("ext", ext)
	m.set_shader_parameter("sz", size)
	m.set_shader_parameter("half_angle", half_angle)
	m.set_shader_parameter("col", c)
	m.set_shader_parameter("halo_col", UiStyle.color("halo", Color(0.04, 0.03, 0.06)))
	m.set_shader_parameter("fill_a", fill)
	m.set_shader_parameter("line_a", line)
	m.set_shader_parameter("halo_a", UiStyle.g("halo_alpha", 0.4))
	m.set_shader_parameter("line_w", UiStyle.g("line_w", 0.075))
	m.set_shader_parameter("soft", UiStyle.g("soft", 0.5))
	m.set_shader_parameter("edge_boost", UiStyle.g("edge_boost", 0.85))
	m.set_shader_parameter("style", style)
	m.set_shader_parameter("dash_len", UiStyle.g("range_dash", 0.34))
	m.set_shader_parameter("dash_gap", UiStyle.g("range_gap", 0.26))
	m.set_shader_parameter("inner_a", UiStyle.g("range_inner_alpha", 0.22))
	m.set_shader_parameter("quality", UiStyle.quality())
	m.set_shader_parameter("opacity", UiStyle.opacity())


func _set_ring(mi: MeshInstance3D, center: Vector3, r: float, c: Color, a: float, style := 0) -> void:
	_put(mi, 3, center, 0.0, Vector2(maxf(r, 0.2), maxf(r, 0.2)), c, 0.0, a, style)


## Hides every part (the node stays alive for reuse).
func hide_all() -> void:
	visible = false
	_flash = 0.0
	for mi in [_range_ring, _atk_ring, _area, _land, _label]:
		mi.visible = false


## Shows the preview for `sk` cast by `hero` at ground point `aim`. `flash` > 0 keeps it up for that many seconds (quick
## cast / self skills: the key already cast it, the preview is feedback).
func show_skill(hero, sk: Dictionary, aim: Vector3, with_attack_ring := true, flash := 0.0) -> void:
	var spec = describe(hero, sk, aim)
	last_spec = spec
	_flash = flash
	visible = true
	for mi in [_range_ring, _atk_ring, _area, _land, _label]:
		mi.visible = false
	var o = hero.global_position
	o.y = 0.0
	var c: Color = spec["color"]
	var ok: bool = spec["in_range"]
	var shape_col = c if ok else COL_OUT
	var fill = UiStyle.g("fill_alpha", 0.11) if ok else UiStyle.g("out_fill_alpha", 0.08)
	var line = UiStyle.g("outline_alpha", 0.62) if ok else UiStyle.g("out_alpha", 0.7)
	var sty = 0 if ok else 1   # out of range: dashed outline (shape cue, not only hue)
	if with_attack_ring and hero.atk_range > 0.5:
		_set_ring(_atk_ring, o, hero.atk_range, UiStyle.color("attack", Color(0.9, 0.93, 0.96)), UiStyle.g("attack_alpha", 0.3))
	if float(spec["range"]) > 0.0:
		_set_ring(_range_ring, o, float(spec["range"]), UiStyle.color("range", Color(0.8, 0.85, 0.9)), UiStyle.g("range_alpha", 0.6), 2)
	var dir: Vector3 = spec["dir"]
	var yaw = atan2(dir.x, dir.z)
	match str(spec["kind"]):
		"self", "circle", "target":
			var cen: Vector3 = spec["center"]
			var r = maxf(float(spec["radius"]), 0.3)
			if str(spec["kind"]) == "target":
				if str(spec.get("at", "")) == "ally":
					shape_col = COL_HEAL if ok else COL_OUT
				fill *= 1.3
			_put(_area, 0, cen, 0.0, Vector2(r, r), shape_col, fill, line, sty)
		"line":
			var len = float(spec["length"])
			var w = float(spec["width"])
			_put(_area, 1, Vector3(o.x, 0, o.z) + dir * len * 0.5, yaw, Vector2(w * 0.5, len * 0.5), shape_col, fill, line, sty)
			if float(spec["radius"]) > 0.0:   # landing / explosion disc at the end
				var lr = float(spec["radius"])
				_put(_land, 0, Vector3(o.x, 0, o.z) + dir * len, 0.0, Vector2(lr, lr), shape_col, fill, line, sty)
		"cone":
			var len2 = float(spec["length"])
			_put(_area, 2, o, yaw, Vector2(len2, len2), shape_col, fill, line, sty, deg_to_rad(clampf(float(spec["angle"]), 5.0, 359.0) * 0.5))
	if not ok:
		var cen2: Vector3 = spec["center"]
		_label.global_position = Vector3(cen2.x, 1.6, cen2.z)
		_label.modulate.a = clampf(0.85 * UiStyle.opacity(), 0.3, 1.0)
		_label.visible = true


## Hero basic-attack range ring only (hold the attack_range key).
func show_attack_range(hero) -> void:
	last_spec = {"kind": "attack", "range": hero.atk_range}
	visible = true
	_flash = 0.0
	for mi in [_range_ring, _area, _land, _label]:
		mi.visible = false
	var o = hero.global_position
	_set_ring(_atk_ring, o, hero.atk_range, UiStyle.color("attack", Color(0.9, 0.93, 0.96)), UiStyle.g("attack_alpha_hold", 0.34))


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			hide_all()


# ---------------------------------------------------------------------------------------------- shape description

## Damage / effect colour of a skill: fx.dmg_type (or the skill's, or the hero's default) when it damages enemies;
## green for heal / shield only skills; gold for utility.
static func color_of(hero, sk: Dictionary) -> Color:
	var fx = sk.get("fx", {})
	for k in ["blade_fan", "altar", "brace"]:   # v5 self-fx skills that deal damage (SkillForm)
		if fx.is_empty() and sk.get("self_fx", {}).has(k):
			fx = sk["self_fx"][k].get("fx", {})
	var dmg = false
	for k in ["damage", "atk_ratio", "hp_ratio", "true", "missing_hp", "bleed"]:
		if fx.has(k):
			dmg = true
	if not dmg:
		var pf = sk.get("proj", {}).get("explode_fx", {})
		if pf.has("damage") or pf.has("atk_ratio"):
			dmg = true
			fx = pf
	if dmg:
		if fx.has("true") and bool(fx["true"]):
			return COL_TRUE
		var dt = str(fx.get("dmg_type", sk.get("dmg_type", hero.default_dmg_type())))
		return COL_PHYS if dt == "phys" else (COL_TRUE if dt == "true" else COL_MAGIC)
	var af = sk.get("ally_fx", {})
	for k in ["heal", "heal_pct", "shield"]:
		if af.has(k):
			return COL_HEAL
	if sk.get("self_fx", {}).has("heal") or sk.get("self_fx", {}).has("shield"):
		return COL_HEAL
	return COL_UTIL


## Plain description of the area a skill will cover when cast at `aim` (ground point). See the class comment.
## Keys: kind, range (cast-range ring radius around the hero, 0 = none), radius, width, length, angle, center, dir, in_range, color.
static func describe(hero, sk0: Dictionary, aim: Vector3) -> Dictionary:
	var sk = Skills.normalize(SkillExtE.preview_skill(hero, sk0))   # batch E: evolved variant
	var o = hero.global_position
	o.y = 0.0
	var d = aim - o
	d.y = 0.0
	var dist = d.length()
	var dir = d / dist if dist > 0.05 else Vector3(0, 0, 1)
	var at = str(sk.get("at", "self"))
	var spec = {"kind": "none", "range": 0.0, "radius": 0.0, "width": 0.0, "length": 0.0, "angle": 0.0, "center": o, "dir": dir, "in_range": true, "color": color_of(hero, sk), "at": at}
	var rng = float(sk.get("range", Skills.reach(sk)))
	match str(sk.get("action", "burst")):
		"burst":
			var rad = float(sk.get("radius", 3.0))
			if sk.has("cone"):
				spec.merge({"kind": "cone", "length": rad, "angle": float(sk["cone"])}, true)
			elif at == "self":
				spec.merge({"kind": "self", "radius": rad, "center": o}, true)
			else:
				_point_shape(spec, o, dir, dist, rng, rad if at in ["point", "dir"] else maxf(rad, 0.8))
		"line":
			spec.merge({"kind": "line", "length": float(sk.get("range", 8.0)), "width": float(sk.get("width", 1.5))}, true)
		"projectile":
			if at in ["target", "ally", "any"]:
				_point_shape(spec, o, dir, dist, rng, 0.8)
			else:
				var pr = sk.get("proj", {})
				spec.merge({"kind": "line", "length": float(sk.get("range", 8.0)), "width": maxf(float(sk.get("width", 1.0)), 0.5), "radius": float(pr.get("explode_end", 0.0))}, true)
		"dash":
			var dd = sk.get("dash", {})
			if at in ["target", "ally", "any"]:
				_point_shape(spec, o, dir, dist, rng, 0.8)
			else:
				var land = float(dd.get("land", {}).get("radius", 0.0))
				var dv = dir if float(dd.get("dist", 5.0)) >= 0.0 else -dir
				spec.merge({"kind": "line", "length": absf(float(dd.get("dist", 5.0))), "width": maxf(float(sk.get("radius", 0.5)) * 2.0, 0.8), "radius": land, "dir": dv}, true)
		"blink":
			_point_shape(spec, o, dir, dist, rng, 0.8)
		"zone":
			var zr = float(sk.get("zone", {}).get("radius", 3.0))
			if at == "self":
				spec.merge({"kind": "self", "radius": zr, "center": o}, true)
			else:
				_point_shape(spec, o, dir, dist, rng, zr)
		"channel", "buff":
			var br = float(sk.get("radius", sk.get("zone", {}).get("radius", 0.0)))
			if sk.has("cone"):   # v5 blade fan: aimed cone
				spec.merge({"kind": "cone", "length": br, "angle": float(sk["cone"])}, true)
			elif br > 0.0:
				spec.merge({"kind": "self", "radius": br, "center": o}, true)
		"summon":
			_point_shape(spec, o, dir, dist, rng, 0.8)
		_:
			_point_shape(spec, o, dir, dist, rng, 1.0)
	SkillExtE.preview_shape(sk, spec)   # batch E: wall / cleave discs, dive step range
	return spec


static func _point_shape(spec: Dictionary, o: Vector3, dir: Vector3, dist: float, rng: float, radius: float) -> void:
	spec["kind"] = "circle"
	spec["range"] = rng
	spec["radius"] = radius
	spec["in_range"] = dist <= rng + 0.05
	spec["center"] = o + dir * minf(dist, rng)
