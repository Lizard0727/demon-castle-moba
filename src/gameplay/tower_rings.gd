class_name TowerRings
extends Node3D
## Tower attack-range rings. Shown on the ground around every tower while the viewed hero is near.
## Colour language (viewer = player or spectated hero):
##   red    enemy tower currently targeting YOU
##   green  enemy tower currently targeting a teammate or friendly minion
##   amber  enemy tower, idle
##   cyan   your own tower (brighter while it shoots)
## `Arena.tower_threat(tower, target)` is the single source of this classification (also colours the tower's shots).

const SHOW_MARGIN = 9.0
const COL_YOU = Color(1.0, 0.16, 0.1)
const COL_ALLY = Color(0.3, 1.0, 0.45)
const COL_IDLE = Color(0.95, 0.55, 0.2)
const COL_OWN = Color(0.35, 0.8, 1.0)

var arena = null
var _rings = {}      # tower -> {node, mat}
var _shader = null
var _time = 0.0
var warn_you = false  # true while an enemy tower targets the viewed hero (HUD reads this)


func setup(p_arena):
	arena = p_arena
	_shader = load("res://assets/shaders/fx_range_ring.gdshader")


static func color_for(kind: String) -> Color:
	match kind:
		"you":
			return COL_YOU
		"ally":
			return COL_ALLY
		"own":
			return COL_OWN
	return COL_IDLE


func _ensure(tower):
	if _rings.has(tower):
		return _rings[tower]
	var m = MeshInstance3D.new()
	var q = QuadMesh.new()
	var r = tower.atk_range + tower.radius
	q.size = Vector2(r * 2.0, r * 2.0)
	q.orientation = PlaneMesh.FACE_Y
	m.mesh = q
	var mat = ShaderMaterial.new()
	mat.shader = _shader
	m.material_override = mat
	m.position = Vector3(tower.global_position.x, 0.06, tower.global_position.z)
	m.visible = false
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	_rings[tower] = {"node": m, "mat": mat}
	return _rings[tower]


func _process(delta):
	if arena == null or not arena.running:
		return
	_time += delta
	var viewer = arena.camera_target()
	var enabled = bool(Settings.get_value("tower_range"))
	warn_you = false
	var vpos = viewer.global_position if viewer != null else Vector3(1e6, 0, 1e6)
	for team in [0, 1]:
		for t in arena.towers[team]:
			if not is_instance_valid(t) or t.dead:
				continue
			var e = _ensure(t)
			var reach = t.atk_range + t.radius
			var d = Vector2(vpos.x - t.global_position.x, vpos.z - t.global_position.z).length()
			var near = d <= reach + SHOW_MARGIN
			var tgt = t.tower_target
			var kind = arena.tower_threat(t, tgt) if (tgt != null and is_instance_valid(tgt) and not tgt.dead) else ("own" if viewer != null and t.team == viewer.team else "idle")
			if kind == "you" and viewer != null and t.team != viewer.team:
				warn_you = true
			var shown = enabled and (near or kind == "you")
			e["node"].visible = shown
			if shown:
				var mat = e["mat"]
				var c = color_for(kind)
				mat.set_shader_parameter("col", c)
				var strong = kind == "you" or kind == "ally"
				mat.set_shader_parameter("intensity", 0.95 if strong else 0.5)
				mat.set_shader_parameter("fill", 0.16 if kind == "you" else (0.09 if strong else 0.04))
				mat.set_shader_parameter("pulse", 1.0 if kind == "you" else 0.0)
				mat.set_shader_parameter("t", _time)
	# drop rings of destroyed towers
	for t in _rings.keys():
		if not is_instance_valid(t) or t.dead:
			_rings[t]["node"].queue_free()
			_rings.erase(t)
