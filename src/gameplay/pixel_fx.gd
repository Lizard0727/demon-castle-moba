class_name PixelFx
extends RefCounted
## Plays packed PixelFX sprite-sheet effects (assets/vfx/fx_<key>.png, metadata in
## assets/data/vfx_pixel.json) as camera-facing pixel-art quads. Purely cosmetic.
##
## Example: PixelFx.play(arena, "hit_spark", pos, {"scale": 1.0})
## opts: scale (float), speed (playback multiplier), height (world y offset), tint (Color),
##       from/to (Vector3: line effect, stretched along the screen direction between them),
##       dir (Vector3: roll the effect to face that world direction), flip (bool), follow (Node3D),
##       minor (bool: skipped at low effect quality).

static var _meta: Dictionary = {}
static var _tex: Dictionary = {}
static var _shader: Shader = null


static func _info(key: String):
	if _meta.is_empty():
		_meta = GameData.load_json("res://assets/data/vfx_pixel.json")
	return _meta.get(key, null)


static func exists(key: String) -> bool:
	return _info(key) != null


## Spawns the effect and returns its node (freed automatically when it finishes), or null.
static func play(arena, key: String, pos: Vector3, opts: Dictionary = {}):
	var info = _info(key)
	if info == null or arena == null:
		return null
	if arena.net_tap.is_valid():   # host: mirror this effect to online clients
		arena.net_tap.call("px", key, pos, opts)
	if opts.get("minor", false) and Settings.vfx_quality() == 0:
		return null
	if arena.has_method("fx_hidden") and arena.fx_hidden(pos):
		return null
	if _shader == null:
		_shader = load("res://assets/shaders/fx_pixel.gdshader")
	if not _tex.has(key):
		_tex[key] = load("res://assets/vfx/fx_%s.png" % key)
	var w = float(info["w"])
	var h = float(info["h"])
	var cols = int(info["cols"])
	var frames = int(info["frames"])
	var rows = int(ceil(float(frames) / cols))
	var world_w = float(info["world_width"]) * float(opts.get("scale", 1.0))
	var world_h = world_w * h / w
	var quad = QuadMesh.new()
	quad.size = Vector2(world_w, world_h)
	var pv = info["pivot"]
	quad.center_offset = Vector3((w * 0.5 - float(pv[0])) / w * world_w, (float(pv[1]) - h * 0.5) / h * world_h, 0.0)
	var mat = ShaderMaterial.new()
	mat.shader = _shader
	mat.render_priority = 8
	mat.set_shader_parameter("sheet", _tex[key])
	mat.set_shader_parameter("cols", cols)
	mat.set_shader_parameter("rows", rows)
	mat.set_shader_parameter("frame", 0.0)
	mat.set_shader_parameter("tint", opts.get("tint", Color(1, 1, 1, 1)))
	if opts.get("flip", false):
		mat.set_shader_parameter("flip", -1.0)
	var mi = MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var base_pos = pos + Vector3(0, float(opts.get("height", 0.0)), 0)
	if opts.has("from") and opts.has("to"):
		var a: Vector3 = opts["from"]
		var b: Vector3 = opts["to"]
		base_pos = a
		var d = b - a
		var len = d.length()
		# approx. screen-space direction: x right, z toward the camera appears downward on screen
		mat.set_shader_parameter("roll", atan2(-d.z * 0.62, d.x))
		var native_len = world_w * 0.9
		mat.set_shader_parameter("stretch", Vector2(maxf(len, 0.5) / native_len, 1.0))
	elif opts.has("dir"):
		var dv: Vector3 = opts["dir"]
		mat.set_shader_parameter("roll", atan2(-dv.z * 0.62, dv.x))
	var parent = opts.get("follow", null)
	if parent != null and is_instance_valid(parent):
		parent.add_child(mi)
		mi.position = Vector3(0, float(opts.get("height", 0.0)), 0)
	else:
		arena.add_child(mi)
		mi.global_position = base_pos
	var dur = float(frames) / float(info["fps"]) / float(opts.get("speed", 1.0))
	var tw = mi.create_tween()
	tw.tween_property(mat, "shader_parameter/frame", float(frames) - 0.01, dur)
	tw.tween_callback(mi.queue_free)
	return mi
