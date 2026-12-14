class_name SkillPreview
extends Node3D
## Desktop skill / attack-range indicators (LoL style). One pooled node owned by the Arena: every mesh is created once
## and only re-parameterised each frame. `describe()` turns a skill dict into a plain shape description (data driven:
## at / range / radius / width / cone / dash / zone / proj fields, see docs/skill-schema.md) so tests and the preview share it.
##   kinds: "self" (disc around the hero), "circle" (disc at the cursor, clamped to cast range), "line" (rectangle from
##   the hero), "cone" (sector from the hero), "target" (small marker at the cursor for unit-targeted skills), "none".
## Colour = damage type (phys orange, magic violet, true white, heal / shield green, utility gold); out of range = red-grey.

const COL_PHYS := Color(1.0, 0.55, 0.22)
const COL_MAGIC := Color(0.62, 0.45, 1.0)
const COL_TRUE := Color(0.95, 0.95, 1.0)
const COL_HEAL := Color(0.4, 0.95, 0.55)
const COL_UTIL := Color(1.0, 0.88, 0.45)
const COL_OUT := Color(0.85, 0.2, 0.2)
const Y := 0.07

var _range_ring: MeshInstance3D
var _atk_ring: MeshInstance3D
var _disc: MeshInstance3D
var _disc_edge: MeshInstance3D
var _rect: MeshInstance3D
var _cone: MeshInstance3D
var _label: Label3D
var _flash := 0.0
var _cone_angle := -1.0
var last_spec: Dictionary = {}   ## the spec drawn last frame (tests)


func _init() -> void:
	visible = false
	_range_ring = _ring_mesh()
	_atk_ring = _ring_mesh()
	_disc_edge = _ring_mesh()
	var cyl = CylinderMesh.new()
	cyl.height = 0.02
	cyl.radial_segments = 40
	_disc = _mk(cyl)
	var box = BoxMesh.new()
	box.size = Vector3(1, 0.02, 1)
	_rect = _mk(box)
	_cone = _mk(ArrayMesh.new())
	_label = Label3D.new()
	_label.text = "超出范围"
	_label.font_size = 48
	_label.pixel_size = 0.012
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.modulate = Color(1, 0.5, 0.45)
	_label.outline_size = 12
	_label.visible = false
	if ResourceLoader.exists(GameData.FONT_PATH):
		_label.font = load(GameData.FONT_PATH)
	add_child(_label)


func _ring_mesh() -> MeshInstance3D:
	var t = TorusMesh.new()
	t.rings = 48
	t.ring_segments = 4
	t.inner_radius = 0.9
	t.outer_radius = 1.0
	var mi = _mk(t)
	mi.scale.y = 0.12
	return mi


func _mk(mesh) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.4)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


func _col(mi: MeshInstance3D, c: Color, a: float) -> void:
	(mi.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, a)


func _set_ring(mi: MeshInstance3D, center: Vector3, r: float, c: Color, a: float) -> void:
	var t = mi.mesh as TorusMesh
	var w = 0.07
	t.outer_radius = maxf(r, 0.2) + w
	t.inner_radius = maxf(r, 0.2) - w
	mi.global_position = Vector3(center.x, Y, center.z)
	mi.visible = true
	_col(mi, c, a)


## Hides every part (the node stays alive for reuse).
func hide_all() -> void:
	visible = false
	_flash = 0.0
	for mi in [_range_ring, _atk_ring, _disc, _disc_edge, _rect, _cone, _label]:
		mi.visible = false


