shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, blend_mix;
// Plays one frame of a packed PixelFX sprite sheet on a camera-facing quad.
// The quad's origin is the effect pivot; `stretch` scales it in screen space and `roll` rotates
// around the pivot (used for line effects such as beams and dashes).
uniform sampler2D sheet : filter_nearest, repeat_disable;
uniform int cols = 4;
uniform int rows = 4;
uniform float frame = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 stretch = vec2(1.0);
uniform float roll = 0.0;
uniform float flip = 1.0;

void vertex() {
	mat4 mm = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	vec2 v = VERTEX.xy * stretch;
	v.x *= flip;
	float c = cos(roll);
	float s = sin(roll);
	VERTEX.xy = vec2(c * v.x - s * v.y, s * v.x + c * v.y);
	MODELVIEW_MATRIX = VIEW_MATRIX * mm;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	int f = int(floor(frame));
	float fc = float(f % cols);
	float fr = float(f / cols);
	vec2 uv = (vec2(fc, fr) + UV) / vec2(float(cols), float(rows));
	vec4 t = texture(sheet, uv);
	ALBEDO = t.rgb * tint.rgb;
	ALPHA = t.a * tint.a;
}
