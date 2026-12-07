class_name ModelBuilder
extends RefCounted
## Builds a unit's 3D model out of primitive meshes from a JSON spec (assets/data/unit_models.json).
## Spec: {"h": native height, "humanoid": {...} optional template, "groups": {name: [x,y,z] pivot},
## "parts": [ {s: box|sphere|cyl|cone|light, size, pos, rot(deg), c(hex), emit, team, g(group), range} ]}.
## Group names drive animation in Unit: leg_l/leg_r/arm_l/arm_r (walk + attack), names starting with
## "spin" rotate continuously, "flame" flickers. Faces +Z.
## Returns {root, groups, mats:[{mat, base, tint}]}.


static func _col(v, team_color):
	if v is Color:
		return v
	return Color.html(v)


static func build(spec, team_color):
	var out = {"root": Node3D.new(), "groups": {}, "mats": []}
	var root = out["root"]
	var parts = []
	var groups = spec.get("groups", {}).duplicate(true)
	if spec.has("humanoid"):
		var hp = _humanoid(spec["humanoid"], spec["h"], groups)
		parts.append_array(hp)
	parts.append_array(spec.get("parts", []))
	for gname in groups.keys():
		var pv = Node3D.new()
		var p = groups[gname]
		pv.position = Vector3(p[0], p[1], p[2])
		root.add_child(pv)
		out["groups"][gname] = pv
	for part in parts:
		_add_part(out, part, groups, team_color)
	return out


static func _humanoid(d, h, groups):
	var b = d.get("b", 1.0)
	var hip = 0.45 * h
	var tor_h = 0.33 * h
	var w = 0.27 * b
	var sx = w + 0.07 * b
	var head_r = 0.12 * h
	var head_y = 0.78 * h + head_r * 0.8
	var sh_y = 0.74 * h
	groups["leg_l"] = [-0.5 * w, hip, 0]
	groups["leg_r"] = [0.5 * w, hip, 0]
	groups["arm_l"] = [-sx, sh_y, 0]
	groups["arm_r"] = [sx, sh_y, 0]
	var skin = d["skin"]
	var cloth = d["cloth"]
	var cloth_team = d.get("cloth_team", false)
	var skin_team = d.get("skin_team", false)
	var out = []
	for side in [-1, 1]:
		var g = "leg_l" if side < 0 else "leg_r"
		out.append({"s": "cyl", "size": [0.1 * h * 0.5 * b, 0.1 * h * 0.6 * b, hip], "pos": [side * 0.5 * w, hip * 0.5, 0], "c": cloth, "team": cloth_team, "g": g})
		out.append({"s": "box", "size": [0.12 * b, 0.05, 0.2 * b], "pos": [side * 0.5 * w, 0.03, 0.05], "c": d.get("accent", cloth), "g": g})
		var ga = "arm_l" if side < 0 else "arm_r"
		out.append({"s": "cyl", "size": [0.075 * b, 0.065 * b, 0.33 * h], "pos": [side * sx, sh_y - 0.165 * h, 0], "c": skin, "team": skin_team, "g": ga})
		out.append({"s": "sphere", "size": [0.07 * b, 0.07 * b, 0.07 * b], "pos": [side * sx, sh_y - 0.33 * h, 0], "c": skin, "team": skin_team, "g": ga})
	out.append({"s": "box", "size": [2.0 * w, tor_h, 0.34 * b], "pos": [0, hip + tor_h * 0.5, 0], "c": cloth, "team": cloth_team})
	out.append({"s": "box", "size": [1.9 * w, 0.08 * h, 0.3 * b], "pos": [0, hip + 0.02 * h, 0], "c": d.get("accent", cloth)})
	out.append({"s": "sphere", "size": [head_r, head_r * 1.1, head_r], "pos": [0, head_y, 0], "c": skin, "team": skin_team})
	if d.has("eye"):
		for side in [-1, 1]:
			out.append({"s": "sphere", "size": [0.025 * h, 0.025 * h, 0.025 * h], "pos": [side * head_r * 0.42, head_y + head_r * 0.1, head_r * 0.85], "c": d["eye"], "emit": 2.0})
	return out


static func _add_part(out, part, groups, team_color):
	var parent = out["root"]
	var pos = Vector3(part["pos"][0], part["pos"][1], part["pos"][2]) if part.has("pos") else Vector3.ZERO
	var g = part.get("g", "")
	if g != "" and out["groups"].has(g):
		parent = out["groups"][g]
		var pv = groups[g]
		pos -= Vector3(pv[0], pv[1], pv[2])
	var c = team_color.lerp(Color(0.12, 0.12, 0.16), 0.35) if part.get("team", false) else _col(part.get("c", "#888888"), team_color)
	var s = part["s"]
	var sz = part.get("size", [1, 1, 1])
	var node = null
	if s == "light":
		var l = OmniLight3D.new()
		l.light_color = c
		l.light_energy = part.get("energy", 1.0)
		l.omni_range = part.get("range", 6.0)
		l.position = pos
		parent.add_child(l)
		return
	var mi = MeshInstance3D.new()
	match s:
		"box":
			var m = BoxMesh.new()
			m.size = Vector3(sz[0], sz[1], sz[2])
			mi.mesh = m
		"sphere":
			var m = SphereMesh.new()
			m.radius = 0.5
			m.height = 1.0
			m.radial_segments = 12
			m.rings = 6
			mi.mesh = m
			mi.scale = Vector3(sz[0] * 2.0, sz[1] * 2.0, sz[2] * 2.0)
		"cyl":
			var m = CylinderMesh.new()
			m.top_radius = sz[0]
			m.bottom_radius = sz[1]
			m.height = sz[2]
			m.radial_segments = 10
			mi.mesh = m
		"cone":
			var m = CylinderMesh.new()
			m.top_radius = 0.0
			m.bottom_radius = sz[0]
			m.height = sz[1]
			m.radial_segments = 10
			mi.mesh = m
	mi.position = pos
	if part.has("rot"):
		var r = part["rot"]
		mi.rotation_degrees = Vector3(r[0], r[1], r[2])
	var mat = StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.85
	var emit = part.get("emit", 0.0)
	if emit > 0.0:
		mat.emission_enabled = true
		mat.emission = c
		mat.emission_energy_multiplier = min(emit, 1.3)
	mi.material_override = mat
	parent.add_child(mi)
	out["mats"].append({"mat": mat, "base": c, "tint": emit <= 0.0})
