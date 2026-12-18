// Shared body of fxk_surface_add / fxk_surface_mix (src/gameplay/fx_kit.gd): one-off meshes
// (ground decals, slash arcs, beams, bolts). UV.x runs along the shape, UV.y across.
// kind 0 decal: texture spins, fades in, then erodes with noise.
// kind 1 sweep: the shape is revealed from UV.x = 0 to 1 over `sweep` seconds with the texture's
//        bright head riding the reveal front (slash arcs), then erodes.
// kind 2 scroll: texture scrolls along UV.x (beams, bolts), repeats `tile` times.
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 color : source_color = vec4(1.0);
uniform vec4 color2 : source_color = vec4(1.0);   // tint of the bright parts of the texture
uniform int kind = 0;
uniform float age = 0.0;
uniform float life = 0.6;
uniform float alpha = 1.0;
uniform float erode = 0.8;
uniform float spin = 0.0;
uniform float fade_in = 0.08;
uniform float sweep = 0.15;
uniform float tile = 1.0;
uniform float scroll = 2.0;
uniform float intensity = 1.0;
uniform float seed = 0.0;
uniform int cells = 1;           // atlas textures (ink, smoke...): draw one cell of a cells x cells sheet
uniform vec2 cell = vec2(0.0);

void fragment() {
	vec2 uv = UV;
	float ph = clamp(age / max(life, 0.001), 0.0, 1.0);
	float m = 1.0;
	if (kind == 0) {
		float r = spin * age;
		vec2 c = uv - 0.5;
		uv = vec2(c.x * cos(r) - c.y * sin(r), c.x * sin(r) + c.y * cos(r)) + 0.5;
		m = smoothstep(0.0, fade_in, age);
	} else if (kind == 1) {
		float head = clamp(age / max(sweep, 0.001), 0.0, 1.0);
		m = step(uv.x, head);
		uv.x = clamp(uv.x - head + 1.0, 0.0, 1.0);
		ph = clamp((age - sweep) / max(life - sweep, 0.001), 0.0, 1.0);
	} else {
		uv.x = uv.x * tile - age * scroll;
		m = smoothstep(0.0, fade_in, age);
	}
	vec2 suv = uv;
	if (cells > 1 && kind != 2) {
		suv = (clamp(uv, 0.002, 0.998) + cell) / float(cells);
	}
	vec4 t = texture(tex, suv);
	if (kind != 2) {
		t *= step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	}
	float n = texture(noise_tex, UV * vec2(2.3, 1.1) + vec2(seed, seed * 0.37)).r;
	float thr = smoothstep(0.25, 1.0, ph) * erode;
	float a = t.a * smoothstep(thr, thr + 0.14, mix(t.a, n, 0.6)) * m;
	if (kind == 1) {   // slash body: torn into streaks along the swing, thinning toward the inner edge
		float st = texture(noise_tex, vec2(UV.x * 0.45 + seed, UV.y * 4.0)).r;
		a *= mix(smoothstep(0.35, 0.75, st), 1.0, smoothstep(0.55, 0.9, t.r)) * mix(1.0, 1.0 - UV.y, 0.55);
	}
	if (erode < 0.01) {
		a *= 1.0 - smoothstep(0.6, 1.0, ph);
	}
	ALBEDO = mix(color.rgb, color2.rgb, t.r) * intensity;
	ALPHA = clamp(a * alpha * color.a, 0.0, 1.0);
}