## Shows the preview for `sk` cast by `hero` at ground point `aim`. `flash` > 0 keeps it up for that many seconds (quick
## cast / self skills: the key already cast it, the preview is feedback).
func show_skill(hero, sk: Dictionary, aim: Vector3, with_attack_ring := true, flash := 0.0) -> void:
	var spec = describe(hero, sk, aim)
	last_spec = spec
	_flash = flash
	visible = true
	for mi in [_range_ring, _atk_ring, _disc, _disc_edge, _rect, _cone, _label]:
		mi.visible = false
	var o = hero.global_position
	o.y = 0.0
	var c: Color = spec["color"]
	var ok: bool = spec["in_range"]
	var shape_col = c if ok else COL_OUT
	if with_attack_ring and hero.atk_range > 0.5:
		_set_ring(_atk_ring, o, hero.atk_range, Color(1, 1, 1), 0.28)
	if float(spec["range"]) > 0.0:
		_set_ring(_range_ring, o, float(spec["range"]), c, 0.75 if ok else 0.95)
	var dir: Vector3 = spec["dir"]
	var yaw = atan2(dir.x, dir.z)
	match str(spec["kind"]):
		"self", "circle", "target":
			var cen: Vector3 = spec["center"]
			var r = maxf(float(spec["radius"]), 0.3)
			var cyl = _disc.mesh as CylinderMesh
			cyl.top_radius = r
			cyl.bottom_radius = r
			_disc.global_position = Vector3(cen.x, Y, cen.z)
			_disc.visible = true
			_col(_disc, shape_col, 0.28 if ok else 0.22)
			_set_ring(_disc_edge, cen, r, shape_col, 0.9)
		"line":
			var len = float(spec["length"])
			var w = float(spec["width"])
			_rect.mesh.size = Vector3(w, 0.02, len)
			_rect.global_position = Vector3(o.x, Y, o.z) + dir * len * 0.5
			_rect.global_rotation = Vector3(0, yaw, 0)
			_rect.visible = true
			_col(_rect, shape_col, 0.3)
			if float(spec["radius"]) > 0.0:   # landing / explosion disc at the end
				var cyl2 = _disc.mesh as CylinderMesh
				cyl2.top_radius = float(spec["radius"])
				cyl2.bottom_radius = float(spec["radius"])
				_disc.global_position = Vector3(o.x, Y, o.z) + dir * len
				_disc.visible = true
				_col(_disc, shape_col, 0.25)
		"cone":
			var ang = float(spec["angle"])
			if not is_equal_approx(ang, _cone_angle):
				_cone_angle = ang
				_build_cone(ang)
			var len2 = float(spec["length"])
			_cone.scale = Vector3(len2, 1.0, len2)
			_cone.global_position = Vector3(o.x, Y, o.z)
			_cone.global_rotation = Vector3(0, yaw, 0)
			_cone.visible = true
			_col(_cone, shape_col, 0.3)
	if not ok:
		var cen2: Vector3 = spec["center"]
		_label.global_position = Vector3(cen2.x, 1.6, cen2.z)
		_label.visible = true


func _build_cone(angle_deg: float) -> void:
	var half = deg_to_rad(clampf(angle_deg, 5.0, 359.0) * 0.5)
	var n = 24
	var verts = PackedVector3Array()
	var idx = PackedInt32Array()
	verts.append(Vector3.ZERO)
	for i in range(n + 1):
		var a = -half + 2.0 * half * float(i) / float(n)
		verts.append(Vector3(sin(a), 0, cos(a)))   # +z is the facing direction (yaw = atan2(x, z))
	for i in range(n):
		idx.append(0)
		idx.append(i + 1)
		idx.append(i + 2)
	var arr = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var am = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_cone.mesh = am


## Hero basic-attack range ring only (hold the attack_range key).
func show_attack_range(hero) -> void:
	last_spec = {"kind": "attack", "range": hero.atk_range}
	visible = true
	_flash = 0.0
	for mi in [_range_ring, _disc, _disc_edge, _rect, _cone, _label]:
		mi.visible = false
	var o = hero.global_position
	_set_ring(_atk_ring, o, hero.atk_range, Color(1, 1, 1), 0.7)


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
	var sk = Skills.normalize(sk0)
	var o = hero.global_position
	o.y = 0.0
	var d = aim - o
	d.y = 0.0
	var dist = d.length()
	var dir = d / dist if dist > 0.05 else Vector3(0, 0, 1)
	var at = str(sk.get("at", "self"))
	var spec = {"kind": "none", "range": 0.0, "radius": 0.0, "width": 0.0, "length": 0.0, "angle": 0.0, "center": o, "dir": dir, "in_range": true, "color": color_of(hero, sk)}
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
			if br > 0.0:
				spec.merge({"kind": "self", "radius": br, "center": o}, true)
		"summon":
			_point_shape(spec, o, dir, dist, rng, 0.8)
		_:
			_point_shape(spec, o, dir, dist, rng, 1.0)
	return spec


static func _point_shape(spec: Dictionary, o: Vector3, dir: Vector3, dist: float, rng: float, radius: float) -> void:
	spec["kind"] = "circle"
	spec["range"] = rng
	spec["radius"] = radius
	spec["in_range"] = dist <= rng + 0.05
	spec["center"] = o + dir * minf(dist, rng)
