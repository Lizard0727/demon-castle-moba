class_name PassiveMeter3D
extends Node3D
## Small world-space meter above the player's hero for meter / stacks / cooldown passives: a thin bar plus a short label.
## Child of the hero, created by HudPassive; updated from PassiveInfo.read().

var _back: MeshInstance3D
var _fill: MeshInstance3D
var _label: Label3D
const W := 1.6


func _init() -> void:
	_back = _quad(Color(0.05, 0.04, 0.08, 0.75))
	_fill = _quad(Color(1, 1, 1, 0.95))
	_back.mesh.size = Vector2(W + 0.1, 0.2)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.008
	_label.font_size = 36
	_label.outline_size = 10
	_label.no_depth_test = true
	_label.position = Vector3(0, 0.3, 0)
	if ResourceLoader.exists(GameData.FONT_PATH):
		_label.font = load(GameData.FONT_PATH)
	add_child(_label)


func _quad(c: Color) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(W, 0.14)
	mi.mesh = q
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Refreshes the bar from a PassiveInfo.read() dict.
func update_info(info: Dictionary, hero) -> void:
	visible = not hero.dead and bool(info.get("has", false))
	# right above the hp bar (the name tag moves over it, see OverheadLayout), on the camera's up axis like the sprite
	var above = OverheadLayout.meter_above()
	var cam = hero.arena.camera if hero.arena != null else null
	var cb: Basis = cam.global_transform.basis.orthonormalized() if cam != null else Basis.IDENTITY
	global_transform = Transform3D(cb, OverheadLayout.head_point(hero, above))
	var r = clampf(float(info.get("ratio", 0.0)), 0.0, 1.0)
	_fill.mesh.size = Vector2(maxf(W * r, 0.001), 0.14)
	_fill.position = Vector3(-W * 0.5 * (1.0 - r), 0, 0.001)
	var c: Color = info.get("color", Color.WHITE)
	(_fill.material_override as StandardMaterial3D).albedo_color = c if not info.get("active", false) else c.lerp(Color.WHITE, 0.45)
	_label.text = str(info.get("text", ""))
	_label.modulate = c.lerp(Color.WHITE, 0.5)
