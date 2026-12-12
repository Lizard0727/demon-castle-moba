class_name TowerRings
extends Node3D
## Tower attack-range rings. Shown on the ground around every tower while the viewed hero is near.
## Colour language (viewer = player or spectated hero):
##   red    enemy tower currently targeting YOU
##   green  enemy tower currently targeting a teammate or friendly minion
##   amber  enemy tower, idle
##   cyan   your own tower (brighter while it shoots)
##   violet enemy tower with NO friendly minion in range (idle ring only): your heroes deal -70 % to it; its bar shows a
##          full shield strip and attacking it pops a short hint (works on host and online clients: only needs arena.units)
## `Arena.tower_threat(tower, target)` is the single source of this classification (also colours the tower's shots).

const SHOW_MARGIN = 9.0
const COL_YOU = Color(1.0, 0.16, 0.1)
const COL_ALLY = Color(0.3, 1.0, 0.45)
const COL_IDLE = Color(0.95, 0.55, 0.2)
const COL_OWN = Color(0.35, 0.8, 1.0)
const COL_WARD = Color(0.62, 0.5, 1.0)
const HINT_EVERY = 4.0

var arena = null
var _rings = {}      # tower -> {node, mat}
var _shader = null
var _time = 0.0
var warn_you = false  # true while an enemy tower targets the viewed hero (HUD reads this)
var _ward = {}        # tower -> bool: no friendly minion (of the viewer's team) in range, refreshed a few times per second
var _ward_t = 0.0
var _hint_t = 0.0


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
		"ward":
			return COL_WARD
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
	_hint_t -= delta
	_ward_t -= delta
	var refresh = _ward_t <= 0.0
	if refresh:
		_ward_t = 0.2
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
			var ward = false
			if viewer != null and t.team != viewer.team:
				if refresh or not _ward.has(t):
					_ward[t] = not arena.tower_has_friendly_minion(t, viewer.team)
				ward = _ward[t] and near
			t.ward = ward
			if ward and kind == "idle":
				kind = "ward"
			if ward and viewer != null and not viewer.dead and viewer.attack_target == t:
				_hint(t)
			var shown = enabled and (near or kind == "you")
			e["node"].visible = shown
			if shown:
				var mat = e["mat"]
				var c = color_for(kind)
				mat.set_shader_parameter("col", c)
				var strong = kind == "you" or kind == "ally"
				mat.set_shader_parameter("intensity", 0.95 if strong else (0.75 if kind == "ward" else 0.5))
				mat.set_shader_parameter("fill", 0.16 if kind == "you" else (0.09 if strong else 0.04))
				mat.set_shader_parameter("pulse", 1.0 if kind == "you" else 0.0)
				mat.set_shader_parameter("t", _time)
	# drop rings of destroyed towers
	for t in _rings.keys():
		if not is_instance_valid(t) or t.dead:
			_rings[t]["node"].queue_free()
			_rings.erase(t)
			_ward.erase(t)


## Floating hint above a tower the viewer is attacking while no friendly minion covers it.
func _hint(tower):
	if _hint_t > 0.0:
		return
	_hint_t = HINT_EVERY
	var pct = int(round((1.0 - float(arena.balance["tower"].get("no_minion_hero_dmg_mult", 0.3))) * 100.0))
	var l = Label3D.new()
	l.text = "护盾：附近没有己方小兵，对防御塔伤害 -%d%%" % pct
	l.font = arena._font
	l.font_size = 36
	l.pixel_size = 0.011
	l.modulate = Color(0.75, 0.68, 1.0)
	l.outline_size = 10
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	arena.add_child(l)
	var y0 = tower.global_position.y + 6.2
	l.global_position = Vector3(tower.global_position.x, y0, tower.global_position.z)
	var tw = l.create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.parallel().tween_property(l, "position:y", l.position.y + 1.0, 0.8)
	tw.tween_callback(l.queue_free)
