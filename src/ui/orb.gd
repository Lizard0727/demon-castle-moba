class_name Orb
extends ColorRect
## Liquid gauge orb for health/sanity. Display only; call set_value each frame.

var _mat = ShaderMaterial.new()
var _time = 0.0
var _label = Label.new()


## liquid: liquid colour. Call once after adding to the tree.
func setup(liquid):
	custom_minimum_size = Vector2(120, 120)
	size = Vector2(120, 120)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.shader = load("res://assets/shaders/ui_orb.gdshader")
	_mat.set_shader_parameter("col", liquid)
	material = _mat
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


## value/max_value drive the liquid level; alarm 0..1 makes it pulse.
## shield (hp orb only): a white layer floating on the liquid; hp + shield over max squeezes both to fit.
func set_value(value, max_value, alarm, shield = 0.0):
	_time += get_process_delta_time()
	var f = clamp(value / max_value, 0.0, 1.0)
	var sh = maxf(float(shield), 0.0) / max_value
	var k = 1.0 / maxf(1.0, f + sh)
	_mat.set_shader_parameter("fill", f * k)
	_mat.set_shader_parameter("shield_top", minf((f + sh) * k, 1.0) if sh > 0.0 else 0.0)
	_mat.set_shader_parameter("t", _time)
	_mat.set_shader_parameter("alarm", alarm)
	_label.text = "%d" % int(ceil(value))
	if shield >= 1.0:
		_label.text += "\n+%d" % int(ceil(shield))
