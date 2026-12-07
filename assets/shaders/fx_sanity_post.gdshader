shader_type canvas_item;
// Full-screen sanity distortion: wobble, chromatic aberration and desaturation.
// strength 0 = clean image, 1 = maximum madness.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	float w = strength;
	vec2 off = vec2(sin(uv.y * 18.0 + time_s * 2.3), cos(uv.x * 14.0 + time_s * 1.9)) * 0.006 * w;
	uv += off;
	float ab = 0.004 * w;
	float r = texture(screen_tex, uv + vec2(ab, 0.0)).r;
	float g = texture(screen_tex, uv).g;
	float b = texture(screen_tex, uv - vec2(ab, 0.0)).b;
	vec3 col = vec3(r, g, b);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum) * vec3(1.0, 0.85, 1.1), 0.55 * w);
	COLOR = vec4(col, 1.0);
}
