shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_premul_alpha;
// Soft volumetric-looking shells for SkillVfx: mode 0 fresnel dome with a hex pattern (shields), mode 1 light column (fades up,
// soft edges), mode 2 ribbon (beams / dash trails: gaussian across the width, fades along the length).
// Premultiplied alpha like fx_ground: alpha 0 = additive. `age` is driven by a tween.
uniform vec4 color : source_color = vec4(1.0);
uniform vec4 accent : source_color = vec4(1.0);
uniform int mode = 0;
uniform float age = 0.0;
uniform float life = 1.0;
uniform float fade = 0.3;
uniform float alpha = 0.6;
uniform float glow = 1.0;
uniform float lowq = 0.0;
uniform float head = 1.0;   // ribbon: 1 = bright at +z end (UV.y = 1), 0 = symmetric

varying float v_y;

void vertex() {
	v_y = VERTEX.y;
}

float hex_edge(vec2 p) {
	vec2 q = vec2(p.x * 1.1547, p.y + p.x * 0.5773);
	vec2 g = fract(q) - 0.5;
	vec2 h = abs(g);
	float d = max(h.x, max(h.y, (h.x + h.y) * 0.7));
	return smoothstep(0.42, 0.5, d);
}

void fragment() {
	float fo = 1.0 - smoothstep(max(life - fade, 0.0), life, age);
	float fi = smoothstep(0.0, 0.08, age);
	float env = fo * fi;
	float a = 0.0;
	float h = 0.0;
	if (mode == 0) {
		float f = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
		float base = clamp((v_y + 0.05) / 0.15, 0.0, 1.0);
		a = (0.05 + 0.5 * f) * base;
		if (lowq < 0.5) {
			float hx = hex_edge(vec2(UV.x * 14.0 + age * 0.4, UV.y * 9.0)) * (0.25 + 0.75 * f);
			h = hx * 0.55 * base;
		}
		h += f * 0.5 * base;
		float sweep = smoothstep(0.08, 0.0, abs(fract(age * 1.3) - UV.y)) * 0.35;
		h += sweep * base * (1.0 - lowq);
	} else if (mode == 1) {
		float f = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float up = clamp(1.0 - (v_y + 0.5), 0.0, 1.0);   // 1 at the base, 0 at the top
		a = pow(f, 0.8) * (0.25 + 0.75 * up) * up;
		h = pow(f, 3.0) * pow(up, 1.5) * 0.9;
	} else {
		float x = (UV.x - 0.5) * 2.0;
		float core = exp(-x * x * 9.0);
		float halo = exp(-x * x * 2.2);
		float along = mix(smoothstep(0.0, 0.12, UV.y) * (1.0 - smoothstep(0.88, 1.0, UV.y)), smoothstep(0.0, 0.85, UV.y), head);
		float streak = lowq < 0.5 ? 0.8 + 0.2 * sin(UV.y * 40.0 - age * 40.0) : 1.0;
		a = halo * 0.5 * along;
		h = core * along * streak;
	}
	vec3 hi = mix(accent.rgb, vec3(1.0), 0.45);
	float cover = clamp((a + h * 0.6) * alpha * env, 0.0, 1.0);
	vec3 rgb = (color.rgb * a * 0.9 + hi * h * 1.1) * alpha * env;
	ALBEDO = rgb * mix(0.55, 1.0, glow);
	ALPHA = cover * (1.0 - glow * 0.85);
}
