class_name MetaBackground
extends ColorRect
## Animated eldritch fog background (assets/shaders/ui_meta_bg.gdshader). Purely decorative.

var _mat: ShaderMaterial = ShaderMaterial.new()


## tint / tint2: fog colours; motes 0..1 ember amount.
func _init(tint: Color = Color(0.38, 0.14, 0.5), tint2: Color = Color(0.08, 0.35, 0.4), motes: float = 0.6) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	MetaUI.fill(self)
	color = MetaUI.BG
	_mat.shader = load("res://assets/shaders/ui_meta_bg.gdshader")
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("tint2", tint2)
	_mat.set_shader_parameter("mote_amount", motes)
	material = _mat
	resized.connect(_on_resized)


func _on_resized() -> void:
	_mat.set_shader_parameter("res", size)


## Changes the colours at runtime (result screen uses gold for victory, crimson for defeat).
func set_tint(tint: Color, tint2: Color) -> void:
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("tint2", tint2)
