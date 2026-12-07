shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// Ground ring for tower attack range. uv (0..1) -> circle of radius 0.5. Colour/intensity set from TowerRings.
uniform vec4 col : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform float width = 0.025;
uniform float fill = 0.06;
uniform float intensity = 0.5;
uniform float t = 0.0;
uniform float pulse = 0.0;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0;
	float edge = 1.0 - smoothstep(0.0, width, abs(d - 1.0));
	float inner = (1.0 - smoothstep(0.96, 1.0, d)) * fill;
	float dash = 0.75 + 0.25 * sin(atan(p.y, p.x) * 36.0 + t * 1.5);
	float a = (edge * dash + inner) * intensity * (1.0 + pulse * 0.4 * sin(t * 7.0));
	ALBEDO = col.rgb;
	ALPHA = clamp(a, 0.0, 1.0);
}
