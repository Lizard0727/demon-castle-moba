extends Node3D
## Translucent shield dome over a lane altar / the crystal while its Unit.shield > 0 (host and online clients alike: it
## only reads the parent's replicated shield). Low alpha body, a brighter fresnel rim and slow rising bands, no depth
## write, so units inside and behind it stay readable. Fades in / out over ~0.3 s; shows a faint ground ring too.

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
uniform vec4 col : source_color = vec4(0.45, 0.75, 1.0, 1.0);
uniform float fade = 0.0;
uniform float t = 0.0;
uniform float hit = 0.0;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.2);
	float band = smoothstep(0.82, 1.0, sin(lp.y * 9.0 - t * 1.6) * 0.5 + 0.5);
	float hexish = smoothstep(0.9, 1.0, abs(sin(atan(lp.z, lp.x) * 9.0 + lp.y * 3.0)));
	float a = 0.035 + rim * 0.32 + band * 0.05 + hexish * 0.025 + hit * 0.12;
	ALBEDO = col.rgb * (0.8 + rim * 0.6);
	ALPHA = clamp(a, 0.0, 0.6) * fade;
}
"""

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(0.45, 0.75, 1.0, 1.0);
uniform float fade = 0.0;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float ring = smoothstep(0.80, 0.93, d) * (1.0 - smoothstep(0.95, 1.0, d));
	ALBEDO = col.rgb;
	ALPHA = ring * 0.35 * fade;
}
"""

static var _shader: Shader = null
static var _ring_shader: Shader = null
static var _mesh: SphereMesh = null
static var _quad: PlaneMesh = null

var unit = null
var _mat: ShaderMaterial = null
var _ring_mat: ShaderMaterial = null
var _fade := 0.0
var _t := 0.0
var _last_sh := 0.0
var _hit := 0.0


## r: dome radius (ground), h: dome height (world units).
func setup(p_unit, r: float, h: float, color := Color(0.45, 0.75, 1.0)) -> void:
	unit = p_unit
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_ring_shader = Shader.new()
		_ring_shader.code = RING_SHADER
		_mesh = SphereMesh.new()
		_mesh.radius = 1.0
		_mesh.height = 2.0
		_mesh.is_hemisphere = true
		_mesh.radial_segments = 32
		_mesh.rings = 12
		_quad = PlaneMesh.new()
		_quad.size = Vector2(2.0, 2.0)
	var dome = MeshInstance3D.new()
	dome.name = "ShieldDome"
	dome.mesh = _mesh
	dome.scale = Vector3(r, h, r)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("col", color)
	dome.material_override = _mat
	add_child(dome)
	var ring = MeshInstance3D.new()
	ring.name = "ShieldRing"
	ring.mesh = _quad
	ring.scale = Vector3(r * 1.02, 1.0, r * 1.02)
	ring.position = Vector3(0, 0.07, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = _ring_shader
	_ring_mat.set_shader_parameter("col", color)
	ring.material_override = _ring_mat
	add_child(ring)
	visible = false


func _process(delta: float) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	var sh = float(unit.shield) if not unit.dead else 0.0
	var want = 1.0 if sh > 1.0 else 0.0
	_fade = move_toward(_fade, want, delta / 0.3)
	if sh < _last_sh - 0.5:
		_hit = 1.0   # a hit chipped the shield: brief flash
	_last_sh = sh
	_hit = maxf(0.0, _hit - delta * 4.0)
	visible = _fade > 0.01
	if not visible:
		return
	_t += delta
	_mat.set_shader_parameter("fade", _fade)
	_mat.set_shader_parameter("t", _t)
	_mat.set_shader_parameter("hit", _hit)
	_ring_mat.set_shader_parameter("fade", _fade)


## Current fade (0 hidden .. 1 fully shown), for tests.
func shown() -> float:
	return _fade
